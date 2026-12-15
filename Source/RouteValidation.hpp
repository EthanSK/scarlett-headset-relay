// Revalidate only dependencies of this relay; unrelated microphones and alert outputs are not dependencies. — GPT-6.1 Sol
#pragma once
#include "AudioDevices.hpp"
inline std::string requiredRouteIssue(const RelayDevices& bound,const std::vector<DeviceInfo>& current,AudioDeviceID defaultOutput) {
    const DeviceInfo *source=nullptr,*destination=nullptr;
    for(const auto& device:current) {
        if(device.id==bound.source.id && device.uid==bound.source.uid)source=&device;
        if(device.id==bound.destination.id && device.uid==bound.destination.uid)destination=&device;
    }
    if(!source)return "Scarlett disconnected or changed. Refresh devices, then Start.";
    if(!destination)return "EPOS disconnected or changed. Reconnect the headset, then Start.";
    if(!source->hasAliveStatus || !source->isAlive)return "Scarlett is unavailable. Check its connection.";
    if(!destination->hasAliveStatus || !destination->isAlive)return "EPOS is unavailable. Check its connection.";
    if(defaultOutput!=bound.source.id)return "Default output changed from Scarlett.";
    if(source->rate!=bound.source.rate)return "Scarlett sample rate changed. Refresh devices, then Start.";
    if(destination->rate!=bound.destination.rate)return "EPOS sample rate changed. Refresh devices, then Start.";
    if(source->inputs!=20 || source->inputNames.size()<12 || source->inputNames[10]!="Loop 1" || source->inputNames[11]!="Loop 2")return "Scarlett Loopback layout changed. Refresh devices.";
    if(!RelayDestination::compatible(*destination,bound.destination.uid==targetUID(RelayTarget::usb)?RelayTarget::usb:RelayTarget::bluetooth))return "EPOS output layout changed. Refresh devices.";
    return {};
}
