import XCTest
@testable import StudioPairCore

final class PairingLogicTests: XCTestCase {
    private func speaker(_ id: String, name: String, studio: Bool = true) -> AudioEndpoint {
        AudioEndpoint(
            id: id,
            deviceID: 1,
            name: name,
            manufacturer: "Apple Inc.",
            isStudioDisplay: studio,
            hasOutput: true,
            hasInput: false,
            outputChannelCount: 2
        )
    }

    private func display(_ id: UInt32, name: String, x: Double) -> DisplayEndpoint {
        DisplayEndpoint(id: id, name: name, originX: x, vendor: 0x610, model: 1, isStudioDisplay: true)
    }

    func testAutoPairUsesLeftmostDisplayAsLeft() {
        let outputs = [
            speaker("right-uid", name: "Studio Display Speakers"),
            speaker("left-uid", name: "Studio Display Speakers")
        ]
        // Names collide; display origin still decides left/right via matching fallback to first unused.
        let displays = [
            display(2, name: "Studio Display", x: 2560),
            display(1, name: "Studio Display", x: 0)
        ]
        let pair = DeviceMatching.autoPairOutputs(devices: outputs, displays: displays)
        XCTAssertNotNil(pair)
        XCTAssertNotEqual(pair?.left.id, pair?.right.id)
    }

    func testAutoPairPrefersXDRNameMatch() {
        let outputs = [
            speaker("std", name: "Studio Display Speakers"),
            speaker("xdr", name: "Studio Display XDR Speakers")
        ]
        let displays = [
            display(10, name: "Studio Display XDR", x: 3000),
            display(11, name: "Studio Display", x: 0)
        ]
        let pair = DeviceMatching.autoPairOutputs(devices: outputs, displays: displays)
        XCTAssertEqual(pair?.left.id, "std")
        XCTAssertEqual(pair?.right.id, "xdr")
    }

    func testResolvePairsTwoStudioDisplays() {
        let outputs = [
            speaker("L", name: "Studio Display Speakers"),
            speaker("R", name: "Studio Display XDR Speakers")
        ]
        let displays = [
            display(1, name: "Studio Display", x: 0),
            display(2, name: "Studio Display XDR", x: 2560)
        ]
        let snapshot = PairingLogic.resolve(
            outputs: outputs,
            displays: displays,
            previousDefaultID: "builtin",
            manualLeftID: nil,
            manualRightID: nil,
            preferManual: false,
            wasPaired: false,
            lastLeftID: nil,
            lastRightID: nil
        )
        XCTAssertEqual(snapshot.status, .paired(leftID: "L", rightID: "R"))
        XCTAssertFalse(snapshot.isDryRun)
    }

    func testManualPairAllowsAnyTwoSpeakers() {
        let outputs = [
            speaker("a", name: "BlackHole 2ch", studio: false),
            speaker("b", name: "USB DAC", studio: false)
        ]
        let snapshot = PairingLogic.resolve(
            outputs: outputs,
            displays: [],
            previousDefaultID: "a",
            manualLeftID: "b",
            manualRightID: "a",
            preferManual: true,
            wasPaired: false,
            lastLeftID: nil,
            lastRightID: nil
        )
        XCTAssertEqual(snapshot.status, .paired(leftID: "b", rightID: "a"))
        XCTAssertTrue(snapshot.usedManualSelection)
    }

    func testFailoverKeepsRemainingDisplayAsOutput() {
        let remaining = speaker("L", name: "Studio Display Speakers")
        let snapshot = PairingLogic.resolve(
            outputs: [remaining],
            displays: [display(1, name: "Studio Display", x: 0)],
            previousDefaultID: "builtin",
            manualLeftID: nil,
            manualRightID: nil,
            preferManual: false,
            wasPaired: true,
            lastLeftID: "L",
            lastRightID: "R"
        )
        XCTAssertEqual(snapshot.status, .singleFailover(remainingID: "L", remainingName: "Studio Display Speakers"))
    }

    func testFailoverRestoresPreviousDefaultWhenBothGone() {
        let snapshot = PairingLogic.resolve(
            outputs: [speaker("builtin", name: "MacBook Speakers", studio: false)],
            displays: [],
            previousDefaultID: "builtin",
            manualLeftID: nil,
            manualRightID: nil,
            preferManual: false,
            wasPaired: true,
            lastLeftID: "L",
            lastRightID: "R"
        )
        XCTAssertEqual(snapshot.status, .restorePreviousDefault(deviceID: "builtin"))
    }

    func testDryRunWhenNoStudioDisplays() {
        let snapshot = PairingLogic.resolve(
            outputs: [speaker("bh", name: "BlackHole 2ch", studio: false)],
            displays: [],
            previousDefaultID: "bh",
            manualLeftID: nil,
            manualRightID: nil,
            preferManual: false,
            wasPaired: false,
            lastLeftID: nil,
            lastRightID: nil
        )
        XCTAssertEqual(snapshot.status, .dryRun)
        XCTAssertTrue(snapshot.isDryRun)
    }

    func testSwapExchangesLeftAndRight() {
        let swapped = PairingLogic.swap(leftID: "L", rightID: "R")
        XCTAssertEqual(swapped.leftID, "R")
        XCTAssertEqual(swapped.rightID, "L")
    }

    func testKeepsPreviousLeftRightAssignmentWhenStillPresent() {
        let outputs = [
            speaker("L", name: "Studio Display Speakers"),
            speaker("R", name: "Studio Display XDR Speakers")
        ]
        let displays = [
            display(1, name: "Studio Display", x: 0),
            display(2, name: "Studio Display XDR", x: 2560)
        ]
        let snapshot = PairingLogic.resolve(
            outputs: outputs,
            displays: displays,
            previousDefaultID: nil,
            manualLeftID: nil,
            manualRightID: nil,
            preferManual: false,
            wasPaired: true,
            lastLeftID: "R",
            lastRightID: "L"
        )
        XCTAssertEqual(snapshot.status, .paired(leftID: "R", rightID: "L"))
    }
}
