import AppKit
import CoreGraphics
import SwiftUI

enum HUDKind {
    case volume
    case mute
    case brightness
}

@MainActor
final class HUDController {
    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?

    func show(kind: HUDKind, value: Float, muted: Bool = false) {
        hideTask?.cancel()
        let panel = ensurePanel()
        let view = HUDView(kind: kind, value: muted ? 0 : value)
        if let hosting = panel.contentView as? NSHostingView<HUDView> {
            hosting.rootView = view
        } else {
            panel.contentView = NSHostingView(rootView: view)
        }
        position(panel)
        let workspace = NSWorkspace.shared
        let animate = !workspace.accessibilityDisplayShouldReduceMotion &&
            !workspace.accessibilityDisplayShouldReduceTransparency
        if !panel.isVisible {
            panel.alphaValue = animate ? 0 : 1
            panel.orderFrontRegardless()
        }
        if animate {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.1
                panel.animator().alphaValue = 1
            }
        } else {
            panel.alphaValue = 1
        }
        hideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_150_000_000)
            guard !Task.isCancelled else { return }
            if animate {
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.16
                    panel.animator().alphaValue = 0
                }, completionHandler: nil)
                try? await Task.sleep(nanoseconds: 160_000_000)
            }
            if !Task.isCancelled { panel.orderOut(nil) }
        }
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 248, height: 48),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.appearance = NSAppearance(named: .darkAqua)
        self.panel = panel
        return panel
    }

    private func position(_ panel: NSPanel) {
        guard let screen = NSScreen.main else { return }
        let size = panel.frame.size
        let x = screen.visibleFrame.midX - size.width / 2
        let y = screen.visibleFrame.minY + 128
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }
}

private struct HUDView: View {
    let kind: HUDKind
    let value: Float

    var body: some View {
        HStack(spacing: HardwareTheme.inset) {
            Image(systemName: symbol)
                .frame(width: 16)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(HardwareTheme.track)
                    Capsule()
                        .fill(HardwareTheme.title)
                        .frame(width: geo.size.width * CGFloat(value))
                }
            }
            .frame(height: 4)
            Text("\(Int((value * 100).rounded()))%")
                .monospacedDigit()
                .frame(width: 42, alignment: .trailing)
        }
        .font(HardwareTheme.label)
        .foregroundStyle(HardwareTheme.title)
        .padding(.horizontal, 16)
        .frame(width: 248, height: 48)
        .background(HardwareTheme.card, in: Capsule())
        .overlay { Capsule().strokeBorder(HardwareTheme.border, lineWidth: 1) }
    }

    private var symbol: String {
        switch kind {
        case .volume:
            if value <= 0.001 { return "speaker.slash.fill" }
            if value < 0.33 { return "speaker.wave.1.fill" }
            if value < 0.66 { return "speaker.wave.2.fill" }
            return "speaker.wave.3.fill"
        case .mute:
            return "speaker.slash.fill"
        case .brightness:
            return value < 0.4 ? "sun.min.fill" : "sun.max.fill"
        }
    }
}
