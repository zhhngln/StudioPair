import XCTest
@testable import StudioPairCore

final class DeviceRecoveryTests: XCTestCase {
    private func speaker(_ id: String, xdr: Bool = false) -> AudioEndpoint {
        AudioEndpoint(
            id: id, deviceID: 1, name: xdr ? "Studio Display XDR Speakers" : "Studio Display Speakers",
            isStudioDisplay: true, hasOutput: true, hasInput: false, outputChannelCount: 2
        )
    }

    private func screen(_ id: UInt32, x: Double = 0, y: Double = 0, xdr: Bool = false,
                        main: Bool = false, studio: Bool = true) -> DisplayEndpoint {
        DisplayEndpoint(
            id: id, name: xdr ? "Studio Display XDR" : "Studio Display", originX: x,
            vendor: 0x610, model: 1, isStudioDisplay: studio, originY: y, isMain: main
        )
    }

    private func resolve(_ outputs: [AudioEndpoint], displays: [DisplayEndpoint] = [],
                         manual: (String, String)? = nil, previous: (String, String)? = nil,
                         swapped: Bool? = nil) -> PairingSnapshot {
        PairingLogic.resolve(
            outputs: outputs, displays: displays, previousDefaultID: "builtin",
            manualLeftID: manual?.0, manualRightID: manual?.1, preferManual: manual != nil,
            wasPaired: previous != nil, lastLeftID: previous?.0, lastRightID: previous?.1, swapped: swapped
        )
    }

    func testGenericAppleDisplayAndBuiltInAreExcluded() {
        XCTAssertFalse(DeviceMatching.isStudioDisplayAudio(name: "Display Speakers", manufacturer: "Apple Inc."))
        XCTAssertFalse(DeviceMatching.isStudioDisplayScreen(name: "Built-in Studio Display", vendor: 0x610))
        XCTAssertFalse(DeviceMatching.isStudioDisplayScreen(name: "Pro Display XDR", vendor: 0x610))
        XCTAssertTrue(DeviceMatching.isStudioDisplayAudio(name: "STUDIO   Display XDR", manufacturer: ""))
        XCTAssertTrue(DeviceMatching.isStudioDisplayScreen(name: "StudioDisplay", vendor: 0x610))
    }

    func testDuplicateOrBlankUIDCannotBecomeAPair() {
        let outputs = [speaker("a"), speaker("a"), speaker(" "), speaker("")]
        XCTAssertEqual(resolve(outputs).status, .waitingForTwo)
        XCTAssertEqual(resolve(outputs + [speaker("b")]).status, .paired(leftID: "a", rightID: "b"))
    }

    func testInputOnlyEndpointCannotBeSelectedAsASpeaker() {
        var mic = speaker("mic")
        mic.hasOutput = false
        mic.hasInput = true
        XCTAssertEqual(resolve([speaker("a"), mic], manual: ("a", "mic")).status, .waitingForTwo)
    }

    func testSameNamedOutputsAreStableWhenEnumerationReverses() {
        let pair = [screen(1, x: -2560), screen(2)]
        let first = resolve([speaker("b"), speaker("a")], displays: pair)
        let second = resolve([speaker("a"), speaker("b")], displays: pair)
        XCTAssertEqual(first.status, .paired(leftID: "a", rightID: "b"))
        XCTAssertEqual(first, second)
    }

    func testKnownLayoutSupersedesOldOrderAndAppliesSwapOnce() {
        let outputs = [speaker("a", xdr: true), speaker("b")]
        let layout = [screen(1, x: 2000), screen(2, x: -500, xdr: true)]
        let normal = resolve(outputs, displays: layout, previous: ("b", "a"), swapped: false)
        let reversed = resolve(outputs, displays: layout, previous: ("b", "a"), swapped: true)
        XCTAssertEqual(normal.status, .paired(leftID: "a", rightID: "b"))
        XCTAssertEqual(reversed.status, .paired(leftID: "b", rightID: "a"))
    }

    func testXDRFirstInHALDoesNotStealStandardDisplayMatch() {
        let outputs = [speaker("x", xdr: true), speaker("s")]
        let pair = DeviceMatching.autoPairOutputs(devices: outputs, displays: [screen(1), screen(2, x: 1, xdr: true)])
        XCTAssertEqual(pair?.left.id, "s")
        XCTAssertEqual(pair?.right.id, "x")
    }

    func testVerticalAndMirroredLayoutsHaveStableTieBreakers() {
        let stacked = [screen(1, y: 1440), screen(3, y: -1440)]
        XCTAssertEqual(DeviceMatching.displayPair(stacked).map(\.id), [3, 1])
        let mirrored = [screen(2), screen(1), screen(2)]
        XCTAssertEqual(DeviceMatching.displayPair(mirrored).map(\.id), [1, 2])
    }

    func testExchangingIdenticalScreensFollowsTheirIDs() {
        let original = [screen(1, x: -100), screen(2)]
        let reversed = [screen(2), screen(1, x: 100)]
        XCTAssertTrue(DeviceMatching.identicalDisplaysExchangedSides(previous: original, current: reversed))
        XCTAssertFalse(DeviceMatching.identicalDisplaysExchangedSides(previous: reversed, current: reversed))
    }

    func testMirroringAndReplacementAreNotPhysicalSwaps() {
        let original = [screen(2, x: -100), screen(1)]
        let mirror = [screen(1), screen(2)]
        let replacement = [screen(1), screen(3, x: 100)]
        XCTAssertFalse(DeviceMatching.identicalDisplaysExchangedSides(previous: original, current: mirror))
        XCTAssertFalse(DeviceMatching.identicalDisplaysExchangedSides(previous: original, current: replacement))
    }

    func testBrightnessRequiresTwoDistinctStudioDisplays() {
        let displays = [screen(1), screen(1), screen(2, studio: false)]
        XCTAssertTrue(DeviceMatching.brightnessTargets(displays).isEmpty)
        XCTAssertTrue(DeviceMatching.brightnessTargets([screen(1, studio: false)]).isEmpty)
    }

    func testBrightnessFollowsMainScreenEvenOnRight() {
        let displays = [screen(3, x: -4000, studio: false), screen(1, x: -100), screen(2, main: true)]
        XCTAssertEqual(DeviceMatching.brightnessTargets(displays).map(\.id), [2, 1])
        XCTAssertEqual(DeviceMatching.displayPair(displays).map(\.id), [1, 2])
    }

    func testSingleStudioScreenWaitsInsteadOfOfferingDemo() {
        let state = resolve([], displays: [screen(1)])
        XCTAssertEqual(state.status, .waitingForTwo)
        XCTAssertFalse(state.isDryRun)
    }

    func testMissingOrDuplicateManualSelectionNeverSubstitutesAutoPair() {
        let outputs = [speaker("a"), speaker("b")]
        for selection in [("a", "a"), ("a", "gone"), ("", "b")] {
            let state = resolve(outputs, manual: selection)
            XCTAssertEqual(state.status, .waitingForTwo)
            XCTAssertTrue(state.usedManualSelection)
        }
    }

    func testChangingManualSelectionDoesNotResurrectOldPair() {
        let state = resolve([speaker("a"), speaker("b")], manual: ("c", "b"), previous: ("a", "b"))
        XCTAssertEqual(state.status, .waitingForTwo)
        XCTAssertNil(state.leftID)
        XCTAssertNil(state.rightID)
    }

    func testManualDisconnectAndReconnectPreserveRightSide() {
        let selection = ("a", "b")
        let single = resolve([speaker("b"), speaker("c")], manual: selection, previous: selection)
        XCTAssertEqual(single.status, .singleFailover(remainingID: "b", remainingName: "Studio Display Speakers"))
        XCTAssertNil(single.leftID)
        XCTAssertEqual(single.rightID, "b")
        let back = resolve([speaker("b"), speaker("a")], manual: selection, previous: selection, swapped: true)
        XCTAssertEqual(back.status, .paired(leftID: "a", rightID: "b"))
    }

    func testBothGoneDoesNotRestoreUnknownDevice() {
        let state = resolve([], previous: ("a", "b"))
        XCTAssertEqual(state.status, .restorePreviousDefault(deviceID: nil))
        XCTAssertTrue(state.isDryRun)
    }
}
