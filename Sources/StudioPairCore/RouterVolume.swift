import Foundation

public struct DisplayLevel: Codable, Equatable, Sendable {
    public let volume: Float
    public let muted: Bool

    public init(volume: Float, muted: Bool) {
        self.volume = VolumeMath.clamp(volume)
        self.muted = muted
    }
}

public enum RouterVolume {
    /// Never adopt the driver's full-scale initial value on a fresh activation.
    public static func activation(saved: Float?, current: Float?, captured: [DisplayLevel]) -> Float {
        if let current, current.isFinite { return VolumeMath.clamp(current) }
        if let saved, saved.isFinite { return VolumeMath.clamp(saved) }
        guard !captured.isEmpty else { return 0.5 }
        return captured.reduce(Float(0)) { $0 + ($1.muted ? 0 : $1.volume) } / Float(captured.count)
    }

    public static func decibels(_ scalar: Float) -> Float {
        -63.5 + 63.5 * VolumeMath.clamp(scalar).squareRoot()
    }

    public static func scalar(_ db: Float) -> Float {
        let position = VolumeMath.clamp((db + 63.5) / 63.5)
        return position * position
    }
}

/// Only the default output can be re-selected. An app's explicit device
/// selection is never written, and a prepared display is never a retry target.
package enum PlaybackPolicy {
    package static func recoveryOutput(_ uid: String?, targets: [String]) -> String? {
        guard let uid, !uid.isEmpty, !targets.contains(uid), !AudioIdentifiers.virtualOutputs.contains(uid)
        else { return nil }
        return uid
    }

    package static func busyDisplays(_ targets: Set<String>, playback: [RouterConnectionHandoff.Playback],
                                     host: Int32?) -> Set<String> {
        playback.reduce(into: Set<String>()) { busy, client in
            guard client.processID != host else { return }
            busy.formUnion(client.outputUIDs.intersection(targets))
        }
    }
}
