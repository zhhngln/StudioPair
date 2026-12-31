#ifndef StudioPairDisplayVolume_h
#define StudioPairDisplayVolume_h

#include <CoreAudio/CoreAudio.h>
#include <algorithm>
#include <cmath>
#include <optional>
#include <unistd.h>
#include <vector>

namespace studiopair {

// Called on the management queue, never from an audio callback. A disappearing
// process or a short read defers the hardware write until the next check.
inline std::optional<std::vector<AudioObjectID>> objectList(AudioObjectID object,
                                                            AudioObjectPropertySelector selector,
                                                            AudioObjectPropertyScope scope) {
    AudioObjectPropertyAddress address = {selector, scope, kAudioObjectPropertyElementMain};
    UInt32 size = 0;
    if (AudioObjectGetPropertyDataSize(object, &address, 0, nullptr, &size) != noErr ||
        size % sizeof(AudioObjectID) != 0) return std::nullopt;
    std::vector<AudioObjectID> objects(size / sizeof(AudioObjectID));
    if (size && AudioObjectGetPropertyData(object, &address, 0, nullptr, &size, objects.data()) != noErr)
        return std::nullopt;
    if (size != objects.size() * sizeof(AudioObjectID)) return std::nullopt;
    return objects;
}

template<typename T>
inline bool readProperty(AudioObjectID object, AudioObjectPropertySelector selector, T &value,
                         AudioObjectPropertyScope scope = kAudioObjectPropertyScopeGlobal,
                         AudioObjectPropertyElement element = kAudioObjectPropertyElementMain) {
    AudioObjectPropertyAddress address = {selector, scope, element};
    UInt32 size = sizeof(value);
    return AudioObjectGetPropertyData(object, &address, 0, nullptr, &size, &value) == noErr && size == sizeof(value);
}

inline bool hasDirectPlayback(AudioObjectID device) {
    auto processes = objectList(kAudioObjectSystemObject, kAudioHardwarePropertyProcessObjectList,
                                kAudioObjectPropertyScopeGlobal);
    if (!processes) return true;
    for (auto process : *processes) {
        UInt32 playing = 0;
        pid_t pid = 0;
        if (!readProperty(process, kAudioProcessPropertyIsRunningOutput, playing)) return true;
        if (!playing) continue;
        if (!readProperty(process, kAudioProcessPropertyPID, pid)) return true;
        if (pid == getpid()) continue;
        auto outputs = objectList(process, kAudioProcessPropertyDevices, kAudioObjectPropertyScopeOutput);
        if (!outputs || outputs->empty() || std::find(outputs->begin(), outputs->end(), device) != outputs->end()) return true;
    }
    return false;
}

// The driver can attenuate to compensate for a busy display's current gain.
// Never amplify past unity or raise the hardware to make up a shortfall.
inline float waitingGain(float requestedDB, float actualDB) noexcept {
    return std::pow(10.0f, std::min(0.0f, requestedDB - actualDB) / 20.0f);
}

inline float currentDisplayDB(AudioObjectID device) {
    Float32 result = 0;
    if (readProperty(device, kAudioDevicePropertyVolumeDecibels, result, kAudioObjectPropertyScopeOutput) &&
        std::isfinite(result)) return std::min(0.0f, result);
    Float32 left = 0, right = 0;
    if (readProperty(device, kAudioDevicePropertyVolumeDecibels, left, kAudioObjectPropertyScopeOutput, 1) &&
        readProperty(device, kAudioDevicePropertyVolumeDecibels, right, kAudioObjectPropertyScopeOutput, 2) &&
        std::isfinite(left) && std::isfinite(right)) return std::min(0.0f, std::max(left, right));
    return 0;
}

inline void unmuteDisplay(AudioObjectID device) {
    for (UInt32 element : {0u, 1u, 2u}) {
        UInt32 muted = 0;
        if (!readProperty(device, kAudioDevicePropertyMute, muted, kAudioObjectPropertyScopeOutput, element)) continue;
        if (muted) {
            AudioObjectPropertyAddress address = {kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput, element};
            muted = 0;
            AudioObjectSetPropertyData(device, &address, 0, nullptr, sizeof(muted), &muted);
        }
        if (element == 0) break;
    }
}

} // namespace studiopair
#endif
