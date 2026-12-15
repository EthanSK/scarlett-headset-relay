// Focusrite exposes only visible output rows. Its scrollbar AXValue is a string, not a number.
// This helper preserves the list position and never selects another output or activates the app.
// Found and fixed by GPT-6.1 Sol.
#include "FocusriteMonitorControl.hpp"
#include <chrono>
#include <stdexcept>
#include <vector>

static id attribute(AXUIElementRef element,CFStringRef key) {
    CFTypeRef result=nullptr;if(AXUIElementCopyAttributeValue(element,key,&result)!=kAXErrorSuccess)return nil;
    return CFBridgingRelease(result);
}
static std::string text(AXUIElementRef element,CFStringRef key) {
    id result=attribute(element,key);return [result isKindOfClass:NSString.class]?[result UTF8String]:"";
}
// Only inspect this bounded visible subtree after Outputs is absent. A disconnected
// controller is distinct from ambiguous controls; healthy switches keep their old path.
// Never restart a service, ask for privilege or press a control from this read. — Codex
static bool showsDisconnectedHardware(AXUIElementRef element,unsigned depth,unsigned& remaining,
                                      std::chrono::steady_clock::time_point before) {
    if(remaining==0 || std::chrono::steady_clock::now()>=before)return false;
    --remaining;
    for(CFStringRef key:{kAXTitleAttribute,kAXValueAttribute}) {
        if(std::chrono::steady_clock::now()>=before)return false;
        const auto value=text(element,key);
        if(value.rfind("No Hardware Connected",0)==0 || value.rfind("No Hardware Detected",0)==0)return true;
    }
    if(depth==0 || std::chrono::steady_clock::now()>=before)return false;
    NSArray *children=attribute(element,kAXChildrenAttribute);
    for(id value in children) {
        if(remaining==0)break;
        if(showsDisconnectedHardware((__bridge AXUIElementRef)value,depth-1,remaining,before))return true;
    }
    return false;
}
static AXUIElementRef namedChild(AXUIElementRef parent,const char *role,const char *title,bool optional=false) {
    NSArray *children=attribute(parent,kAXChildrenAttribute);std::vector<AXUIElementRef> matches;
    for(id value in children) {auto child=(__bridge AXUIElementRef)value;
        if(text(child,kAXRoleAttribute)==role && text(child,kAXTitleAttribute)==title)matches.push_back(child);
    }
    if(matches.empty() && optional)return nullptr;
    if(matches.size()!=1)throw std::runtime_error(std::string("Focusrite ")+title+" control is unavailable or ambiguous.");
    return (AXUIElementRef)CFRetain(matches.front());
}
FocusriteMonitorControl::FocusriteMonitorControl(pid_t process) {
    try {
        application=AXUIElementCreateApplication(process);AXUIElementSetMessagingTimeout(application,0.5);
        NSArray *windows=attribute(application,kAXWindowsAttribute);std::vector<AXUIElementRef> matches;
        // On another Space, AXWindows can be empty while the same process's
        // AXMainWindow still exposes the mixer. Never raise or switch desktops,
        // or pick a winner from multiple matches. Found and fixed by GPT-6.3 Astra.
        if([windows isKindOfClass:NSArray.class] && windows.count==0) {
            id main=attribute(application,kAXMainWindowAttribute);
            if(main)windows=@[main];
        }
        for(id value in windows) {auto element=(__bridge AXUIElementRef)value;
            if(text(element,kAXRoleAttribute)=="AXWindow" && text(element,kAXTitleAttribute)=="Focusrite Control")matches.push_back(element);}
        if(matches.size()!=1)throw std::runtime_error("Focusrite Control window is unavailable or ambiguous.");
        window=(AXUIElementRef)CFRetain(matches.front());outputs=namedChild(window,"AXGroup","Outputs",true);
        if(!outputs) {
            unsigned remaining=64;
            if(showsDisconnectedHardware(window,3,remaining,std::chrono::steady_clock::now()+std::chrono::milliseconds(150)))
                throw std::runtime_error("Focusrite Control: No Hardware Connected. Restart Focusrite Control Server, then try Headset again.");
            // Input Settings hides the output controls. Reveal the existing
            // Output Routing page without activating Focusrite or editing a mix.
            inputPage=namedChild(window,"AXRadioButton","Input Settings");
            outputPage=namedChild(window,"AXRadioButton","Output Routing");
            if(text(inputPage,kAXValueAttribute)!="On" || text(outputPage,kAXValueAttribute)!="Off")
                throw std::runtime_error("Focusrite output page state is unavailable.");
            hasChangedPage=true;
            if(AXUIElementPerformAction(outputPage,kAXPressAction)!=kAXErrorSuccess)
                throw std::runtime_error("Cannot show Focusrite Output Routing.");
            outputs=namedChild(window,"AXGroup","Outputs");
            if(text(outputPage,kAXValueAttribute)!="On")throw std::runtime_error("Focusrite Output Routing was not confirmed.");
        }
        monitor=namedChild(outputs,"AXGroup","Monitor Outputs 1-2",true);
        if(!monitor) {
            NSArray *children=attribute(outputs,kAXChildrenAttribute);std::vector<AXUIElementRef> scrollbars;
            for(id value in children) {auto child=(__bridge AXUIElementRef)value;
                if(text(child,kAXRoleAttribute)=="AXScrollBar" && text(child,kAXOrientationAttribute)=="AXVerticalOrientation")scrollbars.push_back(child);
            }
            if(scrollbars.size()!=1)throw std::runtime_error("Focusrite output list has no unique vertical scrollbar.");
            scrollbar=(AXUIElementRef)CFRetain(scrollbars.front());
            if(AXUIElementCopyAttributeValue(scrollbar,kAXValueAttribute,&previousScroll)!=kAXErrorSuccess || !previousScroll || CFGetTypeID(previousScroll)!=CFStringGetTypeID())
                throw std::runtime_error("Focusrite output scroll position cannot be preserved.");
            // A numeric zero is silently ignored by this JUCE control; the exact string value works. Found and fixed by GPT-6.1 Sol.
            hasChangedScroll=true;
            if(AXUIElementSetAttributeValue(scrollbar,kAXValueAttribute,CFSTR("0"))!=kAXErrorSuccess)
                throw std::runtime_error("Cannot reveal Focusrite monitor outputs.");
            monitor=namedChild(outputs,"AXGroup","Monitor Outputs 1-2");
        }
        // A Solo has no outputs 3-4. Refuse a different mixer, even when a
        // Monitor Outputs 1-2 label is present. Found and fixed by GPT-6.3 Astra.
        CFRelease(namedChild(outputs,"AXGroup","Analogue 3-4"));
        muteButton=namedChild(monitor,"AXButton","Mute");
        if(![attribute(muteButton,kAXEnabledAttribute) boolValue])throw std::runtime_error("Focusrite monitor Mute is disabled.");
        CFArrayRef actions=nullptr;bool canPress=false;
        if(AXUIElementCopyActionNames(muteButton,&actions)==kAXErrorSuccess) {canPress=CFArrayContainsValue(actions,CFRangeMake(0,CFArrayGetCount(actions)),kAXPressAction);CFRelease(actions);}
        if(!canPress)throw std::runtime_error("Focusrite monitor Mute has no supported press action.");
        state();
    }catch(...) {release();throw;}
}
FocusriteMonitorControl::~FocusriteMonitorControl() {release();}
std::string FocusriteMonitorControl::readMuteValue(AXUIElementRef button) {
    const auto value=text(button,kAXValueAttribute);
    if(value!="On" && value!="Off")throw std::runtime_error("Focusrite monitor Mute state is unreadable; no blind toggle was used.");
    return value;
}
std::string FocusriteMonitorControl::state() const {
    const auto value=readMuteValue(muteButton);const auto help=text(muteButton,kAXHelpAttribute);
    if(help!="Mute Monitor Outputs 1-2" && help!="Unmute Monitor Outputs 1-2")
        throw std::runtime_error("Focusrite monitor Mute context could not be verified.");
    return value;
}
void FocusriteMonitorControl::setMuted(bool muted) {
    const std::string expected=muted?"On":"Off";
    if(state()==expected)return;
    // One press only. Await the actual state change, without adding a timed pause or retrying a toggle. — GPT-6.1 Sol
    const auto result=AXUIElementPerformAction(muteButton,kAXPressAction);
    const auto deadline=std::chrono::steady_clock::now()+std::chrono::milliseconds(750);
    do {try {if(state()==expected)return;}catch(...) {} }while(std::chrono::steady_clock::now()<deadline);
    throw std::runtime_error(result==kAXErrorSuccess?"Focusrite did not confirm the requested monitor Mute state.":"Focusrite monitor Mute press was not confirmed.");
}
void FocusriteMonitorControl::restoreOwnedMute(AXUIElementRef originalButton,bool hasVerifiedOwner) {
    // AX objects can be recreated by revealing/restoring a JUCE page. The caller
    // may authorize a new object only after rechecking the owned Scarlett UID,
    // same Focusrite process, unique exact monitor path and no observed manual
    // change. An already-Off state never presses Mute. Found and fixed by GPT-6.1 Sol.
    if(state()=="Off")return;
    if(!originalButton || (!CFEqual(muteButton,originalButton) && !hasVerifiedOwner))
        throw std::runtime_error("Focusrite monitor control changed; its Mute was left untouched.");
    setMuted(false);
}
void FocusriteMonitorControl::restoreScroll() {
    if(hasChangedScroll) {
        if(AXUIElementSetAttributeValue(scrollbar,kAXValueAttribute,previousScroll)!=kAXErrorSuccess)
            throw std::runtime_error("Monitor action finished, but the Focusrite list position could not be restored.");
        CFTypeRef current=nullptr;
        const bool restored=AXUIElementCopyAttributeValue(scrollbar,kAXValueAttribute,&current)==kAXErrorSuccess && current && CFEqual(current,previousScroll);
        if(current)CFRelease(current);
        if(!restored)throw std::runtime_error("Monitor action finished, but the Focusrite list position was not confirmed.");
        hasChangedScroll=false;
    }
    if(hasChangedPage) {
        if(text(outputPage,kAXValueAttribute)=="On" && text(inputPage,kAXValueAttribute)=="Off") {
            if(AXUIElementPerformAction(inputPage,kAXPressAction)!=kAXErrorSuccess || text(inputPage,kAXValueAttribute)!="On")
                throw std::runtime_error("Monitor action finished, but the Focusrite page could not be restored.");
        }
        hasChangedPage=false;
    }
}
void FocusriteMonitorControl::release() noexcept {
    try{restoreScroll();}catch(...){}
    for(auto element:{muteButton,monitor,scrollbar,outputs,window,application,inputPage,outputPage})if(element)CFRelease(element);
    if(previousScroll)CFRelease(previousScroll);
    muteButton=monitor=scrollbar=outputs=window=application=inputPage=outputPage=nullptr;previousScroll=nullptr;hasChangedScroll=hasChangedPage=false;
}
