import StudioPairCore
import CoreAudio
import Foundation

enum ProcessAudioPlayback {
    static func processObjects() -> [AudioObjectID] {
        objectIDs(on: CoreAudioClient.system, selector: kAudioHardwarePropertyProcessObjectList)
    }

    static func activeOutputs() -> [RouterConnectionHandoff.Playback] {
        snapshot(requireComplete: false) ?? []
    }

    /// A disappearing process can make a scan incomplete. It is safe to omit
    /// it from the app list, but unsafe to infer that a display is idle.
    static func busyDisplays(_ targets: Set<String>, host: Int32?) -> Set<String>? {
        guard let playback = snapshot(requireComplete: true) else { return nil }
        return PlaybackPolicy.busyDisplays(targets, playback: playback, host: host)
    }

    private static func snapshot(requireComplete: Bool) -> [RouterConnectionHandoff.Playback]? {
        guard let processes = readIDs(on: CoreAudioClient.system, selector: kAudioHardwarePropertyProcessObjectList)
        else { return nil }
        let owner = ProcessInfo.processInfo.processIdentifier
        var result: [RouterConnectionHandoff.Playback] = []
        for process in processes {
            guard let playing: UInt32 = CoreAudioProperty.read(from: process, selector: kAudioProcessPropertyIsRunningOutput)
            else {
                if requireComplete { return nil }
                continue
            }
            guard playing != 0 else { continue }
            guard let pid: Int32 = CoreAudioProperty.read(from: process, selector: kAudioProcessPropertyPID), pid > 0,
                  let devices = readIDs(on: process, selector: kAudioProcessPropertyDevices,
                                        scope: kAudioObjectPropertyScopeOutput) else {
                if requireComplete { return nil }
                continue
            }
            guard pid != owner else { continue }
            let uids = devices.compactMap { string(on: $0, selector: kAudioDevicePropertyDeviceUID) }
            guard !uids.isEmpty, uids.count == devices.count else {
                if requireComplete { return nil }
                continue
            }
            let bundle = requireComplete ? nil : string(on: process, selector: kAudioProcessPropertyBundleID)
            result.append(.init(processID: pid, outputUIDs: Set(uids), bundleID: bundle))
        }
        return result
    }

    static func string(on object: AudioObjectID, selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    static func objectIDs(on object: AudioObjectID, selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        readIDs(on: object, selector: selector) ?? []
    }

    private static func readIDs(
        on object: AudioObjectID, selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> [AudioObjectID]? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let stride = UInt32(MemoryLayout<AudioObjectID>.stride)
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr,
              size.isMultiple(of: stride) else { return nil }
        guard size > 0 else { return [] }
        let expected = size
        var values = [AudioObjectID](repeating: 0, count: Int(size / stride))
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &values) == noErr,
              size == expected else { return nil }
        return values
    }
}
