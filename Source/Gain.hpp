// One gain range for native controls, command validation and DSP protection. — GPT-6.1 Sol
#pragma once
#include <cmath>
struct RelayGain {
    static constexpr double minimumDB=-24,maximumDB=50,initialDB=-12;
    static constexpr float maximumLinear=316.227766017f,initialLinear=0.2511886432f;
    static bool isValid(double decibels) noexcept {return std::isfinite(decibels) && decibels>=minimumDB && decibels<=maximumDB;}
    static float linear(double decibels) noexcept {return std::pow(10.f,float(decibels)/20.f);}
};
