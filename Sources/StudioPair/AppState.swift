import AppKit
import Combine
import CoreAudio
import CoreGraphics
import Foundation
import StudioPairCore

@MainActor
final class AppState: ObservableObject {
    @Published private(set) var statusTitle = "Checking speakers…"
    @Published private(set) var reconnectStatus = ReconnectStatus.idle
    @Published private(set) var isDryRun = false
    @Published private(set) var isPaired = false
    @Published private(set) var audioSyncEnabled = true
    @Published private(set) var brightnessSyncEnabled = true
    @Published private(set) var syncExternalBrightness = true
    @Published private(set) var pairMode: AudioPairMode = .stereo
    @Published private(set) var masterVolume: Float = 0.5
    @Published private(set) var balance: Float = 0
    @Published private(set) var muted = false
    @Published private(set) var masterBrightness: Float = 0.7
    @Published private(set) var micPin: MicPin = .off
    @Published private(set) var launchAtLogin = LaunchAtLoginState(status: .notRegistered)
    @Published private(set) var preferManual = false
    @Published private(set) var manualLeftID = ""
    @Published private(set) var manualRightID = ""
    @Published private(set) var outputs: [AudioEndpoint] = []
    @Published private(set) var hasInputMonitoring = false
    @Published private(set) var hasAccessibility = false
    @Published private(set) var eventTapActive = false
    @Published private(set) var canAdjustBrightness = false
    @Published private(set) var audioIssue: String?
    @Published private(set) var volumeIssue: String?
    @Published private(set) var brightnessIssue: String?
    @Published private(set) var micIssue: String?
    @Published private(set) var toneIssue: String?
    @Published private(set) var activeTestTone: TestToneSide?

    @Published private(set) var engine: AudioEngine?
    @Published private(set) var engineMode: EngineMode = .automatic
    @Published private(set) var character: RouterCharacter = .studioDisplay
    @Published private(set) var inventory = DriverInstaller.inventory(loaded: nil)
    @Published private(set) var maintenance: DriverInstaller.Action?
    @Published private(set) var driverMessage: String?
    @Published private(set) var handoffMessage: String?

    var halActive: Bool { engine == .hal && isPaired }
    var canRetryDriver: Bool { incompatibleInstance != nil && maintenance == nil && audioSyncEnabled }
    var headerStatus: String { reconnectStatus.message ?? statusTitle }
    var canTest: Bool { (isDryRun && !outputs.isEmpty) || (isPaired && !muted && masterVolume > VolumeMath.epsilon) }
    var audioActionTitle: String { route.isPaused ? "Use pair" : "Retry" }
    var leftDeviceName: String { leftOutput.map { outputName($0) } ?? "Disconnected" }
    var rightDeviceName: String { rightOutput.map { outputName($0) } ?? "Disconnected" }

    func outputName(_ output: AudioEndpoint) -> String {
        let matches = outputs.filter { $0.name == output.name }.sorted { $0.id < $1.id }
        guard matches.count > 1, let index = matches.firstIndex(of: output) else { return output.name }
        return "\(output.name) · \(index + 1)"
    }

    private let client = CoreAudioClient()
    private let driver = RouterAudioDriverManager()
    private(set) lazy var routing = AppRoutingController(driver: driver)
    private lazy var displayVolume = DisplayVolumeSession(client: client)
    private lazy var playbackMonitor = ProcessPlaybackMonitor { [weak self] in
        self?.changeSignal.fire()
        self?.routing.checkNow()
    }
    private let changeSignal = ChangeSignal()
    private var handoff: RouterConnectionHandoff?
    private var handoffTask: Task<Void, Never>?
    private var handoffTargets: [String] = []
    private var handoffMode: AudioPairMode?
    private var connection: Set<String> = []
    private var recoveryUsed = false
    private var incompatibleInstance: Int64?
    private var lastDriverInstance: Int64?
    private var volumeTask: Task<Void, Never>?
    private var priorOutput: String?
    private var savedLevel = false
    private let aggregate: AggregateDeviceManager
    private let tones = TestTonePlayer()
    private let brightnessBridge = DisplayServicesBridge()
    private let hud = HUDController()
    private let mediaKeys = MediaKeyTap()
    private let loginItem = MainAppLoginItem()
    private let listenerQueue = DispatchQueue(label: "app.studiopair.coreaudio")
    private var listeners: [AudioObjectPropertySelector: AudioObjectPropertyListenerBlock] = [:]
    private var observers = Set<AnyCancellable>()
    private var reconnect = ReconnectScheduler()
    private var lastReconnect = DiagnosticSummary.Reconnect.none
    private var refreshTask: Task<Void, Never>?
    private var statusTask: Task<Void, Never>?
    private var started = false
    private var sleeping = false
    private var running: Bool { started && !sleeping }

    private var route = OutputRoute()
    private var inputs: [AudioEndpoint] = []
    private var leftOutput: AudioEndpoint?
    private var rightOutput: AudioEndpoint?
    private var speakerIDs: (AudioEndpoint.OutputIdentity?, AudioEndpoint.OutputIdentity?) {
        (leftOutput?.outputIdentity, rightOutput?.outputIdentity)
    }
    private var lastLeftID: String?
    private var lastRightID: String?
    private var swapped = false
    private var displays: [DisplayEndpoint] = []
    private var brightnessEngine = BrightnessSyncEngine()

    init() {
        aggregate = AggregateDeviceManager(client: client)
        let defaults = UserDefaults.standard
        engineMode = EngineMode(rawValue: defaults.string(forKey: "app.studiopair.engine") ?? "") ?? .automatic
        character = RouterCharacter(rawValue: defaults.integer(forKey: "app.studiopair.character")) ?? .studioDisplay
        savedLevel = defaults.object(forKey: "masterVolume") != nil
        let saved = Preferences(defaults.dictionaryRepresentation())
        audioSyncEnabled = saved.audioSyncEnabled
        brightnessSyncEnabled = saved.brightnessSyncEnabled
        syncExternalBrightness = saved.syncExternalBrightness
        pairMode = saved.pairMode
        swapped = saved.swapped
        masterVolume = saved.masterVolume
        balance = saved.balance
        masterBrightness = saved.masterBrightness
        micPin = saved.micPin
        preferManual = saved.preferManual
        manualLeftID = saved.manualLeftID
        manualRightID = saved.manualRightID
        lastLeftID = saved.lastLeftID
        lastRightID = saved.lastRightID
    }

    func start() {
        guard !started else { return }
        started = true
        sleeping = false
        mediaKeys.onKey = { [weak self] key in self?.handleMediaKey(key) ?? false }
        driver.onStatus = { [weak self] in
            self?.changeSignal.fire()
            self?.scheduleRefresh(.poll)
        }
        driver.onVolume = { [weak self] in self?.scheduleVolumeRead() }
        observeSystem()
        refreshAll()
    }

    func stop() {
        guard started else { return }
        started = false
        cancelRefresh()
        observers.removeAll()
        for (selector, block) in listeners {
            client.removeListener(object: CoreAudioClient.system, selector: selector, queue: listenerQueue, block: block)
        }
        listeners.removeAll()
        mediaKeys.stop()
        stopTone()
        releaseOutput()
        driver.reset()
    }

    func command(for action: QuickAction) -> QuickAction.Command? {
        let mode = running && audioSyncEnabled && !route.isPaused ? pairMode : nil
        return action.command(mode: mode, isPaired: isPaired, canTest: canTest)
    }

    func perform(_ action: QuickAction) {
        guard let command = command(for: action) else { return }
        switch command {
        case .setMode(let mode): setAudioMode(mode)
        case .swap: swapLeftRight()
        case .testTone(let side): playTestTone(side)
        }
    }

    func setAudioMode(_ mode: AudioPairMode?) {
        audioSyncEnabled = mode != nil
        if let mode { pairMode = mode }
        retryAudio()
        persist()
    }

    func retryAudio() {
        driverMessage = nil
        incompatibleInstance = nil
        handoffMessage = nil
        cancelHandoff()
        if route.isPaused { route = OutputRoute() }
        stopTone()
        refreshAll()
    }

    func setBrightnessSyncEnabled(_ enabled: Bool) {
        brightnessSyncEnabled = enabled
        brightnessEngine = BrightnessSyncEngine()
        pollBrightness()
        refreshPermissions()
        persist()
    }

    func setSyncExternalBrightness(_ enabled: Bool) {
        syncExternalBrightness = enabled
        pollBrightness()
        persist()
    }

    private func swapLeftRight() {
        guard isPaired, let left = lastLeftID, let right = lastRightID else { return }
        let ids = PairingLogic.swap(leftID: left, rightID: right)
        lastLeftID = ids.leftID
        lastRightID = ids.rightID
        if preferManual {
            manualLeftID = ids.leftID
            manualRightID = ids.rightID
        } else {
            swapped.toggle()
        }
        retryAudio()
        persist()
    }

    private func playTestTone(_ side: TestToneSide) {
        guard canTest else { return }
        let current = client.defaultOutputDeviceID()
        let pairedID = halActive ? driver.deviceID : aggregate.aggregateDeviceID
        let valid = isPaired ? current == pairedID : outputs.contains { $0.deviceID == current }
        guard current != nil, valid else {
            toneIssue = "Audio output changed. Try again."
            scheduleRefresh()
            return
        }
        toneIssue = nil
        let playing = tones.play(left: side == .left) { [weak self] in
            self?.activeTestTone = nil
        }
        activeTestTone = playing ? side : nil
        if !playing { toneIssue = "Can’t play a tone. Check the current output." }
    }

    private func stopTone() {
        tones.stop()
        activeTestTone = nil
        toneIssue = nil
    }

    func toggleMute() {
        guard isPaired else { return }
        muted.toggle()
        if !applyVolume(muteChanged: true) { muted.toggle() }
    }

    func setMasterVolume(_ value: Float) {
        guard isPaired, value.isFinite else { return }
        let previous = (level: masterVolume, muted: muted)
        masterVolume = VolumeMath.clamp(value)
        muted = false
        if applyVolume(muteChanged: previous.muted) {
            savedLevel = true
            UserDefaults.standard.set(masterVolume, forKey: "masterVolume")
        } else {
            (masterVolume, muted) = previous
        }
    }

    func setBalance(_ value: Float) {
        guard value.isFinite else { return }
        let trim = BalanceTrim(value)
        guard trim.value != balance else { return }
        balance = trim.value
        applyVolume()
        UserDefaults.standard.set(trim.percent, forKey: Preferences.balanceTrimKey)
        UserDefaults.standard.removeObject(forKey: "balance")
    }

    func setMasterBrightness(_ value: Float) {
        guard canAdjustBrightness, value.isFinite else { return }
        if applyBrightness(value) { UserDefaults.standard.set(masterBrightness, forKey: "masterBrightness") }
    }

    func setMicPin(_ pin: MicPin) {
        micPin = pin
        persist()
        applyMicLock()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        launchAtLogin = .setEnabled(enabled, using: loginItem)
    }

    func openLoginItems() {
        loginItem.openSettings()
    }

    func refreshLaunchAtLogin() {
        let current = launchAtLogin.refreshed(from: loginItem)
        if current != launchAtLogin { launchAtLogin = current }
    }

    private var diagnosticAudio: DiagnosticSummary.Audio {
        guard audioSyncEnabled else { return .off }
        guard !route.isPaused else { return .paused }
        if isPaired, let leftOutput, let rightOutput {
            return .paired(mode: pairMode, left: leftOutput, right: rightOutput, manual: preferManual)
        }
        if let leftOutput, route.managedID == leftOutput.id { return .single(.left) }
        if let rightOutput, route.managedID == rightOutput.id { return .single(.right) }
        if audioIssue != nil || (leftOutput != nil && rightOutput != nil) { return .unavailable }
        return isDryRun ? .demo : .waiting
    }

    func copyDiagnosticSummary() -> Bool {
        refreshLaunchAtLogin()
        let bundle = Bundle.main
        var report = lastReconnect
        if audioSyncEnabled, !route.isPaused, refreshTask != nil {
            if reconnect.isWaking { report = .checking }
            if reconnect.retryCount > 0 { report = .retrying }
        }
        let text = DiagnosticSummary.format(
            version: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            build: bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
            displays: displays, audio: diagnosticAudio, balance: balance,
            launchAtLogin: launchAtLogin.status, lastReconnect: report,
            routing: .init(engine: engine, mode: engineMode, driver: inventory.status,
                           character: character, appCount: routing.rules.choices.count)
        )
        let pasteboard = NSPasteboard.general
        _ = pasteboard.clearContents()
        return pasteboard.setString(text, forType: .string)
    }

    func setPreferManual(_ enabled: Bool) {
        if enabled, manualLeftID.isEmpty, manualRightID.isEmpty, let leftOutput, let rightOutput {
            manualLeftID = leftOutput.id
            manualRightID = rightOutput.id
        }
        preferManual = enabled
        retryAudio()
        persist()
    }

    func setManualSpeaker(_ id: String, left: Bool) {
        guard preferManual, id != (left ? manualRightID : manualLeftID),
              outputs.contains(where: { $0.id == id }) else { return }
        if left { manualLeftID = id } else { manualRightID = id }
        retryAudio()
        persist()
    }

    func requestInputMonitoring() {
        PermissionChecker.requestInputMonitoring()
        PermissionChecker.openInputMonitoringSettings()
        refreshPermissions()
    }

    func requestAccessibility() {
        PermissionChecker.requestAccessibility()
        PermissionChecker.openAccessibilitySettings()
        refreshPermissions()
    }

    func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - System changes

    private func observeSystem() {
        let selectors: [AudioObjectPropertySelector] = [
            kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice,
            kAudioHardwarePropertyDefaultInputDevice, kAudioHardwarePropertyServiceRestarted
        ]
        for selector in selectors {
            listeners[selector] = client.addListener(object: CoreAudioClient.system, selector: selector, queue: listenerQueue) { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.running else { return }
                    if selector == kAudioHardwarePropertyDefaultInputDevice {
                        self.applyMicLock()
                    } else {
                        if selector == kAudioHardwarePropertyDefaultOutputDevice {
                            self.observeDefaultChange()
                        } else if selector == kAudioHardwarePropertyServiceRestarted {
                            self.resetDriverSession()
                        }
                        self.changeSignal.fire()
                        self.scheduleRefresh()
                    }
                }
            }
        }

        // AppKit posts the settled layout and owns the notification lifetime.
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.scheduleRefresh() }
            .store(in: &observers)

        let workspace = NSWorkspace.shared.notificationCenter
        for notification in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification,
                             NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspace.publisher(for: notification)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.routing.checkNow() }
                .store(in: &observers)
        }
        workspace.publisher(for: NSWorkspace.willSleepNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.sleeping = true
                self?.cancelHandoff()
                self?.routing.stop()
                self?.playbackMonitor.stop()
                self?.cancelRefresh()
                self?.mediaKeys.stop()
                self?.stopTone()
            }
            .store(in: &observers)

        workspace.publisher(for: NSWorkspace.didWakeNotification)
            .merge(with: workspace.publisher(for: NSWorkspace.screensDidWakeNotification))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.handleWake() }
            .store(in: &observers)

        Timer.publish(every: 0.75, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in self?.pollBrightness() }
            .store(in: &observers)
        Timer.publish(every: 2, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in
                guard let self, self.running else { return }
                self.refreshPermissions()
                if self.refreshInventory() { self.scheduleRefresh(.poll) }
                if self.halActive {
                    self.routing.refreshApps()
                    self.readNativeVolume()
                }
                if self.listeners.count != selectors.count { self.scheduleRefresh(.poll) }
            }
            .store(in: &observers)
    }

    private func cancelRefresh() {
        refreshTask?.cancel()
        refreshTask = nil
        reconnect.cancel()
        updateReconnectStatus(.reset)
    }

    private func scheduleRefresh(_ event: ReconnectScheduler.Event = .hotPlug) {
        guard running, let request = reconnect.schedule(event, at: ContinuousClock().now) else { return }
        scheduleRefreshTask(request)
    }

    private func scheduleRefreshTask(_ request: ReconnectScheduler.Request) {
        refreshTask?.cancel()
        refreshTask = Task { @MainActor [weak self] in
            let clock = ContinuousClock()
            try? await Task.sleep(until: request.deadline, clock: clock)
            guard !Task.isCancelled, let self, self.running,
                  self.reconnect.begin(request, at: clock.now) else { return }
            self.refreshTask = nil
            self.refreshAll(automatic: true)
        }
    }

    private func handleWake() {
        guard started else { return }
        sleeping = false
        if !reconnect.isWaking {
            if reconnectStatus != .retrying { updateReconnectStatus(.wake) }
            brightnessEngine = BrightnessSyncEngine()
            refreshPermissions()
        }
        scheduleRefresh(.wake)
    }

    private func updateReconnectStatus(_ event: ReconnectStatus.Event) {
        let next = running && audioSyncEnabled && !route.isPaused ? reconnectStatus.next(event) : .idle
        guard next != reconnectStatus else { return }
        statusTask?.cancel()
        statusTask = nil
        reconnectStatus = next
        guard let duration = next.displayDuration else { return }
        statusTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.updateReconnectStatus(.expired)
        }
    }

    private enum RefreshResult {
        case refreshed
        case settling
        case failed(String)
    }

    private func refreshAll(automatic: Bool = false) {
        guard running, maintenance == nil else { return }
        _ = refreshInventory()
        if !automatic {
            cancelRefresh()
            reconnect.beginImmediately()
        }
        defer { refreshPermissions() }
        let wasPaired = isPaired
        let previous = speakerIDs
        let recovering = reconnect.isWaking || reconnect.retryCount > 0 || (audioIssue != nil && !route.isPaused)
        let result = refreshDevices(automatic: automatic)
        let now = ContinuousClock().now
        switch result {
        case .refreshed:
            _ = reconnect.finish(succeeded: true, at: now)
            let changed = previous != speakerIDs
            if audioSyncEnabled, !route.isPaused,
               recovering || (automatic && (wasPaired != isPaired || (isPaired && changed))) {
                lastReconnect = isPaired ? .connected : .disconnected
            }
            if automatic {
                updateReconnectStatus(.refreshed(
                    wasPaired: wasPaired, isPaired: isPaired, endpointsChanged: changed
                ))
            }
        case .settling:
            if reconnect.retryCount >= 2 { updateReconnectStatus(.enumerationFailed) }
            if let retry = reconnect.finish(succeeded: false, at: now) {
                scheduleRefreshTask(retry)
            }
        case .failed(let issue):
            if audioSyncEnabled, !route.isPaused,
               let retry = reconnect.finish(succeeded: false, at: now) {
                updateReconnectStatus(.enumerationFailed)
                scheduleRefreshTask(retry)
            } else {
                if !audioSyncEnabled || route.isPaused {
                    reconnect.cancel()
                } else {
                    lastReconnect = .failed
                    if !isPaired { statusTitle = "Pair unavailable" }
                }
                updateReconnectStatus(.reset)
                audioIssue = issue
            }
        }
    }

    private func refreshDevices(automatic: Bool) -> RefreshResult {
        guard let screens = DisplayEnumerator.onlineDisplays(previous: displays) else {
            if !audioSyncEnabled { releaseOutput() }
            return .failed("Can’t read the display list.")
        }
        let hasLayout = !DeviceMatching.displayPair(screens).isEmpty
        if reconnect.shouldWaitForLayout(hadLayout: !DeviceMatching.displayPair(displays).isEmpty, hasLayout: hasLayout) {
            return .settling
        }
        if !preferManual, DeviceMatching.identicalDisplaysExchangedSides(previous: displays, current: screens) {
            swapped.toggle()
            UserDefaults.standard.set(swapped, forKey: "swapped")
        }
        if screens != displays { brightnessEngine = BrightnessSyncEngine() }
        displays = screens
        pollBrightness()

        guard let endpoints = client.snapshotEndpoints() else {
            if !audioSyncEnabled { releaseOutput() }
            return .failed("Can’t read the audio device list.")
        }
        let devices = endpoints.filter { !AudioIdentifiers.virtualOutputs.contains($0.id) }
        outputs = DeviceMatching.uniqueEndpoints(devices.filter(\.hasOutput))
        inputs = DeviceMatching.uniqueEndpoints(devices.filter(\.hasInput))
        let hasHistory = lastLeftID != nil && lastRightID != nil
        let snapshot = PairingLogic.resolve(
            outputs: outputs, displays: displays, previousDefaultID: route.previousID,
            manualLeftID: manualLeftID, manualRightID: manualRightID, preferManual: preferManual,
            wasPaired: route.managedID != nil, lastLeftID: lastLeftID, lastRightID: lastRightID,
            swapped: hasLayout || !hasHistory ? swapped : nil
        )
        if automatic, audioSyncEnabled, !route.isPaused,
           reconnect.shouldWaitForPair(snapshot, wasPaired: isPaired, hasLayout: hasLayout) {
            return .settling
        }
        let current = currentOutputID
        let connected = Set(outputs.filter(\.isStudioDisplay).map(\.id))
        if connected.count < 2, !connection.isEmpty {
            connection.removeAll()
            if incompatibleInstance != nil {
                // A failed preparation applies only to this connection.
                incompatibleInstance = nil
                driverMessage = nil
                _ = refreshInventory()
            }
            recoveryUsed = false
            handoffMessage = nil
        }
        if route.isPaused, connected.count >= 2, connection.isEmpty, !preferManual,
           engineMode == .automatic, case .installed = inventory.status {
            route = OutputRoute()
        }
        if !reconnect.isWaking && handoff?.isSwitchingOutput != true {
            let managedAvailable = endpoints.contains { $0.hasOutput && $0.id == route.managedID }
            let livePair = isPaired && outputs.contains { $0.outputIdentity == leftOutput?.outputIdentity }
                && outputs.contains { $0.outputIdentity == rightOutput?.outputIdentity }
            let managesPair = route.managedID.map(AudioIdentifiers.virtualOutputs.contains) ?? false
            route.observe(currentID: current, managedDeviceAvailable: managedAvailable && (!managesPair || livePair))
        }
        let result = apply(snapshot, current: current)
        applyMicLock()
        return result
    }

    // MARK: - Audio routing

    private var currentOutputID: String? {
        client.defaultOutputDeviceID().flatMap { client.uid(for: $0) }
    }

    private func apply(_ snapshot: PairingSnapshot, current: String?) -> RefreshResult {
        let left = outputs.first { $0.id == snapshot.leftID }
        let right = outputs.first { $0.id == snapshot.rightID }
        let changed = speakerIDs != (left?.outputIdentity, right?.outputIdentity)
        if changed { stopTone() }
        leftOutput = left
        rightOutput = right
        isDryRun = snapshot.isDryRun && audioSyncEnabled
        audioIssue = nil
        let wasActive = isPaired
        if changed { volumeIssue = nil }

        guard audioSyncEnabled else {
            statusTitle = "Audio sync off"
            releaseOutput()
            return .refreshed
        }
        guard !route.isPaused else {
            stopHAL(hide: engineMode == .driverless)
            engine = nil
            isPaired = false
            statusTitle = "Audio sync paused"
            audioIssue = "Another output is selected."
            return .refreshed
        }

        switch snapshot.status {
        case .paired(let leftID, let rightID):
            if let left, let right,
               AudioEngine.select(mode: engineMode, driver: inventory.status, speakers: [left, right]) == .hal {
                return useHAL(pair: [left, right], current: current)
            }
            stopHAL(hide: true)
            let oldAggregate = aggregate.aggregateDeviceID
            guard let left, let right,
                  let created = aggregate.createPair(left: left, right: right, mode: pairMode),
                  client.setDefaultOutputDevice(created) else {
                isPaired = false
                statusTitle = "Pair unavailable"
                return .failed("Check both speakers and retry.")
            }
            route.didSelect(OutputRoute.aggregateID, replacing: current)
            engine = .aggregate
            isPaired = true
            statusTitle = snapshot.usedManualSelection ? "Paired · Manual speakers" : "Paired · Studio Displays"
            if lastLeftID != leftID || lastRightID != rightID {
                lastLeftID = leftID
                lastRightID = rightID
                persist()
            }
            if changed || !wasActive || oldAggregate != created || current != OutputRoute.aggregateID {
                applyVolume()
            }
        case .singleFailover(let id, let name):
            let leavingHAL = engine == .hal
            stopHAL(hide: engineMode == .driverless)
            engine = nil
            isPaired = false
            statusTitle = "One speaker connected"
            if let remaining = left ?? right, client.setDefaultOutputDevice(remaining.deviceID) {
                if route.managedID != id, !leavingHAL || !isBusy(id) {
                    // Full pan may have left the survivor at zero.
                    _ = client.setVolume(muted ? 0 : masterVolume, muted: muted, on: remaining)
                }
                route.didSelect(id, replacing: current)
                statusTitle = "Playing on \(name)"
            } else {
                return .failed("Can’t select the remaining speaker.")
            }
            if aggregate.aggregateDeviceID != nil, !aggregate.destroyExisting() {
                return .failed("Can’t remove the old pair.")
            }
        case .restorePreviousDefault, .waitingForTwo, .dryRun:
            releaseOutput()
            if preferManual {
                statusTitle = "Choose two available speakers in Settings"
            } else if isDryRun {
                statusTitle = "Demo · Tones use the current output"
            } else {
                statusTitle = "Waiting for two Studio Display speakers"
            }
        }
        return .refreshed
    }

    private func releaseOutput() {
        var available = Set(outputs.map(\.id))
        if driver.deviceID != nil { available.insert(AudioIdentifiers.device) }
        if let id = aggregate.aggregateDeviceID, client.uid(for: id) == OutputRoute.aggregateID {
            available.insert(OutputRoute.aggregateID)
        }
        if let id = route.restoreID(currentID: currentOutputID, available: available),
           let device = client.deviceID(forUID: id), !client.setDefaultOutputDevice(device) {
            audioIssue = "Can’t restore the previous output."
        }
        stopHAL(hide: !audioSyncEnabled || engineMode == .driverless)
        engine = nil
        if aggregate.aggregateDeviceID != nil, !aggregate.destroyExisting() {
            audioIssue = "Can’t remove the old pair."
        }
        route = OutputRoute()
        isPaired = false
    }

    @discardableResult
    private func applyVolume(muteChanged: Bool = false) -> Bool {
        guard running, audioSyncEnabled, isPaired else { return false }
        if halActive {
            guard currentOutputID == AudioIdentifiers.device else { return false }
            do {
                try driver.setVolume(masterVolume, balance: balance, muted: muted)
                volumeIssue = nil
                return true
            } catch {
                volumeIssue = "Couldn’t change StudioPair volume."
                return false
            }
        }
        guard let leftOutput, let rightOutput,
              let aggregateID = aggregate.aggregateDeviceID,
              client.defaultOutputDeviceID() == aggregateID else { return false }
        let levels = VolumeMath.appliedVolumes(master: masterVolume, balance: balance, muted: muted)
        let left = client.setVolume(levels.left, muted: muted, on: leftOutput, muteChanged: muteChanged)
        let right = client.setVolume(levels.right, muted: muted, on: rightOutput, muteChanged: muteChanged)
        volumeIssue = left && right ? nil : "Volume control isn’t available on both speakers."
        return left || right
    }

    private func applyMicLock() {
        guard running else { return }
        micIssue = nil
        guard micPin != .off else { return }
        let pinned = DeviceMatching.microphone(
            pin: micPin, devices: inputs + outputs,
            leftSpeakerID: preferManual ? manualLeftID : leftOutput?.id,
            rightSpeakerID: preferManual ? manualRightID : rightOutput?.id, displays: displays
        )
        guard let pinned else {
            micIssue = "Waiting for the selected microphone."
            return
        }
        let current = client.defaultInputDeviceID().flatMap { client.uid(for: $0) }
        guard MicLockLogic.restoredInputID(
            pin: micPin, pinnedDeviceID: pinned.id, currentDefaultID: current,
            availableInputIDs: Set(inputs.map(\.id)), lockEnabled: true, userOverrideActive: false
        ) != nil else { return }
        if client.uid(for: pinned.deviceID) != pinned.id || !client.setDefaultInputDevice(pinned.deviceID) {
            micIssue = "Can’t select the microphone. Check Sound settings."
        }
    }

    // MARK: - Brightness

    private func updateBrightnessAvailability(_ issue: String?) {
        let enabled = brightnessSyncEnabled && issue == nil
        if brightnessIssue != issue { brightnessIssue = issue }
        if canAdjustBrightness != enabled { canAdjustBrightness = enabled }
    }

    private func pollBrightness() {
        guard running else { return }
        guard brightnessSyncEnabled else {
            updateBrightnessAvailability(nil)
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        guard !brightnessEngine.isSettling(at: now) else { return }
        let pair = DeviceMatching.brightnessTargets(displays)
        guard let primary = pair.first, let secondary = pair.last else {
            updateBrightnessAvailability("Connect two Studio Displays to sync brightness.")
            return
        }
        guard let source = brightnessBridge.brightness(of: primary.id),
              let target = brightnessBridge.brightness(of: secondary.id) else {
            updateBrightnessAvailability("Brightness control is unavailable on this pair.")
            return
        }
        if masterBrightness != source { masterBrightness = source }
        if brightnessEngine.shouldMirror(primary: source, secondary: target, now: now, syncExternal: syncExternalBrightness) {
            guard brightnessBridge.setBrightness(source, on: secondary.id) else {
                updateBrightnessAvailability("Can’t update the second display.")
                return
            }
            brightnessEngine.recordWrite(primary: source, secondary: source, at: now)
        }
        updateBrightnessAvailability(nil)
    }

    private func applyBrightness(_ value: Float) -> Bool {
        let pair = DeviceMatching.brightnessTargets(displays)
        guard running, brightnessSyncEnabled, canAdjustBrightness, pair.count == 2,
              pair.allSatisfy({ brightnessBridge.canChangeBrightness($0.id) }) else { return false }
        let level = BrightnessSyncEngine.clamp(value)
        let results = pair.map { brightnessBridge.setBrightness(level, on: $0.id) }
        if results.contains(false) {
            updateBrightnessAvailability("Can’t update both displays.")
        }
        guard results.contains(true) else { return false }
        masterBrightness = level
        brightnessEngine.recordWrite(primary: level, secondary: level, at: ProcessInfo.processInfo.systemUptime)
        return true
    }

    // MARK: - Media keys and preferences

    private func handleMediaKey(_ key: MediaKey) -> Bool {
        guard running else { return false }
        switch key {
        case .soundUp, .soundDown, .mute:
            guard isPaired, audioSyncEnabled, !halActive else { return false }
            let previous = (level: masterVolume, muted: muted)
            if key == .mute {
                muted.toggle()
            } else {
                muted = false
                masterVolume = VolumeMath.stepped(master: masterVolume, direction: key == .soundUp ? 1 : -1)
            }
            guard applyVolume(muteChanged: previous.muted != muted) else {
                (masterVolume, muted) = previous
                return false
            }
            hud.show(kind: muted ? .mute : .volume, value: masterVolume, muted: muted)
            UserDefaults.standard.set(masterVolume, forKey: "masterVolume")
        case .brightnessUp, .brightnessDown:
            let value = BrightnessSyncEngine.stepped(masterBrightness, direction: key == .brightnessUp ? 1 : -1)
            guard applyBrightness(value) else { return false }
            hud.show(kind: .brightness, value: masterBrightness)
            UserDefaults.standard.set(masterBrightness, forKey: "masterBrightness")
        }
        return true
    }

    private func refreshPermissions() {
        let monitoring = PermissionChecker.hasInputMonitoring()
        let accessibility = PermissionChecker.hasAccessibility()
        if hasInputMonitoring != monitoring { hasInputMonitoring = monitoring }
        if hasAccessibility != accessibility { hasAccessibility = accessibility }
        if ((isPaired && !halActive) || canAdjustBrightness) && (monitoring || accessibility) {
            if !mediaKeys.isRunning { _ = mediaKeys.start() }
        } else {
            mediaKeys.stop()
        }
        if eventTapActive != mediaKeys.isRunning { eventTapActive = mediaKeys.isRunning }
        refreshLaunchAtLogin()
    }

    private func persist() {
        let defaults = UserDefaults.standard
        defaults.set(audioSyncEnabled, forKey: "audioSyncEnabled")
        defaults.set(brightnessSyncEnabled, forKey: "brightnessSyncEnabled")
        defaults.set(syncExternalBrightness, forKey: "syncExternalBrightness")
        defaults.set(pairMode.rawValue, forKey: "pairMode")
        defaults.set(swapped, forKey: "swapped")
        defaults.set(masterVolume, forKey: "masterVolume")
        defaults.set(masterBrightness, forKey: "masterBrightness")
        defaults.set(micPin.rawValue, forKey: "micPin")
        defaults.set(preferManual, forKey: "preferManual")
        defaults.set(manualLeftID, forKey: "manualLeftID")
        defaults.set(manualRightID, forKey: "manualRightID")
        defaults.set(lastLeftID, forKey: "lastLeftID")
        defaults.set(lastRightID, forKey: "lastRightID")
    }
}

// MARK: - Driver lifecycle and default-output ownership

extension AppState {
    func setEngineMode(_ mode: EngineMode) {
        guard mode != engineMode, maintenance == nil else { return }
        engineMode = mode
        driverMessage = nil
        UserDefaults.standard.set(mode.rawValue, forKey: "app.studiopair.engine")
        incompatibleInstance = nil
        cancelHandoff()
        stopTone()
        refreshAll()
    }

    func setCharacter(_ value: RouterCharacter) {
        guard halActive, value != character else { return }
        character = value
        UserDefaults.standard.set(value.rawValue, forKey: "app.studiopair.character")
        refreshAll()
    }

    func maintainDriver(_ action: DriverInstaller.Action) {
        guard maintenance == nil, action == .uninstall ? inventory.canRemove : inventory.canInstall else { return }
        let previousInstance = driver.status()?.instance
        maintenance = action
        driverMessage = nil
        cancelRefresh()
        cancelHandoff()
        stopTone()
        Task { @MainActor [weak self] in
            do {
                try await Task.detached(priority: .userInitiated) { try DriverInstaller.perform(action) }.value
                guard let self, self.started else { return }
                self.resetDriverSession()
                self.driverMessage = "Waiting for Core Audio…"
                // A same-version repair must also load a fresh HAL instance.
                var confirmed = false
                for _ in 0..<120 {
                    try await Task.sleep(for: .milliseconds(250))
                    guard self.started else { return }
                    _ = self.refreshInventory()
                    if action == .uninstall {
                        confirmed = self.lastDriverInstance == nil
                    } else if self.lastDriverInstance != previousInstance, case .installed = self.inventory.status {
                        confirmed = true
                    }
                    if confirmed { break }
                }
                if !confirmed, action != .uninstall, self.lastDriverInstance == previousInstance {
                    self.incompatibleInstance = previousInstance
                }
                self.driverMessage = confirmed ? nil : "Couldn’t confirm the driver change. If this continues, restart your Mac."
            } catch DriverInstaller.Failure.cancelled {
                self?.driverMessage = "Administrator approval cancelled."
            } catch {
                self?.driverMessage = "Driver maintenance failed. Check the packaged app and try again."
            }
            guard let self, self.started else { return }
            self.maintenance = nil
            self.scheduleRefresh(.wake)
        }
    }

    private func discardDriverInstance() {
        cancelHandoff()
        volumeTask?.cancel()
        routing.stop()
        playbackMonitor.stop()
        driver.reset()
        if engine == .hal {
            engine = nil
            isPaired = false
        }
    }

    private func resetDriverSession() {
        discardDriverInstance()
        incompatibleInstance = nil
        lastDriverInstance = nil
        if running { scheduleRefresh(.wake) }
    }

    private func refreshInventory() -> Bool {
        let live = driver.status()
        let changed = live?.instance != lastDriverInstance
        if changed {
            // A restart may reuse object IDs. Discard stale observers and
            // never adopt the new driver's initial full-scale volume.
            if lastDriverInstance != nil { discardDriverInstance() }
            lastDriverInstance = live?.instance
            if live != nil { incompatibleInstance = nil }
        }
        driver.observe(live)
        var next = DriverInstaller.inventory(loaded: live)
        if changed, maintenance == nil, live != nil || next.status == .notInstalled {
            driverMessage = nil
        }
        if let live, live.instance == incompatibleInstance, case .installed = next.status {
            next = DriverInventory(status: .incompatible(live.driverVersion), canInstall: next.canInstall,
                                   canRemove: next.canRemove, otherDriverPresent: next.otherDriverPresent)
        }
        guard next != inventory else { return changed }
        inventory = next
        return true
    }

    private func observeDefaultChange() {
        let uid = currentOutputID
        handoff?.observeDefaultOutput(uid)
        if let uid, !AudioIdentifiers.virtualOutputs.contains(uid) {
            priorOutput = uid
        }
    }

    private func cancelHandoff() {
        handoff?.cancel()
        handoffTask?.cancel()
        handoff = nil
        handoffTask = nil
        handoffTargets = []
        handoffMode = nil
        changeSignal.fire()
    }

    private func isBusy(_ uid: String) -> Bool {
        ProcessAudioPlayback.busyDisplays([uid], host: driver.status()?.hostProcessID)?.contains(uid) ?? true
    }

    private func stopHAL(hide: Bool) {
        let wasUsingHAL = engine == .hal || handoff != nil || driver.hasConfiguration
        cancelHandoff()
        volumeTask?.cancel()
        playbackMonitor.stop()
        if wasUsingHAL { routing.stop() }
        let live = driver.status()
        if wasUsingHAL || live?.hardwareVolume == true || (hide && live?.published == true) {
            driver.release(hide: hide)
        } else if hide, inventory.canRemove, live == nil {
            try? driver.publish(false)
        }
        displayVolume.restore(available: outputs, host: live?.hostProcessID)
        if engine == .hal {
            engine = nil
            isPaired = false
        }
    }

    private func useHAL(pair: [AudioEndpoint], current: String?) -> RefreshResult {
        let targets = pair.map(\.id)
        let mode = pairMode
        if Set(targets) != connection {
            connection = Set(targets)
            handoffMessage = nil
            recoveryUsed = false
        }
        if handoffTargets != targets || handoffMode != mode { cancelHandoff() }
        if handoff?.isSwitchingOutput == true { return .refreshed }
        if halActive, current == AudioIdentifiers.device,
           driver.status()?.isReady(deviceUIDs: targets, mode: mode) == true {
            do {
                try driver.configure(targets, mode: mode, character: character, routes: routing.current)
                driver.observeVolume()
                try driver.setHardwareVolume(true)
                playbackMonitor.start()
                routing.start(speakers: targets, displays: displays)
                readNativeVolume()
                return .refreshed
            } catch {
                return driverUnavailable()
            }
        }

        cancelHandoff()
        if !halActive { statusTitle = "Preparing StudioPair…" }
        let previous = PlaybackPolicy.recoveryOutput(
            current == AudioIdentifiers.device ? priorOutput : current, targets: targets
        )
        if let previous { priorOutput = previous }
        let attempt = RouterConnectionHandoff(previousOutputUID: previous, initialDefaultUID: current,
                                               routerUID: AudioIdentifiers.device)
        handoff = attempt
        handoffTargets = targets
        handoffMode = mode
        let signal = changeSignal
        playbackMonitor.start()
        handoffTask = Task { @MainActor [weak self] in
            guard let self, self.handoff === attempt else { return }
            defer {
                if self.handoff === attempt {
                    self.handoff = nil
                    self.handoffTask = nil
                    self.scheduleRefresh(.poll)
                }
            }
            do {
                try await attempt.run(.init(
                    snapshot: {
                        let connected = self.running && self.pairMode == mode && pair.allSatisfy {
                            self.client.uid(for: $0.deviceID) == $0.id
                        }
                        let ready = self.driver.status()?.isReady(deviceUIDs: targets, mode: mode) == true
                            && self.driver.deviceID != nil
                        return .init(displaysConnected: connected, targetReady: ready,
                                     defaultOutputUID: self.currentOutputID,
                                     playback: attempt.isSwitchingOutput ? [] : ProcessAudioPlayback.activeOutputs())
                    },
                    prepare: {
                        try self.driver.configure(targets, mode: mode, character: self.character, routes: self.routing.current)
                    },
                    activate: {
                        try self.activateHAL(pair, replacing: current)
                    },
                    selectPreviousOutput: {
                        guard !self.recoveryUsed, self.currentOutputID == AudioIdentifiers.device,
                              let previous, let id = self.client.deviceID(forUID: previous),
                              CoreAudioProperty.read(from: id, selector: kAudioDevicePropertyDeviceIsAlive,
                                                     as: UInt32.self) == 1 else {
                            throw RouterConnectionHandoff.Failure.playbackDidNotFollow
                        }
                        self.recoveryUsed = true
                        guard self.client.setDefaultOutputDevice(id) else {
                            throw RouterConnectionHandoff.Failure.playbackDidNotFollow
                        }
                    },
                    supportsPlaybackVerification: previous != nil && !self.recoveryUsed,
                    waitForChange: { reason in
                        switch reason {
                        case .readiness: try await signal.wait(timeout: 250_000_000)
                        case .playbackConfirmation: try await Task.sleep(for: .seconds(1))
                        case .playbackIdle: try await signal.wait(timeout: 60_000_000_000)
                        }
                    }
                ))
            } catch is CancellationError {
                // A manual choice during readiness or the 250 ms recovery gap
                // also wins when there was no managed output to observe yet.
                if self.handoff === attempt, attempt.isCancelled, let id = self.currentOutputID,
                   !AudioIdentifiers.virtualOutputs.contains(id),
                   pair.allSatisfy({ self.client.uid(for: $0.deviceID) == $0.id }) {
                    self.route.pause(for: id)
                }
            } catch RouterConnectionHandoff.Failure.playbackDidNotFollow {
                self.handoffMessage = "An app kept its own output. Choose System Default in that app to use the pair."
            } catch {
                if self.handoff === attempt { _ = self.driverUnavailable() }
            }
        }
        return .refreshed
    }

    private func driverUnavailable() -> RefreshResult {
        incompatibleInstance = driver.status()?.instance
        stopHAL(hide: true)
        driverMessage = "StudioPair couldn’t start the HAL output. Retrying will check both displays again."
        scheduleRefresh(.hotPlug)
        return .failed("Couldn’t start the audio driver.")
    }

    private func activateHAL(_ pair: [AudioEndpoint], replacing previous: String?) throws {
        let targets = pair.map(\.id)
        guard let device = driver.deviceID, client.uid(for: device) == AudioIdentifiers.device,
              driver.status()?.isReady(deviceUIDs: targets, mode: pairMode) == true
        else { throw RouterAudioDriverManager.Failure.output }
        displayVolume.restore(available: outputs, keeping: Set(targets), host: driver.status()?.hostProcessID)
        let captured = displayVolume.capture(pair)
        let native = halActive || (previous == AudioIdentifiers.device && driver.status()?.hardwareVolume == true)
            ? driver.volume() : nil
        let level = RouterVolume.activation(saved: savedLevel ? masterVolume : nil,
                                            current: native?.level, captured: captured)
        let silent = native?.muted ?? muted
        // Keep software attenuation until the physical targets are ready and
        // the virtual device is actually selected. The driver checks each
        // display for direct playback before handing over its volume.
        try driver.setVolume(level, balance: balance, muted: silent)
        guard client.setDefaultOutputDevice(device) else { throw RouterAudioDriverManager.Failure.output }
        route.didSelect(AudioIdentifiers.device, replacing: previous)
        try driver.setHardwareVolume(true)
        guard aggregate.destroyExisting() else { throw RouterAudioDriverManager.Failure.output }
        engine = .hal
        isPaired = true
        lastLeftID = targets[0]
        lastRightID = targets[1]
        masterVolume = level
        driverMessage = nil
        savedLevel = true
        muted = silent
        volumeIssue = nil
        audioIssue = nil
        lastReconnect = .connected
        statusTitle = "Paired · StudioPair HAL"
        driver.observeVolume()
        routing.start(speakers: targets, displays: displays)
        refreshPermissions()
        persist()
    }

    private func scheduleVolumeRead() {
        volumeTask?.cancel()
        volumeTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .milliseconds(40)) } catch { return }
            self?.readNativeVolume()
        }
    }

    private func readNativeVolume() {
        guard running, maintenance == nil, halActive, currentOutputID == AudioIdentifiers.device,
              let live = driver.status(), live.instance == lastDriverInstance, live.hardwareVolume,
              let native = driver.volume() else { return }
        if muted != native.muted { muted = native.muted }
        if abs(masterVolume - native.level) >= VolumeMath.epsilon {
            masterVolume = native.level
            UserDefaults.standard.set(masterVolume, forKey: "masterVolume")
        }
        // System controls may set both channels to the same value. Reapply the
        // persisted trim around the louder side. Equal values cause no writes.
        if balance != 0 { applyVolume() }
    }
}
