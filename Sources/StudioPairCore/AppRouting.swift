import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

public enum AppDestination: String, CaseIterable, Sendable {
    case left, right
    case both = "pair"
    case mute = "muted"
    case follow = "window"

    public var title: String {
        switch self {
        case .left: "Left"
        case .right: "Right"
        case .both: "Both"
        case .mute: "Mute"
        case .follow: "Follow Window"
        }
    }
}

public struct AppRoutingRules: Equatable, Sendable {
    public private(set) var choices: [String: AppDestination] = [:]
    public var saved: [String: String] { choices.mapValues(\.rawValue) }
    public var followsWindows: Bool { choices.values.contains(.follow) }

    public init(saved: [String: String] = [:]) {
        for (id, value) in saved {
            set(AppDestination(rawValue: value), for: id)
        }
    }

    public mutating func set(_ destination: AppDestination?, for id: String) {
        guard Self.validID(id) else { return }
        choices[id] = destination
    }

    // Bundle rules use a delimiter-based format. A helper must never inject a
    // second rule or a persistent pid override.
    static func validID(_ id: String) -> Bool {
        !id.isEmpty && id != AudioIdentifiers.app && id.utf8.count <= 255 &&
            id.utf8.allSatisfy { (65...90).contains($0) || (97...122).contains($0) ||
                (48...57).contains($0) || [45, 46, 95].contains($0) }
    }

    public static func aliases(for id: String) -> [String] {
        guard id == "com.apple.Safari" else { return [] }
        return ["WebContent", "GPU", "Networking", "WebContent.CaptivePortal", "WebContent.Development",
                "GPU.Development", "Networking.Development", "Plugin.64", "Plugin.64.Development"]
            .map { "com.apple.WebKit." + $0 }
    }

    /// Explicit rules win over inferred helper rules. A shared helper is
    /// resolved by its responsible PID when that information is available.
    public func expanded(helpers: [String: [String]]) -> [String: String] {
        var owners = Dictionary(uniqueKeysWithValues: choices.keys.map { ($0, $0) })
        for id in choices.keys.sorted() {
            for alias in (helpers[id] ?? []) + Self.aliases(for: id) where Self.validID(alias) && owners[alias] == nil {
                owners[alias] = id
            }
        }
        return owners
    }
}

public struct ResolvedRoutes: Equatable, Sendable {
    public var rules: String
    public var processes: [String: String]

    public init(rules: String = "", processes: [String: String] = [:]) {
        self.rules = rules
        self.processes = processes
    }
}

/// Only geometry and local identifiers cross the window-inspection boundary.
public struct WindowAudioRouteResolver: Sendable {
    public struct Target: Equatable, Sendable {
        public let destination: AppDestination
        public let bounds: CGRect
        public init(_ destination: AppDestination, _ bounds: CGRect) {
            self.destination = destination
            self.bounds = bounds
        }
    }

    public struct Window: Sendable {
        public let pid: Int32
        public let id: UInt32
        public let bounds: CGRect
        public init(pid: Int32, id: UInt32, bounds: CGRect) {
            self.pid = pid
            self.id = id
            self.bounds = bounds
        }
    }

    public struct AudioClientProcess: Sendable {
        public let processID: Int32
        public let bundleID: String?
        public let responsibleProcessID: Int32
        public init(processID: Int32, bundleID: String?, responsibleProcessID: Int32) {
            self.processID = processID
            self.bundleID = bundleID
            self.responsibleProcessID = responsibleProcessID
        }
    }

    private var tracked: [Int32: (owner: String, window: UInt32)] = [:]

    public init() {}

    /// The speaker order already includes Swap and manual pairing. One
    /// unambiguous hardware match is sufficient to identify the other panel.
    package static func orderedScreens(matches: [UInt32?], spatial: [UInt32]) -> [UInt32] {
        guard matches.count == 2 else { return [] }
        if let left = matches[0], let right = matches[1], left != right, left != 0, right != 0 {
            return [left, right]
        }
        guard spatial.count == 2, spatial[0] != spatial[1], !spatial.contains(0) else { return [] }
        if matches[0] != matches[1], matches[0] == spatial[1] || matches[1] == spatial[0] {
            return [spatial[1], spatial[0]]
        }
        return spatial
    }

    public static func display(for bounds: CGRect, targets: [Target]) -> AppDestination? {
        guard targets.count == 2, targets[0].bounds != targets[1].bounds,
              bounds.width >= 80, bounds.height >= 80 else { return nil }
        var best: AppDestination?
        var largest: CGFloat = 0
        for target in targets {
            let overlap = bounds.intersection(target.bounds)
            if !overlap.isNull && overlap.width * overlap.height > largest {
                largest = overlap.width * overlap.height
                best = target.destination
            }
        }
        return best
    }

    public mutating func resolve(
        _ rules: AppRoutingRules, helpers: [String: [String]] = [:],
        running: [Int32: String] = [:], clients: [AudioClientProcess] = [],
        windows: [Window] = [], targets: [Target] = []
    ) -> ResolvedRoutes {
        let owners = rules.expanded(helpers: helpers)
        let candidates = Dictionary(grouping: windows, by: \.pid)
        var largest: [String: CGFloat] = [:]
        var destinations = rules.choices.mapValues { $0 == .follow ? .both : $0 }
        var overrides: [String: String] = [:]
        var next: [Int32: (owner: String, window: UInt32)] = [:]

        for pid in running.keys.sorted() {
            guard pid > 0, let id = running[pid], rules.choices[id] == .follow else { continue }
            let visible = (candidates[pid] ?? []).compactMap { window -> (UInt32, CGFloat, AppDestination)? in
                guard let route = Self.display(for: window.bounds, targets: targets) else { return nil }
                return (window.id, window.bounds.width * window.bounds.height, route)
            }
            // A larger or newly focused window cannot identify which stream
            // is playing. Stay with the original until it leaves the Space.
            guard let selection = visible.first(where: { tracked[pid]?.owner == id && tracked[pid]?.window == $0.0 })
                ?? visible.max(by: { $0.1 < $1.1 }) else { continue }
            next[pid] = (id, selection.0)
            overrides[String(pid)] = selection.2.rawValue
            if selection.1 > largest[id, default: 0] {
                destinations[id] = selection.2
                largest[id] = selection.1
            }
        }
        tracked = next
        for client in clients where client.processID > 0 && client.responsibleProcessID > 0 &&
            client.responsibleProcessID != client.processID && overrides[String(client.processID)] == nil {
            if let bundle = client.bundleID, rules.choices[bundle] != nil { continue }
            if let owner = running[client.responsibleProcessID], let fallback = destinations[owner] {
                overrides[String(client.processID)] = overrides[String(client.responsibleProcessID)] ?? fallback.rawValue
            } else if let alias = client.bundleID, owners[alias] != nil {
                overrides[String(client.processID)] = AppDestination.both.rawValue
            }
        }
        let serialized = owners.keys.sorted().compactMap { id -> String? in
            guard let owner = owners[id], let route = destinations[owner] else { return nil }
            return "\(id)=\(route.rawValue)"
        }.joined(separator: "; ")
        return ResolvedRoutes(rules: serialized, processes: overrides)
    }
}
