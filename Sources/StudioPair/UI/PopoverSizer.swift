import AppKit
import CoreGraphics
import SwiftUI

/// Resize only the window hosting this menu extra. The HUD and system menus
/// can have the same width, so a global window search is unsafe.
struct PopoverSizer: NSViewRepresentable {
    func makeNSView(context: Context) -> Probe { Probe(frame: .zero) }
    func updateNSView(_ nsView: Probe, context: Context) {}

    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.backgroundColor = NSColor(HardwareTheme.canvas)
            scheduleResize()
        }

        override func setFrameSize(_ newSize: NSSize) {
            super.setFrameSize(newSize)
            scheduleResize()
        }

        private func scheduleResize() {
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window, self.bounds.height > 40 else { return }
                let height = ceil(window.frameRect(forContentRect: self.bounds).height)
                var frame = window.frame
                guard abs(frame.height - height) >= 1 else { return }
                frame.origin.y = frame.maxY - height
                frame.size.height = height
                window.setFrame(frame, display: true, animate: false)
            }
        }
    }
}
