// Processes transient stereo audio for the native relay; shared by the app and fixture tests. — GPT-6.1 Sol
#pragma once
#include "Gain.hpp"
#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstdint>

struct StereoFrame { float left=0, right=0; };

// One capture producer and one playback consumer; neither audio callback locks or allocates. — GPT-6.1 Sol
class RelayDSP {
public:
    static constexpr uint64_t capacity=65536;
    static constexpr float ceiling=0.794328235f; // -2 dBFS peak ceiling, not a physical hearing-safety guarantee.
    std::atomic<float> targetGain{RelayGain::initialLinear}; // Ethan's "louder around my neck" mode starts at -12 dB.
    std::atomic<float> inputPeak{0}, outputPeak{0}, reductionDB{0};
    std::atomic<uint64_t> underruns{0}, overflows{0}, invalidSamples{0};
    std::atomic<uint32_t> queuedFrames{0};

    void reset(double inputRate, double outputRate) {
        readIndex.store(0); writeIndex.store(0); fraction=0; primed=false;
        nominalRatio=inputRate/outputRate; targetFrames=std::max(1024.0,inputRate*0.04);
        currentGain=targetGain.load(); limiterGain=0; // Fade in from silence each Start/re-prime.
        releaseCoefficient=std::exp(-1.0/(outputRate*0.08));
        gainCoefficient=std::exp(-1.0/(outputRate*0.02));
        inputPeak=0; outputPeak=0; reductionDB=0; underruns=0; overflows=0; invalidSamples=0; queuedFrames=0;
        frames.fill({});
    }
    void capture(const float *left, const float *right, uint32_t count) noexcept {
        const auto write=writeIndex.load(std::memory_order_relaxed);
        const auto read=readIndex.load(std::memory_order_acquire);
        if (count>capacity-(write-read)) {overflows.fetch_add(1,std::memory_order_relaxed);return;}
        float peak=0;
        for(uint32_t i=0;i<count;++i) {
            float l=clean(left[i]), r=clean(right[i]);
            frames[(write+i)&(capacity-1)]={l,r};peak=std::max({peak,std::fabs(l),std::fabs(r)});
        }
        inputPeak.store(peak,std::memory_order_relaxed);
        writeIndex.store(write+count,std::memory_order_release);
    }
    void render(float *left,float *right,uint32_t count) noexcept {
        std::fill_n(left,count,0.f);std::fill_n(right,count,0.f);
        auto read=readIndex.load(std::memory_order_relaxed);
        const auto write=writeIndex.load(std::memory_order_acquire);
        auto available=write-read;
        if(!primed) {
            if(available<static_cast<uint64_t>(targetFrames)+2) {queuedFrames=uint32_t(available);outputPeak=0;return;}
            // Drop old queued audio after a stall; bound latency instead of replaying a backlog.
            if(available>targetFrames*2) {read=write-static_cast<uint64_t>(targetFrames);available=write-read;}
            primed=true;fraction=0;limiterGain=0;
        }
        // Independent hardware clocks drift. A small, bounded ratio correction holds the queue near 40 ms.
        const double error=(double(available)-targetFrames)/targetFrames;
        const double ratio=nominalRatio*(1.0+std::clamp(error*0.001,-0.005,0.005));
        float peak=0, lowestGain=1;
        const float target=targetGain.load(std::memory_order_relaxed);
        const float requestedGain=std::isfinite(target)?std::clamp(target,0.f,RelayGain::maximumLinear):RelayGain::initialLinear;
        bool starved=false;
        for(uint32_t i=0;i<count;++i) {
            if(write-read<2) {starved=true;break;}
            const auto a=frames[read&(capacity-1)],b=frames[(read+1)&(capacity-1)];
            const float l=a.left+(b.left-a.left)*float(fraction), r=a.right+(b.right-a.right)*float(fraction);
            currentGain=requestedGain+(currentGain-requestedGain)*gainCoefficient;
            const float amplifiedPeak=std::max(std::fabs(l),std::fabs(r))*currentGain;
            const float needed=amplifiedPeak>ceiling?ceiling/amplifiedPeak:1.f;
            limiterGain=needed<limiterGain?needed:float(needed+(limiterGain-needed)*releaseCoefficient);
            lowestGain=std::min(lowestGain,limiterGain);
            left[i]=std::clamp(l*currentGain*limiterGain,-ceiling,ceiling);
            right[i]=std::clamp(r*currentGain*limiterGain,-ceiling,ceiling);
            peak=std::max({peak,std::fabs(left[i]),std::fabs(right[i])});
            fraction+=ratio;const auto advance=static_cast<uint64_t>(fraction);
            read+=std::min(advance,write-read);fraction-=advance;
        }
        if(starved) {underruns.fetch_add(1,std::memory_order_relaxed);primed=false;fraction=0;limiterGain=0;}
        readIndex.store(read,std::memory_order_release);
        queuedFrames.store(uint32_t(write-read),std::memory_order_relaxed);
        outputPeak.store(peak,std::memory_order_relaxed);
        reductionDB.store(-20.f*std::log10(std::max(lowestGain,0.000001f)),std::memory_order_relaxed);
    }
private:
    float clean(float sample) noexcept {
        if(!std::isfinite(sample)) {invalidSamples.fetch_add(1,std::memory_order_relaxed);return 0;}
        return std::clamp(sample,-32.f,32.f);
    }
    std::array<StereoFrame,capacity> frames{};
    alignas(64) std::atomic<uint64_t> readIndex{0};
    alignas(64) std::atomic<uint64_t> writeIndex{0};
    double fraction=0,nominalRatio=1,targetFrames=1920;
    double releaseCoefficient=0,gainCoefficient=0;
    float currentGain=RelayGain::initialLinear,limiterGain=0;
    bool primed=false;
};
