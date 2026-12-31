import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import XCTest
@testable import StudioPairCore

final class AppRoutingTests: XCTestCase {
    private typealias Resolver = WindowAudioRouteResolver
    private let targets = [Resolver.Target(.left, CGRect(x: -1000, y: 0, width: 1000, height: 900)),
                           Resolver.Target(.right, CGRect(x: 0, y: 0, width: 1000, height: 900))]
    private let safari = "com.apple.Safari"
    private let gpu = "com.apple.WebKit.GPU"
    private let follow = AppRoutingRules(saved: ["app": "window"])

    private func window(_ id: UInt32, _ x: CGFloat, pid: Int32 = 10, width: CGFloat = 400) -> Resolver.Window {
        .init(pid: pid, id: id, bounds: CGRect(x: x, y: 0, width: width, height: 300))
    }

    func testSpeakerOrderKeepsOneHardwareMatchAfterSwap() {
        for matches: [UInt32?] in [[7, 4], [7, nil], [nil, 4]] {
            XCTAssertEqual(WindowAudioRouteResolver.orderedScreens(matches: matches, spatial: [4, 7]), [7, 4])
        }
        XCTAssertEqual(WindowAudioRouteResolver.orderedScreens(matches: [7, 4], spatial: []), [7, 4])
    }

    func testAmbiguousSpeakerMatchesRequireDistinctFallbackScreens() {
        for matches: [UInt32?] in [[nil, nil], [4, 4]] {
            XCTAssertEqual(WindowAudioRouteResolver.orderedScreens(matches: matches, spatial: [4, 7]), [4, 7])
            XCTAssertEqual(WindowAudioRouteResolver.orderedScreens(matches: matches, spatial: [7, 7]), [])
            XCTAssertEqual(WindowAudioRouteResolver.orderedScreens(matches: matches, spatial: []), [])
        }
    }

    func testChoicesAreDistinctAndRoundTrip() {
        var rules = AppRoutingRules()
        XCTAssertFalse(rules.followsWindows)
        for destination in AppDestination.allCases {
            rules.set(destination, for: "app")
            XCTAssertEqual(AppRoutingRules(saved: rules.saved), rules)
            XCTAssertEqual(rules.choices.count, 1)
            XCTAssertEqual(rules.followsWindows, destination == .follow)
        }
        rules.set(nil, for: "app")
        XCTAssertTrue(rules.saved.isEmpty)
    }

    func testInvalidKeysCannotInjectRoutes() {
        var rules = AppRoutingRules(saved: ["app": "bad"])
        for id in ["", "a\nb", "pid:4", "app=left", "a;b", "app/path", " foo", AudioIdentifiers.app] {
            rules.set(.mute, for: id)
        }
        XCTAssertTrue(rules.choices.isEmpty)
    }

    func testStaticRulesNeedNoWindowsAndHaveStableSerialization() {
        let rules = AppRoutingRules(saved: ["z": "right", "a": "muted", "b": "pair"])
        var resolver = Resolver()
        XCTAssertEqual(resolver.resolve(rules), ResolvedRoutes(rules: "a=muted; b=pair; z=right"))
    }

    func testAliasesAreDeduplicatedAndRemovedWithTheirOwner() {
        var rules = AppRoutingRules(saved: [safari: "left"])
        let helpers = [safari: [gpu, gpu, "app.helper", "bad=muted"]]
        let owners = rules.expanded(helpers: helpers)
        XCTAssertEqual(owners[gpu], safari)
        XCTAssertEqual(owners["com.apple.WebKit.WebContent"], safari)
        XCTAssertNil(owners["bad=muted"])
        XCTAssertEqual(owners["app.helper"], safari)
        rules.set(nil, for: safari)
        XCTAssertTrue(rules.expanded(helpers: helpers).isEmpty)
    }

    func testExplicitHelperSelectionWinsOverInferredRule() {
        let rules = AppRoutingRules(saved: ["browser": "left", "helper": "muted"])
        var resolver = Resolver()
        let result = resolver.resolve(rules, helpers: ["browser": ["helper"]], running: [7: "browser"],
                                      clients: [.init(processID: 8, bundleID: "helper", responsibleProcessID: 7)])
        XCTAssertEqual(result.rules, "browser=left; helper=muted")
        XCTAssertTrue(result.processes.isEmpty)
    }

    func testFollowDefaultsToBothWithoutUsableWindows() {
        var resolver = Resolver()
        XCTAssertEqual(resolver.resolve(follow, running: [10: "app"]), ResolvedRoutes(rules: "app=pair"))
        XCTAssertEqual(resolver.resolve(follow, running: [10: "other"], windows: [window(1, -500)], targets: targets),
                       ResolvedRoutes(rules: "app=pair"))
    }

    func testDisplayWithMostIntersectionWinsIncludingNegativeCoordinates() {
        XCTAssertEqual(Resolver.display(for: window(1, -280).bounds, targets: targets), .left)
        XCTAssertEqual(Resolver.display(for: window(1, -120).bounds, targets: targets), .right)
        XCTAssertEqual(Resolver.display(for: window(1, -200).bounds, targets: targets), .left)
    }

    func testRejectUtilityWindowsMissingScreensAndMirroredBounds() {
        XCTAssertNil(Resolver.display(for: window(1, 0, width: 79).bounds, targets: targets))
        XCTAssertNil(Resolver.display(for: window(1, 1000).bounds, targets: targets))
        XCTAssertNil(Resolver.display(for: window(1, 0).bounds, targets: []))
        XCTAssertNil(Resolver.display(for: window(1, 0).bounds, targets: [targets[1], targets[1]]))
    }

    func testLargestVisibleWindowThenFollowItsIdentityAcrossScreens() {
        var resolver = Resolver()
        func selected(_ windows: [Resolver.Window]) -> String? {
            resolver.resolve(follow, running: [10: "app"], windows: windows, targets: targets).processes["10"]
        }
        XCTAssertEqual(selected([window(1, -400), window(2, 10, width: 600)]), "right")
        XCTAssertEqual(selected([window(3, -900, width: 900), window(2, 20)]), "right")
        XCTAssertEqual(selected([window(3, 10, width: 900), window(2, -500)]), "left")
        XCTAssertEqual(selected([window(3, 10, width: 900)]), "right")
        XCTAssertNil(selected([]))
    }

    func testStoppingAndRelaunchingDropsTheOldWindowIdentity() {
        var resolver = Resolver()
        _ = resolver.resolve(follow, running: [10: "app"], windows: [window(1, 50)], targets: targets)
        _ = resolver.resolve(AppRoutingRules())
        let next = resolver.resolve(follow, running: [10: "app"],
                                    windows: [window(1, 50), window(2, -700, width: 700)], targets: targets)
        XCTAssertEqual(next.processes["10"], "left")
    }

    func testSeparateProcessWindowsCanUseDifferentSides() {
        var resolver = Resolver()
        let result = resolver.resolve(follow, running: [10: "app", 11: "app"],
                                      windows: [window(1, 20), window(2, -700, pid: 11, width: 600)], targets: targets)
        XCTAssertEqual(result.rules, "app=left")
        XCTAssertEqual(result.processes, ["10": "right", "11": "left"])
        XCTAssertFalse(result.rules.contains("pid"))
    }

    func testSharedWebKitHelperFollowsResponsibleAppOnly() {
        var resolver = Resolver()
        let rules = AppRoutingRules(saved: [safari: "window", "other": "muted"])
        let result = resolver.resolve(
            rules, running: [10: safari, 20: "other", 30: "unrelated"],
            clients: [.init(processID: 11, bundleID: gpu, responsibleProcessID: 10),
                      .init(processID: 21, bundleID: gpu, responsibleProcessID: 20),
                      .init(processID: 31, bundleID: gpu, responsibleProcessID: 30)],
            windows: [window(1, -800)], targets: targets
        )
        XCTAssertEqual(result.processes, ["10": "left", "11": "left", "21": "muted", "31": "pair"])
        XCTAssertTrue(result.rules.contains(gpu + "=left"))
    }

    func testHelperWithoutBundleIDUsesResponsibleProcess() {
        var resolver = Resolver()
        let result = resolver.resolve(.init(saved: ["app": "right"]), running: [10: "app"],
                                      clients: [.init(processID: 11, bundleID: nil, responsibleProcessID: 10)])
        XCTAssertEqual(result.processes, ["11": "right"])
    }
}
