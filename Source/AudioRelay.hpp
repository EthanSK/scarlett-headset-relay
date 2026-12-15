// Owns two explicitly selected AUHAL units; no stream exists after Stop. — GPT-6.1 Sol
#pragma once
#include "AudioDevices.hpp"
#include "RelayDSP.hpp"
#include "RelayStatus.hpp"
#include "InitialIOGate.hpp"
#include "RouteValidation.hpp"
#include <CoreAudio/HostTime.h>
#import <AudioToolbox/AudioToolbox.h>
#include <functional>

struct DeviceChangeEvent {
    AudioObjectID object=0;
    uint64_t generation=0;
    std::vector<AudioObjectPropertyAddress> properties;
};
class AudioRelay {
public:
    RelayDSP dsp;
    std::atomic<OSStatus> callbackError{0};
    std::atomic<bool> isRunning{false},deviceChanged{false};
    std::atomic<uint64_t> captureFrames{0},playbackFrames{0},startedAt{0},lastCaptureAt{0},lastPlaybackAt{0};
    std::atomic<double> startupReadyMs{0};
    std::atomic<uint64_t> longestInputGap{0};
    double ageSeconds(uint64_t time) const {auto now=AudioGetCurrentHostTime();return time && now>=time?AudioConvertHostTimeToNanos(now-time)/1e9:0;}
    double longestInputGapSeconds() const {return AudioConvertHostTimeToNanos(longestInputGap.load())/1e9;}
    OutputProgress captureProgress() const {return outputProgress(isRunning.load(),captureFrames.load(),ageSeconds(startedAt.load()),ageSeconds(lastCaptureAt.load()));}
    OutputProgress progress() const {return outputProgress(isRunning.load(),playbackFrames.load(),ageSeconds(startedAt.load()),ageSeconds(lastPlaybackAt.load()));}
    std::atomic<uint64_t> sessionGeneration{0};
    std::function<void(DeviceChangeEvent)> changeHandler;
    RelayDevices devices;
    void start(const RelayDevices& selection);
    void stop() noexcept;
    ~AudioRelay(){stop();}
private:
    InitialIOGate initialIO;
    AudioUnit captureUnit=nullptr,playbackUnit=nullptr;
    struct TwoBuffers {UInt32 count;AudioBuffer buffers[2];} captureBuffers{};
    static constexpr UInt32 maximumFrames=16384;
    std::array<float,maximumFrames> captureLeft{},captureRight{};
    struct Listener {AudioObjectID object;AudioObjectPropertyAddress property;};
    std::vector<Listener> listeners;
    static OSStatus captureCallback(void*,AudioUnitRenderActionFlags*,const AudioTimeStamp*,UInt32,UInt32,AudioBufferList*);
    static OSStatus playbackCallback(void*,AudioUnitRenderActionFlags*,const AudioTimeStamp*,UInt32,UInt32,AudioBufferList*);
    static OSStatus changeCallback(AudioObjectID,UInt32,const AudioObjectPropertyAddress[],void*);
    void addListener(AudioObjectID,AudioObjectPropertySelector,AudioObjectPropertyScope=kAudioObjectPropertyScopeGlobal);
};
