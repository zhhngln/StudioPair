import XCTest
@testable import StudioPairCore

final class OutputRouteTests: XCTestCase {
    private let pair = OutputRoute.aggregateID

    func testIdleSessionNeverRestoresAnOutput() {
        let route = OutputRoute()
        XCTAssertNil(route.restoreID(currentID: "headphones", available: ["builtin", "headphones"]))
    }

    func testFailoverAndRebuildKeepOriginalDefault() {
        var route = OutputRoute()
        route.didSelect(pair, replacing: "builtin")
        route.didSelect(pair, replacing: pair)
        route.didSelect("right", replacing: "right")
        XCTAssertEqual(route.restoreID(currentID: "right", available: ["right", "builtin"]), "builtin")
        route.didSelect(pair, replacing: "right")
        XCTAssertEqual(route.restoreID(currentID: pair, available: [pair, "builtin"]), "builtin")
    }

    func testManualOutputChangePausesWithoutTakingBackControl() {
        var route = OutputRoute()
        route.didSelect(pair, replacing: "builtin")
        XCTAssertNil(route.restoreID(currentID: "headphones", available: [pair, "builtin", "headphones"]))
        route.observe(currentID: "headphones", managedDeviceAvailable: true)
        XCTAssertTrue(route.isPaused)
        XCTAssertNil(route.managedID)
        XCTAssertNil(route.restoreID(currentID: "headphones", available: ["builtin", "headphones"]))
        route.observe(currentID: pair, managedDeviceAvailable: false)
        route.didSelect(pair, replacing: pair)
        XCTAssertFalse(route.isPaused)
        XCTAssertEqual(route.restoreID(currentID: pair, available: ["headphones", pair]), "headphones")
    }

    func testDisappearingRouteIsNotAUserOverride() {
        var route = OutputRoute()
        route.didSelect(pair, replacing: "builtin")
        route.observe(currentID: nil, managedDeviceAvailable: true)
        route.observe(currentID: "right", managedDeviceAvailable: false)
        XCTAssertFalse(route.isPaused)
        XCTAssertEqual(route.managedID, pair)
        XCTAssertEqual(route.restoreID(currentID: nil, available: ["builtin"]), "builtin")
    }

    func testUnavailableOrAlreadyRestoredDefaultIsSkipped() {
        var route = OutputRoute()
        route.didSelect(pair, replacing: "headphones")
        XCTAssertNil(route.restoreID(currentID: pair, available: [pair]))
        XCTAssertNil(route.restoreID(currentID: "headphones", available: ["headphones"]))
    }

    func testStaleAggregateCannotBecomeItsOwnFallback() {
        var route = OutputRoute()
        route.didSelect(pair, replacing: pair)
        XCTAssertNil(route.previousID)
        XCTAssertNil(route.restoreID(currentID: pair, available: [pair]))
    }
}
