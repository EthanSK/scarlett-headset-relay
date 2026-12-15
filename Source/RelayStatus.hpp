// Distinguishes macOS device availability and callback delivery from physical audibility. — GPT-6.1 Sol
#pragma once
#include <cstdint>
enum class OutputProgress { stopped, starting, active, stalled };
inline OutputProgress outputProgress(bool running,uint64_t frames,double secondsSinceStart,double secondsSinceCallback) {
    if(!running)return OutputProgress::stopped;
    if(secondsSinceStart<2 && !frames)return OutputProgress::starting;
    if(!frames || secondsSinceCallback>2)return OutputProgress::stalled;
    return OutputProgress::active;
}
