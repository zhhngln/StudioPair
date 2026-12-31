import CoreGraphics
import StudioPairCore
import SwiftUI

@MainActor
struct AppRouteControls: View {
    @ObservedObject var routing: AppRoutingController
    let active: Bool

    var body: some View {
        HardwareCard {
            HStack {
                Text("App routing")
                Spacer()
                Menu {
                    ForEach(routing.applications) { app in
                        Menu(app.playing ? "\(app.name) · Playing" : app.name) {
                            destinations(app)
                        }
                    }
                } label: {
                    Label("Route app", systemImage: "plus")
                        .font(HardwareTheme.action)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(!active || routing.applications.isEmpty)
            }

            if active {
                ForEach(routing.applications) { app in
                    if let destination = routing.rules.choices[app.id] {
                        HStack(spacing: HardwareTheme.gap) {
                            if app.playing {
                                Image(systemName: "speaker.wave.2")
                                    .accessibilityLabel("Playing")
                            }
                            Text(app.name).lineLimit(1).truncationMode(.middle).help(app.name)
                            Spacer(minLength: 0)
                            Menu(destination.title) { destinations(app) }
                                .menuStyle(.borderlessButton)
                                .fixedSize()
                                .accessibilityLabel(Text("Route \(app.name)"))
                                .accessibilityValue(Text(destination.title))
                            Button {
                                routing.set(nil, for: app.id)
                            } label: {
                                Image(systemName: "xmark")
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("Remove \(app.name) route"))
                        }
                        .font(HardwareTheme.action)
                        .frame(minHeight: HardwareTheme.row)
                    }
                }
                if routing.permissionNeeded {
                    InlineNote("Follow Window uses both displays until Screen Recording access is granted.")
                    Button("Allow Screen Recording") { routing.requestPermission() }
                } else {
                    InlineNote("Only Follow Window needs Screen Recording. Apps sharing one audio process follow a single window.")
                }
                if let issue = routing.issue { InlineNote(issue) }
            } else {
                InlineNote("App routing needs the active HAL output. Your saved routes will resume with the pair.")
            }
        }
        .onAppear { routing.showSettings(true) }
        .onDisappear { routing.showSettings(false) }
    }

    @ViewBuilder private func destinations(_ app: RoutingApp) -> some View {
        ForEach(AppDestination.allCases, id: \.self) { destination in
            Button {
                routing.set(destination, for: app.id)
            } label: {
                if routing.rules.choices[app.id] == destination {
                    Label(destination.title, systemImage: "checkmark")
                } else {
                    Text(destination.title)
                }
            }
        }
    }
}
