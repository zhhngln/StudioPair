import XCTest
@testable import StudioPairCore

final class MicLockLogicTests: XCTestCase {
    func testRestoresPinnedMicWhenSystemSwitchesAway() {
        let restored = MicLockLogic.restoredInputID(
            pin: .left,
            pinnedDeviceID: "left-mic",
            currentDefaultID: "macbook-mic",
            availableInputIDs: ["left-mic", "macbook-mic"],
            lockEnabled: true,
            userOverrideActive: false
        )
        XCTAssertEqual(restored, "left-mic")
    }

    func testDoesNothingWhenAlreadyPinned() {
        let restored = MicLockLogic.restoredInputID(
            pin: .right,
            pinnedDeviceID: "right-mic",
            currentDefaultID: "right-mic",
            availableInputIDs: ["right-mic"],
            lockEnabled: true,
            userOverrideActive: false
        )
        XCTAssertNil(restored)
    }

    func testOffPinDisablesLock() {
        let restored = MicLockLogic.restoredInputID(
            pin: .off,
            pinnedDeviceID: "left-mic",
            currentDefaultID: "macbook-mic",
            availableInputIDs: ["left-mic", "macbook-mic"],
            lockEnabled: true,
            userOverrideActive: false
        )
        XCTAssertNil(restored)
    }

    func testMissingPinnedDeviceDoesNotRestore() {
        let restored = MicLockLogic.restoredInputID(
            pin: .left,
            pinnedDeviceID: "left-mic",
            currentDefaultID: "macbook-mic",
            availableInputIDs: ["macbook-mic"],
            lockEnabled: true,
            userOverrideActive: false
        )
        XCTAssertNil(restored)
    }

    func testUserOverridePausesLock() {
        let restored = MicLockLogic.restoredInputID(
            pin: .left,
            pinnedDeviceID: "left-mic",
            currentDefaultID: "usb-mic",
            availableInputIDs: ["left-mic", "usb-mic"],
            lockEnabled: true,
            userOverrideActive: true
        )
        XCTAssertNil(restored)
    }

    func testMicrophoneSelectionPrefersMatchingDisplay() {
        let devices = [
            AudioEndpoint(id: "L-spk", deviceID: 1, name: "Studio Display Speakers", isStudioDisplay: true, hasOutput: true, hasInput: false, outputChannelCount: 2),
            AudioEndpoint(id: "R-spk", deviceID: 2, name: "Studio Display XDR Speakers", isStudioDisplay: true, hasOutput: true, hasInput: false, outputChannelCount: 2),
            AudioEndpoint(id: "L-mic", deviceID: 3, name: "Studio Display Microphone", isStudioDisplay: true, hasOutput: false, hasInput: true, inputChannelCount: 1),
            AudioEndpoint(id: "R-mic", deviceID: 4, name: "Studio Display XDR Microphone", isStudioDisplay: true, hasOutput: false, hasInput: true, inputChannelCount: 1)
        ]
        let displays = [
            DisplayEndpoint(id: 1, name: "Studio Display", originX: 0, vendor: 0x610, model: 1, isStudioDisplay: true),
            DisplayEndpoint(id: 2, name: "Studio Display XDR", originX: 2560, vendor: 0x610, model: 2, isStudioDisplay: true)
        ]
        let left = DeviceMatching.microphone(pin: .left, devices: devices, leftSpeakerID: "L-spk", rightSpeakerID: "R-spk", displays: displays)
        let right = DeviceMatching.microphone(pin: .right, devices: devices, leftSpeakerID: "L-spk", rightSpeakerID: "R-spk", displays: displays)
        XCTAssertEqual(left?.id, "L-mic")
        XCTAssertEqual(right?.id, "R-mic")
    }

    func testMicrophoneSelectionFallsBackToPairedVirtualInputs() {
        let devices = [
            AudioEndpoint(id: "bh2", deviceID: 1, name: "BlackHole 2ch", isStudioDisplay: false, hasOutput: true, hasInput: true, outputChannelCount: 2, inputChannelCount: 2),
            AudioEndpoint(id: "bh16", deviceID: 2, name: "BlackHole 16ch", isStudioDisplay: false, hasOutput: true, hasInput: true, outputChannelCount: 16, inputChannelCount: 16)
        ]
        let left = DeviceMatching.microphone(pin: .left, devices: devices, leftSpeakerID: "bh2", rightSpeakerID: "bh16", displays: [])
        let right = DeviceMatching.microphone(pin: .right, devices: devices, leftSpeakerID: "bh2", rightSpeakerID: "bh16", displays: [])
        XCTAssertEqual(left?.id, "bh2")
        XCTAssertEqual(right?.id, "bh16")
    }
}
