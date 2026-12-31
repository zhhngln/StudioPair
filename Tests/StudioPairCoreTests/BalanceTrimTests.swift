import XCTest
@testable import StudioPairCore

final class BalanceTrimTests: XCTestCase {
    func testCenterHasUnityGainAndNoNegativeZero() {
        for value: Float in [0, -0.0, 0.0049, -0.0049] {
            let trim = BalanceTrim(value)
            XCTAssertEqual(trim.value, 0)
            XCTAssertEqual(trim.formatted, "Center")
            XCTAssertEqual(trim.gains, ChannelVolumes(left: 1, right: 1))
        }
    }

    func testRoundingAndOnePercentStepsEitherSideOfCenter() {
        XCTAssertEqual(BalanceTrim(0.005).formatted, "R 1%")
        XCTAssertEqual(BalanceTrim(-0.005).formatted, "L 1%")
        XCTAssertEqual(BalanceTrim(0.124).formatted, "R 12%")
        XCTAssertEqual(BalanceTrim(-0.125).formatted, "L 13%")
        XCTAssertEqual(BalanceTrim(BalanceTrim.step).percent, 1)
        XCTAssertEqual(BalanceTrim(-BalanceTrim.step).percent, -1)
    }

    func testFiniteOutliersSaturateBeforeConversionToInteger() {
        let left = BalanceTrim(-Float.greatestFiniteMagnitude)
        let right = BalanceTrim(Float.greatestFiniteMagnitude)
        XCTAssertEqual(left.value, -1)
        XCTAssertEqual(right.value, 1)
        XCTAssertEqual(left.formatted, "L 100%")
        XCTAssertEqual(right.formatted, "R 100%")
        XCTAssertEqual(left.gains, ChannelVolumes(left: 1, right: 0))
        XCTAssertEqual(right.gains, ChannelVolumes(left: 0, right: 1))
    }

    func testNonfiniteTrimCannotReachVolumeOrReadout() {
        for value: Float in [.nan, .infinity, -.infinity] {
            XCTAssertEqual(BalanceTrim(value), BalanceTrim(0))
            XCTAssertEqual(VolumeMath.channelVolumes(master: 0.7, balance: value),
                           ChannelVolumes(left: 0.7, right: 0.7))
        }
    }

    func testEveryStepIsSymmetricMonotonicAndNeverBoosts() {
        var previous = ChannelVolumes(left: 1, right: 0)
        for percent in -100...100 {
            let value = Float(percent) / 100
            let gains = BalanceTrim(value).gains
            XCTAssertEqual(gains.left, BalanceTrim(-value).gains.right)
            XCTAssertEqual(max(gains.left, gains.right), 1)
            XCTAssertGreaterThanOrEqual(min(gains.left, gains.right), 0)
            XCTAssertLessThanOrEqual(gains.left, previous.left)
            XCTAssertGreaterThanOrEqual(gains.right, previous.right)
            previous = gains
        }
    }

    func testFineTrimIsAppliedOnceToMasterAndRespectsMute() {
        let levels = VolumeMath.appliedVolumes(master: 0.8, balance: -0.02, muted: false)
        XCTAssertEqual(levels.left, 0.8, accuracy: 0.00001)
        XCTAssertEqual(levels.right, 0.784, accuracy: 0.00001)
        XCTAssertEqual(VolumeMath.appliedVolumes(master: 0.8, balance: -0.02, muted: true),
                       ChannelVolumes(left: 0, right: 0))
        XCTAssertEqual(VolumeMath.channelVolumes(master: 2, balance: 0.03), BalanceTrim(0.03).gains)
        XCTAssertEqual(VolumeMath.channelVolumes(master: .nan, balance: 0.2), ChannelVolumes(left: 0, right: 0))
    }

    func testAllSavedPercentagesRoundTripAndOverrideLegacyValues() {
        for percent in -100...100 {
            let trim = BalanceTrim(Float(percent) / 100)
            let saved = Preferences([Preferences.balanceTrimKey: trim.percent, "balance": 0.5])
            XCTAssertEqual(saved.balance, trim.value)
            XCTAssertEqual(BalanceTrim(saved.balance).percent, percent)
        }
    }

    func testCorruptPercentagesCannotResurrectLegacyTrim() {
        let invalid: [Any] = [true, "5", [1], Float.nan, Double.infinity, -Float.infinity]
        for value in invalid {
            XCTAssertEqual(Preferences([Preferences.balanceTrimKey: value, "balance": -1]).balance, 0)
        }
        XCTAssertEqual(Preferences([Preferences.balanceTrimKey: -120]).balance, -1)
        XCTAssertEqual(Preferences([Preferences.balanceTrimKey: 101]).balance, 1)
    }

    func testLegacyBalanceKeepsItsOriginalCenterTolerance() {
        XCTAssertEqual(Preferences([:]).balance, 0)
        XCTAssertEqual(Preferences(["balance": -0.045]).balance, 0)
        XCTAssertEqual(Preferences(["balance": -0.05]).balance, -0.05)
        XCTAssertEqual(Preferences(["balance": 0.27]).balance, 0.27)
    }
}
