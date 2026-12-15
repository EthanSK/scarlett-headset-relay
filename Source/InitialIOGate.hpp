// A Start receipt waits for fresh input and output callbacks, never for guessed Bluetooth audibility. — GPT-6.1 Sol
#pragma once
#include <atomic>
#include <dispatch/dispatch.h>
class InitialIOGate {
public:
    void reset(){seen.store(0);ready=dispatch_semaphore_create(0);}
    void input() noexcept {mark(1);}
    void output() noexcept {mark(2);}
    bool wait(double seconds) {return dispatch_semaphore_wait(ready,dispatch_time(DISPATCH_TIME_NOW,int64_t(seconds*NSEC_PER_SEC)))==0;}
private:
    std::atomic<unsigned> seen{0};
    dispatch_semaphore_t ready=dispatch_semaphore_create(0);
    void mark(unsigned bit) noexcept {if(seen.load(std::memory_order_relaxed)==3)return;const auto previous=seen.fetch_or(bit,std::memory_order_acq_rel);if(previous!=3 && (previous|bit)==3)dispatch_semaphore_signal(ready);}
};
