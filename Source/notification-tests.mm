// Reproduce HAL's held teardown lock, notification delivery, listener removal
// and simultaneous real control-socket requests without touching audio devices.
#include "AudioNotifications.hpp"
#include "Control.hpp"
#include <atomic>
#include <mutex>
#include <iostream>

int main() {@autoreleasepool {
    struct State {ControlServer server;std::mutex lock;std::atomic<int> refreshed{0};std::atomic<bool> replied{false};} state;
    auto *test=&state;
    auto changed=dispatch_semaphore_create(0);
    std::atomic<bool> ready{false};auto *readyPointer=&ready;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,10*NSEC_PER_MSEC),dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{*readyPointer=true;dispatch_semaphore_signal(changed);});
    if(!waitForAudioReadiness([&]{return ready.load();},changed,std::chrono::seconds(1)))return 2;
    if(waitForAudioReadiness([]{return false;},changed,std::chrono::milliseconds(5)))return 3;
    if(!test->server.start(^(NSDictionary *request,CommandReply reply){
        reply(@{@"ok":@YES,@"state":request[@"command"],@"running":@NO});
    }))return 1;
    auto listener=deferredAudioNotification(^{
        // Core Audio listener removal waits for its device-teardown lock.
        std::lock_guard<std::mutex> lock(test->lock);++test->refreshed;
    });
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        for(int count=0;count<100;++count) {
            std::lock_guard<std::mutex> lock(test->lock);
            dispatch_sync(audioNotificationQueue(),^{AudioObjectPropertyAddress property{};listener(1,&property);});
        }
        auto result=sendControlRequest(@{@"command":@"status"});
        test->replied=result && [result[@"ok"] boolValue] && [result[@"state"] isEqualToString:@"status"];
        dispatch_async(dispatch_get_main_queue(),^{
            if(test->refreshed!=100 || !test->replied){std::cerr<<"notification or socket progress failed\n";exit(1);}
            test->server.stop();
            std::cout<<"PASS 100 held-HAL-lock notifications, listener mutation and real status IPC complete without deadlock\n";
            exit(0);
        });
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC),dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        std::cerr<<"notification/IPC deadlock watchdog expired\n";exit(1);
    });
    CFRunLoopRun();return 1;
}}
