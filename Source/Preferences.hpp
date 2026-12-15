// User choices persist independently of the current audio/mute session. — GPT-6.1 Sol
#pragma once
#import <Foundation/Foundation.h>
#include "Gain.hpp"
#include "Destination.hpp"
namespace RelaySettings {
inline NSString *const gainKey=@"RelayGainDB";
inline NSString *const muteKey=@"MuteMonitorsPreferred";
inline RelayTarget destination(NSUserDefaults *defaults) {return [[defaults stringForKey:@"HeadsetDestination"] isEqualToString:@"usb"]?RelayTarget::usb:RelayTarget::bluetooth;}
inline void saveDestination(NSUserDefaults *defaults,RelayTarget target) {[defaults setObject:[NSString stringWithUTF8String:targetKey(target)] forKey:@"HeadsetDestination"];}
inline NSString *gainKeyFor(RelayTarget target) {return target==RelayTarget::usb?@"BTD900cRelayGainDB":gainKey;}
inline double gain(NSUserDefaults *defaults,RelayTarget target=RelayTarget::bluetooth) {
    id value=[defaults objectForKey:gainKeyFor(target)];
    if(![value isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)value)==CFBooleanGetTypeID() || !RelayGain::isValid([value doubleValue]))return RelayGain::initialDB;
    return [value doubleValue];
}
inline bool mute(NSUserDefaults *defaults) {
    id value=[defaults objectForKey:muteKey];
    return [value isKindOfClass:NSNumber.class] && [value boolValue];
}
inline void saveGain(NSUserDefaults *defaults,double gainDB,RelayTarget target=RelayTarget::bluetooth) {if(RelayGain::isValid(gainDB))[defaults setDouble:gainDB forKey:gainKeyFor(target)];}
inline void saveMute(NSUserDefaults *defaults,bool enabled) {[defaults setBool:enabled forKey:muteKey];}
}
