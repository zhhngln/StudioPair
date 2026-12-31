import Foundation
import XCTest
@testable import StudioPairCore

final class DiagnosticSummaryTests: XCTestCase {
    private func screen(_ id: UInt32, _ name: String, studio: Bool = true) -> DisplayEndpoint {
        DisplayEndpoint(id: id, name: name, originX: 0, vendor: 0x610, model: 987654321, isStudioDisplay: studio)
    }

    private func speaker(_ id: String, _ device: UInt32, name: String = "Studio Display",
                         studio: Bool = true, channels: Int = 2) -> AudioEndpoint {
        AudioEndpoint(id: id, deviceID: device, name: name, manufacturer: "Private manufacturer",
                      isStudioDisplay: studio, hasOutput: true, hasInput: false, outputChannelCount: channels)
    }

    private func summary(
        version: String? = "0.4.0", build: String? = "4", displays: [DisplayEndpoint] = [],
        audio: DiagnosticSummary.Audio = .waiting, balance: Float = 0,
        login: LoginItemStatus = .notRegistered, reconnect: DiagnosticSummary.Reconnect = .none
    ) -> String {
        DiagnosticSummary.format(version: version, build: build, displays: displays, audio: audio,
                                 balance: balance, launchAtLogin: login, lastReconnect: reconnect)
    }

    func testCompleteStereoSummaryUsesActualChannelsAndModelFamilies() {
        let displays = [screen(1, "Studio Display XDR"), screen(2, "Studio Display")]
        let left = speaker("left", 23, channels: 4)
        let right = speaker("right", 24, name: "Studio Display XDR Speakers")
        let result = summary(displays: displays, audio: .paired(mode: .stereo, left: left, right: right, manual: false),
                             balance: -0.03, login: .enabled, reconnect: .connected)
        XCTAssertEqual(result, """
        StudioPair 0.4.0 (build 4)
        Studio Displays: 2 (Studio Display × 1, Studio Display XDR × 1)
        Pair: Paired (automatic)
        Audio mode: Stereo
        L/R mapping: L → Studio Display (ch 1), R → Studio Display XDR (ch 5)
        Balance trim: L 3%
        Launch at Login: Enabled
        Last reconnect: Speakers connected
        """)
    }

    func testSwapReversesAnonymousDestinationsWithoutSwappingHALChannelsTwice() {
        let a = speaker("AAA", 30)
        let b = speaker("BBB", 31)
        let first = summary(audio: .paired(mode: .stereo, left: a, right: b, manual: false))
        let swapped = summary(audio: .paired(mode: .stereo, left: b, right: a, manual: false))
        XCTAssertTrue(first.contains("L → Studio Display 1 (ch 1), R → Studio Display 2 (ch 3)"))
        XCTAssertTrue(swapped.contains("L → Studio Display 2 (ch 1), R → Studio Display 1 (ch 3)"))
        XCTAssertFalse(swapped.contains("AAA"))
        XCTAssertFalse(swapped.contains("BBB"))
    }

    func testManualMirrorDescribesBothDestinationsWithoutDeviceNames() {
        let left = speaker("usb-998877", 31, name: "Alice’s USB DAC", studio: false)
        let right = speaker("bluetooth-123", 32, name: "Office headphones", studio: false)
        let result = summary(audio: .paired(mode: .mirror, left: left, right: right, manual: true),
                             balance: 0.01, login: .requiresApproval, reconnect: .retrying)
        XCTAssertTrue(result.contains("Pair: Paired (manual)"))
        XCTAssertTrue(result.contains("Audio mode: Mirror"))
        XCTAssertTrue(result.contains("L+R → both (L: Speaker 2, R: Speaker 1)"))
        XCTAssertTrue(result.contains("Balance trim: R 1%"))
        XCTAssertTrue(result.contains("Launch at Login: Needs approval"))
        XCTAssertTrue(result.hasSuffix("Last reconnect: Retrying"))
        for secret in ["usb-", "bluetooth", "Alice", "headphones", "manufacturer"] {
            XCTAssertFalse(result.contains(secret))
        }
    }

    func testCountsOnlyDistinctRecognizedScreensAndNeverPrintsTheirIDs() {
        let displays = [
            screen(88, "StudioDisplay"), screen(88, "StudioDisplay"), screen(99, "STUDIO   DISPLAY"),
            screen(0, "Studio Display XDR"), screen(77, "Other", studio: false)
        ]
        let result = summary(displays: displays)
        XCTAssertTrue(result.contains("Studio Displays: 2 (Studio Display × 2)"))
        for value in ["88", "99", "77", "987654321", "XDR", "Other"] {
            XCTAssertFalse(result.contains(value))
        }
    }

    func testEmptyAndUnrecognizedScreenNamesBecomeFixedLabels() {
        let result = summary(displays: [screen(1, ""), screen(2, "Alice Home Monitor")])
        XCTAssertTrue(result.contains("Studio Displays: 2 (Unknown × 2)"))
        XCTAssertFalse(result.contains("Alice"))
    }

    func testDeviceMetadataCannotInjectClipboardFields() {
        let privateText = "/Users/alice/Documents\nSerial: ABC123\nalice@example.org"
        let left = speaker(privateText, 654321, name: "Studio Display \(privateText)")
        let right = speaker("serial-ABC123", 654322, name: "Studio Display XDR \(privateText)")
        let result = summary(displays: [screen(33, "Studio Display \(privateText)")],
                             audio: .paired(mode: .stereo, left: left, right: right, manual: true))
        for secret in ["Users", "alice", "Serial", "ABC123", "@", "65432", "Private", "987654321"] {
            XCTAssertFalse(result.contains(secret))
        }
        XCTAssertEqual(result.components(separatedBy: "\n").count, 8)
    }

    func testMissingMetadataAndNonfiniteBalanceHaveCompleteFallbacks() {
        let result = summary(version: nil, build: nil, balance: .nan)
        XCTAssertEqual(result, """
        StudioPair Unknown (build Unknown)
        Studio Displays: 0
        Pair: Waiting for two speakers
        Audio mode: Inactive
        L/R mapping: Inactive
        Balance trim: Center
        Launch at Login: Off
        Last reconnect: None
        """)
    }

    func testMalformedVersionAndBuildAreRejectedAsWholeFields() {
        for bad in ["", " ", "\n", "/Users/jane", "user@example.org", "123456789", "４", "4\nPair: Jane",
                    "-5", "4+test", "4\u{0000}", "4 ", "4\u{202E}"] {
            XCTAssertTrue(summary(version: bad, build: bad).hasPrefix("StudioPair Unknown (build Unknown)\n"))
        }
        for bad in ["0.4", "0..4", ".1.1", "0.4.", "0.4.0.1", "1.0.1234", "0.4.0\n", "1.2.x"] {
            XCTAssertTrue(summary(version: bad).hasPrefix("StudioPair Unknown (build 4)\n"))
        }
        XCTAssertTrue(summary(build: "1.0").hasPrefix("StudioPair 0.4.0 (build Unknown)\n"))
        XCTAssertTrue(summary(version: "12.34.56", build: "12345").hasPrefix("StudioPair 12.34.56 (build 12345)\n"))
    }

    func testMalformedEndpointsNeverProduceInventedMappingsOrOverflow() {
        let left = speaker("left", 1)
        var input = speaker("mic", 2)
        input.hasOutput = false
        for bad in [input, speaker(" ", 2), speaker("left", 2), speaker("right", 0), speaker("right", 1),
                    speaker("right", 2, channels: 0), speaker("right", 2, channels: -1),
                    speaker("right", 2, channels: Int.max)] {
            let result = summary(audio: .paired(mode: .stereo, left: left, right: bad, manual: true))
            XCTAssertTrue(result.contains("Pair: Unavailable"))
            XCTAssertTrue(result.contains("L/R mapping: Unavailable"))
        }
    }

    func testInactiveAndFailoverRoutesDoNotClaimAnActiveStereoPair() {
        let cases: [(DiagnosticSummary.Audio, String, String)] = [
            (.off, "Off", "Inactive"), (.paused, "Paused", "Inactive"),
            (.demo, "Demo", "Current output"), (.unavailable, "Unavailable", "Unavailable"),
            (.single(.left), "One speaker", "L+R → left speaker"),
            (.single(.right), "One speaker", "L+R → right speaker")
        ]
        for (audio, pair, mapping) in cases {
            let result = summary(audio: audio)
            XCTAssertTrue(result.contains("Pair: \(pair)\n"))
            XCTAssertTrue(result.contains("L/R mapping: \(mapping)\n"))
            XCTAssertFalse(result.contains("Stereo"))
            XCTAssertFalse(result.contains("Mirror"))
        }
    }

    func testStatusValuesAndOutOfRangeBalanceStayBounded() {
        let statuses: [(DiagnosticSummary.Reconnect, String)] = [
            (.checking, "Checking speakers"), (.disconnected, "Pair unavailable"), (.failed, "Failed")
        ]
        for (status, label) in statuses {
            let result = summary(balance: 10, login: .unavailable, reconnect: status)
            XCTAssertTrue(result.contains("Balance trim: R 100%"))
            XCTAssertTrue(result.contains("Launch at Login: Unavailable"))
            XCTAssertTrue(result.hasSuffix("Last reconnect: \(label)"))
        }
        XCTAssertTrue(summary(balance: -.infinity, login: .notFound).contains("Balance trim: Center"))
        XCTAssertTrue(summary(balance: -2).contains("Balance trim: L 100%"))
    }
}
