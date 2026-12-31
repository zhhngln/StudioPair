import XCTest
@testable import StudioPairCore

final class PreferenceRecoveryTests: XCTestCase {
    func testExistingPreferenceKeysPreserveValidSelections() {
        let saved = Preferences([
            "audioSyncEnabled": false, "brightnessSyncEnabled": true, "syncExternalBrightness": false,
            "pairMode": "mirror", "swapped": true, "micPin": "right", "preferManual": true,
            "manualLeftID": "a", "manualRightID": "b", "lastLeftID": "b", "lastRightID": "a"
        ])
        XCTAssertFalse(saved.audioSyncEnabled)
        XCTAssertTrue(saved.brightnessSyncEnabled)
        XCTAssertFalse(saved.syncExternalBrightness)
        XCTAssertTrue(saved.swapped)
        XCTAssertEqual(saved.pairMode, .mirror)
        XCTAssertEqual(saved.micPin, .right)
        XCTAssertTrue(saved.preferManual)
        XCTAssertEqual(saved.manualLeftID, "a")
        XCTAssertEqual(saved.manualRightID, "b")
        XCTAssertEqual(saved.lastLeftID, "b")
        XCTAssertEqual(saved.lastRightID, "a")
    }

    func testWrongTypesAndUnknownEnumsUseDefaults() {
        let saved = Preferences([
            "masterVolume": "loud", "balance": true, "masterBrightness": [3],
            "audioSyncEnabled": "false", "preferManual": 42, "pairMode": "unknown", "micPin": "center"
        ])
        XCTAssertEqual(saved.masterVolume, 0.5)
        XCTAssertEqual(saved.balance, 0)
        XCTAssertEqual(saved.masterBrightness, 0.7)
        XCTAssertTrue(saved.audioSyncEnabled)
        XCTAssertFalse(saved.preferManual)
        XCTAssertEqual(saved.pairMode, .stereo)
        XCTAssertEqual(saved.micPin, .off)
    }

    func testNonFiniteSavedLevelsCannotReachReadouts() {
        let saved = Preferences([
            "masterVolume": Float.nan, "masterBrightness": Double.infinity, "balance": -Float.infinity
        ])
        XCTAssertEqual(saved.masterVolume, 0.5)
        XCTAssertEqual(saved.masterBrightness, 0.7)
        XCTAssertEqual(saved.balance, 0)
    }

    func testOutOfRangeLevelsAreClampedAndNearCenterSnaps() {
        let saved = Preferences(["masterVolume": 9, "balance": -3, "masterBrightness": -7])
        XCTAssertEqual(saved.masterVolume, 1)
        XCTAssertEqual(saved.balance, -1)
        XCTAssertEqual(saved.masterBrightness, 0)
        XCTAssertEqual(Preferences(["balance": 0.02]).balance, 0)
    }

    func testDuplicateAndStalePairIDsAreCleared() {
        let saved = Preferences(["manualLeftID": "a", "manualRightID": "a", "lastLeftID": "b", "lastRightID": "b"])
        XCTAssertEqual(saved.manualLeftID, "a")
        XCTAssertTrue(saved.manualRightID.isEmpty)
        XCTAssertNil(saved.lastLeftID)
        XCTAssertNil(saved.lastRightID)
        let missing = Preferences(["manualLeftID": OutputRoute.aggregateID, "manualRightID": " \n", "lastRightID": "b"])
        XCTAssertTrue(missing.manualLeftID.isEmpty)
        XCTAssertTrue(missing.manualRightID.isEmpty)
        XCTAssertNil(missing.lastRightID)
    }

    func testNonFiniteLiveValuesAreSafe() {
        XCTAssertEqual(VolumeMath.clamp(.nan), 0)
        XCTAssertEqual(VolumeMath.snappedBalance(.infinity), 0)
        XCTAssertEqual(BrightnessSyncEngine.clamp(-.infinity), 0)
    }

    func testBadSensorDataDoesNotPropagateOrStartSettling() {
        var engine = BrightnessSyncEngine()
        engine.recordWrite(primary: .nan, secondary: 0.4, at: 20)
        XCTAssertFalse(engine.isSettling(at: 20.1))
        XCTAssertFalse(engine.shouldMirror(primary: .nan, secondary: 0.7, now: 21, syncExternal: true))
        XCTAssertFalse(engine.shouldMirror(primary: 0.1, secondary: .infinity, now: 21, syncExternal: true))
    }

    func testFirstPollAndClockResetAreNotSuppressed() {
        var engine = BrightnessSyncEngine()
        XCTAssertTrue(engine.shouldMirror(primary: 0.2, secondary: 0.7, now: 0.1, syncExternal: true))
        engine.recordWrite(primary: 0.3, secondary: 0.3, at: 10)
        XCTAssertTrue(engine.isSettling(at: 10.1))
        XCTAssertFalse(engine.isSettling(at: 9))
        XCTAssertFalse(engine.isSettling(at: 10.5))
    }
}
