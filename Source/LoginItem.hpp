// Native login-item registration, gated to the canonical app and explicit user preference. — GPT-6.1 Sol
#pragma once
#import <Foundation/Foundation.h>
#import <ServiceManagement/ServiceManagement.h>
inline bool isCanonicalRelayBundle() {
    NSString *expected=NSBundle.mainBundle.infoDictionary[@"RelayCanonicalPath"];
    return expected && [NSBundle.mainBundle.bundleURL.path.stringByStandardizingPath isEqualToString:expected.stringByStandardizingPath];
}
inline NSDictionary *loginItemState() {
    if(!isCanonicalRelayBundle())return @{@"enabled":@NO,@"state":@"staged",@"message":@"Launch at Login is pending installation of this update"};
    switch(SMAppService.mainAppService.status) {
        case SMAppServiceStatusEnabled:return @{@"enabled":@YES,@"state":@"enabled",@"message":@"Login opens this app stopped"};
        case SMAppServiceStatusRequiresApproval:return @{@"enabled":@NO,@"state":@"requires_approval",@"message":@"Allow this app in System Settings → Login Items"};
        case SMAppServiceStatusNotRegistered:return @{@"enabled":@NO,@"state":@"disabled",@"message":@"Login opens this app stopped"};
        case SMAppServiceStatusNotFound:return @{@"enabled":@NO,@"state":@"unavailable",@"message":@"Login registration is unavailable for this app"};
    }
    return @{@"enabled":@NO,@"state":@"unknown",@"message":@"Login status is unknown"};
}
inline NSString *setLoginItem(bool enabled) {
    if(!isCanonicalRelayBundle())return @"Open the installed update to change Launch at Login";
    const auto status=SMAppService.mainAppService.status;
    if((enabled && status==SMAppServiceStatusEnabled) || (!enabled && status==SMAppServiceStatusNotRegistered)) {
        [NSUserDefaults.standardUserDefaults setBool:enabled forKey:@"LaunchAtLoginDesired"];return nil;
    }
    NSError *error=nil;
    BOOL ok=enabled?[SMAppService.mainAppService registerAndReturnError:&error]:[SMAppService.mainAppService unregisterAndReturnError:&error];
    if(!ok)return error.localizedDescription?:@"Login registration failed";
    [NSUserDefaults.standardUserDefaults setBool:enabled forKey:@"LaunchAtLoginDesired"];
    return nil;
}
