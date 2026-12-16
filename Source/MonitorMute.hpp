// Optional Focusrite mute ownership; writes only after an explicit Start/mute request. — GPT-6.1 Sol
#pragma once
#include "AudioDevices.hpp"
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#include <atomic>

class MonitorMute {
public:
    std::string inspect(const RelayDevices& selection);
    void begin(const RelayDevices& selection);
    std::string restore() noexcept;
    std::string restorationStatus() const {
        switch(lastRestoration.load()) {
            case RestoreStatus::manual:return "manual_change_preserved";
            case RestoreStatus::alreadyOff:return "already_unmuted_no_press";
            case RestoreStatus::reidentified:return "owned_monitor_reidentified_and_restored";
            case RestoreStatus::restored:return "owned_monitor_restored";
            case RestoreStatus::failed:return "restoration_failed";
            default:return "none";
        }
    }
    bool hasOwnedMute() const {return ownsMute.load();}
    ~MonitorMute(){restore();clearOwnership();}
private:
    std::atomic<bool> ownsMute{false},hasExternalChange{false};
    AXObserverRef observer=nullptr;
    enum class RestoreStatus {none,manual,alreadyOff,reidentified,restored,failed};
    std::atomic<RestoreStatus> lastRestoration{RestoreStatus::none};
    std::string sourceUID;
    pid_t processID=0;
    AXUIElementRef writtenButton=nullptr;
    pid_t findProcess(const RelayDevices& selection,bool *didLaunch=nullptr);
    void clearOwnership() noexcept;
    static void changed(AXObserverRef,AXUIElementRef,CFStringRef,void*);
};
