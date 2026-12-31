import AppKit
import SwiftUI

@main
struct StudioPairApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(state: appDelegate.state)
                .preferredColorScheme(.dark)
        } label: {
            MenuBarStatusIcon(state: appDelegate.state)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarStatusIcon: View {
    @ObservedObject var state: AppState

    var body: some View {
        Image(nsImage: MenuBarIconRenderer.image(
            synced: state.isPaired,
            muted: state.isPaired && state.muted
        ))
        .renderingMode(.template)
        .accessibilityLabel(Text("StudioPair, \(state.headerStatus)"))
    }
}
