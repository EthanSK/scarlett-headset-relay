// Read only. Bind local builds to exact stereo outputs without publishing IDs.
#include "AudioDevices.hpp"
#include <iostream>
int main(int argc,const char** argv) { @autoreleasepool {
    if(argc!=2)return 64;
    try {
        NSMutableDictionary *profile=[@{@"usb":@"",@"bluetooth":@""} mutableCopy];
        for (const auto& d:audioDevices()) {
            if(!d.hasAliveStatus || !d.isAlive || d.outputs!=2 || d.inputs || d.uid.empty())continue;
            NSString *key=nil;
            if(d.name==targetName(RelayTarget::usb) && d.manufacturer=="DSEA A/S" && d.transport==kAudioDeviceTransportTypeUSB)key=@"usb";
            if(d.name==targetName(RelayTarget::bluetooth) && d.transport==kAudioDeviceTransportTypeBluetooth)key=@"bluetooth";
            if(!key)continue;
            if([profile[key] length])throw std::runtime_error("Connect just one headset of each kind.");
            profile[key]=[NSString stringWithUTF8String:d.uid.c_str()];
        }
        if(![profile[@"usb"] length] && ![profile[@"bluetooth"] length])
            throw std::runtime_error("Connect the EPOS BTD 900c or the EPOS IMPACT 500, then build again.");
        NSData *data=[NSJSONSerialization dataWithJSONObject:profile options:0 error:nil];
        if(![data writeToFile:[NSString stringWithUTF8String:argv[1]] options:NSDataWritingWithoutOverwriting error:nil])
            throw std::runtime_error("Could not save the local device profile.");
        std::cout<<"Saved local outputs in DeviceIDs.local.json. Keep this file private.\n";
        return 0;
    } catch (const std::exception& e) {std::cerr<<e.what()<<"\n";return 1;}
}}
