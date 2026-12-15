// Dependency-validation regression tests; never change a live audio route. — GPT-6.1 Sol
#include "USBConnection.hpp"
#include <cassert>
#include <iostream>
int main(){@autoreleasepool{
    DeviceInfo source;source.id=10;source.uid="Scarlett";source.inputs=20;source.outputs=8;source.rate=48000;source.hasAliveStatus=true;source.isAlive=true;source.inputNames.resize(20);source.inputNames[10]="Loop 1";source.inputNames[11]="Loop 2";
    DeviceInfo destination;destination.id=20;destination.name=RelayDestination::name;destination.uid=RelayDestination::uid;destination.manufacturer="DSEA A/S";destination.transport=kAudioDeviceTransportTypeBluetooth;destination.outputs=2;destination.rate=48000;destination.hasAliveStatus=true;destination.isAlive=true;
    source.name="Scarlett 18i8 USB";source.manufacturer="Focusrite";source.transport=kAudioDeviceTransportTypeUSB;
    DeviceInfo solo=source;solo.id=11;solo.uid="Other";solo.name="Scarlett Solo USB";solo.inputs=2;solo.outputs=2;
    assert(hasMatchingMonitorSource({source},source));
    assert(hasMatchingMonitorSource({solo,source},source));
    assert(!hasMatchingMonitorSource({source,solo},solo));
    DeviceInfo unexpected=solo;unexpected.outputs=8;
    assert(!hasMatchingMonitorSource({source,unexpected},source));
    unexpected=solo;unexpected.name="Other Focusrite";
    assert(!hasMatchingMonitorSource({source,unexpected},source));
    unexpected=source;unexpected.uid="Other";unexpected.id=12;
    bool ambiguous=false;
    try{hasMatchingMonitorSource({source,unexpected},source);}catch(const std::runtime_error&){ambiguous=true;}
    assert(ambiguous && !hasMatchingMonitorSource({unexpected},source));
    assert(findRelayDevices({source,destination}).destination.uid==RelayDestination::uid);
    auto bluetooth=destination;bluetooth.id=99;bluetooth.name="EPOS BTD 900c";bluetooth.uid="usb-output";bluetooth.transport=kAudioDeviceTransportTypeUSB;
    assert(findRelayDevices({source,bluetooth,destination}).destination.id==destination.id);
    bool refused=false;try{findRelayDevices({source,bluetooth});}catch(...){refused=true;}assert(refused);
    DeviceInfo usb=destination;usb.id=25;usb.name=targetName(RelayTarget::usb);usb.uid=targetUID(RelayTarget::usb);usb.manufacturer="DSEA A/S";usb.transport=kAudioDeviceTransportTypeUSB;usb.rate=48000;
    assert(findRelayDevices({source,destination,usb},RelayTarget::usb).destination.uid==usb.uid);
    assert(findRelayDevices({source,destination,usb},RelayTarget::bluetooth).destination.uid==destination.uid);
    assert(revalidateRelaySelection({source,usb},{source,destination,usb}).destination.uid==usb.uid);
    assert(requiredRouteIssue({source,usb},{source,usb,destination},source.id).empty());
    // USB and direct Bluetooth coexist on this Mac. Protect both devices'
    // mic and media owners on live transitions. Found and fixed by GPT-6.3 Astra.
    using namespace USBConnection;
    auto directMic=destination;directMic.id=21;directMic.uid="02-00-00-00-00-aa:input";directMic.inputs=1;directMic.outputs=0;
    std::vector<DeviceInfo> both{source,usb,destination,directMic};
    auto live=both;
    std::array<AudioDeviceID,3> selected={31,10,32};
    AudioDeviceID active=0;
    int attempts=0;
    bool success=true;
    auto checkLinks=[&](RelayTarget target=RelayTarget::usb,Mode mode=Mode::usbStarted) {
        return separate({source,target==RelayTarget::usb?usb:destination},live,[&]{return selected;},
            [&](AudioDeviceID id){return id==active;},mode,[&](const std::string& address){
                assert(address=="02-00-00-00-00-AA");++attempts;return success;
            });
    };
    assert(checkLinks(RelayTarget::bluetooth)==Result::notApplicable);
    assert(checkLinks(RelayTarget::usb,Mode::preview)==Result::wouldRelease);
    live={source,usb};assert(checkLinks()==Result::alreadySeparate);
    live=both;live.pop_back();assert(checkLinks()==Result::unknown);
    live=both;live.push_back(destination);assert(checkLinks()==Result::unknown);
    live=both;live[3].hasAliveStatus=false;assert(checkLinks()==Result::unknown);
    live=both;live[2].transport=kAudioDeviceTransportTypeUSB;assert(checkLinks()==Result::unknown);
    live=both;live[1].isAlive=false;assert(checkLinks()==Result::unknown);
    live=both;
    for(auto id:{directMic.id,destination.id}){
        active=id;assert(checkLinks()==Result::protectedRoute);active=0;
        for(auto& route:selected){
            auto old=route;route=id;
            assert(checkLinks()!=Result::released);
            route=0;assert(checkLinks()==Result::unknown);route=old;
        }
    }
    assert(!attempts);
    assert(checkLinks()==Result::released && attempts==1);
    success=false;assert(checkLinks()==Result::failed && attempts==2);
    std::cout<<"PASS exact idle EPOS release on USB, no retry, dry run, direct selection, active mic/output/alerts, missing and ambiguous endpoints\n";
    auto badUSB=usb;badUSB.rate=44100;refused=false;try{findRelayDevices({source,destination,badUSB},RelayTarget::usb);}catch(...){refused=true;}assert(refused);
    refused=false;try{findRelayDevices({source,destination},RelayTarget::usb);}catch(...){refused=true;}assert(refused);
    RelayDevices bound{source,destination};std::vector<DeviceInfo> current{source,destination};
    assert(requiredRouteIssue(bound,current,10).empty());
    DeviceInfo continuity;continuity.id=30;continuity.uid="Continuity microphone";continuity.inputs=1;current.push_back(continuity);
    assert(requiredRouteIssue(bound,current,10).empty());
    current.pop_back();assert(requiredRouteIssue(bound,current,10).empty());
    DeviceInfo duplicate=destination;duplicate.id=99;duplicate.uid="another headset";current.push_back(duplicate);
    assert(requiredRouteIssue(bound,current,10).empty());current.pop_back();
    assert(!requiredRouteIssue(bound,current,20).empty());
    current[0].isAlive=false;assert(!requiredRouteIssue(bound,current,10).empty());current[0]=source;
    current[1].isAlive=false;assert(!requiredRouteIssue(bound,current,10).empty());current[1]=destination;
    current[0].rate=44100;assert(!requiredRouteIssue(bound,current,10).empty());current[0]=source;
    current[1].rate=44100;assert(!requiredRouteIssue(bound,current,10).empty());current[1]=destination;
    current[0].inputNames[10]="different input";assert(!requiredRouteIssue(bound,current,10).empty());current[0]=source;
    current[1].outputs=1;assert(!requiredRouteIssue(bound,current,10).empty());current[1]=destination;
    current[1].id=40;assert(!requiredRouteIssue(bound,current,10).empty());current[1]=destination;
    current[1].uid="replacement endpoint";assert(!requiredRouteIssue(bound,current,10).empty());current[1]=destination;
    current[1].hasAliveStatus=false;assert(!requiredRouteIssue(bound,current,10).empty());current[1]=destination;
    current.pop_back();assert(!requiredRouteIssue(bound,current,10).empty());
    std::cout<<"PASS unrelated Continuity add/remove and other headset ignored; required default output, identity, alive, rate and layout changes rejected\n";
}}
