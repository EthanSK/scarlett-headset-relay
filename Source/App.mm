// Native controls and same-user command handling for the standalone test app. — GPT-6.1 Sol
#import <AppKit/AppKit.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreServices/CoreServices.h>
#include "RelayTheme.hpp"
#include "AudioRelay.hpp"
#include "MonitorMute.hpp"
#include "Control.hpp"
#include "Version.hpp"
#include "LoginItem.hpp"
#include "HeadsetAvailability.hpp"
#include "Preferences.hpp"
#include "DestinationSwitch.hpp"
#include "USBConnection.hpp"
#include "USBVolume.hpp"
#include "VolumeDiagnostics.hpp"
#include "AudioNotifications.hpp"
#include <iostream>

// Fixture adapters avoid all target-app permission probes and hardware queries. — GPT-6.1 Sol
static bool gFixture=false;
static BOOL accessibilityTrusted(){return gFixture?YES:AXIsProcessTrusted();}
static AVAuthorizationStatus inputAuthorization(){return gFixture?AVAuthorizationStatusAuthorized:[AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio];}
static NSDictionary *appLoginState(){return gFixture?@{@"enabled":@NO,@"state":@"fixture",@"message":@"Synthetic test · no audio devices opened"}:loginItemState();}
static NSString *string(const std::string& text) {return [NSString stringWithUTF8String:text.c_str()]?:@"";}
static NSString *dbLabel(float peak) {return peak>0.000001f?[NSString stringWithFormat:@"%.1f dBFS",20*log10f(peak)]:@"−∞ dBFS";}
static constexpr std::array<AudioObjectPropertySelector,3> headsetProperties={kAudioDevicePropertyDeviceIsAlive,kAudioDevicePropertyNominalSampleRate,kAudioDevicePropertyStreamConfiguration};
static void awaitDeviceMetadata(RelayTarget target) {
    // A successful Bluetooth connection can precede Core Audio enumeration.
    // Watch its real device-list event; no polling, route writes or audio streams.
    auto changed=dispatch_semaphore_create(0);
    AudioObjectPropertyListenerBlock listener=^(UInt32,const AudioObjectPropertyAddress*){dispatch_semaphore_signal(changed);};
    auto property=address(kAudioHardwarePropertyDevices);
    if(AudioObjectAddPropertyListenerBlock(kAudioObjectSystemObject,&property,audioNotificationQueue(),listener)!=noErr)return;
    waitForAudioReadiness([target]{try{findRelayDevices(audioDevices(),target);return true;}catch(...){return false;}},changed,std::chrono::seconds(3));
    AudioObjectRemovePropertyListenerBlock(kAudioObjectSystemObject,&property,audioNotificationQueue(),listener);
}
// “Switch audio headset” already verifies the Scarlett before and after
// Start. Read the current routes there too, without launching one utility
// per selection. Keep identities out of normal receipts. Found and fixed by GPT-6.3 Astra.
static NSDictionary *currentRoute(AudioObjectPropertySelector selector) {
    auto device=readProperty<AudioDeviceID>(kAudioObjectSystemObject,selector);
    return @{@"uid":string(readString(device,kAudioDevicePropertyDeviceUID)),
             @"name":string(readString(device,kAudioObjectPropertyName))};
}
static NSDictionary *withCurrentRoutes(NSDictionary *metadata) {
    if(![metadata[@"sourceDefault"] boolValue])return metadata;
    try {
        NSMutableDictionary *result=[metadata mutableCopy];
        result[@"currentRoutes"]=@{@"input":currentRoute(kAudioHardwarePropertyDefaultInputDevice),
                                   @"output":currentRoute(kAudioHardwarePropertyDefaultOutputDevice),
                                   @"system":currentRoute(kAudioHardwarePropertyDefaultSystemOutputDevice)};
        return result;
    }catch(const std::exception&) {return metadata;}
}
static NSDictionary *verification(bool fromApp=false,RelayTarget target=RelaySettings::destination(NSUserDefaults.standardUserDefaults)) {
    try {
        auto devices=findRelayDevices(audioDevices(),target);
        const bool sourceDefault=readProperty<AudioDeviceID>(kAudioObjectSystemObject,kAudioHardwarePropertyDefaultOutputDevice)==devices.source.id;
        auto auth=inputAuthorization();
        return @{@"ok":@(sourceDefault),@"state":@"verified_metadata",@"usbBluetoothPlan":string(USBConnection::description(USBConnection::check(devices,USBConnection::Mode::preview))),@"source":string(devices.source.name),@"destination":string(devices.destination.name),@"destinationUID":string(devices.destination.uid),@"targetTransport":string(targetTransport(target)),@"sourceDefault":@(sourceDefault),@"sourceRate":@(devices.source.rate),@"destinationRate":@(devices.destination.rate),@"inputChannels":@[@11,@12],@"inputAccess":fromApp?@(auth==AVAuthorizationStatusAuthorized):NSNull.null,@"accessibilityAccess":fromApp?@(accessibilityTrusted()):NSNull.null,@"streamsOpened":@NO,@"message":sourceDefault?@"Device metadata is compatible; stream setup and audibility still need Start":@"Scarlett is not the current default output; no routes were changed"};
    }catch(const std::exception& e) {return @{@"ok":@NO,@"state":@"unavailable",@"streamsOpened":@NO,@"message":string(e.what())};}
}

// Only gain has an app-defined default. USB volume belongs to the receiver. — GPT-6.3 Astra
@interface RelayGainSlider : NSSlider
@end
@implementation RelayGainSlider
- (void)mouseDown:(NSEvent*)event {
    if(self.enabled && event.clickCount==2) {
        self.doubleValue=RelayGain::initialDB;
        [self sendAction:self.action to:self.target];
        return;
    }
    [super mouseDown:event];
}
@end

@interface RelayApp : NSObject <NSApplicationDelegate,NSWindowDelegate,NSMenuDelegate> {
    NSWindow *_window;
    RelayLinkView *_linkView;
    NSStatusItem *_statusItem;
    NSMenu *_statusMenu,*_gainMenu,*_destinationMenu;
    NSMenuItem *_menuDestination;
    NSPopUpButton *_destinationPopup;
    RelayTarget _destination;
    USBConnection::Result _usbSeparation;
    NSMenuItem *_menuState,*_menuStartStop,*_menuMute,*_menuLogin,*_menuGain,*_menuAccess;
    NSTextField *_status,*_route,*_format,*_inputValue,*_outputValue,*_gainValue,*_limiterValue,*_queueValue,*_muteHelp;
    NSButton *_startButton,*_stopButton,*_refreshButton,*_muteCheckbox,*_accessButton,*_loginCheckbox,*_loginSettings;
    NSTextField *_loginHelp,*_headsetStatus;
    HeadsetAvailability _headsetAvailability;
    AudioObjectPropertyListenerBlock _deviceListListener;
    AudioDeviceID _watchedHeadset;
    NSSlider *_gainSlider,*_usbVolume;
    NSTextField *_usbValue;
    AudioObjectPropertyListenerBlock _volumeListener;
    AudioDeviceID _volumeDevice,_displayedDevice;
    USBVolume::Hardware _usbHardware;
    std::optional<USBVolume::State> _volume;
    bool _volumeDiagnostics;
    id _wakeCheck;
    NSLevelIndicator *_inputMeter,*_outputMeter;
    NSTimer *_meterTimer;
    dispatch_queue_t _audioQueue;
    AudioRelay *_relay;
    MonitorMute *_monitor;
    ControlServer *_control;
    bool _busy,_running,_muteRequested,_mutePreferred,_fixtureMode,_hasRequestedAccessibility,_fixtureAllowsStart,_fixtureOwnsSettings;
    NSUserDefaults *_settings;
    NSString *_fixtureSettingsDomain;
    NSDictionary *_lastDeviceEvent,*_lastAction;
    NSUInteger _ignoredDeviceEvents,_requiredDeviceChanges;
    int _fixtureAXState;
    NSString *_state,*_message,*_loginError,*_fixtureTracePath;
    NSMutableArray *_fixtureTrace;
}
- (void)buildWindow;
- (void)recordFixtureGain;
- (void)handleDeviceChange:(DeviceChangeEvent)event;
- (void)refreshHeadsetAvailability;
- (void)refreshUSBVolume;
- (void)watchUSBVolume:(AudioDeviceID)device;
- (int)writePreview:(NSString*)path;
- (NSDictionary*)status;
- (void)handleCommand:(NSDictionary*)request reply:(CommandReply)reply;
- (void)handleControlRequest:(NSDictionary*)request reply:(CommandReply)reply;
- (void)setMonitorMute:(bool)enabled reply:(CommandReply)reply;
- (void)startWithMute:(bool)mute reply:(CommandReply)reply;
- (void)selectDestination:(RelayTarget)target start:(bool)start mute:(bool)mute reply:(CommandReply)reply;
- (void)stopWithMessage:(NSString*)message reply:(CommandReply)reply;
@end

@implementation RelayApp
- (void)applicationDidFinishLaunching:(NSNotification*)notification {
    (void)notification;_state=@"stopped";_message=@"Stopped · no audio streams open";
    if(gFixture){
        NSArray *args=NSProcessInfo.processInfo.arguments;NSUInteger index=[args indexOfObject:@"--fixture-settings"];
        NSString *given=index!=NSNotFound && index+1<args.count?args[index+1]:nil;
        if([given hasPrefix:@"com.ethansk.ScarlettEPOSRelay.fixture."])_fixtureSettingsDomain=given;
        else {_fixtureSettingsDomain=[@"com.ethansk.ScarlettEPOSRelay.fixture." stringByAppendingString:NSUUID.UUID.UUIDString];_fixtureOwnsSettings=true;}
        _settings=[[NSUserDefaults alloc] initWithSuiteName:_fixtureSettingsDomain];
        _fixtureAllowsStart=[args containsObject:@"--fixture-session"];
    }
    else _settings=NSUserDefaults.standardUserDefaults;
    _mutePreferred=RelaySettings::mute(_settings);_destination=RelaySettings::destination(_settings);
    _audioQueue=dispatch_queue_create("com.ethansk.ScarlettEPOSRelay.audio-control",DISPATCH_QUEUE_SERIAL);
    _relay=new AudioRelay();_monitor=new MonitorMute();_control=new ControlServer();
    __weak RelayApp *weakSelf=self;
    _relay->changeHandler=[weakSelf](DeviceChangeEvent event) {RelayApp *owner=weakSelf;if(owner)[owner handleDeviceChange:std::move(event)];};
    if([NSProcessInfo.processInfo.arguments containsObject:@"--ui-fixture"]) {
        _fixtureMode=true;
        NSArray *args=NSProcessInfo.processInfo.arguments;NSUInteger trace=[args indexOfObject:@"--fixture-output"];
        if(trace!=NSNotFound && trace+1<args.count)_fixtureTracePath=args[trace+1];_fixtureTrace=[NSMutableArray new];
        [self buildWindow];if(![args containsObject:@"--fixture-headless"])[self buildStatusItem];[self refresh:nil];_relay->dsp.reset(48000,48000);[self gainChanged:nil];
#ifdef RELAY_CONTROL_TEST
        if([args containsObject:@"--fixture-control"] && !_control->start(^(NSDictionary *request,CommandReply reply){[weakSelf handleControlRequest:request reply:reply];})) {std::cerr<<"Fixture socket failed\n";[NSApp terminate:nil];return;}
        if([args containsObject:@"--fixture-headless"])return;
#endif
        _window.title=@"Relay Drag Check · synthetic audio only";[_window orderBack:nil];return;
    }
    if(!_control->start(^(NSDictionary *request,CommandReply reply){[weakSelf handleControlRequest:request reply:reply];})) {
        _message=@"Another relay instance is open, or its private command socket is unavailable.";
        [NSApp terminate:nil];return;
    }
    _volumeListener=deferredAudioNotification(^{[weakSelf refreshUSBVolume];});
    [self buildWindow];[self buildStatusItem];[self refreshHeadsetAvailability];[self refresh:nil];
    if(NSDictionary *check=VolumeDiagnostics::current()) {
        _volumeDiagnostics=true;
        VolumeDiagnostics::record(@"launch",_volume?@(_volume->percent()):nil);
        const auto expiry=[check[@"installed"] doubleValue]+10800;
        dispatch_block_t cleanup=^{
            RelayApp *owner=weakSelf;
            if(owner)owner->_volumeDiagnostics=VolumeDiagnostics::current()!=nil;
        };
        dispatch_after(dispatch_walltime(nullptr,(int64_t)((expiry-NSDate.date.timeIntervalSince1970)*NSEC_PER_SEC)+NSEC_PER_SEC),dispatch_get_main_queue(),cleanup);
        _wakeCheck=[NSWorkspace.sharedWorkspace.notificationCenter addObserverForName:NSWorkspaceDidWakeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification*){cleanup();}];
    }
    _deviceListListener=deferredAudioNotification(^{[weakSelf refreshHeadsetAvailability];});
    auto listAddress=address(kAudioHardwarePropertyDevices);
    AudioObjectAddPropertyListenerBlock(kAudioObjectSystemObject,&listAddress,audioNotificationQueue(),_deviceListListener);
    [self refreshHeadsetAvailability];
    id desiredLogin=[NSUserDefaults.standardUserDefaults objectForKey:@"LaunchAtLoginDesired"];
    if(isCanonicalRelayBundle() && (!desiredLogin || [desiredLogin boolValue] || [NSProcessInfo.processInfo.arguments containsObject:@"--enable-login"]) && SMAppService.mainAppService.status==SMAppServiceStatusNotRegistered) {
        _loginError=setLoginItem(true);[self refreshLogin];
    }
    NSAppleEventDescriptor *event=NSAppleEventManager.sharedAppleEventManager.currentAppleEvent;
    BOOL isLogin=event.eventID==kAEOpenApplication && [event paramDescriptorForKeyword:keyAEPropData].enumCodeValue==keyAELaunchedAsLogInItem;
    if(!isLogin && ![NSProcessInfo.processInfo.arguments containsObject:@"--background"]) [self showControls:nil];
}
- (NSMenuItem*)item:(NSString*)title action:(SEL)action menu:(NSMenu*)menu {
    NSMenuItem *item=[[NSMenuItem alloc] initWithTitle:title action:action keyEquivalent:@""];item.target=self;[menu addItem:item];return item;
}
- (void)buildStatusItem {
    _statusItem=[NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    _statusMenu=[NSMenu new];_statusMenu.delegate=self;_statusMenu.autoenablesItems=NO;
    NSString *name=NSBundle.mainBundle.infoDictionary[@"CFBundleDisplayName"]?:@"Scarlett to Headset Relay";
    NSString *version=NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"]?:@RELAY_VERSION;
    [self item:[NSString stringWithFormat:@"%@ %@",name,version] action:@selector(showControls:) menu:_statusMenu];
    _menuState=[self item:@"Stopped" action:nil menu:_statusMenu];_menuState.enabled=NO;
    [_statusMenu addItem:NSMenuItem.separatorItem];
    _menuStartStop=[self item:@"Start" action:@selector(menuStartStop:) menu:_statusMenu];
    _menuDestination=[self item:@"Connection" action:nil menu:_statusMenu];_destinationMenu=[NSMenu new];_destinationMenu.autoenablesItems=NO;
    for(NSNumber *choice in @[@0,@1]) {NSMenuItem *item=[self item:choice.intValue?@"USB · EPOS BTD 900c":@"Bluetooth · EPOS IMPACT 500" action:@selector(menuDestination:) menu:_destinationMenu];item.tag=choice.integerValue;}
    _menuDestination.submenu=_destinationMenu;
    _menuGain=[self item:@"Gain" action:nil menu:_statusMenu];_gainMenu=[NSMenu new];_gainMenu.autoenablesItems=NO;
    for(NSNumber *gain in @[@(-12),@0,@6,@12,@18,@24,@30,@40,@50]) {NSMenuItem *item=[self item:[NSString stringWithFormat:@"%+d dB",gain.intValue] action:@selector(menuGain:) menu:_gainMenu];item.tag=gain.integerValue;}
    [_gainMenu addItem:NSMenuItem.separatorItem];[self item:@"Custom gain…" action:@selector(showControls:) menu:_gainMenu];_menuGain.submenu=_gainMenu;
    _menuMute=[self item:@"Mute Scarlett monitor outputs" action:@selector(menuMute:) menu:_statusMenu];
    _menuAccess=[self item:@"Accessibility settings…" action:@selector(openAccessibility:) menu:_statusMenu];
    _menuLogin=[self item:@"Launch at Login" action:@selector(menuLogin:) menu:_statusMenu];
    [_statusMenu addItem:NSMenuItem.separatorItem];
    [self item:@"Controls…" action:@selector(showControls:) menu:_statusMenu];
    [self item:@"Quit Scarlett to Headset Relay" action:@selector(quitFromMenu:) menu:_statusMenu];
    _statusItem.menu=_statusMenu;[self updateStatusMenu];
}
- (void)updateStatusMenu {
    if(!_statusItem)return;
    NSImage *image=[NSImage imageWithSystemSymbolName:@"headphones" accessibilityDescription:_running?@"Scarlett to Headset Relay, running":@"Scarlett to Headset Relay, stopped"];
    [image setTemplate:YES];_statusItem.button.image=image;
    _menuState.title=_busy?@"Finishing audio change…":(_running?@"Relaying · EPOS output active":(_headsetAvailability.available?@"Stopped · EPOS available":string(_headsetAvailability.message)));
    _menuStartStop.title=(_running||_monitor->hasOwnedMute())?@"Stop":@"Start";_menuStartStop.enabled=!_busy&&(_running||_monitor->hasOwnedMute()||_headsetAvailability.available||_fixtureMode);
    _menuDestination.title=[NSString stringWithFormat:@"Connection: %@",string(targetTransport(_destination))];
    for(NSMenuItem *item in _destinationMenu.itemArray){item.state=(item.tag==(_destination==RelayTarget::usb?1:0))?NSControlStateValueOn:NSControlStateValueOff;item.enabled=!_busy;}
    _destinationPopup.enabled=!_busy;[_destinationPopup selectItemAtIndex:_destination==RelayTarget::usb?1:0];_gainSlider.enabled=!_busy;_menuGain.enabled=!_busy;
    _menuGain.title=[NSString stringWithFormat:@"Gain: %+.1f dB",_gainSlider.doubleValue];
    for(NSMenuItem *item in _gainMenu.itemArray)if(item.action==@selector(menuGain:))item.state=fabs(double(item.tag)-_gainSlider.doubleValue)<0.01?NSControlStateValueOn:NSControlStateValueOff;
    _menuMute.state=_muteCheckbox.state;_menuMute.enabled=!_busy;
    _menuAccess.hidden=accessibilityTrusted();
    NSDictionary *login=appLoginState();_menuLogin.state=[login[@"enabled"] boolValue]?NSControlStateValueOn:NSControlStateValueOff;_menuLogin.enabled=isCanonicalRelayBundle()&&!_fixtureMode;
}
- (void)menuNeedsUpdate:(NSMenu*)menu {(void)menu;[self updateStatusMenu];}
- (void)menuStartStop:(id)sender {if(_running||_monitor->hasOwnedMute())[self stopClicked:sender];else [self startClicked:sender];}
- (void)menuDestination:(NSMenuItem*)item {[self selectDestination:item.tag?RelayTarget::usb:RelayTarget::bluetooth start:false mute:_muteRequested reply:nil];}
- (void)popupDestination:(NSPopUpButton*)sender {[self selectDestination:sender.indexOfSelectedItem?RelayTarget::usb:RelayTarget::bluetooth start:false mute:_muteRequested reply:nil];}
- (void)menuGain:(NSMenuItem*)item {_gainSlider.doubleValue=item.tag;[self gainChanged:item];}
- (void)menuMute:(id)sender {(void)sender;[self setMonitorMute:!_mutePreferred reply:nil];}
- (void)menuLogin:(id)sender {(void)sender;_loginCheckbox.state=SMAppService.mainAppService.status==SMAppServiceStatusEnabled?NSControlStateValueOff:NSControlStateValueOn;[self loginClicked:nil];[self updateStatusMenu];}
- (void)showControls:(id)sender {(void)sender;[NSApp unhideWithoutActivation];[_window makeKeyAndOrderFront:nil];[NSApp activate];}
- (void)quitFromMenu:(id)sender {[NSApp terminate:sender];}
- (void)buildWindow {
    _window=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,660,792) styleMask:NSWindowStyleMaskFullSizeContentView|NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable backing:NSBackingStoreBuffered defer:NO];
    _window.title=[@"Scarlett to Headset Relay · " stringByAppendingString:@RELAY_VERSION];_window.delegate=self;_window.releasedWhenClosed=NO;
    _window.titlebarAppearsTransparent=YES;
    _window.appearance=[NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    _window.contentView=[[RelayBackdrop alloc] initWithFrame:_window.contentView.bounds];
    _linkView=[[RelayLinkView alloc] initWithFrame:NSMakeRect(0,0,314,88)];
    _linkView.translatesAutoresizingMaskIntoConstraints=NO;
    [_window.contentView addSubview:_linkView];
    [NSLayoutConstraint activateConstraints:@[
        [_linkView.widthAnchor constraintEqualToConstant:314],[_linkView.heightAnchor constraintEqualToConstant:88],
        [_linkView.trailingAnchor constraintEqualToAnchor:_window.contentView.trailingAnchor constant:-28],
        [_linkView.topAnchor constraintEqualToAnchor:[(NSLayoutGuide*)_window.contentLayoutGuide topAnchor] constant:5]
    ]];
    NSScreen *screen=nil;for(NSScreen *candidate in NSScreen.screens)if([candidate.localizedName isEqualToString:@"Built-in Retina Display"])screen=candidate;
    if(!screen)screen=NSScreen.mainScreen;
    NSRect frame=_window.frame;frame.origin=NSMakePoint(NSMidX(screen.visibleFrame)-frame.size.width/2,NSMidY(screen.visibleFrame)-frame.size.height/2);[_window setFrame:frame display:NO];
    NSStackView *stack=[NSStackView stackViewWithViews:@[]];stack.orientation=NSUserInterfaceLayoutOrientationVertical;stack.alignment=NSLayoutAttributeLeading;stack.spacing=8;stack.translatesAutoresizingMaskIntoConstraints=NO;
    [_window.contentView addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[[stack.leadingAnchor constraintEqualToAnchor:_window.contentView.leadingAnchor constant:28],[stack.trailingAnchor constraintEqualToAnchor:_window.contentView.trailingAnchor constant:-28],[stack.topAnchor constraintEqualToAnchor:[(NSLayoutGuide*)_window.contentLayoutGuide topAnchor] constant:20]]];
    NSTextField *title=[self label:@"Scarlett → EPOS" size:31 weight:NSFontWeightBold];
    title.font=[NSFont fontWithDescriptor:[title.font.fontDescriptor fontDescriptorWithDesign:NSFontDescriptorSystemDesignRounded] size:31]?:title.font;
    title.textColor=RelayTheme::color(0xF8EFE1);[stack addArrangedSubview:title];
    NSTextField *subtitle=[self label:@"Boost quiet audio on your headset" size:13 weight:NSFontWeightRegular];subtitle.textColor=RelayTheme::secondary();[stack addArrangedSubview:subtitle];
    [stack setCustomSpacing:20 afterView:subtitle];
    _route=[self label:@"Checking devices…" size:15 weight:NSFontWeightMedium];[stack addArrangedSubview:_route];[_route.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active=YES;
    _destinationPopup=[[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];[_destinationPopup addItemsWithTitles:@[@"Bluetooth · EPOS IMPACT 500",@"USB · EPOS BTD 900c"]];_destinationPopup.target=self;_destinationPopup.action=@selector(popupDestination:);_destinationPopup.accessibilityLabel=@"Headset connection";[_destinationPopup selectItemAtIndex:_destination==RelayTarget::usb?1:0];[stack addArrangedSubview:_destinationPopup];
    _headsetStatus=[self label:@"Checking EPOS availability…" size:12 weight:NSFontWeightMedium];[stack addArrangedSubview:_headsetStatus];[_headsetStatus.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active=YES;
    _format=[self label:@"" size:12 weight:NSFontWeightRegular];_format.textColor=RelayTheme::secondary();[stack addArrangedSubview:_format];
    [self divide:stack];
    _status=[self label:_message size:15 weight:NSFontWeightSemibold];[stack addArrangedSubview:_status];[_status.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active=YES;
    NSStackView *buttons=[NSStackView stackViewWithViews:@[]];buttons.spacing=10;
    _startButton=[NSButton buttonWithTitle:@"Start" target:self action:@selector(startClicked:)];_startButton.bezelStyle=NSBezelStyleRounded;_startButton.keyEquivalent=@"\r";
    _stopButton=[NSButton buttonWithTitle:@"Stop" target:self action:@selector(stopClicked:)];_stopButton.bezelStyle=NSBezelStyleRounded;
    _refreshButton=[NSButton buttonWithTitle:@"Refresh devices" target:self action:@selector(refresh:)];_refreshButton.bezelStyle=NSBezelStyleRounded;
    [buttons addArrangedSubview:_startButton];[buttons addArrangedSubview:_stopButton];[buttons addArrangedSubview:_refreshButton];[stack addArrangedSubview:buttons];
    [self divide:stack];
    _gainSlider=[RelayGainSlider sliderWithValue:RelaySettings::gain(_settings,_destination) minValue:RelayGain::minimumDB maxValue:RelayGain::maximumDB target:self action:@selector(gainChanged:)];_gainSlider.trackFillColor=RelayTheme::mint();_gainSlider.continuous=YES;_gainSlider.accessibilityLabel=@"Relay gain, -24 to +50 decibels";
    _relay->dsp.targetGain=RelayGain::linear(_gainSlider.doubleValue);
    _gainValue=[self label:[NSString stringWithFormat:@"%+.1f dB",_gainSlider.doubleValue] size:13 weight:NSFontWeightMedium];
    [self addLevel:@"Gain" control:_gainSlider value:_gainValue stack:stack];
    _gainSlider.toolTip=[NSString stringWithFormat:@"Boost or lower the copy sent to EPOS. Double-click to reset to %.0f dB.",RelayGain::initialDB];
    _usbVolume=[NSSlider sliderWithValue:0 minValue:0 maxValue:100 target:self action:@selector(usbVolumeChanged:)];
    _usbVolume.enabled=NO;_usbVolume.continuous=YES;_usbVolume.trackFillColor=RelayTheme::color(0x98C8FF);
    _usbVolume.accessibilityLabel=@"EPOS USB volume, percent";
    _usbValue=[self label:@"—" size:13 weight:NSFontWeightMedium];
    [self addLevel:@"USB volume" control:_usbVolume value:_usbValue stack:stack];
    NSTextField *levels=[self label:@"Gain boosts the audio sent to EPOS. USB volume sets the receiver’s own level." size:12 weight:NSFontWeightRegular];
    levels.textColor=RelayTheme::secondary();[stack addArrangedSubview:levels];
    [levels.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active=YES;
    [stack setCustomSpacing:14 afterView:levels];
    _inputMeter=[self meter];_outputMeter=[self meter];_inputValue=[self label:@"−∞ dBFS" size:12 weight:NSFontWeightRegular];_outputValue=[self label:@"−∞ dBFS" size:12 weight:NSFontWeightRegular];
    _inputMeter.fillColor=RelayTheme::coral();_outputMeter.fillColor=RelayTheme::mint();
    [self addLevel:@"Loopback" control:_inputMeter value:_inputValue stack:stack];
    [self addLevel:@"EPOS send" control:_outputMeter value:_outputValue stack:stack];
    _limiterValue=[self label:@"Peak ceiling −2 dBFS · limiter idle" size:12 weight:NSFontWeightRegular];[stack addArrangedSubview:_limiterValue];
    _queueValue=[self label:@"Meters show audio sent to macOS, not sound heard at the headset" size:12 weight:NSFontWeightRegular];_queueValue.textColor=RelayTheme::secondary();[stack addArrangedSubview:_queueValue];
    [self divide:stack];
    _muteCheckbox=[NSButton checkboxWithTitle:@"Mute Scarlett monitor outputs while relaying" target:self action:@selector(muteClicked:)];_muteCheckbox.state=_mutePreferred?NSControlStateValueOn:NSControlStateValueOff;
    _accessButton=[NSButton buttonWithTitle:@"Accessibility settings" target:self action:@selector(openAccessibility:)];_accessButton.bezelStyle=NSBezelStyleRounded;
    [self addSetting:_muteCheckbox action:_accessButton stack:stack];
    _muteHelp=[self label:@"Optional · Focusrite Control + Accessibility access required. An already-muted monitor stays muted." size:12 weight:NSFontWeightRegular];_muteHelp.textColor=RelayTheme::secondary();[stack addArrangedSubview:_muteHelp];[_muteHelp.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active=YES;
    _loginCheckbox=[NSButton checkboxWithTitle:@"Launch at Login" target:self action:@selector(loginClicked:)];
    _loginSettings=[NSButton buttonWithTitle:@"Login Item settings" target:self action:@selector(openLoginSettings:)];_loginSettings.bezelStyle=NSBezelStyleRounded;
    [self addSetting:_loginCheckbox action:_loginSettings stack:stack];
    _loginHelp=[self label:@"Login opens this app stopped" size:12 weight:NSFontWeightRegular];_loginHelp.textColor=RelayTheme::secondary();[stack addArrangedSubview:_loginHelp];
    _destinationPopup.toolTip=@"Choose the headset connection. Each connection remembers its own gain.";
    _muteCheckbox.toolTip=@"Silence the desk speakers while the headset plays. Keep Scarlett Loopback running.";
    _accessButton.toolTip=@"Allow the relay to mute the speakers in Focusrite Control.";
    _loginCheckbox.toolTip=@"Open the relay in the menu bar at login. Audio stays off until you start it.";
    _loginSettings.toolTip=@"Allow the relay to open at login in System Settings.";
    _inputMeter.toolTip=@"Audio from Scarlett Loopback before gain.";
    _outputMeter.toolTip=@"Audio after gain and limiting, before the headset volume control.";
    [self refreshLogin];
    [_loginHelp.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active=YES;
    [self divide:stack];
    NSTextField *help=[self label:@"To mute speakers manually, mute Monitor Outputs 1–2 in Focusrite Control or turn down the Monitor knob. Leave Loopback running.\n\nThe relay copies Scarlett Loopback to your headset. Your Mac keeps its output, microphone and app routing. No extra audio device is added." size:12 weight:NSFontWeightRegular];help.textColor=RelayTheme::secondary();[stack addArrangedSubview:help];[help.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active=YES;
    [self updateControls];
}
- (NSTextField*)label:(NSString*)text size:(CGFloat)size weight:(NSFontWeight)weight {
    NSTextField *field=[NSTextField wrappingLabelWithString:text];field.font=[NSFont systemFontOfSize:size weight:weight];field.selectable=YES;return field;
}
- (NSLevelIndicator*)meter {
    NSLevelIndicator *meter=[[NSLevelIndicator alloc] initWithFrame:NSMakeRect(0,0,350,15)];meter.levelIndicatorStyle=NSLevelIndicatorStyleContinuousCapacity;meter.minValue=-60;meter.maxValue=0;meter.warningValue=-6;meter.criticalValue=-2;meter.doubleValue=-60;meter.warningFillColor=RelayTheme::amber();meter.criticalFillColor=NSColor.systemRedColor;return meter;
}
- (void)divide:(NSStackView*)stack {
    NSBox *rule=[NSBox new];rule.boxType=NSBoxSeparator;
    [stack setCustomSpacing:15 afterView:stack.arrangedSubviews.lastObject];
    [stack addArrangedSubview:rule];[rule.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active=YES;
    [stack setCustomSpacing:15 afterView:rule];
}
// Leave room beside each setting so permission buttons never push the footer out of view. — GPT-6.3 Astra
- (void)addSetting:(NSButton*)check action:(NSButton*)action stack:(NSStackView*)stack {
    NSStackView *row=[NSStackView stackViewWithViews:@[check,action]];
    row.spacing=16;row.alignment=NSLayoutAttributeCenterY;
    [row.heightAnchor constraintGreaterThanOrEqualToConstant:24].active=YES;
    [stack addArrangedSubview:row];
}
- (void)addLevel:(NSString*)name control:(NSControl*)control value:(NSTextField*)value stack:(NSStackView*)stack {
    NSTextField *label=[self label:name size:13 weight:NSFontWeightMedium];
    [label.widthAnchor constraintEqualToConstant:93].active=YES;
    value.font=[NSFont monospacedDigitSystemFontOfSize:13 weight:NSFontWeightSemibold];
    value.alignment=NSTextAlignmentRight;
    [value.widthAnchor constraintEqualToConstant:90].active=YES;
    NSStackView *row=[NSStackView stackViewWithViews:@[label,control,value]];
    row.spacing=12;row.alignment=NSLayoutAttributeCenterY;
    [control setContentHuggingPriority:NSLayoutPriorityDefaultLow-1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    [stack addArrangedSubview:row];[row.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active=YES;
}
- (void)handleDeviceChange:(DeviceChangeEvent)event {
    dispatch_async(_audioQueue,^{
        if(!self->_relay->isRunning.load() || event.generation!=self->_relay->sessionGeneration.load())return;
        std::string issue;
        try {issue=requiredRouteIssue(self->_relay->devices,audioDevices(),readProperty<AudioDeviceID>(kAudioObjectSystemObject,kAudioHardwarePropertyDefaultOutputDevice));}
        catch(const std::exception& error){issue=std::string("Cannot verify the relay devices: ")+error.what();}
        if(!issue.empty())self->_relay->deviceChanged=true;
        NSMutableArray *properties=[NSMutableArray new];
        for(const auto& property:event.properties) {
            char code[5]={char(property.mSelector>>24),char(property.mSelector>>16),char(property.mSelector>>8),char(property.mSelector),0};
            NSString *selector=[[NSString alloc] initWithBytes:code length:4 encoding:NSASCIIStringEncoding]?:[NSString stringWithFormat:@"%u",property.mSelector];
            [properties addObject:@{@"selector":selector,@"selectorValue":@(property.mSelector),@"scope":@(property.mScope),@"element":@(property.mElement)}];
        }
        NSString *reason=issue.empty()?@"Required endpoints and default output unchanged":string(issue);
        NSDictionary *diagnostic=@{@"objectID":@(event.object),@"properties":properties,@"action":issue.empty()?@"ignored":@"stopped",@"reason":reason};
        dispatch_async(dispatch_get_main_queue(),^{
            if(event.generation!=self->_relay->sessionGeneration.load())return;
            self->_lastDeviceEvent=diagnostic;
            if(issue.empty())++self->_ignoredDeviceEvents;else ++self->_requiredDeviceChanges;
            [self refreshHeadsetAvailability];
            if(!issue.empty())[self stopWithMessage:[@"Stopped · " stringByAppendingString:reason] reply:nil];
        });
    });
}
- (void)refreshHeadsetAvailability {
    if(_fixtureMode)return;
    try {_headsetAvailability=headsetAvailability(audioDevices(),_destination);}
    catch(...) {_headsetAvailability={false,0,"unknown","EPOS availability could not be checked"};}
    if(_deviceListListener && _watchedHeadset!=_headsetAvailability.device) {
        for(auto selector:headsetProperties) {
            auto property=address(selector,selector==kAudioDevicePropertyStreamConfiguration?AudioObjectPropertyScope(kAudioDevicePropertyScopeOutput):AudioObjectPropertyScope(kAudioObjectPropertyScopeGlobal));
            if(_watchedHeadset)AudioObjectRemovePropertyListenerBlock(_watchedHeadset,&property,audioNotificationQueue(),_deviceListListener);
            if(_headsetAvailability.device)AudioObjectAddPropertyListenerBlock(_headsetAvailability.device,&property,audioNotificationQueue(),_deviceListListener);
        }
        _watchedHeadset=_headsetAvailability.device;
    }
    [self watchUSBVolume:_destination==RelayTarget::usb && _headsetAvailability.available?_headsetAvailability.device:0];
    [self updateControls];
}
// Reuse the relay's validated destination. A volume notification only refreshes
// this control, never the stream graph or the saved Gain. — GPT-6.3 Astra
- (void)watchUSBVolume:(AudioDeviceID)device {
    if(!_volumeListener || device==_volumeDevice)return;
    for(const auto& property:USBVolume::signals) {
        if(_volumeDevice)AudioObjectRemovePropertyListenerBlock(_volumeDevice,&property,audioNotificationQueue(),_volumeListener);
        if(device)AudioObjectAddPropertyListenerBlock(device,&property,audioNotificationQueue(),_volumeListener);
    }
    _volumeDevice=device;
}
- (void)refreshUSBVolume {
    if(!_fixtureMode)_volume=USBVolume::read(_usbHardware,_destination,_headsetAvailability);
    const bool usb=_destination==RelayTarget::usb;
    const bool available=usb && _headsetAvailability.available && _volume.has_value();
    _displayedDevice=available?_headsetAvailability.device:0;
    _usbVolume.enabled=available && !_busy && !_volume->muted;
    _usbVolume.doubleValue=available?_volume->percent():0;
    _usbValue.stringValue=!usb?@"USB only":!available?@"Unavailable":_volume->muted?@"Muted":[NSString stringWithFormat:@"%d%%",_volume->percent()];
    _usbVolume.toolTip=!usb?@"Choose USB to adjust the receiver’s volume.":_busy?@"Wait for the audio change to finish.":
        !available?@"Connect the EPOS USB receiver and refresh devices.":_volume->muted?@"Unmute the USB receiver to adjust its volume.":
        @"Adjust the EPOS USB receiver’s output even when the relay is stopped. Gain stays the same.";
    _usbVolume.accessibilityHelp=_usbVolume.toolTip;
}
- (void)usbVolumeChanged:(NSSlider*)sender {
    const double requested=sender.doubleValue;
    bool accepted=false;
    if(sender==_usbVolume && sender.enabled) {
        if(_fixtureMode) {
            if(_volume && _destination==RelayTarget::usb && !_busy){_volume->scalar=Float32(requested/100);accepted=true;}
        } else {
            accepted=USBVolume::set(_usbHardware,_destination,_headsetAvailability,_displayedDevice,_busy,requested);
        }
    }
    [self refreshUSBVolume];
    if(!accepted && _usbVolume.enabled){
        _usbValue.stringValue=@"Failed";
        _usbVolume.toolTip=@"The receiver didn’t accept the change. The slider shows the volume reported by macOS.";
    }
    if(_volumeDiagnostics)VolumeDiagnostics::record(accepted?@"submitted":@"refused",_volume?@(_volume->percent()):nil);
}
- (void)showLink:(RelayTheme::Link)link {
    if(![_linkView showLink:link])return;
    _status.textColor=link==RelayTheme::Link::attention?RelayTheme::amber():(link==RelayTheme::Link::sending?RelayTheme::mint():NSColor.labelColor);
}
- (void)updateControls {
    _status.stringValue=_message?:@"";_startButton.enabled=!_busy&&!_running&&(_fixtureMode||_headsetAvailability.available);_stopButton.enabled=(_running||_relay->dsp.outputPeak.load()>0||_monitor->hasOwnedMute())&&!_busy;_refreshButton.enabled=!_busy&&!_running;_muteCheckbox.enabled=!_busy;_accessButton.hidden=accessibilityTrusted();
    _startButton.toolTip=_busy?@"Wait for the audio change to finish.":_running?@"Audio is already going to EPOS.":!_headsetAvailability.available?string(_headsetAvailability.message):@"Send a copy of Scarlett Loopback to the headset.";
    _stopButton.toolTip=_busy?@"Wait for the audio change to finish.":_stopButton.enabled?@"Stop sending audio to EPOS and undo any speaker mute applied by the relay.":@"The relay is already stopped.";
    _refreshButton.toolTip=_running?@"Stop the relay before checking for devices again.":_busy?@"Wait for the audio change to finish.":@"Check the connected Scarlett and EPOS devices again.";
    [self refreshUSBVolume];
    _headsetStatus.stringValue=string(_headsetAvailability.message);
    _headsetStatus.textColor=_headsetAvailability.available?RelayTheme::secondary():RelayTheme::amber();
    BOOL attention=_busy || !_headsetAvailability.available || [_state isEqualToString:@"error"] ||
        [_state isEqualToString:@"permission_required"] || [_state isEqualToString:@"restoration_required"];
    [self showLink:attention?RelayTheme::Link::attention:(_running?RelayTheme::Link::sending:RelayTheme::Link::idle)];
    auto auth=inputAuthorization();_startButton.title=auth==AVAuthorizationStatusNotDetermined?@"Allow input access":@"Start";[self updateStatusMenu];
}
- (void)refresh:(id)sender {
    (void)sender;if(_busy||_running)return;
    if(_fixtureMode){_headsetAvailability={true,1,"available","Synthetic test · no audio devices opened"};_route.stringValue=@"Synthetic stereo input → memory only";_format.stringValue=@"No microphone, speakers or permissions used";[self updateControls];return;}
    [self refreshHeadsetAvailability];
    try {
        auto selection=findRelayDevices(audioDevices(),_destination);
        _route.stringValue=[@"Scarlett 18i8 · Loopback 1–2 → " stringByAppendingString:string(targetName(_destination))];
        _format.stringValue=[NSString stringWithFormat:@"Inputs 11–12 · %.1f kHz → %.1f kHz · stereo",selection.source.rate/1000,selection.destination.rate/1000];
        const bool isDefault=readProperty<AudioDeviceID>(kAudioObjectSystemObject,kAudioHardwarePropertyDefaultOutputDevice)==selection.source.id;
        _message=isDefault?@"Stopped · devices available · no audio streams open":@"Stopped · Scarlett is not the current default output";
        try {_muteHelp.stringValue=[string(_monitor->inspect(selection)) stringByAppendingString:@". Already-muted monitors stay muted."];}catch(...) {_muteHelp.stringValue=@"Optional · open Focusrite Control and allow this app Accessibility access, or use monitor Mute manually.";}
    }catch(const std::exception& e) {_route.stringValue=@"Devices unavailable";_format.stringValue=[@"Connect Scarlett 18i8 USB and " stringByAppendingString:string(targetName(_destination))];_message=string(e.what());}
    [self updateControls];
}
- (void)gainChanged:(id)sender {
    (void)sender;_gainValue.stringValue=[NSString stringWithFormat:@"%+.1f dB",_gainSlider.doubleValue];_relay->dsp.targetGain=RelayGain::linear(_gainSlider.doubleValue);RelaySettings::saveGain(_settings,_gainSlider.doubleValue,_destination);[self updateStatusMenu];[self recordFixtureGain];
}
- (void)recordFixtureGain {
    if(!_fixtureMode || !_fixtureTracePath)return;
    std::array<float,256> input,left,right;input.fill(0.001f);
    for(int block=0;block<80;++block){_relay->dsp.capture(input.data(),input.data(),256);_relay->dsp.render(left.data(),right.data(),256);}
    NSDictionary *entry=@{@"eventType":@(NSApp.currentEvent.type),@"gainDB":@(_gainSlider.doubleValue),@"targetDB":@(20*log10f(_relay->dsp.targetGain.load())),@"outputDB":@(20*log10f(_relay->dsp.outputPeak.load())),@"limitingDB":@(_relay->dsp.reductionDB.load()),@"continuous":@(_gainSlider.continuous)};
    [_fixtureTrace addObject:entry];if(_fixtureTrace.count>200)[_fixtureTrace removeObjectAtIndex:0];
    [[NSJSONSerialization dataWithJSONObject:_fixtureTrace options:NSJSONWritingPrettyPrinted error:nil] writeToFile:_fixtureTracePath atomically:YES];
}
- (void)startClicked:(id)sender {
    (void)sender;
    if(!_fixtureMode && inputAuthorization()==AVAuthorizationStatusNotDetermined) {
        _message=@"Allow Scarlett loopback input in the macOS prompt. No audio starts yet.";[self updateControls];
        [AVCaptureDevice requestAccessForMediaType:AVMediaTypeAudio completionHandler:^(BOOL granted){dispatch_async(dispatch_get_main_queue(),^{self->_message=granted?@"Input access granted. Press Start when ready.":@"Input access denied. Allow Microphone access in System Settings.";[self updateControls];});}];return;
    }
    [self selectDestination:_destination start:true mute:_mutePreferred reply:nil];
}
- (void)stopClicked:(id)sender {(void)sender;[self stopWithMessage:@"Stopped · no audio streams open" reply:nil];}
- (NSDictionary*)status {
    NSMutableDictionary *result=[@{@"ok":@YES,@"inputAccess":@(inputAuthorization()==AVAuthorizationStatusAuthorized),@"accessibilityAccess":@(accessibilityTrusted()),@"state":_state?:@"stopped",@"running":@(_running),@"busy":@(_busy),@"muteMonitors":@(_running&&_muteRequested),@"ownsMonitorMute":@(_monitor->hasOwnedMute()),@"message":_message?:@"",@"source":@"Scarlett 18i8 USB · Loopback 1–2",@"destination":string(targetName(_destination)),@"preferredDestination":string(targetKey(RelaySettings::destination(_settings))),@"activeDestination":_running?string(targetKey(_destination)):NSNull.null,@"selectedDestination":string(targetKey(_destination)),@"targetOutputUID":string(targetUID(_destination)),@"targetTransport":string(targetTransport(_destination)),@"gainDB":@(_gainSlider.doubleValue),@"inputPeakDBFS":@(_relay->dsp.inputPeak.load()>0?20*log10f(_relay->dsp.inputPeak.load()):-120),@"outputPeakDBFS":@(_relay->dsp.outputPeak.load()>0?20*log10f(_relay->dsp.outputPeak.load()):-120),@"underruns":@(_relay->dsp.underruns.load()),@"overflows":@(_relay->dsp.overflows.load()),@"menuBar":@(_statusItem!=nil),@"dockVisible":@(NSApp.activationPolicy==NSApplicationActivationPolicyRegular),@"controlsVisible":@(_window.visible),@"launchAtLogin":appLoginState(),@"version":@RELAY_VERSION} mutableCopy];
    result[@"usbVolumePercent"]=_displayedDevice && _volume?@(_volume->percent()):NSNull.null;
    result[@"usbVolumeAdjustable"]=@(_usbVolume.enabled);
    result[@"usbVolumeMuted"]=_displayedDevice && _volume?@(_volume->muted):NSNull.null;
    result[@"lastAction"]=_lastAction?:NSNull.null;
    result[@"monitorRestoration"]=string(_monitor->restorationStatus());
    result[@"lastDeviceEvent"]=_lastDeviceEvent?:NSNull.null;result[@"ignoredDeviceEvents"]=@(_ignoredDeviceEvents);result[@"requiredDeviceChanges"]=@(_requiredDeviceChanges);
    result[@"preferredMuteMonitors"]=@(_mutePreferred);result[@"savedGainDB"]=@(RelaySettings::gain(_settings,_destination));
    result[@"destinationAvailability"]=string(_headsetAvailability.state);
    result[@"destinationMessage"]=string(_headsetAvailability.message);
    result[@"destinationDeviceID"]=@(_headsetAvailability.device);
    result[@"physicalPlaybackVerified"]=@NO;
    result[@"lastUSBStartBluetooth"]=string(USBConnection::description(_usbSeparation));
    const auto captured=_relay->lastCaptureAt.load();
    result[@"inputCallbackAgeMs"]=captured?@(_relay->ageSeconds(captured)*1000):NSNull.null;
    result[@"longestInputGapMs"]=@(_relay->longestInputGapSeconds()*1000);
    result[@"inputActive"]=@(_relay->captureProgress()==OutputProgress::active);
    result[@"loopbackSignalPresent"]=@([result[@"inputActive"] boolValue] && _relay->dsp.inputPeak.load()>0.00001f);
    result[@"captureFrames"]=@(_relay->captureFrames.load());result[@"playbackFrames"]=@(_relay->playbackFrames.load());
    result[@"startupReadyMs"]=@(_relay->startupReadyMs.load());
    result[@"outputCallbackAgeMs"]=_relay->lastPlaybackAt.load()?@(_relay->ageSeconds(_relay->lastPlaybackAt.load())*1000):NSNull.null;
    result[@"outputActive"]=@(_relay->progress()==OutputProgress::active);
    if(_running) {result[@"sourceDeviceID"]=@(_relay->devices.source.id);result[@"sourceUID"]=string(_relay->devices.source.uid);result[@"destinationUID"]=string(_relay->devices.destination.uid);}
    return result;
}
// Retain the last 32 action outcomes for timeout/mute diagnosis; no PCM or AX trees. — GPT-6.1 Sol
- (void)handleControlRequest:(NSDictionary*)request reply:(CommandReply)reply {
    NSString *command=request[@"command"];
    if(![command isKindOfClass:NSString.class] || [@[@"status",@"verify",@"monitor-status"] containsObject:command]){[self handleCommand:request reply:reply];return;}
    NSString *token=NSUUID.UUID.UUIDString;const double began=NSProcessInfo.processInfo.systemUptime;
    _lastAction=@{@"id":token,@"command":command,@"phase":@"started"};
    [self handleCommand:request reply:^(NSDictionary *result){
        NSMutableDictionary *entry=[@{@"id":token,@"command":command,@"phase":@"completed",@"ok":result[@"ok"]?:@NO,@"state":result[@"state"]?:@"unknown",@"message":result[@"message"]?:@"",@"elapsedMs":@((NSProcessInfo.processInfo.systemUptime-began)*1000),@"time":@([[NSDate date] timeIntervalSince1970])} mutableCopy];
        if(request[@"destination"])entry[@"destination"]=request[@"destination"];
        if(([command isEqual:@"start"] || [command isEqual:@"destination"]) && result[@"lastUSBStartBluetooth"] && [result[@"activeDestination"] isEqual:@"usb"])
            entry[@"lastUSBStartBluetooth"]=result[@"lastUSBStartBluetooth"];
        self->_lastAction=entry;
        if(!self->_fixtureMode){
            NSString *path=[controlDirectory() stringByAppendingPathComponent:@"action-history.json"];
            id old=[NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:path]?:[NSData data] options:0 error:nil];
            NSMutableArray *history=[old isKindOfClass:NSArray.class]?[old mutableCopy]:[NSMutableArray new];[history addObject:entry];while(history.count>32)[history removeObjectAtIndex:0];
            NSData *data=[NSJSONSerialization dataWithJSONObject:history options:NSJSONWritingSortedKeys error:nil];[data writeToFile:path atomically:YES];
        }
        reply(result);
    }];
}
- (void)handleCommand:(NSDictionary*)request reply:(CommandReply)reply {
    NSString *command=request[@"command"];
    id override=request[@"muteMonitors"];
    if(![command isKindOfClass:NSString.class] || (override && (![override isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)override)!=CFBooleanGetTypeID()))) {reply(@{@"ok":@NO,@"state":@"error",@"message":@"Invalid command"});return;}
    if([command isEqualToString:@"status"])reply([self status]);
    else if([command isEqualToString:@"verify"])reply(verification(true,_destination));
    else if([command isEqualToString:@"monitor-status"]) {
        // Read the exact monitor control through the app's own permission; never press Mute. — GPT-6.1 Sol
        if(_busy) {reply(@{@"ok":@NO,@"state":@"busy"});return;}
        _busy=true;[self updateControls];
        dispatch_async(_audioQueue,^{
            NSString *description=nil,*error=nil;
            try {RelayDevices selection;selection.source=findScarlett(audioDevices());description=string(self->_monitor->inspect(selection));}
            catch(const std::exception& e) {error=string(e.what());}
            dispatch_async(dispatch_get_main_queue(),^{
                self->_busy=false;[self updateControls];
                NSMutableDictionary *result=[[self status] mutableCopy];result[@"ok"]=@(!error);result[@"changedMonitorMute"]=@NO;
                if(error)result[@"error"]=error;
                else {result[@"monitorStatus"]=description;result[@"scrollRestored"]=@YES;}
                reply(result);
            });
        });
    }
    else if([command isEqualToString:@"gain"]) {
        if(_busy){reply(@{@"ok":@NO,@"state":@"busy"});return;}
        id gain=request[@"gainDB"];
        if(![gain isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)gain)==CFBooleanGetTypeID() || !RelayGain::isValid([gain doubleValue])) {reply(@{@"ok":@NO,@"state":@"invalid_gain",@"message":@"Gain must be a number from -24 to +50 dB"});return;}
        _gainSlider.doubleValue=[gain doubleValue];[self gainChanged:nil];reply([self status]);
    }
    else if([command isEqualToString:@"mute"]) {
        id enabled=request[@"enabled"];
        if(![enabled isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)enabled)!=CFBooleanGetTypeID()) {reply(@{@"ok":@NO,@"message":@"Mute needs on or off"});return;}
        [self setMonitorMute:[enabled boolValue] reply:reply];
    }
    else if([command isEqualToString:@"start"] || [command isEqualToString:@"destination"]) {
        RelayTarget target=_destination;id requested=request[@"destination"];
        if((requested && (![requested isKindOfClass:NSString.class] || !parseTarget([requested UTF8String],target))) || ([command isEqualToString:@"destination"] && !requested)){reply(@{@"ok":@NO,@"state":@"invalid_destination",@"message":@"Connection needs usb or bluetooth"});return;}
        [self selectDestination:target start:[command isEqualToString:@"start"] mute:override?[override boolValue]:([command isEqualToString:@"destination"]&&_running?_muteRequested:_mutePreferred) reply:reply];
    }
    else if([command isEqualToString:@"stop"]) [self stopWithMessage:@"Stopped · no audio streams open" reply:reply];
    else reply(@{@"ok":@NO,@"state":@"error",@"message":@"Unknown command"});
}
- (void)requestAccessibility {
    if(!_hasRequestedAccessibility) {
        _hasRequestedAccessibility=true;
        NSDictionary *options=@{(__bridge NSString*)kAXTrustedCheckOptionPrompt:@YES};
        AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)options);
    }
    _muteCheckbox.state=_mutePreferred?NSControlStateValueOn:NSControlStateValueOff;
    _muteHelp.stringValue=@"Allow this app in Accessibility settings, then retry monitor mute. Audio keeps its current state.";
    _accessButton.hidden=NO;
}
- (void)openAccessibility:(id)sender {(void)sender;[NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"]];}
- (void)applicationDidBecomeActive:(NSNotification*)note {
    (void)note;[self refreshHeadsetAvailability];[self updateControls];[self refreshLogin];
    if(_hasRequestedAccessibility && accessibilityTrusted()) {_muteHelp.stringValue=@"Accessibility access granted. Retry monitor mute.";_hasRequestedAccessibility=false;}
}
- (void)muteClicked:(id)sender {(void)sender;[self setMonitorMute:_muteCheckbox.state==NSControlStateValueOn reply:nil];}
- (void)setMonitorMute:(bool)enabled reply:(CommandReply)reply {
    if(_busy) {_muteCheckbox.state=_mutePreferred?NSControlStateValueOn:NSControlStateValueOff;if(reply)reply(@{@"ok":@NO,@"state":@"busy"});return;}
    _mutePreferred=enabled;RelaySettings::saveMute(_settings,enabled);
    _muteCheckbox.state=_mutePreferred?NSControlStateValueOn:NSControlStateValueOff;
    if(!_running) {_muteHelp.stringValue=@"Choice saved for Start. Stopped audio leaves the monitors unchanged.";[self updateControls];if(reply)reply([self status]);return;}
    if(enabled==_muteRequested) {if(reply)reply([self status]);return;}
    if(_fixtureMode) {
        if(_fixtureAXState) {if(reply)reply(@{@"ok":@NO,@"error":_fixtureAXState==1?@"accessibility_required":@"focusrite_unavailable"});return;}
        _muteRequested=enabled;if(reply)reply([self status]);return;
    }
    if((enabled || _monitor->hasOwnedMute()) && !accessibilityTrusted()) {[self requestAccessibility];if(reply) {NSMutableDictionary *result=[[self status] mutableCopy];result[@"ok"]=@NO;result[@"error"]=@"accessibility_required";reply(result);}return;}
    _busy=true;[self updateControls];
    dispatch_async(_audioQueue,^{
        NSString *error=nil;
        try {
            if(enabled)self->_monitor->begin(self->_relay->devices);
            else {auto issue=self->_monitor->restore();if(!issue.empty())error=string(issue);}
        }catch(const std::exception& e) {error=string(e.what());}
        dispatch_async(dispatch_get_main_queue(),^{
            self->_busy=false;if(!error)self->_muteRequested=enabled;
            self->_muteCheckbox.state=self->_mutePreferred?NSControlStateValueOn:NSControlStateValueOff;
            self->_muteHelp.stringValue=error?:@"Choice saved. Already-muted monitors stay muted.";
            [self updateControls];if(reply) {NSMutableDictionary *result=[[self status] mutableCopy];result[@"ok"]=@(!error);if(error)result[@"error"]=error;reply(result);}
        });
    });
}
- (void)refreshLogin {
    if(!_loginCheckbox)return;NSDictionary *state=appLoginState();
    _loginCheckbox.enabled=isCanonicalRelayBundle()&&!_fixtureMode;
    _loginCheckbox.allowsMixedState=YES;
    _loginCheckbox.state=[state[@"enabled"] boolValue]?NSControlStateValueOn:([state[@"state"] isEqualToString:@"staged"]||[state[@"state"] isEqualToString:@"requires_approval"]?NSControlStateValueMixed:NSControlStateValueOff);
    _loginHelp.stringValue=_loginError?:state[@"message"];
    _loginSettings.hidden=![state[@"state"] isEqualToString:@"requires_approval"];[self updateStatusMenu];
}
- (void)loginClicked:(id)sender {
    (void)sender;_loginError=setLoginItem(_loginCheckbox.state==NSControlStateValueOn);[self refreshLogin];
}
- (void)openLoginSettings:(id)sender {(void)sender;[SMAppService openSystemSettingsLoginItems];}
// Menu, Controls and CLI all use this serialized owner and per-connection gain. — GPT-6.1 Sol
- (void)selectDestination:(RelayTarget)target start:(bool)start mute:(bool)mute reply:(CommandReply)reply {
    if(_busy || (!_running && _monitor->hasOwnedMute())){if(reply)reply(@{@"ok":@NO,@"state":@"busy",@"message":@"Finish the current audio change first"});return;}
    const auto previous=_destination;
    if(_running && mute!=_muteRequested){if(reply)reply(@{@"ok":@NO,@"state":@"running",@"message":@"Use mute on or mute off to change monitor mute"});return;}
    if(_running && target!=previous) {
        const double oldGain=_gainSlider.doubleValue,newGain=RelaySettings::gain(_settings,target);
        _busy=true;_state=@"switching";_message=@"Switching headset connection…";[_meterTimer invalidate];_meterTimer=nil;[self updateControls];
        dispatch_async(_audioQueue,^{
            std::string error;bool recovered=false,started=false;
            auto separation=USBConnection::Result::notApplicable;
            try {
                if(self->_fixtureMode){started=true;self->_relay->dsp.targetGain=RelayGain::linear(newGain);}
                else {
                    const auto selected=findRelayDevices(audioDevices(),target);
                    if(readProperty<AudioDeviceID>(kAudioObjectSystemObject,kAudioHardwarePropertyDefaultOutputDevice)!=selected.source.id)throw std::runtime_error("Scarlett is not the current default output. No routes were changed.");
                    const auto old=self->_relay->devices;
                    auto outcome=switchDestinationStream([&]{self->_relay->stop();},[&]{self->_relay->dsp.targetGain=RelayGain::linear(newGain);self->_relay->start(selected);},[&]{
                        const auto issue=requiredRouteIssue(old,audioDevices(),readProperty<AudioDeviceID>(kAudioObjectSystemObject,kAudioHardwarePropertyDefaultOutputDevice));if(!issue.empty())throw std::runtime_error(issue);
                        self->_relay->dsp.targetGain=RelayGain::linear(oldGain);self->_relay->start(old);
                    });
                    started=outcome.switched;recovered=outcome.recovered;error=outcome.error;
                    if(started)separation=USBConnection::check(self->_relay->devices,USBConnection::Mode::usbStarted);
                    if(!started && !recovered){auto restoration=self->_monitor->restore();if(!restoration.empty())error+=" "+restoration;}
                }
            }catch(const std::exception& e){error=e.what();recovered=self->_fixtureMode || self->_relay->isRunning.load();}
            dispatch_async(dispatch_get_main_queue(),^{
                self->_busy=false;self->_running=started||recovered;
                if(started && target==RelayTarget::usb)self->_usbSeparation=separation;
                if(started){self->_destination=target;RelaySettings::saveDestination(self->_settings,target);self->_gainSlider.doubleValue=newGain;}
                else {self->_destination=previous;self->_gainSlider.doubleValue=oldGain;self->_relay->dsp.targetGain=RelayGain::linear(oldGain);}
                self->_gainValue.stringValue=[NSString stringWithFormat:@"%+.1f dB",self->_gainSlider.doubleValue];
                self->_state=self->_running?@"running":(self->_monitor->hasOwnedMute()?@"restoration_required":@"error");
                self->_message=started?@"Relaying · EPOS output active":(recovered?[@"Connection change failed; previous connection kept. " stringByAppendingString:string(error)]:string(error));
                if(self->_running)self->_meterTimer=[NSTimer scheduledTimerWithTimeInterval:0.1 target:self selector:@selector(updateMeters:) userInfo:nil repeats:YES];
                [self refreshHeadsetAvailability];[self updateControls];
                if(reply){NSMutableDictionary *result=[[self status] mutableCopy];result[@"ok"]=@(started);result[@"previousRouteRecovered"]=@(recovered);reply(result);}
            });
        });return;
    }
    if(_running && target==previous){if(start)[self startWithMute:mute reply:reply];else if(reply)reply([self status]);return;}
    _destination=target;_gainSlider.doubleValue=RelaySettings::gain(_settings,target);_relay->dsp.targetGain=RelayGain::linear(_gainSlider.doubleValue);_gainValue.stringValue=[NSString stringWithFormat:@"%+.1f dB",_gainSlider.doubleValue];
    if(!start){RelaySettings::saveDestination(_settings,target);[self refresh:nil];if(reply)reply([self status]);return;}
    [self startWithMute:mute reply:^(NSDictionary *result){
        if([result[@"ok"] boolValue])RelaySettings::saveDestination(self->_settings,target);
        else {self->_destination=previous;self->_gainSlider.doubleValue=RelaySettings::gain(self->_settings,previous);self->_relay->dsp.targetGain=RelayGain::linear(self->_gainSlider.doubleValue);}
        [self refreshHeadsetAvailability];[self updateControls];NSMutableDictionary *receipt=[[self status] mutableCopy];receipt[@"ok"]=result[@"ok"]?:@NO;if(result[@"message"] && ![result[@"ok"] boolValue])receipt[@"message"]=result[@"message"];if(reply)reply(receipt);
    }];
}
- (void)startWithMute:(bool)mute reply:(CommandReply)reply {
    if(_busy) {if(reply)reply(@{@"ok":@NO,@"state":@"busy",@"message":@"Another audio command is finishing; check status"});return;}
    if(_running) {if(reply) {if(mute==_muteRequested)reply([self status]);else reply(@{@"ok":@NO,@"state":@"running",@"message":@"Relay is already running. Use mute on or mute off to change monitor mute."});}return;}
    if(_fixtureMode) {
        if(_fixtureAllowsStart){_state=@"running";_running=true;_muteRequested=mute;_message=@"Synthetic session · no audio streams opened";[self updateControls];if(reply)reply([self status]);}
        else {_state=@"error";_message=@"EPOS unavailable · connect the headset, then refresh devices";[self updateControls];if(reply)reply(@{@"ok":@NO,@"state":_state,@"message":_message});}
        return;
    }
    if(inputAuthorization()!=AVAuthorizationStatusAuthorized) {
        _state=@"permission_required";_message=@"Input access needed. Open the app and allow Microphone access, then press Start.";[self updateControls];if(reply)reply(@{@"ok":@NO,@"state":_state,@"message":_message});return;
    }
    if(mute && !accessibilityTrusted()) {[self requestAccessibility];if(reply)reply(@{@"ok":@NO,@"state":@"permission_required",@"message":@"Allow Accessibility access, then retry monitor mute"});return;}
    const auto selectedTarget=_destination;
    _busy=true;_state=@"starting";_message=@"Starting relay…";[self updateControls];
    dispatch_async(_audioQueue,^{
        NSString *error=nil;
        auto separation=USBConnection::Result::notApplicable;
        try {
            auto selection=findRelayDevices(audioDevices(),selectedTarget);
            if(readProperty<AudioDeviceID>(kAudioObjectSystemObject,kAudioHardwarePropertyDefaultOutputDevice)!=selection.source.id)throw std::runtime_error("Scarlett is not the current default output. No routes were changed.");
            if(mute)self->_monitor->begin(selection);
            self->_relay->start(selection);
            separation=USBConnection::check(self->_relay->devices,USBConnection::Mode::usbStarted);
        }catch(const std::exception& e) {error=string(e.what());self->_relay->stop();auto restore=self->_monitor->restore();if(!restore.empty())error=[error stringByAppendingFormat:@" %@",string(restore)];}
        dispatch_async(dispatch_get_main_queue(),^{
            self->_busy=false;
            if(!error && selectedTarget==RelayTarget::usb)self->_usbSeparation=separation;
            if(!error && self->_relay->deviceChanged.load()) {self->_running=true;[self stopWithMessage:@"Stopped · audio device changed during Start. Refresh devices." reply:reply];return;}
            self->_running=!error;self->_muteRequested=error?false:mute;self->_state=error?(self->_monitor->hasOwnedMute()?@"restoration_required":@"error"):@"running";self->_message=error?:@"Relaying · EPOS output active";
            if(!error){
                self->_meterTimer=[NSTimer scheduledTimerWithTimeInterval:0.1 target:self selector:@selector(updateMeters:) userInfo:nil repeats:YES];
                self->_muteHelp.stringValue=self->_mutePreferred!=mute?@"This start overrides the saved monitor choice. The saved choice is unchanged.":@"Saved monitor choice applied. Already-muted monitors stay muted.";
            }
            [self updateControls];if(reply) {NSMutableDictionary *result=[[self status] mutableCopy];result[@"ok"]=@(!error);reply(result);}
        });
    });
}
- (void)stopWithMessage:(NSString*)message reply:(CommandReply)reply {
    if(_busy) {if(reply)reply(@{@"ok":@NO,@"state":@"busy",@"message":@"Another audio command is finishing; check status"});return;}
    if(!_running && !_monitor->hasOwnedMute()) {
        if(![_state isEqualToString:@"restoration_required"]) {_state=@"stopped";_message=message;_muteRequested=false;_muteHelp.stringValue=@"Saved monitor choice kept for next Start.";[self updateControls];}
        if(reply)reply([self status]);return;
    }
    _busy=true;_state=@"stopping";[_meterTimer invalidate];_meterTimer=nil;[self updateControls];
    dispatch_async(_audioQueue,^{
        self->_relay->stop();auto restore=self->_monitor->restore();NSString *restoration=string(restore);
        dispatch_async(dispatch_get_main_queue(),^{
            self->_busy=false;self->_running=false;self->_muteRequested=false;self->_state=restoration.length?@"restoration_required":@"stopped";self->_message=restoration.length?restoration:message;
            self->_muteHelp.stringValue=@"Saved monitor choice kept for next Start.";
            self->_inputMeter.doubleValue=-60;self->_outputMeter.doubleValue=-60;self->_inputValue.stringValue=@"−∞ dBFS";self->_outputValue.stringValue=@"−∞ dBFS";self->_limiterValue.stringValue=@"Peak ceiling −2 dBFS · limiter idle";self->_queueValue.stringValue=@"No audio saved · Headset playback adds delay";
            [self updateControls];if(reply) {NSMutableDictionary *result=[[self status] mutableCopy];result[@"ok"]=@(restoration.length==0);reply(result);}
        });
    });
}
- (void)updateMeters:(NSTimer*)timer {
    (void)timer;
    if(_relay->progress()==OutputProgress::stalled) {[self stopWithMessage:@"Stopped · EPOS output stopped responding. Check the headset, then Start." reply:nil];return;}
    if(auto error=_relay->callbackError.load()) {[self stopWithMessage:[NSString stringWithFormat:@"Stopped · audio callback failed (%d). Refresh devices.",int(error)] reply:nil];return;}
    float input=_relay->dsp.inputPeak.load(),output=_relay->dsp.outputPeak.load();_inputValue.stringValue=dbLabel(input);_outputValue.stringValue=dbLabel(output);
    // "Waiting for Loopback audio" means delivery stalled. Quiet music and
    // paused players still send frames. Found and fixed by GPT-6.3 Astra.
    bool starting=_relay->progress()==OutputProgress::starting;
    bool waiting=!starting && _relay->captureProgress()==OutputProgress::stalled;
    [self showLink:starting || waiting || _busy || !_headsetAvailability.available?RelayTheme::Link::attention:RelayTheme::Link::sending];
    _status.stringValue=starting?@"Starting EPOS output…":(waiting?@"Relaying · waiting for Loopback audio":@"Relaying · EPOS output active");
    _inputMeter.doubleValue=input>0?20*log10f(input):-60;_outputMeter.doubleValue=output>0?20*log10f(output):-60;
    _limiterValue.stringValue=[NSString stringWithFormat:@"Peak ceiling −2 dBFS · limiting %.1f dB",_relay->dsp.reductionDB.load()];
    _queueValue.stringValue=[NSString stringWithFormat:@"Sent to macOS · queue %.0f ms · dropouts %llu · full buffers %llu",1000.0*_relay->dsp.queuedFrames.load()/_relay->devices.source.rate,_relay->dsp.underruns.load(),_relay->dsp.overflows.load()];
}
- (int)writePreview:(NSString*)path {
    _state=@"stopped";_message=@"Stopped · no audio streams open";_relay=new AudioRelay();_monitor=new MonitorMute();_fixtureMode=true;
    _destination=RelayTarget::usb;_volume=USBVolume::State{0.65f,false};
    [self buildWindow];[self refresh:nil];
    const auto gain=_relay->dsp.targetGain.load();
    if(!_usbVolume.enabled || _usbVolume.doubleValue!=65 || ![_usbVolume isContinuous])return 1;
    _usbVolume.doubleValue=42;[_usbVolume sendAction:_usbVolume.action to:_usbVolume.target];
    if([[self status][@"usbVolumePercent"] intValue]!=42 || gain!=_relay->dsp.targetGain.load())return 1;
    _volume->scalar=0.76f;[self refreshUSBVolume];if(_usbVolume.doubleValue!=76)return 1;
    _busy=true;[self updateControls];if(_usbVolume.enabled)return 1;
    _busy=false;_destination=RelayTarget::bluetooth;[self updateControls];if(_usbVolume.enabled)return 1;
    _destination=RelayTarget::usb;_volume->muted=true;[self updateControls];if(_usbVolume.enabled)return 1;
    _volume->muted=false;[self updateControls];
    for(NSControl *control in @[_gainSlider,_usbVolume,_inputMeter,_outputMeter,_startButton,
        _stopButton,_refreshButton,_destinationPopup,_loginCheckbox,_muteCheckbox,_accessButton,_loginSettings])
        if(!control.toolTip.length)return 1;
    // Exercise the real artwork without changing global motion settings or starting a relay. — GPT-6.3 Astra
    auto animated=[&](){
        for(CALayer *layer in _linkView.layer.sublayers)if(layer.animationKeys.count)return true;
        return false;
    };
    [_linkView showLink:RelayTheme::Link::sending];
    [_linkView applyVisibility:YES reduceMotion:NO];if(!animated())return 1;
    [_linkView applyVisibility:YES reduceMotion:YES];if(animated())return 1;
    [_linkView applyVisibility:NO reduceMotion:NO];if(animated())return 1;
    [_window.contentView layoutSubtreeIfNeeded];
    NSRect gainFrame=[_gainSlider convertRect:_gainSlider.bounds toView:_window.contentView];
    _accessButton.hidden=NO;_loginSettings.hidden=NO;
    [_window.contentView layoutSubtreeIfNeeded];
    if(!NSEqualRects(gainFrame,[_gainSlider convertRect:_gainSlider.bounds toView:_window.contentView]) ||
       NSMinY(_loginHelp.superview.frame)<0 || ![_window makeFirstResponder:_gainSlider])return 1;
    [self refreshLogin];
    [_startButton performClick:nil];
    if(![_state isEqualToString:@"error"] || _relay->isRunning.load())return 1;
    _gainSlider.doubleValue=RelayGain::maximumDB;[_gainSlider sendAction:_gainSlider.action to:_gainSlider.target];
    if(fabs(_relay->dsp.targetGain.load()-RelayGain::linear(RelayGain::maximumDB))>0.001)return 1;
    __block bool gainAccepted=false,gainRejected=false;
    [self handleCommand:@{@"command":@"gain",@"gainDB":@50} reply:^(NSDictionary *result){gainAccepted=[result[@"ok"] boolValue];}];
    [self handleCommand:@{@"command":@"gain",@"gainDB":@51} reply:^(NSDictionary *result){gainRejected=![result[@"ok"] boolValue];}];
    if(!gainAccepted || !gainRejected || _gainSlider.doubleValue!=RelayGain::maximumDB)return 1;
    if(![_gainSlider isKindOfClass:RelayGainSlider.class])return 1;
    NSEvent *reset=[NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:NSZeroPoint
        modifierFlags:0 timestamp:0 windowNumber:_window.windowNumber context:nil eventNumber:1 clickCount:2 pressure:1];
    [_gainSlider mouseDown:reset];
    if(_gainSlider.doubleValue!=RelayGain::initialDB ||
       fabs(_relay->dsp.targetGain.load()-RelayGain::initialLinear)>0.001 || _usbVolume.doubleValue!=76)return 1;
    _running=true;_fixtureAXState=1;
    __block bool denied=false,unavailable=false;
    [self setMonitorMute:true reply:^(NSDictionary *result){denied=![result[@"ok"] boolValue];}];
    if(!denied || !_running || _muteRequested)return 1;
    _fixtureAXState=2;[self setMonitorMute:true reply:^(NSDictionary *result){unavailable=![result[@"ok"] boolValue];}];
    if(!unavailable || !_running || _muteRequested)return 1;
    _fixtureAXState=0;[self updateControls];[self setMonitorMute:true reply:nil];
    if(!_muteRequested || !_running || _relay->isRunning.load())return 1;
    [_muteCheckbox performClick:nil];if(_muteRequested || !_running)return 1;
    _running=false;_state=@"stopped";_message=@"Stopped · no audio streams open";[self refresh:nil];
    [_window.contentView layoutSubtreeIfNeeded];
    NSBitmapImageRep *image=[_window.contentView bitmapImageRepForCachingDisplayInRect:_window.contentView.bounds];
    [_window.contentView cacheDisplayInRect:_window.contentView.bounds toBitmapImageRep:image];
    NSData *png=[image representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    bool saved=[png writeToFile:path atomically:YES];
    delete _relay;_relay=nullptr;delete _monitor;_monitor=nullptr;
    std::cout<<"PASS native USB slider and gain independence, gain reset, tooltips, Start failure, commands and mute safety. No audio streams opened\n";
    return saved?0:1;
}
// Closing Controls hides only its window; the menu bar and active relay remain available. — GPT-6.1 Sol
- (BOOL)windowShouldClose:(NSWindow*)sender {
    if(_fixtureMode)return YES;
    [sender orderOut:nil];return NO;
}
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication*)sender {(void)sender;return _fixtureMode;}
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication*)sender {
    (void)sender;if(_busy)return NSTerminateCancel;
    [_meterTimer invalidate];_meterTimer=nil;
    if(_running || _monitor->hasOwnedMute()) { _busy=true;dispatch_async(_audioQueue,^{self->_relay->stop();auto restore=self->_monitor->restore();if(!restore.empty())std::cerr<<restore<<"\n";dispatch_async(dispatch_get_main_queue(),^{[NSApp replyToApplicationShouldTerminate:YES];});});return NSTerminateLater;}
    return NSTerminateNow;
}
- (BOOL)applicationShouldHandleReopen:(NSApplication*)sender hasVisibleWindows:(BOOL)visible {(void)sender;(void)visible;[self showControls:nil];return YES;}
- (void)applicationWillTerminate:(NSNotification*)notification {(void)notification;if(_fixtureOwnsSettings)[_settings removePersistentDomainForName:_fixtureSettingsDomain];if(_deviceListListener) {
        auto property=address(kAudioHardwarePropertyDevices);AudioObjectRemovePropertyListenerBlock(kAudioObjectSystemObject,&property,audioNotificationQueue(),_deviceListListener);
        if(_watchedHeadset)for(auto selector:headsetProperties) {
            property=address(selector,selector==kAudioDevicePropertyStreamConfiguration?AudioObjectPropertyScope(kAudioDevicePropertyScopeOutput):AudioObjectPropertyScope(kAudioObjectPropertyScopeGlobal));
            AudioObjectRemovePropertyListenerBlock(_watchedHeadset,&property,audioNotificationQueue(),_deviceListListener);
        }
    }
    [self watchUSBVolume:0];
    if(_wakeCheck)[NSWorkspace.sharedWorkspace.notificationCenter removeObserver:_wakeCheck];
    if(_statusItem)[NSStatusBar.systemStatusBar removeStatusItem:_statusItem];_control->stop();delete _control;delete _relay;delete _monitor;}
@end

int main() {
    @autoreleasepool {
        NSArray<NSString*> *arguments=NSProcessInfo.processInfo.arguments;
        gFixture=[arguments containsObject:@"--ui-fixture"] || [arguments containsObject:@"--ui-preview"];
        if([arguments containsObject:@"--command"]) {
            NSUInteger index=[arguments indexOfObject:@"--command"];
            if(index+1>=arguments.count)return 64;
            NSString *command=arguments[index+1];
            NSNumber *gain=nil,*muteChoice=nil,*startMuteOverride=nil;bool dryRun=false,waitForDevices=false,includeRoutes=false;NSString *destination=nil;
            NSUInteger next=index+2;
            if([command isEqualToString:@"gain"]) {
                if(next>=arguments.count)return 64;
                const char *number=[arguments[next++] UTF8String];char *end=nullptr;double value=strtod(number,&end);
                if(!number[0] || !end || *end || !RelayGain::isValid(value)) {std::cerr<<"Gain must be a finite number from -24 to +50 dB\n";return 64;}gain=@(value);
                if(next<arguments.count && [arguments[next] isEqualToString:@"--dry-run"]) {dryRun=true;++next;}
            }else if([command isEqualToString:@"mute"]) {
                if(next>=arguments.count || (![@"on" isEqualToString:arguments[next]] && ![@"off" isEqualToString:arguments[next]]))return 64;
                muteChoice=@([arguments[next++] isEqualToString:@"on"]);
            }else if([command isEqualToString:@"destination"]) {
                if(next>=arguments.count)return 64;destination=arguments[next++];
            }else if([command isEqualToString:@"start"] || [command isEqualToString:@"verify"]) {
                while(next<arguments.count) {
                    NSString *flag=arguments[next++];
                    if([flag isEqualToString:@"--destination"] && !destination && next<arguments.count)destination=arguments[next++];
                    else if([command isEqualToString:@"start"] && !startMuteOverride && [flag isEqualToString:@"--mute-monitors"])startMuteOverride=@YES;
                    else if([command isEqualToString:@"start"] && !startMuteOverride && [flag isEqualToString:@"--no-mute-monitors"])startMuteOverride=@NO;
                    else if([command isEqualToString:@"verify"] && !includeRoutes && [flag isEqualToString:@"--current-routes"])includeRoutes=true;
                    else if([command isEqualToString:@"verify"] && !waitForDevices && [flag isEqualToString:@"--wait-for-devices"])waitForDevices=true;
                    else return 64;
                }
            }
            RelayTarget target=RelaySettings::destination(NSUserDefaults.standardUserDefaults);
            if(destination && !parseTarget(destination.UTF8String,target))return 64;
            if(next!=arguments.count) {std::cerr<<"Unexpected command arguments\n";return 64;}
            if([command isEqualToString:@"verify"]) {if(waitForDevices)awaitDeviceMetadata(target);auto result=verification(false,target);if(includeRoutes)result=withCurrentRoutes(result);NSData *data=[NSJSONSerialization dataWithJSONObject:result options:NSJSONWritingSortedKeys error:nil];std::cout.write((const char*)data.bytes,data.length);std::cout<<"\n";return [result[@"ok"] boolValue]?0:1;}
            return runControlCommand(command,startMuteOverride,gain,dryRun,muteChoice,destination);
        }
        [NSApplication sharedApplication];[NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        NSMenu *menu=[NSMenu new];NSMenuItem *appItem=[NSMenuItem new];[menu addItem:appItem];NSMenu *appMenu=[NSMenu new];[appMenu addItemWithTitle:@"Quit Scarlett to Headset Relay" action:@selector(terminate:) keyEquivalent:@"q"];appItem.submenu=appMenu;NSApp.mainMenu=menu;
        RelayApp *delegate=[RelayApp new];
        if([arguments containsObject:@"--ui-preview"]) {NSUInteger i=[arguments indexOfObject:@"--ui-preview"];if(i+1>=arguments.count)return 64;return [delegate writePreview:arguments[i+1]];}
        NSApp.delegate=delegate;[NSApp run];
    }
    return 0;
}
