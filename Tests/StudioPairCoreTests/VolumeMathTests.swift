import XCTest
@testable import StudioPairCore

final class VolumeMathTests: XCTestCase {
    func testCenteredBalanceKeepsBothChannelsAtMaster() {
        let volumes = VolumeMath.channelVolumes(master: 0.5, balance: 0)
        XCTAssertEqual(volumes.left, 0.5, accuracy: 0.0001)
        XCTAssertEqual(volumes.right, 0.5, accuracy: 0.0001)
    }

    func testBalanceFullRightMutesLeft() {
        let volumes = VolumeMath.channelVolumes(master: 1, balance: 1)
        XCTAssertEqual(volumes.left, 0, accuracy: 0.0001)
        XCTAssertEqual(volumes.right, 1, accuracy: 0.0001)
    }

    func testBalanceFullLeftMutesRight() {
        let volumes = VolumeMath.channelVolumes(master: 0.8, balance: -1)
        XCTAssertEqual(volumes.left, 0.8, accuracy: 0.0001)
        XCTAssertEqual(volumes.right, 0, accuracy: 0.0001)
    }

    func testPartialBalanceAttenuatesFarSideOnly() {
        let volumes = VolumeMath.channelVolumes(master: 1, balance: 0.25)
        XCTAssertEqual(volumes.left, 0.75, accuracy: 0.0001)
        XCTAssertEqual(volumes.right, 1, accuracy: 0.0001)
    }

    func testMuteZerosBothChannels() {
        let volumes = VolumeMath.appliedVolumes(master: 0.7, balance: -0.2, muted: true)
        XCTAssertEqual(volumes.left, 0)
        XCTAssertEqual(volumes.right, 0)
    }

    func testStepAndClamp() {
        XCTAssertEqual(VolumeMath.stepped(master: 0.5, direction: 1), 0.5 + VolumeMath.step, accuracy: 0.0001)
        XCTAssertEqual(VolumeMath.stepped(master: 0, direction: -1), 0)
        XCTAssertEqual(VolumeMath.stepped(master: 1, direction: 1), 1)
        XCTAssertEqual(VolumeMath.clamp(1.4), 1)
        XCTAssertEqual(VolumeMath.clamp(-0.2), 0)
    }

    func testMuteToggle() {
        XCTAssertTrue(VolumeMath.toggleMute(isMuted: false))
        XCTAssertFalse(VolumeMath.toggleMute(isMuted: true))
    }

    func testBalanceSnapsToCenter() {
        XCTAssertEqual(VolumeMath.snappedBalance(0.03), 0)
        XCTAssertEqual(VolumeMath.snappedBalance(-0.04), 0)
        XCTAssertEqual(VolumeMath.snappedBalance(0.2), 0.2, accuracy: 0.0001)
        XCTAssertEqual(VolumeMath.snappedBalance(-1.4), -1)
    }
}
