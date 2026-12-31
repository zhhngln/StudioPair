import Foundation

/// The caller supplies monotonic time and runs the refresh synchronously.
/// A returned request replaces the one timer. Nil leaves any timer alone.
public struct ReconnectScheduler: Sendable {
    public enum Event: Equatable, Sendable {
        case hotPlug, wake, poll
    }

    public struct Request: Equatable, Sendable {
        public let deadline: ContinuousClock.Instant
        fileprivate let limit: ContinuousClock.Instant
        fileprivate let generation: UInt64
    }

    private enum Phase: Sendable {
        case idle, pending(Request), refreshing, exhausted
    }

    private static let debounce: Duration = .milliseconds(250)
    private static let backoff: [Duration] = [
        .milliseconds(400), .milliseconds(800), .milliseconds(1_600), .seconds(3)
    ]

    private var phase = Phase.idle
    private var generation: UInt64 = 0
    public private(set) var isWaking = false
    public private(set) var retryCount = 0
    public var canRetry: Bool { retryCount < Self.backoff.count }

    public init() {}

    public mutating func schedule(_ event: Event, at now: ContinuousClock.Instant) -> Request? {
        let deadline = now.advanced(by: Self.debounce)
        switch phase {
        case .refreshing:
            return nil
        case .pending(let pending):
            guard event != .poll else { return nil }
            if event == .wake { isWaking = true }
            // A notification from our own aggregate must never shorten a
            // retry, reset its budget, or postpone it indefinitely.
            let next = min(deadline, pending.limit)
            guard next > pending.deadline else { return nil }
            return enqueue(next, limit: pending.limit)
        case .exhausted where event == .poll:
            return nil
        case .idle, .exhausted:
            retryCount = 0
            isWaking = event == .wake
            return enqueue(deadline, limit: now.advanced(by: .seconds(1)))
        }
    }

    public mutating func begin(_ request: Request, at now: ContinuousClock.Instant) -> Bool {
        guard case .pending(let pending) = phase, pending == request, now >= request.deadline else { return false }
        phase = .refreshing
        return true
    }

    /// Startup and explicit user changes supersede any automatic recovery.
    public mutating func beginImmediately() {
        cancel()
        phase = .refreshing
    }

    /// Keep the pre-sleep layout while AppKit repopulates screen names.
    public func shouldWaitForLayout(hadLayout: Bool, hasLayout: Bool) -> Bool {
        isWaking && hadLayout && !hasLayout && retryCount < 2
    }

    /// HAL may return a valid but partial list. Confirm a loss once before
    /// failover, and allow longer when both screens are still reporting in.
    public func shouldWaitForPair(_ snapshot: PairingSnapshot, wasPaired: Bool, hasLayout: Bool) -> Bool {
        guard canRetry else { return false }
        if case .paired = snapshot.status { return false }
        if wasPaired && retryCount == 0 { return true }
        if isWaking && retryCount < 2 { return true }
        return hasLayout && !snapshot.usedManualSelection
    }

    public mutating func finish(succeeded: Bool, at now: ContinuousClock.Instant) -> Request? {
        guard case .refreshing = phase else { return nil }
        if succeeded {
            cancel()
            return nil
        }
        guard canRetry else {
            phase = .exhausted
            isWaking = false
            return nil
        }
        let deadline = now.advanced(by: Self.backoff[retryCount])
        retryCount += 1
        return enqueue(deadline, limit: deadline.advanced(by: Self.debounce))
    }

    public mutating func cancel() {
        phase = .idle
        retryCount = 0
        isWaking = false
    }

    private mutating func enqueue(_ deadline: ContinuousClock.Instant, limit: ContinuousClock.Instant) -> Request {
        generation &+= 1
        let request = Request(deadline: deadline, limit: limit, generation: generation)
        phase = .pending(request)
        return request
    }
}
