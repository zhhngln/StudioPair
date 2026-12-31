import CoreGraphics
import StudioPairCore
import SwiftUI

@MainActor
struct DriverControls: View {
    @ObservedObject var state: AppState
    let compact: Bool

    private var activeLabel: String {
        if let engine = state.engine { return engine.rawValue }
        return state.engineMode.rawValue
    }

    var body: some View {
        HardwareCard {
            if !compact {
                HStack {
                    Text("Audio engine")
                    Spacer()
                    SegmentedModeSwitch(
                        title: "Audio engine",
                        options: EngineMode.allCases.map { ($0, $0.rawValue) },
                        selection: $state.engineModeSelection
                    )
                    .disabled(state.maintenance != nil)
                }
            }
            HStack(spacing: HardwareTheme.gap) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(compact ? "Audio driver · \(activeLabel)" : "StudioPair audio driver")
                    InlineNote(state.inventory.status.title)
                }
                if let action = state.maintenance {
                    Text(action == .uninstall ? "Removing…" : "Installing…")
                        .font(HardwareTheme.detail)
                } else {
                    actions
                    if compact { engineMenu }
                }
            }
            if let message = state.driverMessage {
                HStack(spacing: HardwareTheme.gap) {
                    InlineNote(message)
                    if state.canRetryDriver {
                        Button("Retry") { state.retryAudio() }
                            .accessibilityLabel("Retry StudioPair audio driver")
                    }
                }
            } else if !compact {
                InlineNote("Driver changes need administrator approval and briefly restart system audio.")
                if state.inventory.otherDriverPresent {
                    InlineNote("Nearfield is also installed. Its driver is managed separately.")
                }
                if !state.inventory.canInstall && !state.inventory.canRemove {
                    InlineNote("Open the packaged StudioPair app to manage its driver.")
                }
            } else if state.inventory.status == .notInstalled && state.engineMode == .automatic {
                InlineNote("Install for native volume and app routing. Audio will restart briefly.")
            }
        }
    }

    @ViewBuilder private var actions: some View {
        switch state.inventory.status {
        case .notInstalled:
            Button("Install") { state.maintainDriver(.install) }
                .disabled(!state.inventory.canInstall)
        case .installed:
            removeButton
        case .updateAvailable, .incompatible:
            if state.inventory.canInstall {
                Button("Update") { state.maintainDriver(.update) }
            }
            if !compact && state.inventory.canRemove { removeButton }
        }
    }

    private var removeButton: some View {
        Button("Uninstall") { state.maintainDriver(.uninstall) }
            .disabled(!state.inventory.canRemove)
            .help("Remove the StudioPair driver and restart system audio")
    }

    private var engineMenu: some View {
        Menu {
            ForEach(EngineMode.allCases, id: \.self) { mode in
                Button {
                    state.setEngineMode(mode)
                } label: {
                    if state.engineMode == mode { Label(mode.rawValue, systemImage: "checkmark") }
                    else { Text(mode.rawValue) }
                }
            }
            if state.inventory.canRemove {
                Button("Uninstall Driver") { state.maintainDriver(.uninstall) }
            }
        } label: {
            Image(systemName: "chevron.down")
                .frame(width: 20, height: HardwareTheme.row)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Audio engine")
        .accessibilityValue(Text(state.engineMode.rawValue))
        .help("Audio engine · \(state.engineMode.rawValue)")
    }
}

@MainActor
struct CharacterControls: View {
    @ObservedObject var state: AppState

    var body: some View {
        HardwareCard {
            HStack {
                Text("Character")
                Spacer()
                Menu {
                    ForEach(RouterCharacter.allCases, id: \.self) { value in
                        Button {
                            state.setCharacter(value)
                        } label: {
                            if state.character == value { Label(value.title, systemImage: "checkmark") }
                            else { Text(value.title) }
                        }
                    }
                } label: {
                    Text(state.character.title)
                        .font(HardwareTheme.action)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(!state.halActive)
                .accessibilityLabel("Bass compensation")
                .accessibilityValue(Text(state.character.title))
            }
            InlineNote(state.halActive
                       ? "Studio Display keeps the native bass boost. Warm, Balanced and Neutral remove more of it at lower volumes."
                       : "Character needs the HAL driver and two Studio Displays in Automatic mode.")
        }
    }
}

private extension AppState {
    var engineModeSelection: EngineMode {
        get { engineMode }
        set { setEngineMode(newValue) }
    }
}
