// Check for a second link to Ethan's headset only on a requested USB stream.
// Called from the serial control queue, never from audio callbacks. — GPT-6.3 Astra
#pragma once
#include "RouteValidation.hpp"
#include <strings.h>
#include <array>

namespace USBConnection {
enum class Result { notApplicable, alreadySeparate, protectedRoute, unknown, wouldRelease, released, failed };
enum class Mode { preview, usbStarted };
inline const char *description(Result result) {
    switch(result) {
        case Result::notApplicable:return "not_applicable";
        case Result::alreadySeparate:return "no_direct_output";
        case Result::protectedRoute:return "in_use";
        case Result::unknown:return "not_verified";
        case Result::wouldRelease:return "would_disconnect";
        case Result::released:return "disconnected";
        case Result::failed:return "disconnect_failed";
    }
}

// The BTD and the Mac's direct connection both controlled the same player. A
// second EPOS media link could repeatedly pause Spotify even after Relay Stop.
// Only release the idle direct link after USB succeeds. Preserve calls, alert
// routes and deliberate mic selections. Found and fixed by GPT-6.3 Astra.
template<class ReadDefaults,class IsRunning,class Disconnect>
Result separate(const RelayDevices& bound,const std::vector<DeviceInfo>& current,
                ReadDefaults defaults,IsRunning running,Mode mode,Disconnect disconnect) {
    if(!RelayDestination::matches(bound.destination,RelayTarget::usb))return Result::notApplicable;
    const std::string output=targetUID(RelayTarget::bluetooth);
    const auto address=output.substr(0,output.find(':'));
    const auto input=address+":input";
    const DeviceInfo *speaker=nullptr,*mic=nullptr;
    for(const auto& device:current) {
        const bool isOutput=strcasecmp(device.uid.c_str(),output.c_str())==0;
        if(!isOutput && strcasecmp(device.uid.c_str(),input.c_str())!=0)continue;
        auto& slot=isOutput?speaker:mic;
        if(slot || !device.id || device.name!=targetName(RelayTarget::bluetooth) ||
           device.transport!=kAudioDeviceTransportTypeBluetooth || !device.hasAliveStatus || !device.isAlive)
            return Result::unknown;
        slot=&device;
    }
    if(!speaker && !mic)return Result::alreadySeparate;
    if(!speaker || !mic || !speaker->outputs || !mic->inputs)return Result::unknown;
    const auto selected=defaults();
    if(!requiredRouteIssue(bound,current,selected[1]).empty())return Result::unknown;
    for(const auto id:selected) {
        if(!id)return Result::unknown;
        if(id==speaker->id || id==mic->id)return Result::protectedRoute;
    }
    if(running(speaker->id) || running(mic->id))return Result::protectedRoute;
    if(mode==Mode::preview)return Result::wouldRelease;
    return disconnect(address)?Result::released:Result::failed;
}

// Use the same installed Bluetooth tool as Headset preparation. One address,
// no unpairing, no retry or new service. Confirm disappearance in Core Audio.
// Found and fixed by GPT-6.3 Astra.
inline Result check(const RelayDevices& bound,Mode mode) {
    if(!RelayDestination::matches(bound.destination,RelayTarget::usb))return Result::notApplicable;
    try {
        return separate(bound,audioDevices(),[]{
            return std::array<AudioDeviceID,3>{
                readProperty<AudioDeviceID>(kAudioObjectSystemObject,kAudioHardwarePropertyDefaultInputDevice),
                readProperty<AudioDeviceID>(kAudioObjectSystemObject,kAudioHardwarePropertyDefaultOutputDevice),
                readProperty<AudioDeviceID>(kAudioObjectSystemObject,kAudioHardwarePropertyDefaultSystemOutputDevice)};
        },[](AudioDeviceID id){
            return readProperty<UInt32>(id,kAudioDevicePropertyDeviceIsRunningSomewhere)!=0;
        },mode,[](const std::string& address){
            NSTask *task=[NSTask new];
            task.executableURL=[NSURL fileURLWithPath:@"/opt/homebrew/bin/blueutil"];
            task.arguments=@[@"--disconnect",[NSString stringWithUTF8String:address.c_str()]];
            task.standardOutput=NSFileHandle.fileHandleWithNullDevice;
            task.standardError=NSFileHandle.fileHandleWithNullDevice;
            auto done=dispatch_semaphore_create(0);
            task.terminationHandler=^(NSTask*){dispatch_semaphore_signal(done);};
            if(![task launchAndReturnError:nullptr])return false;
            if(dispatch_semaphore_wait(done,dispatch_time(DISPATCH_TIME_NOW,5LL*NSEC_PER_SEC))) {
                if(task.running)[task terminate];
                return false;
            }
            if(task.terminationStatus!=0)return false;
            for(const auto& device:audioDevices())
                if(!strcasecmp(device.uid.c_str(),(address+":output").c_str()) ||
                   !strcasecmp(device.uid.c_str(),(address+":input").c_str()))return false;
            return true;
        });
    }catch(const std::exception&){return Result::unknown;}
}
}
