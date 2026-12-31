import Foundation

public struct BrightnessSyncEngine: Equatable, Sendable {
    public var lastWrittenPrimary: Float?
    public var lastWrittenSecondary: Float?
    public var lastWriteTime: TimeInterval
    public var settleWindow: TimeInterval
    public var matchEpsilon: Float

    public init(
        lastWrittenPrimary: Float? = nil,
        lastWrittenSecondary: Float? = nil,
        lastWriteTime: TimeInterval = 0,
        settleWindow: TimeInterval = 0.45,
        matchEpsilon: Float = 0.012
    ) {
        self.lastWrittenPrimary = lastWrittenPrimary
        self.lastWrittenSecondary = lastWrittenSecondary
        self.lastWriteTime = lastWriteTime
        self.settleWindow = settleWindow
        self.matchEpsilon = matchEpsilon
    }

    public static func clamp(_ value: Float) -> Float {
        value.isFinite ? min(max(value, 0), 1) : 0
    }

    public static func stepped(_ value: Float, direction: Int, step: Float = 1.0 / 16.0) -> Float {
        clamp(value + Float(direction) * step)
    }

    public mutating func recordWrite(primary: Float, secondary: Float, at time: TimeInterval) {
        guard primary.isFinite, secondary.isFinite, time.isFinite else { return }
        lastWrittenPrimary = Self.clamp(primary)
        lastWrittenSecondary = Self.clamp(secondary)
        lastWriteTime = time
    }

    public func shouldMirror(
        primary: Float,
        secondary: Float,
        now: TimeInterval,
        syncExternal: Bool
    ) -> Bool {
        guard syncExternal, primary.isFinite, secondary.isFinite, now.isFinite else { return false }
        let source = Self.clamp(primary)
        let target = Self.clamp(secondary)
        if abs(source - target) <= matchEpsilon {
            return false
        }
        return !isSettling(at: now)
    }

    public func isSettling(at time: TimeInterval) -> Bool {
        let elapsed = time - lastWriteTime
        return lastWrittenPrimary != nil && lastWrittenSecondary != nil && elapsed >= 0 && elapsed < settleWindow
    }
}
