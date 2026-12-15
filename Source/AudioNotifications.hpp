// Keep HAL notifications out of AppKit and return before any listener mutation.
// A HAL notification may hold device teardown locks while it delivers a block.
#pragma once
#import <CoreAudio/CoreAudio.h>
#import <dispatch/dispatch.h>
#include <chrono>

template<typename Check>
bool waitForAudioReadiness(Check ready,dispatch_semaphore_t changed,std::chrono::nanoseconds timeout) {
    const auto deadline=std::chrono::steady_clock::now()+timeout;
    while(!ready()) {
        const auto left=std::chrono::duration_cast<std::chrono::nanoseconds>(deadline-std::chrono::steady_clock::now()).count();
        if(left<=0 || dispatch_semaphore_wait(changed,dispatch_time(DISPATCH_TIME_NOW,left))!=0)return ready();
    }
    return true;
}

inline dispatch_queue_t audioNotificationQueue() {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{queue=dispatch_queue_create("com.ethansk.ScarlettEPOSRelay.notifications",DISPATCH_QUEUE_SERIAL);});
    return queue;
}

inline AudioObjectPropertyListenerBlock deferredAudioNotification(dispatch_block_t work) {
    // Never query devices or add/remove listeners while HAL is invoking us.
    // Deferring to main from an independent queue breaks the HAL/main wait cycle.
    return ^(UInt32,const AudioObjectPropertyAddress*) {dispatch_async(dispatch_get_main_queue(),work);};
}
