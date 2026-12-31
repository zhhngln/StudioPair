import CoreGraphics
import Foundation
import StudioPairCore

/// Actor isolation keeps the window list, audio clients and helper scans off
/// the main thread. The owner cancels stale deliveries when settings change.
actor WindowRouteFollower {
    typealias Resolver = WindowAudioRouteResolver
    private var resolver = Resolver()
    private let catalog = AudioClientProcessCatalog()
    private var helpers: [String: [String]] = [:]

    func resolve(rules: AppRoutingRules, running: [Int32: String], targets: [Resolver.Target],
                 applications: [String: URL]) -> ResolvedRoutes {
        for (id, url) in applications where helpers[id] == nil {
            helpers[id] = RoutingAppCatalog.routingBundleIdentifiers(forAppAt: url, primaryBundleIdentifier: id)
        }
        let needsWindows = targets.count == 2 && running.values.contains { rules.choices[$0] == .follow }
        let windows = needsWindows && CGPreflightScreenCaptureAccess() ? visibleWindows() : []
        return resolver.resolve(rules, helpers: helpers, running: running, clients: catalog.current(),
                                windows: windows, targets: targets)
    }

    private func visibleWindows() -> [Resolver.Window] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        return list.compactMap { info in
            guard (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1 > 0,
                  let pid = info[kCGWindowOwnerPID as String] as? NSNumber,
                  let id = info[kCGWindowNumber as String] as? NSNumber,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return Resolver.Window(pid: pid.int32Value, id: id.uint32Value, bounds: rect)
        }
    }
}
