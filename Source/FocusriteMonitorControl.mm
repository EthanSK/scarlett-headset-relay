// Focusrite exposes only visible output rows. Its scrollbar AXValue is a string, not a number.
// This helper preserves the list position and never selects another output or clicks by location.
// Found and fixed by GPT-6.1 Sol.
#include "FocusriteMonitorControl.hpp"
#include <chrono>
#include <stdexcept>
#include <vector>
#include <thread>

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
// JUCE can publish a new page or row after the AX action returns.
// Re-read only missing nodes, never repeat a press or tolerate ambiguity.
// Found and fixed by GPT-6.3 Astra.
static AXUIElementRef revealedChild(AXUIElementRef parent,const char *role,const char *title) {
    const auto deadline=std::chrono::steady_clock::now()+std::chrono::milliseconds(300);
    do {
        @autoreleasepool {
            if(auto child=namedChild(parent,role,title,true))return child;
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(12));
    } while(std::chrono::steady_clock::now()<deadline);
    return namedChild(parent,role,title);
}
// “Switch audio headset” needs the 18i8 even when the Solo is frontmost.
// The same window can appear through several AX paths. Use object identity,
// never display coordinates, ordering or a window title alone. Found and fixed by GPT-6.3 Astra.
static NSArray *controllerWindows(AXUIElementRef app) {
    NSMutableArray *windows=[NSMutableArray array];
    auto add=[&](id candidate) {
        if(!candidate || [windows containsObject:candidate])return;
        auto e=(__bridge AXUIElementRef)candidate;
        if(text(e,kAXRoleAttribute)=="AXWindow" && text(e,kAXTitleAttribute)=="Focusrite Control")
            [windows addObject:candidate];
    };
    for(CFStringRef key:{kAXWindowsAttribute,kAXChildrenAttribute,CFSTR("AXChildrenInNavigationOrder")}) {
        id list=attribute(app,key);
        if([list isKindOfClass:NSArray.class])for(id candidate in list)add(candidate);
    }
    add(attribute(app,kAXMainWindowAttribute));
    add(attribute(app,kAXFocusedWindowAttribute));
    return windows;
}

// The Solo really does expose an empty Outputs group. Settings identifies it
// even on Input Settings. Leave an already open drawer alone. Found and fixed by GPT-6.3 Astra.
static bool showsSolo(AXUIElementRef window) {
    auto settings=namedChild(window,"AXCheckBox","Settings",true);
    if(!settings)return false;
    __attribute__((objc_precise_lifetime)) id owner=CFBridgingRelease(settings);
    auto toggle=(__bridge AXUIElementRef)owner;
    const bool closed=text(toggle,kAXValueAttribute)=="Off";
    if(closed)AXUIElementPerformAction(toggle,kAXPressAction);
    if(text(toggle,kAXValueAttribute)!="On")return false;
    // Settings can report On before the model text enters the tree. Only
    // re-read during discovery, never repeat a press. Found and fixed by GPT-6.3 Astra.
    unsigned models=0;
    bool solo=false;
    const auto deadline=std::chrono::steady_clock::now()+std::chrono::milliseconds(350);
    do {
        @autoreleasepool {
            for(id value in attribute(window,kAXChildrenAttribute)) {
                auto e=(__bridge AXUIElementRef)value;
                if(text(e,kAXRoleAttribute)!="AXStaticText")continue;
                auto label=text(e,kAXValueAttribute);
                if(label.rfind("Scarlett ",0)==0){++models;solo=label=="Scarlett Solo (3rd Gen)";}
            }
        }
        if(!models && closed)std::this_thread::sleep_for(std::chrono::milliseconds(12));
    } while(!models && closed && std::chrono::steady_clock::now()<deadline);
    if(closed && text(toggle,kAXValueAttribute)=="On") {
        AXUIElementPerformAction(toggle,kAXPressAction);
        if(text(toggle,kAXValueAttribute)!="Off")
            throw std::runtime_error("Focusrite Control settings could not be restored.");
    }
    return models==1 && solo;
}
static constexpr auto soloMessage="Focusrite Control is showing the Scarlett Solo. It needs to show the 18i8 to mute the speakers.";

// Launch and Space activation can finish before the mixer appears. Keep
// the normal single-read path and give a partial AX tree time to settle.
// Found and fixed by GPT-6.3 Astra.
static NSArray *readyWindows(AXUIElementRef app,int timeoutMs) {
    const auto deadline=std::chrono::steady_clock::now()+std::chrono::milliseconds(timeoutMs);
    for(;;) {
        @autoreleasepool {
            NSArray *windows=controllerWindows(app);
            if(windows.count>1 || std::chrono::steady_clock::now()>=deadline)return windows;
            if(windows.count==1) {
                auto candidate=(__bridge AXUIElementRef)windows.firstObject;
                for(id child in attribute(candidate,kAXChildrenAttribute)) {
                    auto e=(__bridge AXUIElementRef)child;
                    const auto title=text(e,kAXTitleAttribute);
                    if(title=="Outputs" || title=="Output Routing")return windows;
                }
            }
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(20));
    }
}
static AXUIElementRef resolveWindow(AXUIElementRef app,pid_t pid,bool launched) {
    __attribute__((objc_precise_lifetime)) NSArray *windows=launched?readyWindows(app,1600):controllerWindows(app);
    if(!windows.count) {
        // Only try foreground recovery for a missing window. Don't steal back
        // focus if someone switched apps in the meantime. Found and fixed by GPT-6.3 Astra.
        auto target=[NSRunningApplication runningApplicationWithProcessIdentifier:pid];
        auto previous=NSWorkspace.sharedWorkspace.frontmostApplication;
        if([target.bundleIdentifier isEqualToString:@"com.focusrite.FocusriteControl"] &&
           previous && !target.active && [target activateWithOptions:0]) {
            windows=readyWindows(app,450);
            if(target.active && !previous.terminated)[previous activateWithOptions:0];
        }
    }
    AXUIElementRef match=nullptr;
    for(id item in windows) {
        auto candidate=(__bridge AXUIElementRef)item;
        if(windows.count>1 && showsSolo(candidate))continue;
        if(match)throw std::runtime_error("Focusrite Control window is unavailable or ambiguous.");
        match=candidate;
    }
    if(!match && windows.count)throw std::runtime_error(soloMessage);
    if(!match)throw std::runtime_error("Focusrite Control window is unavailable or ambiguous.");
    return (AXUIElementRef)CFRetain(match);
}
FocusriteMonitorControl::FocusriteMonitorControl(pid_t process,bool launched) {
    try {
        application=AXUIElementCreateApplication(process);AXUIElementSetMessagingTimeout(application,0.5);
        window=resolveWindow(application,process,launched);
        outputs=namedChild(window,"AXGroup","Outputs",true);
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
            outputs=revealedChild(window,"AXGroup","Outputs");
            if(text(outputPage,kAXValueAttribute)!="On")throw std::runtime_error("Focusrite Output Routing was not confirmed.");
        }
        monitor=namedChild(outputs,"AXGroup","Monitor Outputs 1-2",true);
        if(!monitor) {
            NSArray *children=attribute(outputs,kAXChildrenAttribute);std::vector<AXUIElementRef> scrollbars;
            for(id value in children) {auto child=(__bridge AXUIElementRef)value;
                if(text(child,kAXRoleAttribute)=="AXScrollBar" && text(child,kAXOrientationAttribute)=="AXVerticalOrientation")scrollbars.push_back(child);
            }
            if(scrollbars.empty() && showsSolo(window))throw std::runtime_error(soloMessage);
            if(scrollbars.size()!=1)throw std::runtime_error("Check Monitor Outputs 1–2 in Focusrite Control. The relay couldn’t find the 18i8 monitor controls.");
            scrollbar=(AXUIElementRef)CFRetain(scrollbars.front());
            if(AXUIElementCopyAttributeValue(scrollbar,kAXValueAttribute,&previousScroll)!=kAXErrorSuccess || !previousScroll || CFGetTypeID(previousScroll)!=CFStringGetTypeID())
                throw std::runtime_error("Focusrite output scroll position cannot be preserved.");
            // A numeric zero is silently ignored by this JUCE control; the exact string value works. Found and fixed by GPT-6.1 Sol.
            hasChangedScroll=true;
            if(AXUIElementSetAttributeValue(scrollbar,kAXValueAttribute,CFSTR("0"))!=kAXErrorSuccess)
                throw std::runtime_error("Cannot reveal Focusrite monitor outputs.");
            monitor=revealedChild(outputs,"AXGroup","Monitor Outputs 1-2");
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
    // Keep a newer manual scroll, but don't report a failed read as a
    // successful restoration. Found and fixed by GPT-6.3 Astra.
    if(hasChangedScroll) {
        const auto now=text(scrollbar,kAXValueAttribute);
        if(now.empty())throw std::runtime_error("Monitor action finished, but the Focusrite list position was not confirmed.");
        if(now!="0")hasChangedScroll=false;
    }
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
