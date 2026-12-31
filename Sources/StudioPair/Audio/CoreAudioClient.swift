import CoreAudio
import Foundation
import StudioPairCore

final class CoreAudioClient {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    private func allDeviceIDs() -> [AudioDeviceID]? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(Self.system, &address, 0, nil, &size) == noErr else {
            return nil
        }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        guard count > 0 else { return [] }
        var devices = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(Self.system, &address, 0, nil, &size, &devices) == noErr else {
            return nil
        }
        return Array(devices.prefix(Int(size) / MemoryLayout<AudioDeviceID>.size))
    }

    func snapshotEndpoints() -> [AudioEndpoint]? {
        allDeviceIDs()?.compactMap { endpoint(for: $0) }
    }

    private func endpoint(for deviceID: AudioDeviceID) -> AudioEndpoint? {
        guard let uid = uid(for: deviceID), !uid.isEmpty,
              uint32Property(deviceID, selector: kAudioDevicePropertyDeviceIsAlive) != 0 else {
            return nil
        }
        let name = stringProperty(deviceID, selector: kAudioObjectPropertyName) ?? "Unknown Device"
        let manufacturer = stringProperty(deviceID, selector: kAudioObjectPropertyManufacturer) ?? ""
        let outputChannels = channelCount(deviceID, scope: kAudioDevicePropertyScopeOutput)
        let inputChannels = channelCount(deviceID, scope: kAudioDevicePropertyScopeInput)
        let transport = uint32Property(deviceID, selector: kAudioDevicePropertyTransportType)
        let model = stringProperty(deviceID, selector: kAudioDevicePropertyModelUID) ?? ""
        let physical = transport == kAudioDeviceTransportTypeUSB || transport == kAudioDeviceTransportTypeThunderbolt
        let studio = DeviceMatching.isPhysicalStudioAudio(
            name: name, manufacturer: manufacturer, model: model, uid: uid, physicalTransport: physical,
            aggregate: uint32Property(deviceID, selector: kAudioObjectPropertyClass) == kAudioAggregateDeviceClassID
        )
        return AudioEndpoint(
            id: uid,
            deviceID: deviceID,
            name: name,
            manufacturer: manufacturer,
            isStudioDisplay: studio,
            hasOutput: outputChannels > 0,
            hasInput: inputChannels > 0,
            outputChannelCount: outputChannels,
            inputChannelCount: inputChannels
        )
    }

    func deviceID(forUID uid: String) -> AudioDeviceID? {
        allDeviceIDs()?.first { self.uid(for: $0) == uid }
    }

    func defaultOutputDeviceID() -> AudioDeviceID? {
        uint32Property(Self.system, selector: kAudioHardwarePropertyDefaultOutputDevice)
    }

    func defaultInputDeviceID() -> AudioDeviceID? {
        uint32Property(Self.system, selector: kAudioHardwarePropertyDefaultInputDevice)
    }

    func setDefaultOutputDevice(_ deviceID: AudioDeviceID) -> Bool {
        // The alert sound destination is a separate user preference.
        defaultOutputDeviceID() == deviceID ||
            setUInt32(Self.system, selector: kAudioHardwarePropertyDefaultOutputDevice, value: deviceID)
    }

    func setDefaultInputDevice(_ deviceID: AudioDeviceID) -> Bool {
        setUInt32(Self.system, selector: kAudioHardwarePropertyDefaultInputDevice, value: deviceID)
    }

    func uid(for deviceID: AudioDeviceID) -> String? {
        stringProperty(deviceID, selector: kAudioDevicePropertyDeviceUID)
    }

    func displayLevel(_ endpoint: AudioEndpoint) -> (volume: Float, muted: Bool)? {
        let device = endpoint.deviceID
        guard uid(for: device) == endpoint.id else { return nil }
        let elements: [UInt32] = [kAudioObjectPropertyElementMain, 1, 2]
        let levels = elements.compactMap { element -> Float? in
            if let scalar = CoreAudioProperty.read(from: device, selector: kAudioDevicePropertyVolumeScalar,
                                                  scope: kAudioObjectPropertyScopeOutput, element: element, as: Float.self),
               scalar.isFinite { return scalar }
            guard let db = CoreAudioProperty.read(from: device, selector: kAudioDevicePropertyVolumeDecibels,
                                                 scope: kAudioObjectPropertyScopeOutput, element: element, as: Float.self),
                  db.isFinite else { return nil }
            return RouterVolume.scalar(db)
        }
        let mutes = elements.compactMap { element in
            CoreAudioProperty.read(from: device, selector: kAudioDevicePropertyMute,
                                   scope: kAudioObjectPropertyScopeOutput, element: element, as: UInt32.self)
        }
        guard let level = levels.first, level.isFinite else { return nil }
        return (VolumeMath.clamp(level), (mutes.first ?? 0) != 0)
    }

    func setVolume(_ value: Float, muted: Bool, on endpoint: AudioEndpoint, muteChanged: Bool = false) -> Bool {
        let device = endpoint.deviceID
        guard uid(for: device) == endpoint.id else { return false }
        let scope = kAudioDevicePropertyScopeOutput
        let volume = kAudioDevicePropertyVolumeScalar
        let mute = kAudioDevicePropertyMute
        let elements: [AudioObjectPropertyElement] = endpoint.outputChannelCount > 1 ? [1, 2] : [1]

        func apply(_ selector: AudioObjectPropertySelector, write: (AudioObjectPropertyElement) -> Bool) -> Bool {
            let main = kAudioObjectPropertyElementMain
            if hasProperty(device, selector: selector, scope: scope, element: main), write(main) { return true }
            var applied = false
            for element in elements where hasProperty(device, selector: selector, scope: scope, element: element) {
                if write(element) { applied = true }
            }
            return applied
        }

        let volumeSet = apply(volume) {
            setFloat(device, selector: volume, scope: scope, element: $0, value: VolumeMath.clamp(value))
        }
        let muteSet = apply(mute) {
            setUInt32(device, selector: mute, scope: scope, element: $0, value: muted ? 1 : 0)
        }
        return volumeSet || (muteChanged && muteSet)
    }

    func setPreferredStereoChannels(left: UInt32, right: UInt32, on deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyPreferredChannelsForStereo,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        let size = UInt32(MemoryLayout<UInt32>.size * 2)
        var channels: [UInt32] = [0, 0]
        var readSize = size
        if AudioObjectGetPropertyData(deviceID, &address, 0, nil, &readSize, &channels) == noErr,
           channels == [left, right] { return true }
        channels = [left, right]
        return AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &channels) == noErr
    }

    func addListener(
        object: AudioObjectID,
        selector: AudioObjectPropertySelector,
        queue: DispatchQueue,
        handler: @escaping @Sendable () -> Void
    ) -> AudioObjectPropertyListenerBlock? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let block: AudioObjectPropertyListenerBlock = { _, _ in
            handler()
        }
        guard AudioObjectAddPropertyListenerBlock(object, &address, queue, block) == noErr else { return nil }
        return block
    }

    func removeListener(
        object: AudioObjectID,
        selector: AudioObjectPropertySelector,
        queue: DispatchQueue,
        block: @escaping AudioObjectPropertyListenerBlock
    ) {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectRemovePropertyListenerBlock(object, &address, queue, block)
    }

    private func channelCount(_ deviceID: AudioDeviceID, scope: AudioObjectPropertyScope) -> Int {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr,
              Int(size) >= MemoryLayout<AudioBufferList>.size else {
            return 0
        }
        let storage = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { storage.deallocate() }
        let bufferList = storage.bindMemory(to: AudioBufferList.self, capacity: 1)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, bufferList) == noErr else {
            return 0
        }
        let count = Int(bufferList.pointee.mNumberBuffers)
        guard count > 0, count <= Int(size) / MemoryLayout<AudioBuffer>.stride else { return 0 }
        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        return buffers.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private func stringProperty(_ object: AudioObjectID, selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size = UInt32(MemoryLayout<CFString?>.size)
        var value: Unmanaged<CFString>?
        let status = AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value)
        guard status == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    private func uint32Property(
        _ object: AudioObjectID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
        element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
    ) -> UInt32? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
        var size = UInt32(MemoryLayout<UInt32>.size)
        var value: UInt32 = 0
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else {
            return nil
        }
        return value
    }

    private func hasProperty(
        _ object: AudioObjectID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope,
        element: AudioObjectPropertyElement
    ) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
        return AudioObjectHasProperty(object, &address)
    }

    private func setUInt32(
        _ object: AudioObjectID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
        element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain,
        value: UInt32
    ) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
        var mutable = value
        return AudioObjectSetPropertyData(object, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &mutable) == noErr
    }

    private func setFloat(
        _ object: AudioObjectID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope,
        element: AudioObjectPropertyElement,
        value: Float
    ) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
        var mutable = value
        return AudioObjectSetPropertyData(object, &address, 0, nil, UInt32(MemoryLayout<Float>.size), &mutable) == noErr
    }
}
