// Read-only Core Audio device discovery and validation; used by the app and --inspect. — GPT-6.1 Sol
#pragma once
#import <Foundation/Foundation.h>
#import <CoreAudio/CoreAudio.h>
#include <vector>
#include <string>
#include <stdexcept>
#include "Destination.hpp"

struct DeviceInfo {
    AudioDeviceID id=0;
    std::string name,uid,manufacturer;
    UInt32 inputs=0,outputs=0,transport=0;
    double rate=0;
    bool hasAliveStatus=false,isAlive=false;
    std::vector<std::string> inputNames;
};
// Ethan can explicitly select either connection; their microphones are never targets. — GPT-6.1 Sol
namespace RelayDestination {
inline constexpr const char *name="EPOS IMPACT 500";
inline constexpr const char *uid=targetUID(RelayTarget::bluetooth);
inline bool matches(const DeviceInfo& d,RelayTarget t=RelayTarget::bluetooth) {return d.name==targetName(t) && d.uid==targetUID(t) && d.transport==(t==RelayTarget::usb?kAudioDeviceTransportTypeUSB:kAudioDeviceTransportTypeBluetooth) && (t!=RelayTarget::usb || d.manufacturer=="DSEA A/S");}
inline bool compatible(const DeviceInfo& d,RelayTarget t=RelayTarget::bluetooth) {return matches(d,t) && d.inputs==0 && d.outputs==2 && (t==RelayTarget::usb?d.rate==48000:(d.rate==44100 || d.rate==48000)) && d.hasAliveStatus && d.isAlive;}
}
inline AudioObjectPropertyAddress address(AudioObjectPropertySelector selector,AudioObjectPropertyScope scope=kAudioObjectPropertyScopeGlobal,UInt32 element=0) {return {selector,scope,element};}
template<typename T> inline T readProperty(AudioObjectID object,AudioObjectPropertySelector selector,AudioObjectPropertyScope scope=kAudioObjectPropertyScopeGlobal,UInt32 element=0) {
    T value{};UInt32 size=sizeof(T);auto a=address(selector,scope,element);
    if(AudioObjectGetPropertyData(object,&a,0,nullptr,&size,&value)!=noErr) throw std::runtime_error("Audio device details are unavailable. Refresh devices.");
    return value;
}
inline std::string readString(AudioObjectID id,AudioObjectPropertySelector selector,AudioObjectPropertyScope scope=kAudioObjectPropertyScopeGlobal,UInt32 element=0) {
    auto a=address(selector,scope,element);CFStringRef value=nullptr;UInt32 size=sizeof(value);
    if(AudioObjectGetPropertyData(id,&a,0,nullptr,&size,&value)!=noErr || !value)return {};
    NSString *string=CFBridgingRelease(value);return string.UTF8String?:"";
}
inline UInt32 channelCount(AudioDeviceID id,AudioObjectPropertyScope scope) {
    auto a=address(kAudioDevicePropertyStreamConfiguration,scope);UInt32 size=0;
    if(AudioObjectGetPropertyDataSize(id,&a,0,nullptr,&size)!=noErr || size<sizeof(UInt32))return 0;
    std::vector<uint8_t> bytes(size);auto *list=reinterpret_cast<AudioBufferList*>(bytes.data());
    if(AudioObjectGetPropertyData(id,&a,0,nullptr,&size,list)!=noErr)return 0;
    UInt32 count=0;for(UInt32 i=0;i<list->mNumberBuffers;++i)count+=list->mBuffers[i].mNumberChannels;return count;
}
inline std::vector<DeviceInfo> audioDevices() {
    auto a=address(kAudioHardwarePropertyDevices);UInt32 size=0;
    if(AudioObjectGetPropertyDataSize(kAudioObjectSystemObject,&a,0,nullptr,&size)!=noErr)throw std::runtime_error("Cannot read audio devices.");
    std::vector<AudioDeviceID> ids(size/sizeof(AudioDeviceID));
    if(AudioObjectGetPropertyData(kAudioObjectSystemObject,&a,0,nullptr,&size,ids.data())!=noErr)throw std::runtime_error("Cannot read audio devices.");
    std::vector<DeviceInfo> result;
    for(auto id:ids) {
        DeviceInfo d;d.id=id;d.name=readString(id,kAudioObjectPropertyName);d.uid=readString(id,kAudioDevicePropertyDeviceUID);d.manufacturer=readString(id,kAudioObjectPropertyManufacturer);
        d.inputs=channelCount(id,kAudioDevicePropertyScopeInput);d.outputs=channelCount(id,kAudioDevicePropertyScopeOutput);
        try {d.rate=readProperty<Float64>(id,kAudioDevicePropertyNominalSampleRate);d.transport=readProperty<UInt32>(id,kAudioDevicePropertyTransportType);}catch(...) {continue;}
        try {d.isAlive=readProperty<UInt32>(id,kAudioDevicePropertyDeviceIsAlive)!=0;d.hasAliveStatus=true;}catch(...) {}
        for(UInt32 el=1;el<=d.inputs;++el)d.inputNames.push_back(readString(id,kAudioObjectPropertyElementName,kAudioDevicePropertyScopeInput,el));
        result.push_back(d);
    }
    return result;
}
inline DeviceInfo findScarlett(const std::vector<DeviceInfo>& all) {
    std::vector<DeviceInfo> sources;
    for(const auto& d:all)if(d.name=="Scarlett 18i8 USB" && d.manufacturer=="Focusrite" && d.transport==kAudioDeviceTransportTypeUSB)sources.push_back(d);
    if(sources.size()!=1)throw std::runtime_error("Connect one Scarlett 18i8 USB, then refresh devices.");
    return sources.front();
}
// Ethan's Headset command targets the 18i8, even with the two-channel Solo
// attached. An unknown second interface is still ambiguous. The caller also
// checks the multi-output mixer before touching Mute. Found and fixed by GPT-6.3 Astra.
inline bool hasMatchingMonitorSource(const std::vector<DeviceInfo>& all,const DeviceInfo& selected) {
    const auto source=findScarlett(all);
    if(source.uid.empty() || source.uid!=selected.uid || source.id!=selected.id ||
       source.inputs!=20 || source.outputs!=8 || !source.hasAliveStatus || !source.isAlive)return false;
    for(const auto& device:all) {
        if(device.id==source.id || device.manufacturer!="Focusrite" || (!device.inputs && !device.outputs))continue;
        if(device.name!="Scarlett Solo USB" || device.transport!=kAudioDeviceTransportTypeUSB ||
           device.inputs!=2 || device.outputs!=2 || device.uid.empty() || device.uid==source.uid)return false;
    }
    return true;
}
struct RelayDevices { DeviceInfo source,destination; };
inline RelayDevices findRelayDevices(const std::vector<DeviceInfo>& all,RelayTarget target=RelayTarget::bluetooth) {
    std::vector<DeviceInfo> sources,destinations;
    for(const auto& d:all) {
        if(d.name=="Scarlett 18i8 USB" && d.manufacturer=="Focusrite" && d.transport==kAudioDeviceTransportTypeUSB)sources.push_back(d);
        if(RelayDestination::matches(d,target))destinations.push_back(d);
    }
    if(sources.size()!=1)throw std::runtime_error("Connect one Scarlett 18i8 USB, then refresh devices.");
    if(destinations.size()!=1)throw std::runtime_error(target==RelayTarget::usb?"Connect EPOS BTD 900c USB, then refresh devices.":"Connect EPOS IMPACT 500 over Bluetooth, then refresh devices.");
    const auto& s=sources.front();const auto& d=destinations.front();
    if((s.hasAliveStatus&&!s.isAlive)||(d.hasAliveStatus&&!d.isAlive))throw std::runtime_error("An audio device is unavailable. Reconnect it, then Start again.");
    // Focusrite 18i8 3rd Gen: "Loopback 1–2" means Core Audio inputs 11–12, labelled Loop 1/2 by this driver.
    if(s.inputs!=20 || s.inputNames.size()<12 || s.inputNames[10]!="Loop 1" || s.inputNames[11]!="Loop 2" || (s.rate!=44100 && s.rate!=48000))
        throw std::runtime_error("Scarlett needs its 20-input layout with Loop 1–2 at inputs 11–12, at 44.1 or 48 kHz. No settings were changed.");
    if(!RelayDestination::compatible(d,target))throw std::runtime_error(target==RelayTarget::usb?"EPOS BTD 900c needs stereo USB at 48 kHz. No settings were changed.":"EPOS output needs stereo Bluetooth at 44.1 or 48 kHz. No settings were changed.");
    return {s,d};
}
// Stream setup revalidates the selected connection, never a default Bluetooth guess. — GPT-6.1 Sol
inline RelayDevices revalidateRelaySelection(const RelayDevices& selection,const std::vector<DeviceInfo>& current) {
    RelayTarget target;
    if(selection.destination.uid==targetUID(RelayTarget::usb))target=RelayTarget::usb;
    else if(selection.destination.uid==targetUID(RelayTarget::bluetooth))target=RelayTarget::bluetooth;
    else throw std::runtime_error("Unknown headset output; no audio streams opened.");
    const auto fresh=findRelayDevices(current,target);
    if(fresh.source.uid!=selection.source.uid || fresh.destination.uid!=selection.destination.uid || fresh.source.id!=selection.source.id || fresh.destination.id!=selection.destination.id)
        throw std::runtime_error("Audio devices changed. Refresh devices, then Start again.");
    return fresh;
}
inline std::string defaultRoutes() {
    std::string text;
    for(auto selector:{kAudioHardwarePropertyDefaultInputDevice,kAudioHardwarePropertyDefaultOutputDevice,kAudioHardwarePropertyDefaultSystemOutputDevice}) {
        auto id=readProperty<AudioDeviceID>(kAudioObjectSystemObject,selector);
        text+=std::to_string(selector)+"="+std::to_string(id)+" "+readString(id,kAudioObjectPropertyName)+"\n";
    }
    return text;
}
