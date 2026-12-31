import CoreAudio
import Foundation
import StudioPairCore

/// The box stays addressable while the stereo device is hidden. All mutations
/// are serialized on the main actor and use a fresh UID lookup after restarts.
@MainActor
final class RouterAudioDriverManager {
    enum Failure: Error { case configuration, output, volume }

    private struct Controls: Equatable {
        let left: AudioObjectID
        let right: AudioObjectID
        let mute: AudioObjectID
    }

    private var statusObserver: CoreAudioPropertyObserver?
    private var controlObservers: [CoreAudioPropertyObserver] = []
    private var observedControls: Controls?
    private var instance: Int64?
    private var lastRoutes: ResolvedRoutes?
    var hasConfiguration: Bool { lastRoutes != nil }
    var onStatus: (@MainActor () -> Void)?
    var onVolume: (@MainActor () -> Void)?

    private func translate(_ uid: String, _ selector: AudioObjectPropertySelector) -> AudioObjectID? {
        var address = Self.address(selector)
        let string = uid as CFString
        var pointer = Unmanaged.passUnretained(string).toOpaque()
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let result = withExtendedLifetime(string) {
            AudioObjectGetPropertyData(CoreAudioClient.system, &address, UInt32(MemoryLayout<UnsafeRawPointer>.size),
                                       &pointer, &size, &id)
        }
        return result == noErr && id != kAudioObjectUnknown ? id : nil
    }

    private var boxID: AudioObjectID? {
        translate(AudioIdentifiers.box, kAudioHardwarePropertyTranslateUIDToBox)
    }

    var deviceID: AudioObjectID? {
        translate(AudioIdentifiers.device, kAudioHardwarePropertyTranslateUIDToDevice)
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    func status() -> RouterDriverStatus? {
        guard let boxID else { return nil }
        var address = Self.address(AudioIdentifiers.status)
        var value: Unmanaged<CFPropertyList>?
        var size = UInt32(MemoryLayout<Unmanaged<CFPropertyList>?>.size)
        guard AudioObjectGetPropertyData(boxID, &address, 0, nil, &size, &value) == noErr,
              let dictionary = value?.takeRetainedValue() as? [String: Any] else { return nil }
        return RouterDriverStatus(dictionary: dictionary)
    }

    func observe(_ status: RouterDriverStatus?) {
        let box = status == nil ? nil : boxID
        if instance != status?.instance || statusObserver?.observedObjectID != box {
            reset()
            instance = status?.instance
            if let box {
                statusObserver = CoreAudioPropertyObserver(objectID: box, selector: AudioIdentifiers.status) { [weak self] in
                    self?.onStatus?()
                }
            }
        }
    }

    func reset() {
        statusObserver?.invalidate()
        statusObserver = nil
        stopObservingVolume()
        instance = nil
        lastRoutes = nil
    }

    private func send(_ changes: [String: Any]) throws {
        guard !changes.isEmpty else { return }
        guard let boxID else { throw RouterConnectionHandoff.Failure.notLoaded }
        var address = Self.address(AudioIdentifiers.settings)
        var dictionary = changes as CFDictionary
        let result = withUnsafeMutablePointer(to: &dictionary) { pointer in
            AudioObjectSetPropertyData(boxID, &address, 0, nil, UInt32(MemoryLayout<CFDictionary>.size), pointer)
        }
        guard result == noErr else { throw Failure.configuration }
    }

    func publish(_ enabled: Bool) throws {
        guard let boxID else { throw RouterConnectionHandoff.Failure.notLoaded }
        let current: UInt32? = CoreAudioProperty.read(from: boxID, selector: kAudioBoxPropertyAcquired)
        let value: UInt32 = enabled ? 1 : 0
        guard current != value else { return }
        guard CoreAudioProperty.write(value, to: boxID, selector: kAudioBoxPropertyAcquired) == noErr
        else { throw Failure.configuration }
    }

    func configure(_ targets: [String], mode: AudioPairMode, character: RouterCharacter,
                   routes: ResolvedRoutes) throws {
        guard let live = status() else { throw RouterConnectionHandoff.Failure.notLoaded }
        guard live.isCompatible, targets.count == 2, targets[0] != targets[1],
              AudioIdentifiers.virtualOutputs.isDisjoint(with: targets) else { throw Failure.configuration }
        observe(live)
        var changes: [String: Any] = [:]
        if live.targetDevices != targets || live.targetMode != mode.driverValue || lastRoutes == nil {
            changes["deviceName"] = "StudioPair"
            changes["targetDevices"] = targets
            changes["targetMode"] = mode.driverValue
            changes["displayVolume"] = "software"
        }
        if live.character != character.amount { changes["character"] = character.amount }
        if lastRoutes != routes {
            changes["routingEnabled"] = !routes.rules.isEmpty
            changes["routeRules"] = routes.rules
            changes["processRoutes"] = routes.processes
        }
        try send(changes)
        lastRoutes = routes
        try publish(true)
    }

    func setRoutes(_ routes: ResolvedRoutes) throws {
        guard let live = status(), live.isCompatible else { throw Failure.configuration }
        observe(live)
        guard routes != lastRoutes else { return }
        try send(["routingEnabled": !routes.rules.isEmpty, "routeRules": routes.rules,
                  "processRoutes": routes.processes])
        lastRoutes = routes
    }

    func setHardwareVolume(_ enabled: Bool) throws {
        guard let live = status(), live.isCompatible else { throw Failure.configuration }
        if live.hardwareVolume != enabled {
            try send(["displayVolume": enabled ? "hardware" : "software"])
        }
    }

    func release(hide: Bool) {
        stopObservingVolume()
        if status()?.isCompatible == true {
            try? send(["displayVolume": "software", "processRoutes": [String: String](),
                       "routeRules": "", "routingEnabled": false])
        }
        lastRoutes = nil
        if hide { try? publish(false) }
    }

    private func controls() -> Controls? {
        guard let deviceID else { return nil }
        let owned = ProcessAudioPlayback.objectIDs(on: deviceID, selector: kAudioObjectPropertyOwnedObjects)
        func find(_ kind: AudioClassID, _ element: UInt32) -> AudioObjectID? {
            owned.first { id in
                CoreAudioProperty.read(from: id, selector: kAudioObjectPropertyClass, as: UInt32.self) == kind &&
                    CoreAudioProperty.read(from: id, selector: kAudioControlPropertyScope, as: UInt32.self)
                        == kAudioObjectPropertyScopeOutput &&
                    CoreAudioProperty.read(from: id, selector: kAudioControlPropertyElement, as: UInt32.self) == element
            }
        }
        guard let left = find(kAudioVolumeControlClassID, 1),
              let right = find(kAudioVolumeControlClassID, 2),
              let mute = find(kAudioMuteControlClassID, kAudioObjectPropertyElementMain) else { return nil }
        return Controls(left: left, right: right, mute: mute)
    }

    private func stopObservingVolume() {
        controlObservers.forEach { $0.invalidate() }
        controlObservers.removeAll()
        observedControls = nil
    }

    func observeVolume() {
        guard let ids = controls(), ids != observedControls || controlObservers.count != 3 else { return }
        stopObservingVolume()
        observedControls = ids
        controlObservers = [ids.left, ids.right, ids.mute].compactMap { id in
            let selector = id == ids.mute ? kAudioBooleanControlPropertyValue : kAudioLevelControlPropertyScalarValue
            return CoreAudioPropertyObserver(objectID: id, selector: selector) { [weak self] in
                self?.onVolume?()
            }
        }
    }

    private func value(_ id: AudioObjectID) -> Float? {
        CoreAudioProperty.read(from: id, selector: kAudioLevelControlPropertyScalarValue, as: Float.self)
    }

    func volume() -> (level: Float, muted: Bool)? {
        guard let ids = controls(), let left = value(ids.left), let right = value(ids.right),
              left.isFinite, right.isFinite,
              let mute: UInt32 = CoreAudioProperty.read(from: ids.mute, selector: kAudioBooleanControlPropertyValue)
        else { return nil }
        return (VolumeMath.clamp(max(left, right)), mute != 0)
    }

    func setVolume(_ level: Float, balance: Float, muted: Bool) throws {
        guard let ids = controls() else { throw Failure.volume }
        let levels = VolumeMath.channelVolumes(master: level, balance: balance)
        for (id, desired) in [(ids.left, levels.left), (ids.right, levels.right)] {
            if let current = value(id), abs(current - desired) < VolumeMath.epsilon { continue }
            guard CoreAudioProperty.write(desired, to: id, selector: kAudioLevelControlPropertyScalarValue) == noErr
            else { throw Failure.volume }
        }
        let wanted: UInt32 = muted ? 1 : 0
        if CoreAudioProperty.read(from: ids.mute, selector: kAudioBooleanControlPropertyValue, as: UInt32.self) != wanted {
            guard CoreAudioProperty.write(wanted, to: ids.mute, selector: kAudioBooleanControlPropertyValue) == noErr
            else { throw Failure.volume }
        }
    }
}
