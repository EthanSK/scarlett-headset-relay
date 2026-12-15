// Native preference round-trips in a test-only domain; no app/audio permissions. — GPT-6.1 Sol
#include "Preferences.hpp"
#include <cassert>
#include <iostream>
int main(int argc,const char **argv){@autoreleasepool{
    assert(argc==3);NSString *suite=[NSString stringWithUTF8String:argv[2]];
    assert([suite hasPrefix:@"com.ethansk.ScarlettEPOSRelay.fixture."]);
    NSUserDefaults *settings=[[NSUserDefaults alloc] initWithSuiteName:suite];std::string operation=argv[1];
    if(operation=="write") {
        [settings removePersistentDomainForName:suite];assert(RelaySettings::gain(settings)==-12 && !RelaySettings::mute(settings));
        [settings setDouble:8.2753125 forKey:@"BTD900cRelayGainDB"];
        assert(RelaySettings::gain(settings)==-12);
        assert(RelaySettings::destination(settings)==RelayTarget::bluetooth);RelaySettings::saveDestination(settings,RelayTarget::usb);
        assert(RelaySettings::gain(settings,RelayTarget::usb)==8.2753125);
        [settings setDouble:3.6588125 forKey:@"RelayGainDB"];
        assert(RelaySettings::gain(settings)==3.6588125);
        RelaySettings::saveGain(settings,6.25);
        assert([settings doubleForKey:@"BTD900cRelayGainDB"]==8.2753125);RelaySettings::saveMute(settings,true);
        RelaySettings::saveGain(settings,INFINITY);assert(RelaySettings::gain(settings)==6.25);
    } else if(operation=="read"){assert(RelaySettings::destination(settings)==RelayTarget::usb);assert(RelaySettings::gain(settings)==6.25 && RelaySettings::mute(settings));}
    else if(operation=="off")RelaySettings::saveMute(settings,false);
    else if(operation=="read-off")assert(RelaySettings::gain(settings)==6.25 && !RelaySettings::mute(settings));
    else if(operation=="invalid") {
        [settings setBool:YES forKey:RelaySettings::gainKey];assert(RelaySettings::gain(settings)==-12);
        [settings setDouble:51 forKey:RelaySettings::gainKey];assert(RelaySettings::gain(settings)==-12);
        [settings setObject:@"invalid" forKey:RelaySettings::muteKey];assert(!RelaySettings::mute(settings));
        [settings removePersistentDomainForName:suite];
    } else return 64;
    std::cout<<"PASS preferences "<<operation<<"\n";
}}
