import XCTest
@testable import StudioPairCore

final class BrightnessSyncTests: XCTestCase {
    func testClampKeepsBrightnessInRange() {
        XCTAssertEqual(BrightnessSyncEngine.clamp(-0.3), 0)
        XCTAssertEqual(BrightnessSyncEngine.clamp(1.8), 1)
        XCTAssertEqual(BrightnessSyncEngine.clamp(0.42), 0.42)
    }

    func testStepMovesByOneSixteenth() {
        XCTAssertEqual(BrightnessSyncEngine.stepped(0.5, direction: 1), 0.5 + 1.0 / 16.0, accuracy: 0.0001)
        XCTAssertEqual(BrightnessSyncEngine.stepped(0, direction: -1), 0)
    }

    func testDoesNotMirrorWhenAlreadyMatched() {
        var engine = BrightnessSyncEngine()
        engine.recordWrite(primary: 0.4, secondary: 0.4, at: 10)
        XCTAssertFalse(engine.shouldMirror(primary: 0.405, secondary: 0.4, now: 12, syncExternal: true))
    }

    func testSuppressesFeedbackDuringSettleWindow() {
        var engine = BrightnessSyncEngine()
        engine.recordWrite(primary: 0.7, secondary: 0.7, at: 5)
        XCTAssertFalse(engine.shouldMirror(primary: 0.7, secondary: 0.2, now: 5.2, syncExternal: true))
    }

    func testMirrorsExternalPrimaryChangeAfterSettle() {
        var engine = BrightnessSyncEngine()
        engine.recordWrite(primary: 0.3, secondary: 0.3, at: 1)
        XCTAssertTrue(engine.shouldMirror(primary: 0.8, secondary: 0.3, now: 2, syncExternal: true))
    }

    func testExternalSyncToggleDisablesMirroring() {
        var engine = BrightnessSyncEngine()
        engine.recordWrite(primary: 0.3, secondary: 0.3, at: 1)
        XCTAssertFalse(engine.shouldMirror(primary: 0.9, secondary: 0.3, now: 3, syncExternal: false))
    }
}
