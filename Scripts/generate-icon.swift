import AppKit
import CoreGraphics
import Foundation

// StudioPair app icon v5 — refined overlapping Studio Display pair (no link glyph) on the monochrome obsidian base of GridDraw v2.7.0.
// Same CLI as Scripts/generate-icon.swift: generate-icon <AppIcon.iconset directory>
// All geometry is authored in 1024×1024 top-left coordinates (image space) and
// converted to CoreGraphics' bottom-left space when building paths.

@main
struct GenerateIcon {
    static func main() throws {
        guard CommandLine.arguments.count == 2 else { throw CocoaError(.fileWriteUnknown) }
        let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        for size in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let suffix = scale == 2 ? "@2x" : ""
                let file = folder.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
                try render(pixels: size * scale).write(to: file)
            }
        }
    }

    static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    /// CoreGraphics shadow offsets and blur are measured in device pixels and ignore the CTM,
    /// so authored 1024-space values are multiplied by pixels / 1024.

    /// `dy` is positive downward (image space). Base space is y-up, hence the sign flip.
    static func setShadow(_ ctx: CGContext, pixels: Int, dx: CGFloat = 0, dy: CGFloat = 0, blur: CGFloat, color: CGColor) {
        let shadowScale = CGFloat(pixels) / 1024
        ctx.setShadow(offset: CGSize(width: dx * shadowScale, height: -dy * shadowScale),
                      blur: blur * shadowScale, color: color)
    }

    static func render(pixels: Int) throws -> Data {
        guard let ctx = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { throw CocoaError(.fileWriteUnknown) }

        let unit = CGFloat(pixels) / 1024
        // Work in top-left image coordinates: flip Y after scaling.
        ctx.scaleBy(x: unit, y: unit)
        ctx.translateBy(x: 0, y: 1024)
        ctx.scaleBy(x: 1, y: -1)
        ctx.clear(CGRect(x: 0, y: 0, width: 1024, height: 1024))
        ctx.setAllowsAntialiasing(true)
        ctx.interpolationQuality = .high

        drawBase(ctx, pixels: pixels)
        drawDisplays(ctx, pixels: pixels)

        guard let image = ctx.makeImage(),
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return png
    }

    // MARK: - Helpers

    static func color(_ rgb: Int, _ alpha: CGFloat = 1) -> CGColor {
        let r = CGFloat((rgb >> 16) & 255) / 255
        let g = CGFloat((rgb >> 8) & 255) / 255
        let b = CGFloat(rgb & 255) / 255
        return CGColor(colorSpace: space, components: [r, g, b, alpha])!
    }

    static func gray(_ v: Int, _ blueLift: Int = 2, _ alpha: CGFloat = 1) -> CGColor {
        color((v << 16) | (v << 8) | min(255, v + blueLift), alpha)
    }

    /// Continuous-corner macOS squircle (superellipse n = 4.5), matching GridDraw v2.7.0.
    static func squircle(inset: CGFloat, n: CGFloat = 4.5) -> CGPath {
        let path = CGMutablePath()
        let a = 432 - inset
        let steps = 1440
        for i in 0..<steps {
            let t = CGFloat(i) / CGFloat(steps) * 2 * .pi
            let c = cos(t)
            let s = sin(t)
            let x = 512 + a * (c < 0 ? -1 : 1) * pow(abs(c), 2 / n)
            let y = 512 + a * (s < 0 ? -1 : 1) * pow(abs(s), 2 / n)
            if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
        }
        path.closeSubpath()
        return path
    }

    static func roundedRect(_ r: CGRect, _ radius: CGFloat) -> CGPath {
        CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    static func fill(_ ctx: CGContext, _ path: CGPath, _ paint: CGColor) {
        ctx.addPath(path)
        ctx.setFillColor(paint)
        ctx.fillPath()
    }

    /// Vertical gradient across the canvas. Stops use image-space y (0 = top).
    static func verticalGradient(_ ctx: CGContext, _ stops: [(CGFloat, CGColor)], from y0: CGFloat = 0, to y1: CGFloat = 1024) {
        let gradient = CGGradient(colorsSpace: space, colors: stops.map { $0.1 } as CFArray,
                                  locations: stops.map { ($0.0 - y0) / (y1 - y0) })!
        ctx.drawLinearGradient(gradient, start: CGPoint(x: 512, y: y0), end: CGPoint(x: 512, y: y1),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    static func clipped(_ ctx: CGContext, _ path: CGPath, _ body: () -> Void) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        body()
        ctx.restoreGState()
    }

    // MARK: - Obsidian base (shared with GridDraw v2.7.0)

    static func drawBase(_ ctx: CGContext, pixels: Int) {
        let shell = squircle(inset: 0)

        // Soft drop shadow beneath the tile, stronger toward the bottom.
        ctx.saveGState()
        setShadow(ctx, pixels: pixels, dy: 14, blur: 40, color: color(0x000000, 0.42))
        fill(ctx, shell, color(0x000000, 1))
        ctx.restoreGState()

        // Rim: light silver at the crown, fading toward the base.
        clipped(ctx, shell) {
            verticalGradient(ctx, [
                (80, gray(150, 5)), (300, gray(104, 4)), (512, gray(72, 3)),
                (720, gray(56, 2)), (943, gray(44, 2)),
            ])
        }
        // Narrow dark groove just inside the rim.
        clipped(ctx, squircle(inset: 4)) {
            verticalGradient(ctx, [(80, gray(50)), (512, gray(26)), (943, gray(9, 1))])
        }
        // Matte obsidian body: charcoal sheen near the top, deep black at the bottom.
        clipped(ctx, squircle(inset: 6.5)) {
            verticalGradient(ctx, [
                (86, gray(49)), (300, gray(36)), (512, gray(24)), (720, gray(17, 1)), (940, gray(11, 1)),
            ])
        }
    }

    // MARK: - v5: refined overlapping Studio Display pair (no link glyph)

    static func insetRect(_ r: CGRect, _ d: CGFloat) -> CGRect { r.insetBy(dx: d, dy: d) }

    /// Diagonal gradient from the top-left to the bottom-right of `rect` (image space, y down), clipped to `path`.
    static func diagonalGradient(_ ctx: CGContext, path: CGPath, rect: CGRect,
                                 colors: [CGColor], locations: [CGFloat]) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        let g = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locations)!
        ctx.drawLinearGradient(g, start: CGPoint(x: rect.minX, y: rect.minY),
                               end: CGPoint(x: rect.maxX, y: rect.maxY),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
    }

    /// Soft diagonal sheen band across `rect`, peaking at `peak` (0 = top-left, 1 = bottom-right).
    static func sheenBand(_ ctx: CGContext, path: CGPath, rect: CGRect,
                          peak: CGFloat, halfWidth: CGFloat, alpha: CGFloat) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        let g = CGGradient(colorsSpace: space, colors: [
            color(0xFFFFFF, 0), color(0xFFFFFF, alpha), color(0xFFFFFF, 0),
        ] as CFArray, locations: [max(peak - halfWidth, 0), peak, min(peak + halfWidth, 1)])!
        ctx.drawLinearGradient(g, start: CGPoint(x: rect.minX, y: rect.minY),
                               end: CGPoint(x: rect.maxX, y: rect.maxY), options: [])
        ctx.restoreGState()
    }

    static func strokeRing(_ ctx: CGContext, _ path: CGPath, width: CGFloat, color c: CGColor) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setLineWidth(width)
        ctx.setStrokeColor(c)
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// Razor-thin specular line along the top edge of `path`, fading out toward the sides.
    static func topSpecular(_ ctx: CGContext, path: CGPath, rect: CGRect, width: CGFloat, color c: CGColor) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        ctx.clip(to: CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * 0.5))
        ctx.addPath(path)
        ctx.setLineWidth(width * 2)
        ctx.setStrokeColor(c)
        ctx.strokePath()
        ctx.restoreGState()
    }

    static func drawDisplays(_ ctx: CGContext, pixels: Int) {
        // Two 16:10 displays, rear upper-left (porcelain) and front lower-right (graphite glass).
        // Union is centered at (512, 512). Image space, y down.
        let w: CGFloat = 560
        let h: CGFloat = 350
        let dx: CGFloat = 130
        let dy: CGFloat = 210
        let radius: CGFloat = 46
        let uw = w + dx
        let uh = h + dy
        let rear = CGRect(x: 512 - uw / 2, y: 512 - uh / 2, width: w, height: h)
        let front = CGRect(x: 512 + uw / 2 - w, y: 512 + uh / 2 - h, width: w, height: h)
        let rearPath = roundedRect(rear, radius)
        let frontPath = roundedRect(front, radius)

        // Keep hairlines visible at 16/32 px.
        let px = 1024 / CGFloat(pixels)

        // ---------- Rear: luminous porcelain / frosted silver-white panel ----------
        ctx.saveGState()
        setShadow(ctx, pixels: pixels, blur: 60, color: color(0xFFFFFF, 0.16))
        fill(ctx, rearPath, color(0xF1F1F4))
        ctx.restoreGState()

        ctx.saveGState()
        setShadow(ctx, pixels: pixels, dy: 10, blur: 40, color: color(0x000000, 0.45))
        fill(ctx, rearPath, color(0xF1F1F4))
        ctx.restoreGState()

        diagonalGradient(ctx, path: rearPath, rect: rear,
                         colors: [color(0xFFFFFF), color(0xF1F1F4), color(0xDCDCE2)],
                         locations: [0, 0.5, 1])
        // Soft diagonal pearl sheen.
        sheenBand(ctx, path: rearPath, rect: rear, peak: 0.38, halfWidth: 0.27, alpha: 0.55)

        // Delicate recessed hairline frame: soft grey groove with a light lip just below it.
        let hairInset: CGFloat = 16
        let hairWidth = max(2.5, px * 0.6)
        let hairRect = insetRect(rear, hairInset + hairWidth / 2)
        let hairPath = roundedRect(hairRect, radius - hairInset - hairWidth / 2)
        ctx.saveGState()
        ctx.addPath(rearPath)
        ctx.clip()
        var lipRect = hairRect
        lipRect.origin.y += hairWidth + 1
        strokeRing(ctx, roundedRect(lipRect, radius - hairInset - hairWidth / 2), width: hairWidth,
                   color: color(0xFFFFFF, 0.7))
        strokeRing(ctx, hairPath, width: hairWidth, color: color(0xB4B4BC, 0.42))
        ctx.restoreGState()

        // Razor-sharp top-edge specular highlight.
        topSpecular(ctx, path: rearPath, rect: rear, width: max(2.5, px * 0.6), color: color(0xFFFFFF, 0.9))
        // Subtle thickness line along the bottom edge of the slab.
        ctx.saveGState()
        ctx.addPath(rearPath)
        ctx.clip()
        ctx.clip(to: CGRect(x: rear.minX, y: rear.maxY - rear.height * 0.5, width: rear.width, height: rear.height * 0.5))
        strokeRing(ctx, rearPath, width: 6, color: color(0xB8B8C0, 0.5))
        ctx.restoreGState()

        // ---------- Front: brushed dark-graphite glass display, elevated ----------
        // Broad ambient shadow plus tight contact shadow cast onto the rear panel and the base.
        ctx.saveGState()
        setShadow(ctx, pixels: pixels, dx: -5, dy: 8, blur: 44, color: color(0x000000, 0.80))
        fill(ctx, frontPath, color(0x232326))
        ctx.restoreGState()
        ctx.saveGState()
        setShadow(ctx, pixels: pixels, dx: -1, dy: 3, blur: 10, color: color(0x000000, 0.45))
        fill(ctx, frontPath, color(0x232326))
        ctx.restoreGState()

        // Thin machined-metal bezel: silver-graphite vertical gradient.
        clipped(ctx, frontPath) {
            verticalGradient(ctx, [
                (front.minY, color(0x8D8D8D)), (front.minY + h * 0.45, color(0x606060)), (front.maxY, color(0x3A3A3A)),
            ], from: front.minY, to: front.maxY)
        }

        let bezel: CGFloat = 12
        let screen = insetRect(front, bezel)
        let screenPath = roundedRect(screen, radius - bezel)

        // Recessed deep obsidian-graphite glass.
        diagonalGradient(ctx, path: screenPath, rect: screen,
                         colors: [color(0x3A3A3D), color(0x232326), color(0x121212)],
                         locations: [0, 0.5, 1])
        // Subtle diagonal studio-display glass reflection.
        sheenBand(ctx, path: screenPath, rect: screen, peak: 0.36, halfWidth: 0.26, alpha: 0.12)

        // Delicate inner bezel shadow around the recessed screen.
        ctx.saveGState()
        ctx.addPath(screenPath)
        ctx.clip()
        setShadow(ctx, pixels: pixels, dy: 3, blur: 10, color: color(0x000000, 0.55))
        ctx.addPath(screenPath)
        ctx.addRect(insetRect(front, -40))
        ctx.setFillColor(color(0x000000, 1))
        ctx.fillPath(using: .evenOdd)
        ctx.restoreGState()

        // Thin dark seam and machined inner lip between bezel and glass.
        strokeRing(ctx, roundedRect(insetRect(front, bezel - 0.75), radius - bezel + 0.75),
                   width: 1.5, color: color(0x000000, 0.35))
        drawInnerLip(ctx, front: front, bezel: bezel, radius: radius)

        // Razor-sharp top specular rim on the bezel.
        topSpecular(ctx, path: frontPath, rect: front, width: max(2.5, px * 0.6), color: color(0xE4E4EA, 0.95))
    }

    /// Machined inner lip: thin bright line just outside the glass, lighter at the top.
    static func drawInnerLip(_ ctx: CGContext, front: CGRect, bezel: CGFloat, radius: CGFloat) {
        let lipRect = insetRect(front, bezel - 2.25)
        let lipPath = roundedRect(lipRect, radius - bezel + 2.25)
        ctx.saveGState()
        ctx.addPath(lipPath)
        ctx.setLineWidth(1.5)
        ctx.replacePathWithStrokedPath()
        ctx.clip()
        let g = CGGradient(colorsSpace: space, colors: [
            color(0xD8D8DE, 0.55), color(0x6A6A70, 0.55),
        ] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: front.minY), end: CGPoint(x: 0, y: front.maxY),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
    }
}
