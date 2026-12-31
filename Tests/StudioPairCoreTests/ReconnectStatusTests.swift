import XCTest
@testable import StudioPairCore

final class ReconnectStatusTests: XCTestCase {
    private let steady = ReconnectStatus.Event.refreshed(wasPaired: true, isPaired: true, endpointsChanged: false)
    private let lost = ReconnectStatus.Event.refreshed(wasPaired: true, isPaired: false, endpointsChanged: true)
    private let waiting = ReconnectStatus.Event.refreshed(wasPaired: false, isPaired: false, endpointsChanged: false)
    private let restored = ReconnectStatus.Event.refreshed(wasPaired: false, isPaired: true, endpointsChanged: true)

    func testIdleAndUnchangedSnapshotsAreSilent() {
        XCTAssertNil(ReconnectStatus.idle.message)
        XCTAssertNil(ReconnectStatus.idle.displayDuration)
        XCTAssertEqual(ReconnectStatus.idle.next(steady), .idle)
        XCTAssertEqual(ReconnectStatus.idle.next(waiting), .idle)
    }

    func testWakeAndRepeatedNotificationsSettleWithoutFalseReconnect() {
        let checking = ReconnectStatus.idle.next(.wake)
        XCTAssertEqual(checking, .checking)
        XCTAssertEqual(checking.next(.wake), checking)
        XCTAssertEqual(checking.next(steady), checking)
        XCTAssertEqual(checking.next(.expired), .idle)
    }

    func testFailoverFallsBackToPersistentStatusIfSpeakerStaysMissing() {
        let disconnected = ReconnectStatus.idle.next(lost)
        XCTAssertEqual(disconnected, .reconnecting)
        XCTAssertEqual(disconnected.next(waiting), disconnected)
        XCTAssertNil(disconnected.next(.expired).next(waiting).message)
    }

    func testReconnectReplacesPendingDisconnectAndSurvivesAggregateNotification() {
        let recovered = ReconnectStatus.idle.next(.wake).next(lost).next(restored)
        XCTAssertEqual(recovered, .reconnected)
        XCTAssertEqual(recovered.next(steady), recovered)
        XCTAssertEqual(recovered.next(.expired), .idle)
        XCTAssertEqual(recovered.next(lost), .reconnecting)
    }

    func testReplacementEndpointsCanReconnectBetweenSnapshots() {
        let replacement = ReconnectStatus.Event.refreshed(wasPaired: true, isPaired: true, endpointsChanged: true)
        XCTAssertEqual(ReconnectStatus.idle.next(replacement), .reconnected)
        XCTAssertEqual(ReconnectStatus.idle.next(restored), .reconnected)
    }

    func testRetryWaitsForActualEnumerationAndIgnoresOldTimeout() {
        let retrying = ReconnectStatus.checking.next(.enumerationFailed)
        XCTAssertEqual(retrying, .retrying)
        XCTAssertNotNil(retrying.message)
        XCTAssertNil(retrying.displayDuration)
        XCTAssertEqual(retrying.next(.expired).next(.enumerationFailed), .retrying)
        XCTAssertEqual(retrying.next(steady), .idle)
        XCTAssertEqual(retrying.next(waiting), .idle)
        XCTAssertEqual(retrying.next(restored), .reconnected)
        XCTAssertEqual(retrying.next(lost), .reconnecting)
    }

    func testTransientMessagesExpireAndAllStatesResetOnSleepOrDisable() {
        for state in [ReconnectStatus.checking, .reconnecting, .reconnected] {
            XCTAssertNotNil(state.message)
            XCTAssertEqual(state.displayDuration, .milliseconds(1_500))
            XCTAssertEqual(state.next(.expired), .idle)
            XCTAssertEqual(state.next(.reset), .idle)
        }
        XCTAssertEqual(ReconnectStatus.retrying.next(.reset), .idle)
        XCTAssertEqual(ReconnectStatus.idle.next(.reset), .idle)
    }
}
