import AppKit
import CoreGraphics
#if SWIFT_PACKAGE
import StudioPairCore
#endif

enum MenuBarIconRenderer {
    @MainActor
    static func image(synced: Bool, muted: Bool) -> NSImage {
        let image = NSImage(size: LinkedDisplayGeometry.menuSize, flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let retina = abs(context.ctm.a) >= 2
            let scale: CGFloat = retina ? 2 : 1
            let geometry = LinkedDisplayGeometry.menuBar(retina: retina)
            context.saveGState()
            defer { context.restoreGState() }
            context.scaleBy(x: 1 / scale, y: 1 / scale)
            context.setStrokeColor(gray: 0, alpha: 1)
            draw(geometry, in: context, synced: synced)
            if muted {
                let slash = CGMutablePath()
                slash.move(to: CGPoint(x: 2 * scale, y: 2 * scale))
                slash.addLine(to: CGPoint(x: 18 * scale, y: 16 * scale))
                context.saveGState()
                context.setBlendMode(.clear)
                context.setLineWidth(geometry.frameWidth + 2 * scale)
                context.addPath(slash)
                context.strokePath()
                context.restoreGState()
                context.setLineWidth(geometry.frameWidth)
                context.addPath(slash)
                context.strokePath()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    static func draw(_ geometry: LinkedDisplayGeometry, in context: CGContext, synced: Bool) {
        let rear = geometry.rear
        let front = geometry.front
        let radius = geometry.cornerRadius

        // Stop the rear outline at the front bezel, including for template images.
        context.setLineWidth(geometry.frameWidth)
        context.setLineCap(.butt)
        context.move(to: CGPoint(x: rear.maxX, y: front.maxY))
        context.addArc(center: CGPoint(x: rear.maxX - radius, y: rear.maxY - radius),
                       radius: radius, startAngle: 0, endAngle: .pi / 2, clockwise: false)
        context.addArc(center: CGPoint(x: rear.minX + radius, y: rear.maxY - radius),
                       radius: radius, startAngle: .pi / 2, endAngle: .pi, clockwise: false)
        context.addArc(center: CGPoint(x: rear.minX + radius, y: rear.minY + radius),
                       radius: radius, startAngle: .pi, endAngle: 3 * .pi / 2, clockwise: false)
        context.addLine(to: CGPoint(x: front.minX, y: rear.minY))
        context.strokePath()

        context.addPath(CGPath(roundedRect: front, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.strokePath()

        context.setLineWidth(geometry.linkWidth)
        context.setLineCap(.round)
        for direction in [CGFloat(-1), CGFloat(1)] {
            let end = front.midX + direction * geometry.opening
            let center = CGPoint(x: front.midX + direction * geometry.linkOffset, y: front.midY)
            context.move(to: CGPoint(x: end, y: front.midY + geometry.linkRadius))
            context.addArc(center: center, radius: geometry.linkRadius,
                           startAngle: .pi / 2, endAngle: -.pi / 2, clockwise: direction > 0)
            context.addLine(to: CGPoint(x: end, y: front.midY - geometry.linkRadius))
        }
        if synced {
            context.move(to: CGPoint(x: front.midX - geometry.bridge, y: front.midY))
            context.addLine(to: CGPoint(x: front.midX + geometry.bridge, y: front.midY))
        }
        context.strokePath()
    }
}
