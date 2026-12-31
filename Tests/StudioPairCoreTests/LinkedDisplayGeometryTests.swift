import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import XCTest
@testable import StudioPairCore

final class LinkedDisplayGeometryTests: XCTestCase {
    private let sizes = [16, 32, 64, 128, 256, 512, 1024]

    private func checkMark(_ mark: LinkedDisplayGeometry, in bounds: CGRect) {
        let rear = mark.rear
        let front = mark.front
        let outer = rear.union(front).insetBy(dx: -mark.frameWidth / 2, dy: -mark.frameWidth / 2)
        XCTAssertEqual(rear.size, front.size)
        XCTAssertGreaterThan(rear.maxX - front.minX, mark.cornerRadius)
        XCTAssertGreaterThan(front.maxY - rear.minY, mark.cornerRadius)
        XCTAssertGreaterThanOrEqual(front.minX - rear.minX, mark.cornerRadius)
        XCTAssertGreaterThanOrEqual(rear.maxY - front.maxY, mark.cornerRadius)
        XCTAssertEqual(outer.midX, bounds.midX)
        XCTAssertEqual(outer.midY, bounds.midY)
        XCTAssertTrue(bounds.insetBy(dx: 1, dy: 1).contains(outer))

        let halfFrame = mark.frameWidth / 2
        let halfLink = mark.linkWidth / 2
        let reach = mark.linkOffset + mark.linkRadius
        XCTAssertGreaterThanOrEqual(front.width / 2 - halfFrame - reach - halfLink, 1)
        XCTAssertGreaterThanOrEqual(front.height / 2 - halfFrame - mark.linkRadius - halfLink, 1)
        XCTAssertGreaterThan(mark.linkOffset, mark.opening)
        XCTAssertGreaterThan(mark.bridge, 0)
        XCTAssertLessThan(mark.bridge, mark.linkOffset)

        for rect in [rear, front] {
            for edge in [rect.minX, rect.maxX, rect.minY, rect.maxY] {
                XCTAssertEqual(edge - halfFrame, (edge - halfFrame).rounded())
                XCTAssertEqual(edge + halfFrame, (edge + halfFrame).rounded())
            }
        }
        for edge in [front.midX - reach, front.midX + reach, front.midY,
                     front.midY - mark.linkRadius, front.midY + mark.linkRadius] {
            XCTAssertEqual(edge - halfLink, (edge - halfLink).rounded())
            XCTAssertEqual(edge + halfLink, (edge + halfLink).rounded())
        }
    }

    func testMenuBarFramesAndLinkAlignToBackingPixels() {
        let size = LinkedDisplayGeometry.menuSize
        checkMark(.menuBar(retina: false), in: CGRect(origin: .zero, size: size))
        let retina = LinkedDisplayGeometry.menuBar(retina: true)
        checkMark(retina, in: CGRect(x: 0, y: 0, width: 2 * size.width, height: 2 * size.height))
        XCTAssertEqual(retina.frameWidth, 3)
        XCTAssertEqual(retina.linkWidth, 2)
    }

    func testAllIconsetSizesLeaveCenteredTransparentPaddingAndClearLink() {
        for pixels in sizes {
            let tile = LinkedDisplayGeometry.appTile(pixels: pixels)
            XCTAssertEqual(tile.minX, tile.minY)
            XCTAssertEqual(tile.width, tile.height)
            XCTAssertEqual(tile.midX, CGFloat(pixels) / 2)
            XCTAssertGreaterThanOrEqual(tile.minX, 1)
            XCTAssertEqual(tile.minX, tile.minX.rounded())
            checkMark(.appIcon(pixels: pixels), in: tile)
        }
        XCTAssertEqual(LinkedDisplayGeometry.appTile(pixels: 1024).minX, 96)
    }

    func testLargeAppMarksAreScaledCopiesOfRetinaTemplate() {
        let template = LinkedDisplayGeometry.menuBar(retina: true)
        for pixels in sizes where pixels >= 64 {
            let mark = LinkedDisplayGeometry.appIcon(pixels: pixels)
            let factor = CGFloat(pixels) / 64
            XCTAssertEqual(mark.front.width, template.front.width * factor)
            XCTAssertEqual(mark.front.height, template.front.height * factor)
            XCTAssertEqual(mark.front.minX - mark.rear.minX, (template.front.minX - template.rear.minX) * factor)
            XCTAssertEqual(mark.rear.minY - mark.front.minY, (template.rear.minY - template.front.minY) * factor)
            XCTAssertEqual(mark.frameWidth, template.frameWidth * factor)
            XCTAssertEqual(mark.cornerRadius, template.cornerRadius * factor)
            XCTAssertEqual(mark.linkWidth, template.linkWidth * factor)
            XCTAssertEqual(mark.linkRadius, template.linkRadius * factor)
            XCTAssertEqual(mark.linkOffset, template.linkOffset * factor)
            XCTAssertEqual(mark.opening, template.opening * factor)
            XCTAssertEqual(mark.bridge, template.bridge * factor)
        }
    }
}
