import AppKit
import Combine
import CoreGraphics
import StudioPairCore

@MainActor
final class AppRoutingController: ObservableObject {
    private static let key = "app.studiopair.routing.apps"
    @Published private(set) var rules = AppRoutingRules(
        saved: UserDefaults.standard.dictionary(forKey: "app.studiopair.routing.apps") as? [String: String] ?? [:]
    )
    @Published private(set) var applications: [RoutingApp] = []
    @Published private(set) var permissionNeeded = false
    @Published private(set) var issue: String?

    private let driver: RouterAudioDriverManager
    private var worker = WindowRouteFollower()
    private var targets: [WindowAudioRouteResolver.Target] = []
    private var speakers: [String] = []
    private var displays: [DisplayEndpoint] = []
    private var task: Task<Void, Never>?
    private var periodic: Task<Void, Never>?
    private var active = false
    private var settingsVisible = false
    private var lastResolved: ResolvedRoutes?

    init(driver: RouterAudioDriverManager) {
        self.driver = driver
    }

    var current: ResolvedRoutes {
        if let lastResolved { return lastResolved }
        var resolver = WindowAudioRouteResolver()
        return resolver.resolve(rules)
    }

    func showSettings(_ visible: Bool) {
        settingsVisible = visible
        if visible { refreshApps() }
    }

    func refreshApps() {
        guard settingsVisible, active else { return }
        let next = RoutingAppCatalog.applications(rules: rules)
        if applications != next { applications = next }
    }

    func set(_ destination: AppDestination?, for id: String) {
        guard active else { return }
        if destination == .follow && !CGPreflightScreenCaptureAccess() {
            _ = CGRequestScreenCaptureAccess()
        }
        rules.set(destination, for: id)
        UserDefaults.standard.set(rules.saved, forKey: Self.key)
        lastResolved = nil
        task?.cancel()
        worker = WindowRouteFollower()
        apply(current)
        restart()
    }

    func requestPermission() {
        guard active, rules.followsWindows else { return }
        if !CGRequestScreenCaptureAccess(),
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            _ = NSWorkspace.shared.open(url)
        }
        checkNow()
    }

    func start(speakers: [String], displays: [DisplayEndpoint]) {
        guard !active || self.speakers != speakers || self.displays != displays else { return }
        active = true
        self.speakers = speakers
        self.displays = displays
        restart()
    }

    func stop() {
        active = false
        task?.cancel()
        periodic?.cancel()
        task = nil
        periodic = nil
        lastResolved = nil
        worker = WindowRouteFollower()
        targets = []
        applications = []
        permissionNeeded = false
        issue = nil
    }

    private func restart() {
        periodic?.cancel()
        targets = rules.followsWindows ? screenTargets() : []
        permissionNeeded = rules.followsWindows && !CGPreflightScreenCaptureAccess()
        refreshApps()
        checkNow()
        guard rules.followsWindows else { return }
        periodic = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                guard let self, self.active else { return }
                self.checkNow()
            }
        }
    }

    func checkNow() {
        guard active else { return }
        task?.cancel()
        task = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
            guard let self, self.active else { return }
            self.refreshApps()
            guard !self.rules.choices.isEmpty else { return }
            let denied = self.rules.followsWindows && !CGPreflightScreenCaptureAccess()
            if denied != self.permissionNeeded { self.permissionNeeded = denied }
            var apps: [String: URL] = [:]
            for id in self.rules.choices.keys {
                apps[id] = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
            }
            let result = await self.worker.resolve(
                rules: self.rules, running: RoutingAppCatalog.running(),
                targets: denied ? [] : self.targets, applications: apps
            )
            guard !Task.isCancelled, self.active else { return }
            self.apply(result)
        }
    }

    private func apply(_ routes: ResolvedRoutes) {
        do {
            try driver.setRoutes(routes)
            lastResolved = routes
            if issue != nil { issue = nil }
        } catch {
            issue = "Couldn’t apply app routing. Check the audio driver."
        }
    }

    private func screenTargets() -> [WindowAudioRouteResolver.Target] {
        let matched = speakers.map { uid in
            StudioDisplayScreenMatcher.screen(forAudioDeviceUID: uid)?
                .deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        }
        let spatial = DeviceMatching.displayPair(displays).map(\.id)
        let ids = WindowAudioRouteResolver.orderedScreens(matches: matched, spatial: spatial)
        guard ids.count == 2 else { return [] }
        return [.init(.left, CGDisplayBounds(ids[0])), .init(.right, CGDisplayBounds(ids[1]))]
    }
}
