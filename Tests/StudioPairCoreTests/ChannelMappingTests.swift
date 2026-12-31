import XCTest
@testable import StudioPairCore

final class ChannelMappingTests: XCTestCase {
    func testStereoMapsLeftDisplayToLeftChannel() {
        let map = ChannelMapping.map(mode: .stereo, swapped: false, leftChannelCount: 2, rightChannelCount: 2)
        XCTAssertFalse(map.stacked)
        XCTAssertEqual(map.preferredLeft, 1)
        XCTAssertEqual(map.preferredRight, 3)
        XCTAssertEqual(map.leftDisplayOutputChannels, [1, 2])
        XCTAssertEqual(map.rightDisplayOutputChannels, [3, 4])
    }

    func testStereoSwapSendsLeftChannelToRightDisplay() {
        let map = ChannelMapping.map(mode: .stereo, swapped: true, leftChannelCount: 2, rightChannelCount: 2)
        XCTAssertFalse(map.stacked)
        XCTAssertEqual(map.preferredLeft, 3)
        XCTAssertEqual(map.preferredRight, 1)
        XCTAssertEqual(map.leftDisplayOutputChannels, [3, 4])
        XCTAssertEqual(map.rightDisplayOutputChannels, [1, 2])
    }

    func testMirrorStacksAndKeepsNativeStereo() {
        let map = ChannelMapping.map(mode: .mirror, swapped: false, leftChannelCount: 2, rightChannelCount: 2)
        XCTAssertTrue(map.stacked)
        XCTAssertEqual(map.preferredLeft, 1)
        XCTAssertEqual(map.preferredRight, 2)
    }

    func testMonoDevicesStillProduceDistinctPreferredChannels() {
        let map = ChannelMapping.map(mode: .stereo, swapped: false, leftChannelCount: 1, rightChannelCount: 1)
        XCTAssertEqual(map.preferredLeft, 1)
        XCTAssertEqual(map.preferredRight, 2)
    }

    func testSwapFlagToggles() {
        XCTAssertTrue(ChannelMapping.swappedFlag(current: false))
        XCTAssertFalse(ChannelMapping.swappedFlag(current: true))
    }
}
