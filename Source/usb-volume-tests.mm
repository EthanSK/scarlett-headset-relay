// No devices opened. Exercise the same guarded volume action as the native control. — GPT-6.3 Astra
#include "USBVolume.hpp"
#include "VolumeDiagnostics.hpp"
#include <cassert>
#include <iostream>
struct Receiver {
    int writes=0;
    bool online=true,fail=false;
    USBVolume::State level{0.73f,false};
    std::optional<USBVolume::State> read(AudioDeviceID id) {
        assert(id==77);
        if(!online)throw std::runtime_error("disconnected");
        return level;
    }
    bool write(AudioDeviceID id,float amount) {
        assert(id==77);
        ++writes;if(fail)return false;
        level.scalar=amount;
        return true;
    }
};
static NSString *fixtureDirectory;
NSString *controlDirectory(){return fixtureDirectory;}
int main(){@autoreleasepool{
    NSDictionary *record=@{@"build":@RELAY_BUILD,@"installed":@100};
    assert(VolumeDiagnostics::active(record,10899) && !VolumeDiagnostics::active(record,10900));
    assert(!VolumeDiagnostics::active(record,99) && !VolumeDiagnostics::active(nil,101));
    assert(!VolumeDiagnostics::active(@{@"build":@"other",@"installed":@100},101));

    fixtureDirectory=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    auto files=NSFileManager.defaultManager;
    assert([files createDirectoryAtPath:fixtureDirectory withIntermediateDirectories:NO attributes:nil error:nil]);
    NSString *path=VolumeDiagnostics::path();
    auto create=[&](NSTimeInterval age){
        NSDictionary *obj=@{@"installed":@(NSDate.date.timeIntervalSince1970-age),@"build":@RELAY_BUILD};
        return [[NSJSONSerialization dataWithJSONObject:obj options:0 error:nil] writeToFile:path atomically:YES];
    };
    assert(create(1));
    VolumeDiagnostics::record(@"launch",@65);
    auto first=VolumeDiagnostics::current();
    VolumeDiagnostics::record(@"submitted",@27);
    auto next=VolumeDiagnostics::current();
    assert([first[@"installed"] isEqual:next[@"installed"]] && [next[@"count"] intValue]==2);
    assert(create(10801) && !VolumeDiagnostics::current() && ![files fileExistsAtPath:path]);
    VolumeDiagnostics::record(@"submitted",@46);
    assert(![files fileExistsAtPath:path]);
    assert([files removeItemAtPath:fixtureDirectory error:nil]);
    using namespace USBVolume;
    Receiver receiver;
    const auto usb=RelayTarget::usb;
    HeadsetAvailability endpoint{true,77,"available",""};
    assert(read(receiver,usb,endpoint)->percent()==73);
    assert(!read(receiver,RelayTarget::bluetooth,endpoint));
    auto change=[&](double v){return set(receiver,usb,endpoint,77,false,v);};
    assert(!change(-1) && !change(101) && !change(NAN) && !change(INFINITY));
    assert(!set(receiver,RelayTarget::bluetooth,endpoint,77,false,80));
    assert(!set(receiver,usb,endpoint,77,true,80));
    assert(!set(receiver,usb,endpoint,75,false,80));
    endpoint.available=false;assert(!change(80));endpoint.available=true;
    receiver.level.muted=true;assert(!change(80));receiver.level.muted=false;
    receiver.online=false;assert(!change(80));receiver.online=true;
    receiver.level.scalar=NAN;assert(!change(80));receiver.level.scalar=0.73f;
    assert(change(73) && !receiver.writes);
    for(int v:{0,22,50,100}){assert(change(v));assert(read(receiver,usb,endpoint)->percent()==v);}
    receiver.fail=true;assert(!change(73) && read(receiver,usb,endpoint)->percent()==100);
    receiver.level.scalar=0.25f;assert(read(receiver,usb,endpoint)->percent()==25 && receiver.writes==5);
    std::cout<<"PASS USB volume bounds, destination, mute, busy, disconnect, external changes and failed write\n";
}}
