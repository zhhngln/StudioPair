import CoreAudio
import Foundation
import StudioPairCore

final class AggregateDeviceManager {
    private struct Configuration: Equatable {
        let left: AudioEndpoint.OutputIdentity
        let right: AudioEndpoint.OutputIdentity
        let mode: AudioPairMode
    }

    private let client: CoreAudioClient
    private(set) var aggregateDeviceID: AudioDeviceID?
    private var configuration: Configuration?

    init(client: CoreAudioClient) {
        self.client = client
    }

    private var existingID: AudioDeviceID? {
        // Device IDs are ephemeral. Never destroy an unrelated device that
        // inherited the old ID after a reconnect or coreaudiod restart.
        if let aggregateDeviceID, client.uid(for: aggregateDeviceID) == OutputRoute.aggregateID {
            return aggregateDeviceID
        }
        return client.deviceID(forUID: OutputRoute.aggregateID)
    }

    func destroyExisting() -> Bool {
        destroy(existingID)
    }

    private func destroy(_ existing: AudioDeviceID?) -> Bool {
        if let existing, AudioHardwareDestroyAggregateDevice(existing) != noErr { return false }
        aggregateDeviceID = nil
        configuration = nil
        return true
    }

    func createPair(left: AudioEndpoint, right: AudioEndpoint, mode: AudioPairMode) -> AudioDeviceID? {
        guard left.id != right.id, left.deviceID != right.deviceID,
              left.hasOutput, right.hasOutput,
              client.uid(for: left.deviceID) == left.id, client.uid(for: right.deviceID) == right.id else { return nil }
        let requested = Configuration(left: left.outputIdentity, right: right.outputIdentity, mode: mode)
        let map = ChannelMapping.map(
            mode: mode, swapped: false,
            leftChannelCount: left.outputChannelCount, rightChannelCount: right.outputChannelCount
        )

        // Creation itself fires a device-list notification. Reuse the same live
        // aggregate, but rebuild when a sub-device returns with a new object ID.
        let existing = existingID
        if requested != configuration || existing == nil || existing != aggregateDeviceID {
            // Use the same lookup for comparison and removal. A temporary
            // lookup failure must not destroy a pair on a second scan.
            if let existing, !destroy(existing) { return nil }
            let subDevices: [[String: Any]] = [
                [kAudioSubDeviceUIDKey: left.id, kAudioSubDeviceDriftCompensationKey: 0],
                [kAudioSubDeviceUIDKey: right.id, kAudioSubDeviceDriftCompensationKey: 1]
            ]
            let description: [String: Any] = [
                kAudioAggregateDeviceNameKey: "StudioPair Speakers",
                kAudioAggregateDeviceUIDKey: OutputRoute.aggregateID,
                kAudioAggregateDeviceSubDeviceListKey: subDevices,
                kAudioAggregateDeviceMasterSubDeviceKey: left.id,
                kAudioAggregateDeviceClockDeviceKey: left.id,
                kAudioAggregateDeviceIsPrivateKey: 0,
                kAudioAggregateDeviceIsStackedKey: map.stacked ? 1 : 0
            ]
            var created: AudioDeviceID = 0
            let status = AudioHardwareCreateAggregateDevice(description as CFDictionary, &created)
            guard status == noErr, created != 0 else { return nil }
            aggregateDeviceID = created
            configuration = requested
        }

        // Stacked outputs already carry the same native stream. Stereo needs
        // a confirmed channel map before we can safely redirect system audio.
        guard let id = aggregateDeviceID,
              map.stacked || client.setPreferredStereoChannels(left: map.preferredLeft, right: map.preferredRight, on: id)
        else { return nil }
        return id
    }
}
