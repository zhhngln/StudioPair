import AppKit
import CoreGraphics
import Foundation
import SwiftUI
import StudioPairCore

@MainActor
struct MenuBarView: View {
    @ObservedObject var state: AppState
    @State private var showingSettings = false
    @State private var copyFeedback: (id: UUID, message: String)?
    @FocusState private var navigationFocused: Bool

    private var bodyHeight: CGFloat {
        max(220, min(600, (NSScreen.main?.visibleFrame.height ?? 800) - 200))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: HardwareTheme.gap) {
            header
            if let issue = state.audioIssue {
                HStack(spacing: HardwareTheme.gap) {
                    InlineNote(issue)
                    Button(state.audioActionTitle) { state.retryAudio() }
                }
            }
            if showingSettings {
                ScrollView {
                    VStack(alignment: .leading, spacing: HardwareTheme.gap) { settingsView }
                }
                .frame(height: min(520, bodyHeight))
            } else {
                ViewThatFits(in: .vertical) {
                    VStack(alignment: .leading, spacing: HardwareTheme.gap) { mainView }
                        .fixedSize(horizontal: false, vertical: true)
                    ScrollView {
                        VStack(alignment: .leading, spacing: HardwareTheme.gap) { mainView }
                    }
                    .frame(height: bodyHeight)
                }
                .frame(maxHeight: bodyHeight)
            }
        }
        .font(HardwareTheme.label)
        .foregroundStyle(HardwareTheme.title)
        .buttonStyle(HardwareButtonStyle())
        .toggleStyle(HardwareToggleStyle())
        .tint(HardwareTheme.title)
        .padding(HardwareTheme.inset)
        .frame(width: 352, alignment: .top)
        .fixedSize(horizontal: false, vertical: true)
        .background(HardwareTheme.canvas)
        .background(PopoverSizer())
        .onChange(of: showingSettings) { _, _ in navigationFocused = true }
    }

    private var header: some View {
        HStack(spacing: HardwareTheme.gap) {
            VStack(alignment: .leading, spacing: 3) {
                Text(showingSettings ? "Settings" : "StudioPair")
                    .font(HardwareTheme.heading)
                    .accessibilityAddTraits(.isHeader)
                InlineNote(state.headerStatus)
                    .transaction { $0.disablesAnimations = true }
            }
            Button {
                showingSettings.toggle()
            } label: {
                if showingSettings {
                    Text("Done")
                } else {
                    Image(systemName: "gearshape")
                }
            }
            .focused($navigationFocused)
            .keyboardShortcut(showingSettings ? .escape : ",", modifiers: showingSettings ? [] : .command)
            .accessibilityLabel(showingSettings ? "Back to StudioPair" : "Settings")
            .help(showingSettings ? "Back to StudioPair (Esc)" : "Settings (⌘,)")
        }
        .padding(.horizontal, 2)
        .padding(.bottom, 4)
    }

    @ViewBuilder private var mainView: some View {
        DriverControls(state: state, compact: true)
        if let message = state.handoffMessage { InlineNote(message) }
        HardwareCard {
            HStack {
                if case .setMode(let next)? = state.command(for: .toggleMode) {
                    let title = next == .stereo ? "Switch to Stereo" : "Switch to Mirror"
                    Button {
                        state.perform(.toggleMode)
                    } label: {
                        HStack(spacing: 5) {
                            Text("Audio mode")
                            shortcutHint(.toggleMode)
                        }
                        .frame(minHeight: HardwareTheme.row)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(QuickAction.toggleMode.shortcut)
                    .accessibilityLabel(Text(title))
                    .help("\(title) (\(QuickAction.toggleMode.hint))")
                } else {
                    Text("Audio mode")
                }
                Spacer()
                SegmentedModeSwitch<AudioPairMode?>(
                    title: "Audio",
                    options: [(.stereo, "Stereo"), (.mirror, "Mirror"), (nil, "Off")],
                    selection: $state.audioModeSelection
                )
            }

            if state.isPaired || state.isDryRun {
                HStack(spacing: HardwareTheme.gap) {
                    toneButton(.left)
                    if state.isPaired {
                        Button {
                            state.perform(.swap)
                        } label: {
                            VStack(spacing: 3) {
                                Image(systemName: "arrow.left.arrow.right")
                                shortcutHint(.swap)
                            }
                            .padding(.vertical, 6)
                        }
                        .keyboardShortcut(QuickAction.swap.shortcut)
                        .disabled(state.command(for: .swap) == nil)
                        .help("Swap left and right speakers (\(QuickAction.swap.hint))")
                        .accessibilityLabel("Swap left and right speakers")
                    }
                    toneButton(.right)
                }
                if let issue = state.toneIssue {
                    InlineNote(issue)
                } else if !state.canTest {
                    InlineNote(state.isDryRun ? "Connect an audio output to play tones." : "Turn up the volume to test each channel.")
                } else if state.isPaired && state.pairMode == .mirror {
                    InlineNote("Both speakers play the same mix.")
                }
            }
            if state.isPaired {
                HStack(spacing: HardwareTheme.gap) {
                    Button {
                        state.toggleMute()
                    } label: {
                        Image(systemName: state.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .frame(width: 16)
                    }
                    .accessibilityLabel(state.muted ? "Unmute speakers" : "Mute speakers")
                    .help(state.muted ? "Unmute" : "Mute")
                    LevelSlider(title: "Volume", value: $state.volumeLevel)
                }
                if let issue = state.volumeIssue { InlineNote(issue) }
            }
        }

        HardwareCard {
            brightnessToggle
            if state.canAdjustBrightness {
                HStack(spacing: HardwareTheme.gap) {
                    Image(systemName: "sun.max.fill")
                        .frame(width: 32)
                        .accessibilityHidden(true)
                    LevelSlider(title: "Brightness", value: $state.brightnessLevel)
                }
            }
            if let issue = state.brightnessIssue { InlineNote(issue) }
        }

        HardwareCard {
            HStack {
                Text("Mic lock")
                Spacer()
                SegmentedModeSwitch(
                    title: "Microphone",
                    options: [(MicPin.left, "Left"), (.right, "Right"), (.off, "Off")],
                    selection: $state.microphoneSelection
                )
            }
            if let issue = state.micIssue { InlineNote(issue) }
        }

        keySyncRow
    }

    private func toneButton(_ side: TestToneSide) -> some View {
        let left = side == .left
        let action: QuickAction = left ? .testLeft : .testRight
        let title = left ? "Test left" : "Test right"
        let name = left ? state.leftDeviceName : state.rightDeviceName
        let playing = state.activeTestTone == side
        return Button {
            state.perform(action)
        } label: {
            VStack(spacing: 3) {
                HStack(spacing: 5) {
                    Image(systemName: playing ? "waveform" : "play.fill")
                        .font(.system(size: 10))
                        .frame(width: 12)
                    Text(title)
                    shortcutHint(action, selected: playing)
                }
                if state.isPaired {
                    Text(name)
                        .font(HardwareTheme.detail)
                        .foregroundStyle(playing ? HardwareTheme.canvas : HardwareTheme.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .buttonStyle(HardwareButtonStyle(selected: playing))
        .keyboardShortcut(action.shortcut)
        .disabled(state.command(for: action) == nil)
        .help(state.isPaired ? "\(title) · \(name)" : "\(title) on the current output")
        .accessibilityLabel(Text(state.isPaired ? "\(title), \(name)" : title))
        .accessibilityValue(playing ? "Playing" : "")
    }

    private func shortcutHint(_ action: QuickAction, selected: Bool = false) -> some View {
        Text(action.hint)
            .font(HardwareTheme.detail)
            .monospacedDigit()
            .foregroundStyle(selected ? HardwareTheme.canvas : HardwareTheme.secondary)
            .fixedSize()
            .accessibilityHidden(true)
    }

    private var brightnessToggle: some View {
        Toggle("Brightness sync", isOn: $state.syncBrightness)
    }

    private var keySyncRow: some View {
        HStack(spacing: HardwareTheme.gap) {
            Image(systemName: "keyboard")
                .accessibilityHidden(true)
            if state.halActive && !state.canAdjustBrightness {
                InlineNote("macOS handles volume keys.")
            } else if !state.isPaired && !state.canAdjustBrightness {
                InlineNote("Key sync idle")
            } else if state.eventTapActive {
                InlineNote(state.halActive ? "Brightness keys synced · Native volume" : "Key sync active")
            } else if !state.hasInputMonitoring {
                InlineNote(state.halActive || !state.isPaired
                           ? "Allow Input Monitoring for brightness keys."
                           : "Allow Input Monitoring to sync keys.")
                Button("Allow") { state.requestInputMonitoring() }
            } else if !state.hasAccessibility {
                InlineNote("Allow Accessibility to sync keys.")
                Button("Allow") { state.requestAccessibility() }
            } else {
                InlineNote("Key sync couldn’t start. Reopen StudioPair.")
            }
        }
        .frame(minHeight: HardwareTheme.row)
        .padding(.horizontal, 2)
    }

    @ViewBuilder private var settingsView: some View {
        DriverControls(state: state, compact: false)
        CharacterControls(state: state)
        AppRouteControls(routing: state.routing, active: state.halActive)
        HardwareCard {
            Toggle("Choose speakers manually", isOn: $state.useManualSpeakers)
            if state.preferManual {
                pickerRow(left: true)
                pickerRow(left: false)
                if state.outputs.count < 2 {
                    InlineNote("Connect two audio outputs to make a pair.")
                }
            }
        }

        HardwareCard {
            HStack {
                Text("L/R Balance Trim")
                Spacer()
                Button("Center") { state.setBalance(0) }
                    .disabled(state.balance == 0)
                    .accessibilityLabel("Center left and right balance")
            }
            LevelSlider(title: "L/R Balance Trim", value: $state.stereoBalance, centered: true)
                .help("Move toward the quieter speaker. Use the arrow keys for 1% steps.")
        }

        HardwareCard {
            brightnessToggle
            Toggle("Follow Control Center brightness", isOn: $state.followBrightness)
                .disabled(!state.brightnessSyncEnabled)
                .help("Follow brightness changes on the primary Studio Display, including automatic adjustments.")
            loginRow
        }

        HardwareCard {
            InlineNote(state.halActive
                       ? "Input Monitoring is optional for brightness keys. macOS handles volume and mute."
                       : "Input Monitoring is optional for brightness keys and driverless volume keys.")
            permissionRow("Input Monitoring", granted: state.hasInputMonitoring) { [state] in state.requestInputMonitoring() }
            permissionRow("Accessibility", granted: state.hasAccessibility) { [state] in state.requestAccessibility() }
        }

        HStack(spacing: HardwareTheme.gap) {
            Button {
                let copied = state.copyDiagnosticSummary()
                copyFeedback = (UUID(), copied ? "Copied" : "Copy failed")
            } label: {
                Text(copyFeedback?.message ?? "Copy Diagnostic Summary")
                    .font(HardwareTheme.action)
                    .foregroundStyle(copyFeedback == nil ? HardwareTheme.title : HardwareTheme.secondary)
                    .frame(minHeight: HardwareTheme.row)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Copy Diagnostic Summary")
            .accessibilityValue(Text(copyFeedback?.message ?? ""))
            .help("Copy pairing and audio details without device names or identifiers.")
            .task(id: copyFeedback?.id) { @MainActor in
                guard let id = copyFeedback?.id else { return }
                try? await Task.sleep(for: .milliseconds(1_500))
                guard !Task.isCancelled, copyFeedback?.id == id else { return }
                copyFeedback = nil
            }
            .onDisappear { copyFeedback = nil }
            Spacer()
            Button("Quit StudioPair") { state.quit() }
                .keyboardShortcut("q", modifiers: .command)
        }
        .padding(.horizontal, 2)
    }

    @ViewBuilder private var loginRow: some View {
        let login = state.launchAtLogin
        Toggle(isOn: $state.launchRequested) {
            HStack(spacing: HardwareTheme.gap) {
                Text("Launch at Login")
                Text(login.status.label)
                    .font(HardwareTheme.detail)
                    .foregroundStyle(HardwareTheme.secondary)
            }
        }
        .accessibilityValue(Text(login.status.label))
        .onAppear { state.refreshLaunchAtLogin() }

        if let error = login.errorMessage {
            InlineNote(error)
        } else if login.status == .notFound {
            InlineNote("macOS couldn’t find the login item. Open StudioPair from Applications and try again.")
        } else if login.status == .unavailable {
            InlineNote("macOS couldn’t determine the login item status.")
        }
        if login.status == .requiresApproval || login.errorMessage != nil {
            Button("Open Login Items in System Settings") { state.openLoginItems() }
        }
    }

    private func pickerRow(left: Bool) -> some View {
        let title = left ? "Left" : "Right"
        let id = left ? state.manualLeftID : state.manualRightID
        let other = left ? state.manualRightID : state.manualLeftID
        let selected = state.outputs.first { $0.id == id }
        let name = selected.map { state.outputName($0) } ?? (id.isEmpty ? "Choose speaker" : "Disconnected")
        return HStack(spacing: HardwareTheme.gap) {
            Text(title).frame(width: 40, alignment: .leading)
            Menu {
                ForEach(state.outputs) { output in
                    Button {
                        state.setManualSpeaker(output.id, left: left)
                    } label: {
                        if output.id == id {
                            Label(state.outputName(output), systemImage: "checkmark")
                        } else {
                            Text(state.outputName(output))
                        }
                    }
                    .disabled(output.id == other)
                }
            } label: {
                HStack {
                    Text(name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                }
                .font(HardwareTheme.action)
                .padding(.horizontal, 8)
                .frame(minHeight: HardwareTheme.row)
                .background(HardwareTheme.control, in: RoundedRectangle(cornerRadius: 6))
                .overlay {
                    RoundedRectangle(cornerRadius: 6).strokeBorder(HardwareTheme.border, lineWidth: 1)
                }
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .disabled(state.outputs.isEmpty)
            .accessibilityLabel(Text("\(title) speaker"))
            .accessibilityValue(Text(name))
            .help(name)
        }
    }

    private func permissionRow(
        _ title: String, granted: Bool, action: @escaping @MainActor @Sendable () -> Void
    ) -> some View {
        HStack {
            Text(title)
            Spacer()
            if granted {
                Label("Allowed", systemImage: "checkmark")
                    .font(HardwareTheme.detail)
                    .foregroundStyle(HardwareTheme.secondary)
            } else {
                Button("Allow") { action() }
                    .accessibilityLabel(Text("Allow \(title)"))
            }
        }
        .frame(minHeight: HardwareTheme.row)
    }
}

private extension QuickAction {
    var shortcut: KeyboardShortcut { KeyboardShortcut(KeyEquivalent(rawValue), modifiers: .command) }
}

// Project writable key paths through @ObservedObject. All writes stay on
// AppState's main actor and go through the same validated actions as before.
private extension AppState {
    var audioModeSelection: AudioPairMode? {
        get { audioSyncEnabled ? pairMode : nil }
        set { setAudioMode(newValue) }
    }

    var volumeLevel: Float {
        get { muted ? 0 : masterVolume }
        set { setMasterVolume(newValue) }
    }

    var brightnessLevel: Float {
        get { masterBrightness }
        set { setMasterBrightness(newValue) }
    }

    var microphoneSelection: MicPin {
        get { micPin }
        set { setMicPin(newValue) }
    }

    var syncBrightness: Bool {
        get { brightnessSyncEnabled }
        set { setBrightnessSyncEnabled(newValue) }
    }

    var useManualSpeakers: Bool {
        get { preferManual }
        set { setPreferManual(newValue) }
    }

    var stereoBalance: Float {
        get { balance }
        set { setBalance(newValue) }
    }

    var followBrightness: Bool {
        get { syncExternalBrightness }
        set { setSyncExternalBrightness(newValue) }
    }

    var launchRequested: Bool {
        get { launchAtLogin.isRequested }
        set { setLaunchAtLogin(newValue) }
    }
}
