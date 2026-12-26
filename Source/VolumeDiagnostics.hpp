// Local development installs can opt into a three-hour receiver check. The
// installer creates the file once. Deleting it stops collection. — GPT-6.3 Astra
#pragma once
#import <Foundation/Foundation.h>
#include "Version.hpp"
#include "Control.hpp"

namespace VolumeDiagnostics {
inline bool active(NSDictionary *record,NSTimeInterval now) {
    if(![record isKindOfClass:NSDictionary.class] || ![record[@"build"] isEqual:@RELAY_BUILD] ||
       ![record[@"installed"] isKindOfClass:NSNumber.class])return false;
    const auto age=now-[record[@"installed"] doubleValue];
    return age>=0 && age<10800;
}
inline NSString *path(){return [controlDirectory() stringByAppendingPathComponent:@"usb-volume-check.json"];}
inline NSDictionary *current(){
    NSData *data=[NSData dataWithContentsOfFile:path()];
    if(!data)return nil;
    NSDictionary *record=[NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if(active(record,NSDate.date.timeIntervalSince1970))return record;
    [NSFileManager.defaultManager removeItemAtPath:path() error:nil];
    return nil;
}
inline void record(NSString *event,NSNumber *level){
    NSDictionary *previous=current();if(!previous)return;
    NSMutableDictionary *next=[previous mutableCopy];
    next[@"time"]=@(NSDate.date.timeIntervalSince1970);
    next[@"event"]=event;
    next[@"percent"]=level?:NSNull.null;
    next[@"count"]=@([previous[@"count"] integerValue]+1);
    // No create option: a cancelled check must stay cancelled.
    NSData *data=[NSJSONSerialization dataWithJSONObject:next options:0 error:nil];
    NSFileHandle *file=[NSFileHandle fileHandleForWritingAtPath:path()];
    if(data && [file truncateAtOffset:0 error:nil])[file writeData:data error:nil];
    [file closeFile];
}
}
