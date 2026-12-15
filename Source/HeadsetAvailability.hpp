// Read-only macOS endpoint state. An available endpoint is not proof of power or audible sound. — GPT-6.1 Sol
#pragma once
#include "AudioDevices.hpp"
struct HeadsetAvailability {
    bool available=false;
    AudioDeviceID device=0;
    std::string state="unavailable",message="EPOS unavailable · turn on and connect the headset";
};
inline HeadsetAvailability headsetAvailability(const std::vector<DeviceInfo>& devices,RelayTarget target=RelayTarget::bluetooth) {
    std::vector<DeviceInfo> matches;
    for(const auto& d:devices)if(d.uid==targetUID(target))matches.push_back(d);
    if(matches.empty())return {false,0,"unavailable",target==RelayTarget::usb?"USB dongle unavailable · connect BTD 900c":"EPOS unavailable · turn on and connect the headset"};
    if(matches.size()!=1)return {false,0,"ambiguous","More than one EPOS output found"};
    const auto& d=matches.front();
    if(d.hasAliveStatus&&!d.isAlive)return {false,d.id,"unavailable","EPOS unavailable · turn on and connect the headset"};
    if(!d.hasAliveStatus)return {false,d.id,"unknown","EPOS availability could not be checked"};
    if(!RelayDestination::compatible(d,target))
        return {false,d.id,"incompatible",target==RelayTarget::usb?"EPOS BTD 900c needs stereo USB at 48 kHz":"EPOS output needs stereo Bluetooth at 44.1 or 48 kHz"};
    return {true,d.id,"available",target==RelayTarget::usb?"USB dongle available · headset link not verified":"EPOS available to macOS"};
}
