// Ethan's “USB volume” is the receiver's own output control, downstream of
// the relay's Gain and peak limiter. Never use the Mac default or the mic. — GPT-6.3 Astra
#pragma once
#include "HeadsetAvailability.hpp"
#import <AudioToolbox/AudioHardwareService.h>
#include <array>
#include <cmath>
#include <optional>

namespace USBVolume {
constexpr auto mainVolume=kAudioHardwareServiceDeviceProperty_VirtualMainVolume;
constexpr auto output=kAudioObjectPropertyScopeOutput;
constexpr std::array<AudioObjectPropertyAddress,4> signals={{
    {mainVolume,output,0},{kAudioDevicePropertyVolumeScalar,output,1},
    {kAudioDevicePropertyVolumeScalar,output,2},{kAudioDevicePropertyMute,output,0}
}};

struct State {
    float scalar;
    bool muted;
    int percent()const {return int(std::lround(scalar*100));}
};

struct Hardware {
    static bool matches(AudioDeviceID id) {
        return id!=kAudioObjectUnknown &&
            readString(id,kAudioDevicePropertyDeviceUID)==targetUID(RelayTarget::usb) &&
            readProperty<UInt32>(id,kAudioDevicePropertyTransportType)==kAudioDeviceTransportTypeUSB &&
            readProperty<UInt32>(id,kAudioDevicePropertyDeviceIsAlive)==1;
    }
    std::optional<State> read(AudioDeviceID id) const {
        Boolean writable=false;
        if(!matches(id) || AudioObjectIsPropertySettable(id,&signals.front(),&writable)!=noErr || !writable)
            return std::nullopt;
        return State{readProperty<Float32>(id,mainVolume,output),readProperty<UInt32>(id,kAudioDevicePropertyMute,output)!=0};
    }
    bool write(AudioDeviceID id,Float32 scalar) const {
        // A removal may have invalidated the numeric device ID since the last notification.
        return matches(id) && AudioObjectSetPropertyData(id,&signals.front(),0,nullptr,sizeof(scalar),&scalar)==noErr;
    }
};

// Only the selected, validated BTD 900c is eligible. Never cache a desired volume
// or replay a write on device arrival. Read back the actual (possibly stepped) level.
template<class Device>
std::optional<State> read(Device& device,RelayTarget target,const HeadsetAvailability& endpoint) {
    if(target!=RelayTarget::usb || !endpoint.available || !endpoint.device)return std::nullopt;
    try {
        auto value=device.read(endpoint.device);
        if(value && value->scalar>=0 && value->scalar<=1)return value;
    }catch(const std::exception&) {}
    return std::nullopt;
}

template<class Device>
bool set(Device& device,RelayTarget target,const HeadsetAvailability& endpoint,
         AudioDeviceID displayed,bool busy,double percent) {
    if(busy || !displayed || displayed!=endpoint.device ||
       !std::isfinite(percent) || percent<0 || percent>100)return false;
    auto before=read(device,target,endpoint);
    if(!before || before->muted)return false;
    const auto value=Float32(std::round(percent)/100);
    if(std::abs(value-before->scalar)<0.0001f)return true;
    try {return device.write(displayed,value);}catch(const std::exception&) {return false;}
}
}
