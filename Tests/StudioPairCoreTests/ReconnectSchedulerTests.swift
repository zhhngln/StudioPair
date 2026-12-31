import XCTest
@testable import StudioPairCore

final class ReconnectSchedulerTests: XCTestCase {
    private let start = ContinuousClock().now
    private let missing = PairingSnapshot(status: .waitingForTwo)

    private func time(_ milliseconds: Int) -> ContinuousClock.Instant {
        start.advanced(by: .milliseconds(milliseconds))
    }

    func testBurstRunsOnlyAtTheTrailingEdge() throws {
        var scheduler = ReconnectScheduler()
        let first = try XCTUnwrap(scheduler.schedule(.hotPlug, at: start))
        let second = try XCTUnwrap(scheduler.schedule(.hotPlug, at: time(100)))
        let last = try XCTUnwrap(scheduler.schedule(.hotPlug, at: time(290)))
        XCTAssertEqual(first.deadline, time(250))
        XCTAssertEqual(last.deadline, time(540))
        XCTAssertFalse(scheduler.begin(first, at: time(400)))
        XCTAssertFalse(scheduler.begin(second, at: time(400)))
        XCTAssertFalse(scheduler.begin(last, at: time(539)))
        XCTAssertTrue(scheduler.begin(last, at: time(540)))
        XCTAssertFalse(scheduler.begin(last, at: time(541)))
    }

    func testSustainedEventsCannotStarveARefresh() throws {
        var scheduler = ReconnectScheduler()
        var pending = try XCTUnwrap(scheduler.schedule(.hotPlug, at: start))
        for tick in stride(from: 100, through: 900, by: 100) {
            pending = scheduler.schedule(.hotPlug, at: time(tick)) ?? pending
        }
        XCTAssertEqual(pending.deadline, time(1_000))
        XCTAssertTrue(scheduler.begin(pending, at: time(1_000)))
    }

    func testDeviceChangeAndBothWakeEventsShareOneWakeRefresh() throws {
        var scheduler = ReconnectScheduler()
        let plug = try XCTUnwrap(scheduler.schedule(.hotPlug, at: start))
        let wake = try XCTUnwrap(scheduler.schedule(.wake, at: time(10)))
        XCTAssertNil(scheduler.schedule(.wake, at: time(10)))
        let last = try XCTUnwrap(scheduler.schedule(.hotPlug, at: time(20)))
        XCTAssertFalse(scheduler.begin(plug, at: last.deadline))
        XCTAssertFalse(scheduler.begin(wake, at: last.deadline))
        XCTAssertTrue(scheduler.begin(last, at: last.deadline))
        XCTAssertTrue(scheduler.isWaking)
        XCTAssertNil(scheduler.finish(succeeded: true, at: last.deadline))
        XCTAssertFalse(scheduler.isWaking)
    }

    func testBackoffIsMeasuredFromEachFailureAndStopsAfterFourRetries() throws {
        var scheduler = ReconnectScheduler()
        scheduler.beginImmediately()
        var now = start
        for (index, delay) in [400, 800, 1_600, 3_000].enumerated() {
            let request = try XCTUnwrap(scheduler.finish(succeeded: false, at: now))
            XCTAssertEqual(scheduler.retryCount, index + 1)
            XCTAssertEqual(request.deadline, now.advanced(by: .milliseconds(delay)))
            XCTAssertTrue(scheduler.begin(request, at: request.deadline))
            now = request.deadline.advanced(by: .milliseconds(30))
        }
        XCTAssertFalse(scheduler.canRetry)
        XCTAssertNil(scheduler.finish(succeeded: false, at: now))
        XCTAssertNil(scheduler.schedule(.poll, at: now))
        XCTAssertNil(scheduler.finish(succeeded: false, at: now))
        let fresh = try XCTUnwrap(scheduler.schedule(.hotPlug, at: now))
        XCTAssertEqual(scheduler.retryCount, 0)
        XCTAssertEqual(fresh.deadline, now.advanced(by: .milliseconds(250)))
    }

    func testWakeAndAggregateNotificationsCannotBypassBackoff() throws {
        var scheduler = ReconnectScheduler()
        scheduler.beginImmediately()
        let retry = try XCTUnwrap(scheduler.finish(succeeded: false, at: start))
        XCTAssertNil(scheduler.schedule(.hotPlug, at: time(10)))
        XCTAssertNil(scheduler.schedule(.wake, at: time(20)))
        XCTAssertTrue(scheduler.isWaking)
        let postponed = try XCTUnwrap(scheduler.schedule(.hotPlug, at: time(380)))
        XCTAssertFalse(scheduler.begin(retry, at: time(400)))
        XCTAssertEqual(postponed.deadline, time(630))
        let last = try XCTUnwrap(scheduler.schedule(.wake, at: time(600)))
        XCTAssertEqual(last.deadline, time(650))
        XCTAssertEqual(scheduler.retryCount, 1)
        XCTAssertTrue(scheduler.begin(last, at: time(650)))
        let next = try XCTUnwrap(scheduler.finish(succeeded: false, at: time(650)))
        XCTAssertEqual(next.deadline, time(1_450))
        XCTAssertTrue(scheduler.isWaking)
    }

    func testSuccessfulRetryResetsBudgetAndDoesNotLeaveAWakeTimer() throws {
        var scheduler = ReconnectScheduler()
        let wake = try XCTUnwrap(scheduler.schedule(.wake, at: start))
        XCTAssertTrue(scheduler.begin(wake, at: time(250)))
        let retry = try XCTUnwrap(scheduler.finish(succeeded: false, at: time(250)))
        XCTAssertTrue(scheduler.begin(retry, at: time(650)))
        XCTAssertNil(scheduler.finish(succeeded: true, at: time(650)))
        XCTAssertEqual(scheduler.retryCount, 0)
        XCTAssertFalse(scheduler.isWaking)
        XCTAssertFalse(scheduler.begin(retry, at: time(800)))
        let next = try XCTUnwrap(scheduler.schedule(.hotPlug, at: time(900)))
        XCTAssertTrue(scheduler.begin(next, at: time(1_150)))
        let firstRetry = try XCTUnwrap(scheduler.finish(succeeded: false, at: time(1_150)))
        XCTAssertEqual(firstRetry.deadline, time(1_550))
    }

    func testCancellationInvalidatesEvenAnIdenticalDeadline() throws {
        var scheduler = ReconnectScheduler()
        let old = try XCTUnwrap(scheduler.schedule(.wake, at: start))
        scheduler.cancel()
        scheduler.cancel()
        let next = try XCTUnwrap(scheduler.schedule(.hotPlug, at: start))
        XCTAssertFalse(scheduler.isWaking)
        XCTAssertFalse(scheduler.begin(old, at: time(250)))
        XCTAssertTrue(scheduler.begin(next, at: time(250)))
        scheduler.cancel()
        XCTAssertNil(scheduler.finish(succeeded: false, at: time(300)))
    }

    func testManualRefreshSupersedesOutstandingRetry() throws {
        var scheduler = ReconnectScheduler()
        scheduler.beginImmediately()
        let retry = try XCTUnwrap(scheduler.finish(succeeded: false, at: start))
        scheduler.beginImmediately()
        XCTAssertEqual(scheduler.retryCount, 0)
        XCTAssertFalse(scheduler.begin(retry, at: time(500)))
        XCTAssertNil(scheduler.schedule(.hotPlug, at: time(500)))
        XCTAssertNil(scheduler.finish(succeeded: true, at: time(500)))
    }

    func testPollNeverExtendsDebounceOrRetry() throws {
        var scheduler = ReconnectScheduler()
        let poll = try XCTUnwrap(scheduler.schedule(.poll, at: start))
        XCTAssertNil(scheduler.schedule(.poll, at: time(200)))
        XCTAssertTrue(scheduler.begin(poll, at: time(250)))
        let retry = try XCTUnwrap(scheduler.finish(succeeded: false, at: time(250)))
        XCTAssertNil(scheduler.schedule(.poll, at: time(600)))
        scheduler.cancel()
        XCTAssertFalse(scheduler.begin(retry, at: time(650)))
        XCTAssertEqual(scheduler.retryCount, 0)
    }

    func testUnplugNeedsOneConfirmationBeforeFailover() throws {
        var scheduler = ReconnectScheduler()
        scheduler.beginImmediately()
        let single = PairingSnapshot(status: .singleFailover(remainingID: "a", remainingName: "Speaker"))
        XCTAssertTrue(scheduler.shouldWaitForPair(single, wasPaired: true, hasLayout: false))
        let retry = try XCTUnwrap(scheduler.finish(succeeded: false, at: start))
        XCTAssertTrue(scheduler.begin(retry, at: retry.deadline))
        XCTAssertFalse(scheduler.shouldWaitForPair(single, wasPaired: true, hasLayout: false))
        XCTAssertFalse(scheduler.shouldWaitForPair(missing, wasPaired: false, hasLayout: false))
    }

    func testPartialWakeSnapshotSettlesButLivePairIsImmediatelyUsable() throws {
        var scheduler = ReconnectScheduler()
        let wake = try XCTUnwrap(scheduler.schedule(.wake, at: start))
        XCTAssertTrue(scheduler.begin(wake, at: wake.deadline))
        let pair = PairingSnapshot(status: .paired(leftID: "a", rightID: "b"))
        XCTAssertFalse(scheduler.shouldWaitForPair(pair, wasPaired: true, hasLayout: true))
        var now = wake.deadline
        for _ in 0..<2 {
            XCTAssertTrue(scheduler.shouldWaitForPair(missing, wasPaired: false, hasLayout: false))
            let retry = try XCTUnwrap(scheduler.finish(succeeded: false, at: now))
            now = retry.deadline
            XCTAssertTrue(scheduler.begin(retry, at: now))
        }
        XCTAssertFalse(scheduler.shouldWaitForPair(missing, wasPaired: false, hasLayout: false))
    }

    func testLateScreenNamesGetTwoChecksOnlyWhenAWakeLostTheLayout() throws {
        var scheduler = ReconnectScheduler()
        XCTAssertFalse(scheduler.shouldWaitForLayout(hadLayout: true, hasLayout: false))
        let wake = try XCTUnwrap(scheduler.schedule(.wake, at: start))
        XCTAssertTrue(scheduler.begin(wake, at: wake.deadline))
        XCTAssertFalse(scheduler.shouldWaitForLayout(hadLayout: true, hasLayout: true))
        XCTAssertFalse(scheduler.shouldWaitForLayout(hadLayout: false, hasLayout: false))
        var now = wake.deadline
        for _ in 0..<2 {
            XCTAssertTrue(scheduler.shouldWaitForLayout(hadLayout: true, hasLayout: false))
            let retry = try XCTUnwrap(scheduler.finish(succeeded: false, at: now))
            now = retry.deadline
            XCTAssertTrue(scheduler.begin(retry, at: now))
        }
        XCTAssertFalse(scheduler.shouldWaitForLayout(hadLayout: true, hasLayout: false))
    }

    func testScreensWithoutSpeakersWaitOnlyWithinBudgetAndRespectManualChoice() throws {
        var scheduler = ReconnectScheduler()
        scheduler.beginImmediately()
        let manual = PairingSnapshot(status: .waitingForTwo, usedManualSelection: true)
        XCTAssertFalse(scheduler.shouldWaitForPair(manual, wasPaired: false, hasLayout: true))
        var now = start
        for _ in 0..<4 {
            XCTAssertTrue(scheduler.shouldWaitForPair(missing, wasPaired: false, hasLayout: true))
            let request = try XCTUnwrap(scheduler.finish(succeeded: false, at: now))
            now = request.deadline
            XCTAssertTrue(scheduler.begin(request, at: now))
        }
        XCTAssertFalse(scheduler.shouldWaitForPair(missing, wasPaired: true, hasLayout: true))
    }

    func testSpeakerIdentityIgnoresMetadataAndInputChanges() {
        let speaker = AudioEndpoint(id: "speaker", deviceID: 2, name: "Studio Display",
                                    isStudioDisplay: true, hasOutput: true, hasInput: false, outputChannelCount: 2)
        var updated = speaker
        updated.name = "Studio Display Speakers"
        updated.manufacturer = "Apple"
        updated.hasInput = true
        updated.inputChannelCount = 2
        XCTAssertEqual(speaker.outputIdentity, updated.outputIdentity)
        updated.deviceID = 3
        XCTAssertNotEqual(speaker.outputIdentity, updated.outputIdentity)
        updated = speaker
        updated.id = "replacement"
        XCTAssertNotEqual(speaker.outputIdentity, updated.outputIdentity)
        updated = speaker
        updated.outputChannelCount = 1
        XCTAssertNotEqual(speaker.outputIdentity, updated.outputIdentity)
    }
}
