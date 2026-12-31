import Foundation

public enum VolumeMath {
    public static let step: Float = 1.0 / 16.0
    public static let epsilon: Float = 0.0001

    public static func clamp(_ value: Float, min minValue: Float = 0, max maxValue: Float = 1) -> Float {
        guard value.isFinite else { return 0 }
        return Swift.min(Swift.max(value, minValue), maxValue)
    }

    public static func channelVolumes(master: Float, balance: Float) -> ChannelVolumes {
        let level = clamp(master)
        let gains = BalanceTrim(balance).gains
        return ChannelVolumes(left: level * gains.left, right: level * gains.right)
    }

    public static func stepped(master: Float, direction: Int) -> Float {
        clamp(master + Float(direction) * step)
    }

    public static func toggleMute(isMuted: Bool) -> Bool {
        !isMuted
    }

    public static func appliedVolumes(master: Float, balance: Float, muted: Bool) -> ChannelVolumes {
        if muted {
            return ChannelVolumes(left: 0, right: 0)
        }
        return channelVolumes(master: master, balance: balance)
    }

    public static func snappedBalance(_ value: Float, threshold: Float = 0.045) -> Float {
        let clamped = clamp(value, min: -1, max: 1)
        return abs(clamped) <= threshold ? 0 : clamped
    }
}
