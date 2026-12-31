import Foundation

public enum LoginItemStatus: Equatable, Sendable {
    case notRegistered
    case enabled
    case requiresApproval
    case notFound
    case unavailable

    public var label: String {
        switch self {
        case .notRegistered: "Off"
        case .enabled: "Enabled"
        case .requiresApproval: "Needs approval"
        case .notFound, .unavailable: "Unavailable"
        }
    }
}

public protocol LoginItemService {
    var status: LoginItemStatus { get }
    func register() throws
    func unregister() throws
}

public struct LaunchAtLoginState: Equatable, Sendable {
    public let status: LoginItemStatus
    public let errorMessage: String?

    // A pending request can still be cancelled with the switch.
    public var isRequested: Bool { isEnabled || status == .requiresApproval }
    public var isEnabled: Bool { status == .enabled }

    public init(status: LoginItemStatus, errorMessage: String? = nil) {
        self.status = status
        self.errorMessage = errorMessage
    }

    public func refreshed(from service: some LoginItemService) -> Self {
        let current = service.status
        return current == status ? self : Self(status: current)
    }

    public static func setEnabled(_ enabled: Bool, using service: some LoginItemService) -> Self {
        let before = Self(status: service.status)
        guard before.isRequested != enabled else { return before }

        let action = enabled ? "enable" : "disable"
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            return Self(status: service.status, errorMessage: "Couldn’t \(action) Launch at Login. \(error.localizedDescription)")
        }

        let result = Self(status: service.status)
        let matchesRequest = enabled ? result.isRequested : result.status == .notRegistered
        guard matchesRequest else {
            return Self(status: result.status,
                        errorMessage: "Couldn’t \(action) Launch at Login. Check Login Items in System Settings.")
        }
        return result
    }
}
