import XCTest
@testable import StudioPairCore

final class QuickActionTests: XCTestCase {
    func testHintsAndKeysAreUniqueAndAvoidStandardCommands() {
        let actions = QuickAction.allCases
        XCTAssertEqual(actions.map(\.hint), ["⌘1", "⌘2", "⌘3", "⌘4"])
        XCTAssertEqual(Set(actions.map(\.rawValue)).count, actions.count)
        for key in ",qms" {
            XCTAssertNil(QuickAction(rawValue: key))
        }
    }

    func testCommandOneTogglesInBothDirections() {
        let action = QuickAction(rawValue: "1")
        XCTAssertEqual(action?.command(mode: .stereo, isPaired: true, canTest: true), .setMode(.mirror))
        XCTAssertEqual(action?.command(mode: .mirror, isPaired: true, canTest: false), .setMode(.stereo))
    }

    func testOffAndPausedIgnoreAllKeysEvenWithStaleAvailability() {
        for action in QuickAction.allCases {
            XCTAssertNil(action.command(mode: nil, isPaired: true, canTest: true))
        }
    }

    func testSwapRequiresPairButNeverRequiresAudibleVolume() {
        let action = QuickAction(rawValue: "2")
        for mode in AudioPairMode.allCases {
            XCTAssertEqual(action?.command(mode: mode, isPaired: true, canTest: false), .swap)
            XCTAssertNil(action?.command(mode: mode, isPaired: false, canTest: true))
        }
    }

    func testToneKeysPreserveSidesForPairAndDemo() {
        for paired in [true, false] {
            for mode in AudioPairMode.allCases {
                let left = QuickAction(rawValue: "3")?.command(mode: mode, isPaired: paired, canTest: true)
                let right = QuickAction(rawValue: "4")?.command(mode: mode, isPaired: paired, canTest: true)
                XCTAssertEqual(left, .testTone(.left))
                XCTAssertEqual(right, .testTone(.right))
            }
        }
    }

    func testUnavailableTonesAreSuppressedWithoutBlockingModeSelection() {
        for paired in [true, false] {
            XCTAssertNil(QuickAction.testLeft.command(mode: .stereo, isPaired: paired, canTest: false))
            XCTAssertNil(QuickAction.testRight.command(mode: .mirror, isPaired: paired, canTest: false))
            XCTAssertEqual(QuickAction.toggleMode.command(mode: .stereo, isPaired: paired, canTest: false),
                           .setMode(.mirror))
        }
    }
}
