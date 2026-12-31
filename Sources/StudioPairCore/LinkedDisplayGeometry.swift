import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Coordinates are in backing pixels, including the half-pixel centers of
/// odd-width strokes. The app icon uses the same 2× master from 64 px up.
public struct LinkedDisplayGeometry: Equatable, Sendable {
    public static let menuSize = CGSize(width: 20, height: 18)

    public let rear: CGRect
    public let front: CGRect
    public let frameWidth: CGFloat
    public let cornerRadius: CGFloat
    public let linkWidth: CGFloat
    public let linkRadius: CGFloat
    public let linkOffset: CGFloat
    public let opening: CGFloat
    public let bridge: CGFloat

    public static func menuBar(retina: Bool) -> Self {
        let scale: CGFloat = retina ? 2 : 1
        let center = CGPoint(x: menuSize.width * scale / 2, y: menuSize.height * scale / 2)
        return Self(center: center, scale: scale)
    }

    public static func appIcon(pixels: Int) -> Self {
        let side = CGFloat(pixels)
        return Self(center: CGPoint(x: side / 2, y: side / 2), scale: side / 32)
    }

    public static func appTile(pixels: Int) -> CGRect {
        let size = CGFloat(pixels)
        let inset = floor(size * 3 / 32)
        return CGRect(x: 0, y: 0, width: size, height: size).insetBy(dx: inset, dy: inset)
    }

    private init(center: CGPoint, scale: CGFloat) {
        // At 16 and 32 px leave a full pixel between the link and each bezel.
        let compact = scale < 1
        let halfWidth = compact ? 6 : floor(9.5 * scale)
        let halfHeight = compact ? 5 : 8 * scale
        let width = compact ? 9 : 13 * scale
        let height = compact ? 6 : (9.5 * scale).rounded()
        frameWidth = max(1, floor(1.5 * scale))
        cornerRadius = 2 * scale
        let x = halfWidth - frameWidth / 2
        let y = halfHeight - frameWidth / 2
        rear = CGRect(x: center.x - x, y: center.y + y - height, width: width, height: height)
        front = CGRect(x: center.x + x - width, y: center.y - y, width: width, height: height)

        linkWidth = max(1, scale)
        linkRadius = 2 * scale
        linkOffset = compact ? 1.5 : (scale == 1 ? 2.5 : 2.25 * scale)
        opening = compact ? 1 : (scale == 1 ? 1.5 : 1.25 * scale)
        bridge = compact ? 0.5 : (scale == 1 ? 1.5 : 1.75 * scale)
    }
}
