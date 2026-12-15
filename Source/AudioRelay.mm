// AUHAL stream setup, lifecycle and callbacks for the driverless Scarlett → EPOS relay. — GPT-6.1 Sol
#include "AudioRelay.hpp"
#include <cstring>

static void requireAudio(OSStatus result,const char *operation) {
    if(result!=noErr)throw std::runtime_error(std::string(operation)+" failed (Core Audio "+std::to_string(result)+"). No default devices were changed.");
}
static AudioUnit makeHAL() {
    AudioComponentDescription description{kAudioUnitType_Output,kAudioUnitSubType_HALOutput,kAudioUnitManufacturer_Apple,0,0};
    AudioUnit unit=nullptr;auto component=AudioComponentFindNext(nullptr,&description);
    if(!component)throw std::runtime_error("macOS audio output unit is unavailable.");
    requireAudio(AudioComponentInstanceNew(component,&unit),"Create audio unit");return unit;
}
static AudioStreamBasicDescription stereoFormat(double rate) {
    AudioStreamBasicDescription format{};format.mSampleRate=rate;format.mFormatID=kAudioFormatLinearPCM;
    format.mFormatFlags=AudioFormatFlags(kAudioFormatFlagsNativeFloatPacked)|AudioFormatFlags(kAudioFormatFlagIsNonInterleaved);
    format.mBytesPerPacket=sizeof(float);format.mFramesPerPacket=1;format.mBytesPerFrame=sizeof(float);format.mChannelsPerFrame=2;format.mBitsPerChannel=32;return format;
}
void AudioRelay::start(const RelayDevices& selection) {
    stop();devices=selection;deviceChanged=false;callbackError=0;
    // Re-read the exact selected connection after any device reconnect. — GPT-6.1 Sol
    devices=revalidateRelaySelection(selection,audioDevices());
    try {
        captureUnit=makeHAL();UInt32 enable=1,disable=0;
        requireAudio(AudioUnitSetProperty(captureUnit,kAudioOutputUnitProperty_EnableIO,kAudioUnitScope_Input,1,&enable,sizeof(enable)),"Enable Scarlett input");
        requireAudio(AudioUnitSetProperty(captureUnit,kAudioOutputUnitProperty_EnableIO,kAudioUnitScope_Output,0,&disable,sizeof(disable)),"Disable Scarlett output");
        requireAudio(AudioUnitSetProperty(captureUnit,kAudioOutputUnitProperty_CurrentDevice,kAudioUnitScope_Global,0,&devices.source.id,sizeof(AudioDeviceID)),"Select Scarlett input");
        auto inputFormat=stereoFormat(devices.source.rate);
        requireAudio(AudioUnitSetProperty(captureUnit,kAudioUnitProperty_StreamFormat,kAudioUnitScope_Output,1,&inputFormat,sizeof(inputFormat)),"Set loopback client format");
        SInt32 channelMap[2]={10,11};
        requireAudio(AudioUnitSetProperty(captureUnit,kAudioOutputUnitProperty_ChannelMap,kAudioUnitScope_Output,1,channelMap,sizeof(channelMap)),"Select Loopback 1–2 only");
        SInt32 actualMap[2]={-1,-1};UInt32 mapSize=sizeof(actualMap);
        requireAudio(AudioUnitGetProperty(captureUnit,kAudioOutputUnitProperty_ChannelMap,kAudioUnitScope_Output,1,actualMap,&mapSize),"Verify Loopback map");
        if(mapSize!=sizeof(actualMap) || actualMap[0]!=10 || actualMap[1]!=11)throw std::runtime_error("Scarlett did not accept the Loopback 1–2 channel map.");
        AURenderCallbackStruct inputCallback{captureCallback,this};
        requireAudio(AudioUnitSetProperty(captureUnit,kAudioOutputUnitProperty_SetInputCallback,kAudioUnitScope_Global,0,&inputCallback,sizeof(inputCallback)),"Set loopback callback");
        playbackUnit=makeHAL();
        requireAudio(AudioUnitSetProperty(playbackUnit,kAudioOutputUnitProperty_EnableIO,kAudioUnitScope_Input,1,&disable,sizeof(disable)),"Disable EPOS microphone");
        requireAudio(AudioUnitSetProperty(playbackUnit,kAudioOutputUnitProperty_CurrentDevice,kAudioUnitScope_Global,0,&devices.destination.id,sizeof(AudioDeviceID)),"Select EPOS output");
        auto outputFormat=stereoFormat(devices.destination.rate);
        requireAudio(AudioUnitSetProperty(playbackUnit,kAudioUnitProperty_StreamFormat,kAudioUnitScope_Input,0,&outputFormat,sizeof(outputFormat)),"Set EPOS client format");
        AURenderCallbackStruct outputCallback{playbackCallback,this};
        requireAudio(AudioUnitSetProperty(playbackUnit,kAudioUnitProperty_SetRenderCallback,kAudioUnitScope_Input,0,&outputCallback,sizeof(outputCallback)),"Set EPOS callback");
        requireAudio(AudioUnitInitialize(captureUnit),"Initialize Scarlett input");
        requireAudio(AudioUnitInitialize(playbackUnit),"Initialize EPOS output");
        UInt32 maximum=0,size=sizeof(maximum);
        requireAudio(AudioUnitGetProperty(captureUnit,kAudioUnitProperty_MaximumFramesPerSlice,kAudioUnitScope_Global,0,&maximum,&size),"Read input buffer size");
        if(maximum>maximumFrames)throw std::runtime_error("Scarlett audio buffer is too large for this test app.");
        dsp.reset(devices.source.rate,devices.destination.rate);
        captureBuffers.count=2;
        captureBuffers.buffers[0]={1,maximumFrames*sizeof(float),captureLeft.data()};captureBuffers.buffers[1]={1,maximumFrames*sizeof(float),captureRight.data()};
        for(auto id:{devices.source.id,devices.destination.id}) {
            addListener(id,kAudioDevicePropertyDeviceIsAlive);addListener(id,kAudioDevicePropertyNominalSampleRate);
            addListener(id,kAudioDevicePropertyStreamConfiguration,id==devices.source.id?kAudioDevicePropertyScopeInput:kAudioDevicePropertyScopeOutput);
        }
        addListener(kAudioObjectSystemObject,kAudioHardwarePropertyDevices);
        for(auto selector:{kAudioHardwarePropertyDefaultInputDevice,kAudioHardwarePropertyDefaultOutputDevice,kAudioHardwarePropertyDefaultSystemOutputDevice})addListener(kAudioObjectSystemObject,selector);
        if(readProperty<Float64>(devices.source.id,kAudioDevicePropertyNominalSampleRate)!=devices.source.rate || readProperty<Float64>(devices.destination.id,kAudioDevicePropertyNominalSampleRate)!=devices.destination.rate)
            throw std::runtime_error("An audio device changed sample rate during setup. Refresh devices.");
        if(readProperty<AudioDeviceID>(kAudioObjectSystemObject,kAudioHardwarePropertyDefaultOutputDevice)!=devices.source.id)
            throw std::runtime_error("Default output changed from Scarlett during setup.");
        startedAt=AudioGetCurrentHostTime();
        requireAudio(AudioOutputUnitStart(captureUnit),"Start Scarlett loopback");
        requireAudio(AudioOutputUnitStart(playbackUnit),"Start EPOS output");
        if(!initialIO.wait(3))throw std::runtime_error("EPOS output did not start sending audio. Check the headset, then Start again.");
        startupReadyMs=ageSeconds(startedAt.load())*1000;
        const auto issue=requiredRouteIssue(devices,audioDevices(),readProperty<AudioDeviceID>(kAudioObjectSystemObject,kAudioHardwarePropertyDefaultOutputDevice));
        if(!issue.empty())throw std::runtime_error(issue);
        isRunning=true;
    }catch(...) {stop();throw;}
}
void AudioRelay::stop() noexcept {
    sessionGeneration.fetch_add(1);
    isRunning=false;
    for(const auto& listener:listeners)AudioObjectRemovePropertyListener(listener.object,&listener.property,changeCallback,this);
    listeners.clear();
    // Stop/dispose before wiping buffers: Core Audio callbacks cannot outlive their storage.
    for(auto *unit:{&playbackUnit,&captureUnit})if(*unit) {AudioOutputUnitStop(*unit);AudioUnitUninitialize(*unit);AudioComponentInstanceDispose(*unit);*unit=nullptr;}
    std::fill(captureLeft.begin(),captureLeft.end(),0);std::fill(captureRight.begin(),captureRight.end(),0);
    dsp.reset(48000,48000);callbackError=0;
    captureFrames=0;playbackFrames=0;startedAt=0;lastCaptureAt=0;lastPlaybackAt=0;
    startupReadyMs=0;longestInputGap=0;
    initialIO.reset();
}
OSStatus AudioRelay::captureCallback(void *context,AudioUnitRenderActionFlags *flags,const AudioTimeStamp *time,UInt32,UInt32 count,AudioBufferList*) {
    auto& self=*static_cast<AudioRelay*>(context);
    if(count>maximumFrames) {self.callbackError=kAudioUnitErr_TooManyFramesToProcess;return noErr;}
    self.captureBuffers.buffers[0].mDataByteSize=count*sizeof(float);self.captureBuffers.buffers[1].mDataByteSize=count*sizeof(float);
    const auto result=AudioUnitRender(self.captureUnit,flags,time,1,count,reinterpret_cast<AudioBufferList*>(&self.captureBuffers));
    if(result!=noErr) {self.callbackError=result;return noErr;}
    self.dsp.capture(self.captureLeft.data(),self.captureRight.data(),count);
    if(count) {
        const auto now=AudioGetCurrentHostTime(),previous=self.lastCaptureAt.exchange(now);
        if(previous && now>previous && now-previous>self.longestInputGap.load(std::memory_order_relaxed))
            self.longestInputGap.store(now-previous,std::memory_order_relaxed);
        self.captureFrames.fetch_add(count,std::memory_order_relaxed);
        self.initialIO.input();
    }
    return noErr;
}
OSStatus AudioRelay::playbackCallback(void *context,AudioUnitRenderActionFlags *flags,const AudioTimeStamp*,UInt32,UInt32 count,AudioBufferList *data) {
    auto& self=*static_cast<AudioRelay*>(context);
    if(!data)return noErr;
    if(data->mNumberBuffers!=2 || data->mBuffers[0].mNumberChannels!=1 || data->mBuffers[1].mNumberChannels!=1 || !data->mBuffers[0].mData || !data->mBuffers[1].mData || data->mBuffers[0].mDataByteSize<count*sizeof(float) || data->mBuffers[1].mDataByteSize<count*sizeof(float) || self.callbackError.load()!=0 || self.deviceChanged.load()) {
        for(UInt32 i=0;i<data->mNumberBuffers;++i)if(data->mBuffers[i].mData)std::memset(data->mBuffers[i].mData,0,data->mBuffers[i].mDataByteSize);
        *flags|=kAudioUnitRenderAction_OutputIsSilence;
        if(!self.callbackError.load() && !self.deviceChanged.load())self.callbackError=kAudioUnitErr_FormatNotSupported;
        return noErr;
    }
    self.dsp.render(static_cast<float*>(data->mBuffers[0].mData),static_cast<float*>(data->mBuffers[1].mData),count);
    self.playbackFrames.fetch_add(count,std::memory_order_relaxed);self.lastPlaybackAt=AudioGetCurrentHostTime();if(count)self.initialIO.output();return noErr;
}
OSStatus AudioRelay::changeCallback(AudioObjectID object,UInt32 count,const AudioObjectPropertyAddress properties[],void *context) {
    auto& self=*static_cast<AudioRelay*>(context);
    DeviceChangeEvent event;event.object=object;event.generation=self.sessionGeneration.load();
    if(count && properties)event.properties.assign(properties,properties+count);
    // Do not silence output merely because an unrelated device appeared or disappeared.
    // The serial control queue revalidates our exact endpoints before setting deviceChanged.
    if(self.changeHandler)self.changeHandler(std::move(event));return noErr;
}
void AudioRelay::addListener(AudioObjectID id,AudioObjectPropertySelector selector,AudioObjectPropertyScope scope) {
    auto property=address(selector,scope);requireAudio(AudioObjectAddPropertyListener(id,&property,changeCallback,this),"Watch audio device changes");listeners.push_back({id,property});
}
