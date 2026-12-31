import XCTest
@testable import StudioPairCore

final class DotMatrixTests: XCTestCase {
    func testGlyphIsFiveBySeven() {
        let glyph = DotMatrixFont.glyph(for: "8")
        XCTAssertEqual(glyph.count, 7)
        XCTAssertEqual(glyph[0].count, 5)
        XCTAssertTrue(glyph[0][1])
        XCTAssertFalse(glyph[0][0])
    }

    func testUnknownCharacterFallsBackToBlank() {
        let glyph = DotMatrixFont.glyph(for: "?")
        XCTAssertTrue(glyph.allSatisfy { row in row.allSatisfy { !$0 } })
    }

    func testLitColumnsMapsZeroAndFullScale() {
        XCTAssertEqual(DotMatrixFont.litColumns(value: 0, columns: 24), 0)
        XCTAssertEqual(DotMatrixFont.litColumns(value: 1, columns: 24), 24)
        XCTAssertEqual(DotMatrixFont.litColumns(value: 0.5, columns: 24), 12)
    }

    func testLeadingIndexTracksPeakColumn() {
        XCTAssertNil(DotMatrixFont.leadingIndex(value: 0, columns: 24))
        XCTAssertEqual(DotMatrixFont.leadingIndex(value: 0.5, columns: 24), 11)
        XCTAssertEqual(DotMatrixFont.leadingIndex(value: 1, columns: 16), 15)
    }

    func testBalanceOffsetIsCenterZero() {
        XCTAssertEqual(DotMatrixFont.balanceOffset(balance: 0, columns: 21), 0)
        XCTAssertEqual(DotMatrixFont.balanceOffset(balance: 1, columns: 21), 10)
        XCTAssertEqual(DotMatrixFont.balanceOffset(balance: -1, columns: 21), -10)
    }
}
