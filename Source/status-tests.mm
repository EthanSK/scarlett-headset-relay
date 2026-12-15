// Synthetic status/lifecycle regressions: no live device, permission or application calls. — GPT-6.1 Sol
#include "HeadsetAvailability.hpp"
#include "InitialIOGate.hpp"
#include "RelayStatus.hpp"
#include <cassert>
#include <iostream>
int main(){@autoreleasepool{
    DeviceInfo e;e.id=7;e.name=RelayDestination::name;e.uid=RelayDestination::uid;e.manufacturer="DSEA A/S";e.outputs=2;e.rate=48000;e.transport=kAudioDeviceTransportTypeBluetooth;e.hasAliveStatus=true;e.isAlive=true;
    assert(headsetAvailability({e}).available);
    assert(!headsetAvailability({}).available);
    auto dead=e;dead.isAlive=false;assert(headsetAvailability({dead}).state=="unavailable");
    auto unknown=e;unknown.hasAliveStatus=false;assert(headsetAvailability({unknown}).state=="unknown");
    auto mono=e;mono.outputs=1;assert(headsetAvailability({mono}).state=="incompatible");
    auto mic=e;mic.uid="dongle-input";mic.inputs=1;mic.outputs=0;assert(!headsetAvailability({mic}).available);
    assert(headsetAvailability({e,mic}).available);
    auto bluetooth=e;bluetooth.name="EPOS BTD 900c";bluetooth.uid="usb-output";bluetooth.transport=kAudioDeviceTransportTypeUSB;
    assert(!headsetAvailability({bluetooth}).available && headsetAvailability({bluetooth,e,mic}).device==e.id);
    auto other=e;other.uid="other-dongle";assert(!headsetAvailability({other}).available);
    auto wrongTransport=e;wrongTransport.transport=kAudioDeviceTransportTypeUSB;assert(!headsetAvailability({wrongTransport}).available);
    auto badRate=e;badRate.rate=16000;assert(headsetAvailability({badRate}).state=="incompatible");
    assert(headsetAvailability({e,e}).state=="ambiguous");
    auto reconnected=e;reconnected.id=99;assert(headsetAvailability({reconnected}).device==99);
    auto usb=e;usb.name=targetName(RelayTarget::usb);usb.uid=targetUID(RelayTarget::usb);usb.manufacturer="DSEA A/S";usb.transport=kAudioDeviceTransportTypeUSB;usb.rate=48000;
    assert(headsetAvailability({e,usb},RelayTarget::usb).device==usb.id);
    assert(!headsetAvailability({e},RelayTarget::usb).available);
    assert(!headsetAvailability({usb},RelayTarget::bluetooth).available);
    assert(outputProgress(false,100,20,1)==OutputProgress::stopped);
    assert(outputProgress(true,0,1,0)==OutputProgress::starting);
    assert(outputProgress(true,0,3,0)==OutputProgress::stalled);
    assert(outputProgress(true,1024,3,.01)==OutputProgress::active);
    assert(outputProgress(true,1024,8,3)==OutputProgress::stalled);
    InitialIOGate gate;gate.input();assert(!gate.wait(0));gate.output();assert(gate.wait(0));
    gate.input();gate.output();assert(!gate.wait(0));
    gate.reset();assert(!gate.wait(0));gate.output();assert(!gate.wait(0));gate.input();assert(gate.wait(0));
    gate.reset();assert(!gate.wait(.001));
    std::cout<<"PASS endpoint unavailable/dead/unknown/mono/input-only/ambiguous/reconnected; startup and stalled callback states; fresh two-sided Start acknowledgement with reset and timeout\n";
}}
