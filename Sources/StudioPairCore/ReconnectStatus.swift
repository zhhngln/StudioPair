/// Transient copy for the existing status line. Routing and persistent errors
/// remain independent of the lifetime of this feedback.
public enum ReconnectStatus: Equatable, Sendable {
    case idle
    case checking
    case reconnecting
    case retrying
    case reconnected

    public enum Event: Sendable {
        case wake
        case enumerationFailed
        case refreshed(wasPaired: Bool, isPaired: Bool, endpointsChanged: Bool)
        case expired
        case reset
    }

    public var message: String? {
        switch self {
        case .idle: nil
        case .checking: "Checking speakers…"
        case .reconnecting: "Reconnecting speakers…"
        case .retrying: "Retrying speaker discovery…"
        case .reconnected: "Speakers connected"
        }
    }

    public var displayDuration: Duration? {
        switch self {
        case .idle, .retrying: nil
        case .checking, .reconnecting, .reconnected: .milliseconds(1_500)
        }
    }

    public func next(_ event: Event) -> Self {
        switch event {
        case .wake: return .checking
        case .enumerationFailed: return .retrying
        case .reset: return .idle
        case .expired: return displayDuration == nil ? self : .idle
        case .refreshed(let wasPaired, let isPaired, let endpointsChanged):
            if isPaired && (!wasPaired || endpointsChanged) { return .reconnected }
            if !isPaired && wasPaired { return .reconnecting }
            if self == .retrying { return .idle }
            // Core Audio also reports our own aggregate creation and removal.
            // An unchanged snapshot must neither erase nor extend the message.
            return self
        }
    }
}
