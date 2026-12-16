// Tests the real native helper against an in-memory AX tree; no app or permission probes. — GPT-6.1 Sol
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#include <cassert>
#include <iostream>
static NSString *scrollValue,*muteValue;
static bool duplicateMonitor,wrongHelp,canPress,ignorePress,pressReportsError,inputPageOn,disconnected;
static unsigned pagePresses;
static unsigned presses,scrollWrites;
static bool otherSpace,ambiguousWindow,missingMain,soloMixer;
static NSDictionary *analogueNode,*soloWindow,*settings,*model,*secondWindow;
static bool frontSolo,drawer,onlySolo,childOnly,focusedOnly,missingBar,duplicateBar,lateModel;
static unsigned drawerPresses,drawerReads,lateWindow,latePage,lateRow;

static NSDictionary *appNode,*windowNode,*outputsNode,*monitorNode,*buttonNode,*scrollNode,*inputPageNode,*outputPageNode;
static void resetFake() {
    frontSolo=drawer=onlySolo=childOnly=focusedOnly=missingBar=duplicateBar=lateModel=false;
    drawerPresses=drawerReads=lateWindow=latePage=lateRow=0;
    soloWindow=@{@"kind":@"solo"};secondWindow=@{@"kind":@"second"};
    settings=@{@"kind":@"settings"};model=@{@"kind":@"model"};
    otherSpace=ambiguousWindow=missingMain=soloMixer=false;
    analogueNode=@{@"kind":@"analogue"};
    scrollValue=@"286";muteValue=@"Off";duplicateMonitor=wrongHelp=ignorePress=pressReportsError=false;canPress=true;presses=scrollWrites=0;inputPageOn=false;disconnected=false;pagePresses=0;
    appNode=@{@"kind":@"app"};windowNode=@{@"kind":@"window"};outputsNode=@{@"kind":@"outputs"};
    monitorNode=@{@"kind":@"monitor"};buttonNode=@{@"kind":@"button"};scrollNode=@{@"kind":@"scroll"};inputPageNode=@{@"kind":@"inputPage"};outputPageNode=@{@"kind":@"outputPage"};
}
static AXUIElementRef fakeCreate(pid_t){return (AXUIElementRef)CFRetain((__bridge CFTypeRef)appNode);}
static AXError fakeTimeout(AXUIElementRef,float){return kAXErrorSuccess;}
static AXError fakeCopy(AXUIElementRef e,CFStringRef k,CFTypeRef *out) {
    id node=(__bridge id)e,value=nil;NSString *key=(__bridge NSString*)k;
    if([key isEqualToString:@"AXWindows"] && node==appNode)value=otherSpace?@[]:ambiguousWindow?@[windowNode,secondWindow]:(frontSolo||onlySolo)?@[soloWindow]:@[windowNode];
    if(node==appNode && [key isEqualToString:@"AXFocusedWindow"] && focusedOnly)value=windowNode;
    if(node==appNode && [key isEqualToString:@"AXChildren"] && childOnly)value=@[windowNode];
    if([key isEqualToString:@"AXMainWindow"] && node==appNode && !missingMain)value=onlySolo?soloWindow:windowNode;
    if(node==appNode && lateWindow) {if([key isEqualToString:@"AXFocusedWindow"])--lateWindow;return kAXErrorNoValue;}
    if([key isEqualToString:@"AXTitle"]) {
        if(node==windowNode||node==secondWindow||node==soloWindow)value=@"Focusrite Control";
        if(node==settings)value=@"Settings";
        if(node==outputsNode)value=@"Outputs";
        if(node==analogueNode)value=@"Analogue 3-4";
        if(node==monitorNode)value=@"Monitor Outputs 1-2";
        if(node==buttonNode)value=@"Mute";
        if(node==inputPageNode)value=@"Input Settings";if(node==outputPageNode)value=@"Output Routing";
    }
    if([key isEqualToString:@"AXRole"])value=node==model?@"AXStaticText":node==settings?@"AXCheckBox":(node==windowNode||node==secondWindow||node==soloWindow)?@"AXWindow":(node==inputPageNode||node==outputPageNode)?@"AXRadioButton":node==scrollNode?@"AXScrollBar":node==buttonNode?@"AXButton":@"AXGroup";
    if([key isEqualToString:@"AXChildren"]) {
        if(node==soloWindow) {
            value=@[settings,outputsNode];
            if(drawer && (!lateModel || ++drawerReads>1))value=@[settings,model,outputsNode];
        }
        if(node==windowNode)value=disconnected?@[buttonNode]:inputPageOn?@[inputPageNode,outputPageNode]:@[inputPageNode,outputPageNode,outputsNode];
        if(node==outputsNode)value=[scrollValue isEqualToString:@"0"]?(duplicateMonitor?@[monitorNode,monitorNode,analogueNode,scrollNode]:soloMixer?@[monitorNode,scrollNode]:@[monitorNode,analogueNode,scrollNode]):@[scrollNode];
        if(node==windowNode && latePage && !inputPageOn){--latePage;value=@[inputPageNode,outputPageNode];}
        if(node==outputsNode && lateRow && [scrollValue isEqualToString:@"0"]){--lateRow;value=@[scrollNode];}
        if(node==outputsNode && (onlySolo||missingBar))value=@[];
        if(node==outputsNode && duplicateBar)value=@[scrollNode,scrollNode];
        if(node==monitorNode)value=@[buttonNode];
    }
    if([key isEqualToString:@"AXOrientation"] && node==scrollNode)value=@"AXVerticalOrientation";
    if([key isEqualToString:@"AXValue"])value=node==settings?(drawer?@"On":@"Off"):node==model?@"Scarlett Solo (3rd Gen)":node==scrollNode?scrollValue:node==buttonNode?(disconnected?@"No Hardware Connected 3.20.0.220":muteValue):node==inputPageNode?(inputPageOn?@"On":@"Off"):node==outputPageNode?(inputPageOn?@"Off":@"On"):nil;
    if([key isEqualToString:@"AXEnabled"] && node==buttonNode)value=@YES;
    if([key isEqualToString:@"AXHelp"] && node==buttonNode)value=wrongHelp?@"Mute Loopback 1-2":[muteValue isEqualToString:@"On"]?@"Unmute Monitor Outputs 1-2":@"Mute Monitor Outputs 1-2";
    if(!value)return kAXErrorNoValue;
    *out=CFRetain((__bridge CFTypeRef)value);return kAXErrorSuccess;
}
static AXError fakeSet(AXUIElementRef e,CFStringRef k,CFTypeRef v) {
    assert((__bridge id)e==scrollNode && CFEqual(k,kAXValueAttribute));
    // The real Focusrite/JUCE control silently ignores numeric values.
    if(CFGetTypeID(v)==CFStringGetTypeID()){scrollValue=[(__bridge NSString*)v copy];++scrollWrites;}
    return kAXErrorSuccess;
}
static AXError fakeActions(AXUIElementRef e,CFArrayRef *out) {
    assert((__bridge id)e==buttonNode);*out=(CFArrayRef)CFRetain((__bridge CFTypeRef)(canPress?@[(__bridge NSString*)kAXPressAction]:@[]));return kAXErrorSuccess;
}
static AXError fakePress(AXUIElementRef e,CFStringRef a) {
    if((__bridge id)e==settings){assert(CFEqual(a,kAXPressAction));drawer=!drawer;++drawerPresses;return kAXErrorSuccess;}
    if((__bridge id)e==inputPageNode || (__bridge id)e==outputPageNode){assert(CFEqual(a,kAXPressAction));inputPageOn=(__bridge id)e==inputPageNode;++pagePresses;return kAXErrorSuccess;}
    assert((__bridge id)e==buttonNode && CFEqual(a,kAXPressAction));++presses;
    if(!ignorePress)muteValue=[muteValue isEqualToString:@"Off"]?@"On":@"Off";
    return pressReportsError?kAXErrorCannotComplete:kAXErrorSuccess;
}
#define AXUIElementCreateApplication fakeCreate
#define AXUIElementSetMessagingTimeout fakeTimeout
#define AXUIElementCopyAttributeValue fakeCopy
#define AXUIElementSetAttributeValue fakeSet
#define AXUIElementCopyActionNames fakeActions
#define AXUIElementPerformAction fakePress
#include "FocusriteMonitorControl.mm"
static bool constructionFails(){try{FocusriteMonitorControl c(1);return false;}catch(...){return true;}}
int main(){@autoreleasepool{
    resetFake();lateWindow=2;lateRow=2;latePage=2;inputPageOn=true;
    {FocusriteMonitorControl c(1,true);c.setMuted(true);assert(presses==1 && !lateWindow && !latePage && !lateRow);}
    assert(inputPageOn && pagePresses==2 && scrollWrites==2 && [scrollValue isEqualToString:@"286"]);
    resetFake();frontSolo=true;lateModel=true;
    {FocusriteMonitorControl c(1);c.setMuted(true);c.setMuted(true);assert(presses==1 && !drawer && drawerPresses==2);}
    resetFake();onlySolo=true;bool identified=false;
    try{FocusriteMonitorControl c(1);}catch(const std::runtime_error& e){identified=std::string(e.what()).find("Scarlett Solo")!=std::string::npos;}
    assert(identified && !drawer && drawerPresses==2 && presses==0 && scrollWrites==0);
    resetFake();onlySolo=drawer=true;assert(constructionFails() && drawer && !drawerPresses && !presses);
    resetFake();otherSpace=missingMain=childOnly=true;{FocusriteMonitorControl c(1);assert(c.state()=="Off");}
    resetFake();otherSpace=missingMain=focusedOnly=true;{FocusriteMonitorControl c(1);assert(c.state()=="Off");}
    resetFake();missingBar=inputPageOn=true;assert(constructionFails() && inputPageOn && presses==0);
    resetFake();duplicateBar=true;assert(constructionFails() && presses==0 && !scrollWrites);
    resetFake();scrollValue=@"0";{FocusriteMonitorControl c(1);assert(!scrollWrites && !drawerPresses && !pagePresses);}
    resetFake();{FocusriteMonitorControl c(1);scrollValue=@"110";}assert([scrollValue isEqualToString:@"110"]);

    resetFake();otherSpace=true;
    {FocusriteMonitorControl c(1);c.setMuted(true);c.restoreOwnedMute(c.button());assert(c.state()=="Off" && presses==2);}
    assert([scrollValue isEqualToString:@"286"]);
    resetFake();otherSpace=true;missingMain=true;assert(constructionFails() && presses==0);
    resetFake();ambiguousWindow=true;assert(constructionFails() && presses==0);
    resetFake();otherSpace=true;soloMixer=true;assert(constructionFails() && presses==0 && [scrollValue isEqualToString:@"286"]);
    resetFake();disconnected=true;bool connectionRefused=false;
    try{FocusriteMonitorControl c(1);}catch(const std::runtime_error& e){connectionRefused=std::string(e.what()).find("No Hardware Connected")!=std::string::npos;}
    assert(connectionRefused && presses==0 && pagePresses==0 && scrollWrites==0);
    resetFake();
    {FocusriteMonitorControl c(1);assert(c.state()=="Off" && [scrollValue isEqualToString:@"0"]);c.restoreScroll();}
    assert([scrollValue isEqualToString:@"286"] && presses==0 && scrollWrites==2);
    {FocusriteMonitorControl c(1);c.setMuted(true);assert(c.state()=="On");c.setMuted(true);assert(presses==1);c.setMuted(false);assert(c.state()=="Off" && presses==2);c.restoreScroll();}
    assert([scrollValue isEqualToString:@"286"]);
    resetFake();inputPageOn=true;{FocusriteMonitorControl c(1);assert(!inputPageOn && pagePresses==1);c.restoreScroll();assert(inputPageOn && pagePresses==2);}assert(presses==0);
    resetFake();inputPageOn=true;wrongHelp=true;assert(constructionFails() && inputPageOn && pagePresses==2 && presses==0);
    resetFake();muteValue=@"On";{FocusriteMonitorControl c(1);c.setMuted(true);}assert(presses==0 && [muteValue isEqualToString:@"On"] && [scrollValue isEqualToString:@"286"]);
    resetFake();{FocusriteMonitorControl c(1);c.restoreOwnedMute((__bridge AXUIElementRef)appNode);assert(presses==0 && c.state()=="Off");}
    resetFake();muteValue=@"On";{
        FocusriteMonitorControl c(1);
        bool refused=false;
        try{c.restoreOwnedMute((__bridge AXUIElementRef)appNode);}catch(const std::runtime_error&){refused=true;}
        assert(refused && presses==0 && c.state()=="On");
        c.restoreOwnedMute(c.button());assert(presses==1 && c.state()=="Off");
    }
    resetFake();duplicateMonitor=true;assert(constructionFails() && presses==0 && [scrollValue isEqualToString:@"286"]);
    resetFake();wrongHelp=true;assert(constructionFails() && presses==0 && [scrollValue isEqualToString:@"286"]);
    resetFake();muteValue=@"unknown";assert(constructionFails() && presses==0);
    resetFake();canPress=false;assert(constructionFails() && presses==0);
    resetFake();pressReportsError=true;{FocusriteMonitorControl c(1);c.setMuted(true);assert(c.state()=="On" && presses==1);}
    resetFake();ignorePress=true;bool failed=false;{FocusriteMonitorControl c(1);try{c.setMuted(true);}catch(...){failed=true;}}assert(failed && presses==1 && [scrollValue isEqualToString:@"286"]);
    resetFake();muteValue=@"On";{FocusriteMonitorControl c(1);c.restoreOwnedMute((__bridge AXUIElementRef)appNode,true);assert(c.state()=="Off" && presses==1);}
    resetFake();{FocusriteMonitorControl c(1);c.restoreOwnedMute((__bridge AXUIElementRef)appNode,true);assert(c.state()=="Off" && presses==0);}
    resetFake();wrongHelp=true;assert(constructionFails() && presses==0);
    std::cout<<"PASS real monitor helper: hidden row, string scroll restoration, On/Off help, one press, idempotence, ambiguous/wrong context rejection, unconfirmed press failure; no live AX calls\n";
}}
