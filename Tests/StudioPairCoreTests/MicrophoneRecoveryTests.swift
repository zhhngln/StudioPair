import XCTest
@testable import StudioPairCore

final class MicrophoneRecoveryTests: XCTestCase {
    private func endpoint(_ id: String, input: Bool = false, studio: Bool = true, xdr: Bool = false) -> AudioEndpoint {
        let model = xdr ? "Studio Display XDR" : "Studio Display"
        return AudioEndpoint(
            id: id, deviceID: 1, name: studio ? model : "Built-in microphone", isStudioDisplay: studio,
            hasOutput: !input, hasInput: input
        )
    }

    private func mic(_ pin: MicPin, devices: [AudioEndpoint], left: String = "a", right: String = "b") -> String? {
        DeviceMatching.microphone(
            pin: pin, devices: devices, leftSpeakerID: left, rightSpeakerID: right, displays: []
        )?.id
    }

    func testMissingDisplayMicDoesNotHijackBuiltInInput() {
        let devices = [endpoint("a"), endpoint("builtin", input: true, studio: false)]
        XCTAssertNil(mic(.left, devices: devices))
    }

    func testMissingRightSideDoesNotSelectLeftMic() {
        let devices = [endpoint("a"), endpoint("mic-a", input: true)]
        XCTAssertNil(mic(.right, devices: devices))
        XCTAssertEqual(mic(.left, devices: devices), "mic-a")
    }

    func testIdenticalNamesStayDistinctAndFollowSpeakerSwap() {
        let devices = [endpoint("b"), endpoint("a"), endpoint("mic-b", input: true), endpoint("mic-a", input: true)]
        XCTAssertEqual(mic(.left, devices: devices), "mic-a")
        XCTAssertEqual(mic(.right, devices: devices), "mic-b")
        XCTAssertEqual(mic(.left, devices: devices, left: "b", right: "a"), "mic-b")
    }

    func testAmbiguousMicWaitsForOtherInputToReturn() {
        let devices = [endpoint("a"), endpoint("b"), endpoint("mic-b", input: true)]
        XCTAssertNil(mic(.left, devices: devices))
        XCTAssertNil(mic(.right, devices: devices))
        XCTAssertEqual(mic(.right, devices: devices + [endpoint("mic-a", input: true)]), "mic-b")
    }

    func testAbsentXDRMicCannotFallBackToStandardModel() {
        let devices = [endpoint("a"), endpoint("b", xdr: true), endpoint("mic-a", input: true)]
        XCTAssertNil(mic(.right, devices: devices))
        XCTAssertEqual(mic(.left, devices: devices), "mic-a")
    }

    func testManualDuplexDeviceWinsEvenWithStudioInputPresent() {
        var duplex = endpoint("usb", input: true, studio: false)
        duplex.hasOutput = true
        let devices = [duplex, endpoint("a"), endpoint("mic-a", input: true)]
        XCTAssertEqual(mic(.right, devices: devices, right: "usb"), "usb")
        XCTAssertNil(mic(.off, devices: devices, right: "usb"))
    }

    func testKnownScreensCanIdentifyMicsBeforeSpeakersAreReady() {
        let displays = [
            DisplayEndpoint(id: 1, name: "Studio Display XDR", originX: -1, vendor: 0x610, model: 1, isStudioDisplay: true),
            DisplayEndpoint(id: 2, name: "Studio Display", originX: 0, vendor: 0x610, model: 2, isStudioDisplay: true)
        ]
        let devices = [endpoint("a", input: true), endpoint("b", input: true, xdr: true)]
        let selected = DeviceMatching.microphone(
            pin: .left, devices: devices, leftSpeakerID: nil, rightSpeakerID: nil, displays: displays
        )
        XCTAssertEqual(selected?.id, "b")
    }
}
