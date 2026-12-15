// Owns optional monitor mute and restores only its own change, using the focused native helper. — GPT-6.1 Sol
#include "MonitorMute.hpp"
#include "FocusriteMonitorControl.hpp"

std::string MonitorMute::inspect(const RelayDevices& selection) {
    FocusriteMonitorControl control(findProcess(selection));auto value=control.state();control.restoreScroll();
    return value=="On"?"Monitor Outputs 1–2: muted":"Monitor Outputs 1–2: not muted";
}
void MonitorMute::begin(const RelayDevices& selection) {
    if(ownsMute)throw std::runtime_error("A previous monitor mute still needs restoration. Stop, then check Focusrite.");
    try {
        const auto process=findProcess(selection);FocusriteMonitorControl control(process);
        if(control.state()=="On") {control.restoreScroll();return;}
        sourceUID=selection.source.uid;processID=process;writtenButton=(AXUIElementRef)CFRetain(control.button());ownsMute=true;hasExternalChange=false;
        control.setMuted(true);
        if(AXObserverCreate(processID,changed,&observer)==kAXErrorSuccess) {
            if(AXObserverAddNotification(observer,writtenButton,kAXValueChangedNotification,this)==kAXErrorSuccess)
                CFRunLoopAddSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(observer),kCFRunLoopCommonModes);
            else {CFRelease(observer);observer=nullptr;}
        }
        control.restoreScroll();
    }catch(const std::exception& error) {
        const std::string original=error.what();const auto restoration=restore();
        throw std::runtime_error(original+(restoration.empty()?"":" "+restoration));
    }
}
std::string MonitorMute::restore() noexcept {
    if(!ownsMute)return {};
    if(hasExternalChange.load()) {lastRestoration=RestoreStatus::manual;clearOwnership();return {};}
    try {
        RelayDevices selection;selection.source=findScarlett(audioDevices());
        if(selection.source.uid!=sourceUID)throw std::runtime_error("Scarlett changed; monitor Mute was left untouched.");
        const auto process=findProcess(selection);
        if(process!=processID)throw std::runtime_error("Focusrite restarted; monitor Mute was left untouched.");
        FocusriteMonitorControl control(process);
        const bool alreadyOff=control.state()=="Off",rebuilt=!CFEqual(control.button(),writtenButton);
        if(hasExternalChange.load()){control.restoreScroll();clearOwnership();return {};}
        control.restoreOwnedMute(writtenButton,true);control.restoreScroll();lastRestoration=alreadyOff?RestoreStatus::alreadyOff:(rebuilt?RestoreStatus::reidentified:RestoreStatus::restored);clearOwnership();return {};
    }catch(const std::exception& e) {lastRestoration=RestoreStatus::failed;return e.what();}catch(...) {lastRestoration=RestoreStatus::failed;return "Check Focusrite monitor Mute manually.";}
}
pid_t MonitorMute::findProcess(const RelayDevices& selection) {
    if(!AXIsProcessTrusted())throw std::runtime_error("Monitor mute needs Accessibility access for this app in System Settings.");
    if(!hasMatchingMonitorSource(audioDevices(),selection.source))
        throw std::runtime_error("Monitor mute needs the same single Scarlett connected.");
    auto apps=[NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.focusrite.FocusriteControl"];
    if(apps.count!=1)throw std::runtime_error("Open Focusrite Control with its Output Routing controls available.");
    return apps.firstObject.processIdentifier;
}
void MonitorMute::clearOwnership() noexcept {
    ownsMute=false;
    if(observer) {CFRunLoopRemoveSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(observer),kCFRunLoopCommonModes);if(writtenButton)AXObserverRemoveNotification(observer,writtenButton,kAXValueChangedNotification);CFRelease(observer);observer=nullptr;}
    if(writtenButton) {CFRelease(writtenButton);writtenButton=nullptr;}
}
void MonitorMute::changed(AXObserverRef,AXUIElementRef element,CFStringRef,void *context) {
    auto& self=*static_cast<MonitorMute*>(context);
    // Off-screen disappearance is not proof of a manual mute change. Found and fixed by GPT-6.1 Sol.
    try {if(self.ownsMute.load() && FocusriteMonitorControl::readMuteValue(element)=="Off")self.hasExternalChange=true;}catch(...) {}
}
