// Native equivalent of a focused AppleScript: reveal, identify, press and read back one monitor Mute control. — GPT-6.1 Sol
#pragma once
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#include <string>

class FocusriteMonitorControl {
public:
    explicit FocusriteMonitorControl(pid_t process,bool launched=false);
    ~FocusriteMonitorControl();
    FocusriteMonitorControl(const FocusriteMonitorControl&)=delete;
    FocusriteMonitorControl& operator=(const FocusriteMonitorControl&)=delete;
    AXUIElementRef button() const {return muteButton;}
    std::string state() const;
    void setMuted(bool muted);
    void restoreOwnedMute(AXUIElementRef originalButton,bool hasVerifiedOwner=false);
    void restoreScroll();
    static std::string readMuteValue(AXUIElementRef button);
private:
    AXUIElementRef application=nullptr,window=nullptr,outputs=nullptr,monitor=nullptr,muteButton=nullptr,scrollbar=nullptr,inputPage=nullptr,outputPage=nullptr;
    CFTypeRef previousScroll=nullptr;
    bool hasChangedScroll=false;
    bool hasChangedPage=false;
    void release() noexcept;
};
