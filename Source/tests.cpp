// Synthetic DSP acceptance tests; no device, microphone or speaker is opened. — GPT-6.1 Sol
#include "RelayDSP.hpp"
#include "RelayStatus.hpp"
#include <cassert>
#include <iostream>
#include <limits>
#include <memory>
#include <thread>

static void testSilenceAndCeiling() {
    auto dsp=std::make_unique<RelayDSP>();dsp->targetGain=RelayGain::maximumLinear;dsp->reset(48000,44100);
    std::array<float,4096> left,right,outputLeft,outputRight;
    outputLeft.fill(7);outputRight.fill(7);dsp->render(outputLeft.data(),outputRight.data(),512);
    for(int i=0;i<512;++i)assert(outputLeft[i]==0 && outputRight[i]==0);
    left.fill(4);right.fill(-2);left[5]=std::numeric_limits<float>::infinity();left[6]=std::numeric_limits<float>::quiet_NaN();
    dsp->capture(left.data(),right.data(),4096);dsp->render(outputLeft.data(),outputRight.data(),2048);
    for(int i=0;i<2048;++i) {assert(std::isfinite(outputLeft[i])&&std::isfinite(outputRight[i]));assert(std::fabs(outputLeft[i])<=RelayDSP::ceiling && std::fabs(outputRight[i])<=RelayDSP::ceiling);}
    assert(dsp->invalidSamples==2);assert(dsp->outputPeak>0);assert(dsp->reductionDB>0);
    dsp->reset(48000,48000);assert(dsp->inputPeak==0 && dsp->outputPeak==0 && dsp->queuedFrames==0);
    std::cout<<"PASS silence, finite samples, stereo peak ceiling, reset\n";
}
static void testResamplingAndIsolation() {
    for(auto rates:{std::pair{48000.0,44100.0},std::pair{44100.0,48000.0},std::pair{48000.0,48000.0}}) {
        auto dsp=std::make_unique<RelayDSP>();dsp->targetGain=1;dsp->reset(rates.first,rates.second);
        std::array<float,512> left,right,outputLeft,outputRight;right.fill(0);
        double inputTime=0;int inputFrames=0,outputFrames=0;int signChanges=0;float last=0;
        // Feed 60 seconds in timestamp order, including a 100 ppm capture clock offset.
        for(int block=0;block<int(rates.second*60/512);++block) {
            while(inputTime<double(outputFrames)/rates.second+0.06) {
                for(int i=0;i<512;++i)left[i]=0.25f*std::sin(2*3.141592653589793*997*(inputFrames+i)/rates.first);
                dsp->capture(left.data(),right.data(),512);inputFrames+=512;inputTime=inputFrames/(rates.first*1.0001);
            }
            dsp->render(outputLeft.data(),outputRight.data(),512);outputFrames+=512;
            for(int i=0;i<512;++i) {assert(outputRight[i]==0);assert(std::isfinite(outputLeft[i]));if(last<0&&outputLeft[i]>=0)++signChanges;last=outputLeft[i];}
        }
        assert(dsp->overflows==0 && dsp->underruns==0);assert(dsp->queuedFrames<12000);
        assert(std::abs(signChanges-997*60)<250);
    }
    std::cout<<"PASS 60-second rate conversion in both directions, clock drift, stereo isolation\n";
}
static void testOverflowAndUnderflow() {
    auto dsp=std::make_unique<RelayDSP>();dsp->reset(48000,48000);
    std::array<float,4096> samples,out; samples.fill(.1f);
    for(int i=0;i<17;++i)dsp->capture(samples.data(),samples.data(),4096);
    assert(dsp->overflows>0);
    for(int i=0;i<32;++i)dsp->render(out.data(),samples.data(),4096);
    assert(dsp->underruns>0);
    dsp->capture(out.data(),out.data(),4096);dsp->render(samples.data(),out.data(),512);
    for(float value:out)assert(std::isfinite(value));
    std::cout<<"PASS full buffer, starvation, recovery\n";
}
static void testConcurrentCallbacks() {
    auto dsp=std::make_unique<RelayDSP>();dsp->reset(48000,44100);
    std::thread capture([&]{std::array<float,128> input;input.fill(.05f);for(int i=0;i<20000;++i)dsp->capture(input.data(),input.data(),128);});
    std::thread playback([&]{std::array<float,256> left,right;for(int i=0;i<10000;++i) {dsp->render(left.data(),right.data(),256);for(float sample:left)assert(std::isfinite(sample)&&std::fabs(sample)<=RelayDSP::ceiling);}});
    capture.join();playback.join();std::cout<<"PASS concurrent capture/playback callbacks\n";
}
static void testMaximumGainQuietSignal() {
    assert(RelayGain::isValid(50) && RelayGain::isValid(-24));
    assert(!RelayGain::isValid(50.01) && !RelayGain::isValid(-24.01) && !RelayGain::isValid(INFINITY) && !RelayGain::isValid(NAN));
    auto dsp=std::make_unique<RelayDSP>();dsp->targetGain=RelayGain::maximumLinear;dsp->reset(48000,48000);
    std::array<float,4096> input,left,right;input.fill(0.001f);
    dsp->capture(input.data(),input.data(),4096);
    for(int i=0;i<120;++i) {dsp->capture(input.data(),input.data(),512);dsp->render(left.data(),right.data(),512);}
    assert(dsp->outputPeak>0.30f && dsp->outputPeak<0.33f);
    input.fill(1.f);dsp->capture(input.data(),input.data(),4096);dsp->render(left.data(),right.data(),4096);
    for(float value:left)assert(std::fabs(value)<=RelayDSP::ceiling);
    std::cout<<"PASS +50 dB lifts -60 dBFS input about 50 dB; full-scale input stays limited; invalid gain rejected\n";
}
// Replay the two one-second input gaps and a long, valid pause without
// opening real audio devices. Found and fixed by GPT-6.3 Astra.
static void testLoopbackPauseAndResume() {
    auto dsp=std::make_unique<RelayDSP>();dsp->reset(48000,48000);
    std::array<float,512> audio{},left,right;
    for(int cycle=0;cycle<2;++cycle) {
        for(int i=0;i<1500;++i) {
            dsp->capture(audio.data(),audio.data(),512);
            dsp->render(left.data(),right.data(),512);
        }
        assert(dsp->inputPeak==0 && dsp->outputPeak==0 && dsp->underruns==uint64_t(cycle));
        assert(outputProgress(true,1500*512,16,.01)==OutputProgress::active);
        for(int i=0;i<94;++i)dsp->render(left.data(),right.data(),512);
        assert(dsp->underruns==uint64_t(cycle+1) && dsp->outputPeak==0);
        assert(outputProgress(true,1500*512,20,3)==OutputProgress::stalled);
        audio.fill(.01f);
        for(int i=0;i<12;++i) {
            dsp->capture(audio.data(),audio.data(),512);
            dsp->render(left.data(),right.data(),512);
        }
        assert(dsp->outputPeak>0 && !dsp->overflows);
        audio.fill(0);
    }
    std::cout<<"PASS valid silent frames, two capture gaps, automatic reprime and recovery\n";
}
int main() {testLoopbackPauseAndResume();testMaximumGainQuietSignal();testSilenceAndCeiling();testResamplingAndIsolation();testOverflowAndUnderflow();testConcurrentCallbacks();}
