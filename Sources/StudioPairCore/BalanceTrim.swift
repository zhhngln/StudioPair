import Foundation

/// Negative favors left, positive favors right. Use the same precision for
/// pointer drags, keyboard steps, saved values and the text readout.
public struct BalanceTrim: Equatable, Sendable {
    public static let range: ClosedRange<Float> = -1...1
    public static let step: Float = 0.01

    public let percent: Int
    public var value: Float { Float(percent) / 100 }

    public init(_ value: Float) {
        let clamped = VolumeMath.clamp(value, min: Self.range.lowerBound, max: Self.range.upperBound)
        percent = Int((clamped * 100).rounded())
    }

    public var formatted: String {
        guard percent != 0 else { return "Center" }
        return "\(percent < 0 ? "L" : "R") \(abs(percent))%"
    }

    /// Only attenuate the opposite speaker, so neither exceeds master volume.
    public var gains: ChannelVolumes {
        ChannelVolumes(left: 1 - max(0, value), right: 1 + min(0, value))
    }
}
