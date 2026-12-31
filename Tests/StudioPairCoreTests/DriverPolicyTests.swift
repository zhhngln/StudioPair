import Foundation
import XCTest
@testable import StudioPairCore

final class DriverPolicyTests: XCTestCase {
    private func endpoint(_ id: String, _ number: UInt32, studio: Bool = true) -> AudioEndpoint {
        AudioEndpoint(id: id, deviceID: number, name: "Studio Display", isStudioDisplay: studio,
                      hasOutput: true, hasInput: false, outputChannelCount: 2)
    }

    private func live(_ overrides: [String: Any] = [:]) -> RouterDriverStatus? {
        let dictionary: [String: Any] = [
            "protocolVersion": 1, "driverVersion": "1.3.4", "instance": Int64(513),
            "ready": true, "hidden": false, "published": true,
            "targetDevices": ["A", "B"], "targetMode": "stereo",
            "capabilities": Array(RouterDriverStatus.required), "hostProcessID": 34,
            "displayVolume": "hardware", "latencyMilliseconds": 23.5, "character": 1.0
        ]
        return RouterDriverStatus(dictionary: dictionary.merging(overrides) { _, replacement in replacement })
    }

    func testIdentifiersMatchThePackagedDriverAndRemainDisjoint() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().resolvingSymlinksInPath()
        let dir = root.appendingPathComponent("Vendor/app-router-audio-device/proxyAudioDevice")
        let data = try Data(contentsOf: dir.appendingPathComponent("Info.plist"))
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        XCTAssertEqual(AudioIdentifiers.factory, "69C12FE4-E848-40E2-A384-35CA92999B52")
        XCTAssertEqual(AudioIdentifiers.pluginType, "443ABAB8-E7B3-491A-B985-BEB9187030DB")
        XCTAssertEqual(plist["CFPlugInFactories"] as? [String: String], [AudioIdentifiers.factory: "StudioPairAudio_Create"])
        XCTAssertEqual(plist["CFPlugInTypes"] as? [String: [String]], [AudioIdentifiers.pluginType: [AudioIdentifiers.factory]])
        XCTAssertNil(plist["CFPlugInDynamicRegistration"])
        XCTAssertNil(plist["CFPlugInDynamicRegisterFunction"])
        XCTAssertEqual(AudioIdentifiers.bundle, "app.studiopair.AudioDevice")
        XCTAssertEqual(plist["CFBundleIdentifier"] as? String, AudioIdentifiers.bundle)
        XCTAssertEqual(plist["CFBundleName"] as? String, AudioIdentifiers.executable)
        XCTAssertEqual(plist["CFBundleExecutable"] as? String, AudioIdentifiers.executable)
        XCTAssertEqual(AudioIdentifiers.driver, "StudioPairAudioDevice.driver")
        XCTAssertEqual(OutputRoute.aggregateID, "app.studiopair.aggregate")
        XCTAssertEqual(AudioIdentifiers.virtualOutputs, ["app.studiopair.aggregate", "app.studiopair.DriverTargetAggregate",
                                                         "StudioPairAudioDevice_UID"])
        XCTAssertEqual(AudioIdentifiers.box, "StudioPairAudioBox_UID")
        XCTAssertEqual(AudioIdentifiers.model, "StudioPairAudioDevice_ModelUID")
        let header = try String(contentsOf: dir.appendingPathComponent("ProxyAudioDevice.h"), encoding: .utf8)
        for name in [AudioIdentifiers.bundle, AudioIdentifiers.device, AudioIdentifiers.box,
                     AudioIdentifiers.model, AudioIdentifiers.privateTarget] {
            XCTAssertTrue(header.contains("\"\(name)\""))
        }
        XCTAssertEqual(AudioIdentifiers.settings, 0x73707374)
        XCTAssertEqual(AudioIdentifiers.status, 0x73707373)
        XCTAssertTrue(header.contains("'spst'") && header.contains("'spss'"))
    }

    func testOwnedVirtualDevicesCannotBeManualOrHistoricalSpeakers() {
        for uid in AudioIdentifiers.virtualOutputs {
            let values = Preferences(["manualLeftID": uid, "manualRightID": "B", "lastLeftID": "A", "lastRightID": uid])
            XCTAssertEqual(values.manualLeftID, "")
            XCTAssertNil(values.lastLeftID)
            XCTAssertNil(values.lastRightID)
        }
    }

    func testVersionComparisonUsesNumericComponentsAndPadsZero() {
        XCTAssertEqual(RouterDriverVersion("1"), RouterDriverVersion("1.0.0"))
        XCTAssertEqual(RouterDriverVersion("01.02"), RouterDriverVersion("1.2.0"))
        XCTAssertLessThan(RouterDriverVersion("1.3.9")!, RouterDriverVersion("1.3.10")!)
        XCTAssertGreaterThan(RouterDriverVersion("2")!, RouterDriverVersion("1.999.999")!)
    }

    func testMalformedVersionNeverBecomesAUsableDriver() {
        for value in ["", ".", "1..1", "1.", "1.2.3.4", "-1", "+3", "１.０", "1 beta", "1\n", String(repeating: "9", count: 65)] {
            XCTAssertNil(RouterDriverVersion(value))
            XCTAssertEqual(DriverStatus.evaluate(present: true, validIdentity: true, installed: value,
                                                 bundled: "1.3.4", loaded: live()), .incompatible(nil))
        }
    }

    func testMissingOnDiskAndForeignBundleCannotBeSelected() {
        XCTAssertEqual(DriverStatus.evaluate(present: false, validIdentity: true, installed: "1.3.4",
                                             bundled: nil, loaded: live()), .notInstalled)
        XCTAssertEqual(DriverStatus.evaluate(present: true, validIdentity: false, installed: "1.3.4",
                                             bundled: "1.4", loaded: live()), .incompatible(nil))
    }

    func testUpgradeOfferedBeforeCheckingOldProtocol() {
        XCTAssertEqual(DriverStatus.evaluate(present: true, validIdentity: true, installed: "1.2",
                                             bundled: "1.3.4", loaded: nil),
                       .updateAvailable(installed: "1.2", bundled: "1.3.4"))
    }

    func testOnlyCompatibleLoadedDriverIsInstalled() {
        for status in [nil, live(["protocolVersion": 2]), live(["capabilities": ["character"]]),
                       live(["driverVersion": "1.3.3"])] {
            XCTAssertEqual(DriverStatus.evaluate(present: true, validIdentity: true, installed: "1.3.4",
                                                 bundled: "1.3.4", loaded: status), .incompatible("1.3.4"))
        }
        XCTAssertEqual(DriverStatus.evaluate(present: true, validIdentity: true, installed: "1.3.4",
                                             bundled: "1.0", loaded: live()), .installed("1.3.4"))
    }

    func testDriverStatusParsesTypedValuesAndRejectsMissingProtocol() throws {
        XCTAssertNil(RouterDriverStatus(dictionary: [:]))
        let status = try XCTUnwrap(live())
        XCTAssertEqual(status.instance, 513)
        XCTAssertEqual(status.hostProcessID, 34)
        XCTAssertTrue(status.hardwareVolume)
        XCTAssertEqual(status.latencyMilliseconds, 23.5)
        XCTAssertEqual(status.character, 1)
        XCTAssertTrue(status.isCompatible)
    }

    func testReadinessRequiresExactOrderModeAndPublication() throws {
        let status = try XCTUnwrap(live())
        XCTAssertTrue(status.isReady(deviceUIDs: ["A", "B"], mode: .stereo))
        for ids in [["A"], ["A", "A"], ["B", "A"], ["A", "B", "C"]] {
            XCTAssertFalse(status.isReady(deviceUIDs: ids, mode: .stereo))
        }
        XCTAssertFalse(status.isReady(deviceUIDs: ["A", "B"], mode: .mirror))
        XCTAssertTrue(try XCTUnwrap(live(["targetMode": "mono"])).isReady(deviceUIDs: ["A", "B"], mode: .mirror))
        for overrides in [["hidden": true], ["ready": false], ["published": false]] {
            XCTAssertFalse(try XCTUnwrap(live(overrides)).isReady(deviceUIDs: ["A", "B"], mode: .stereo))
        }
    }

    func testHALSelectionNeedsAutomaticAndCurrentDriver() {
        let speakers = [endpoint("A", 1), endpoint("B", 2)]
        XCTAssertEqual(AudioEngine.select(mode: .automatic, driver: .installed("1.3.4"), speakers: speakers), .hal)
        XCTAssertEqual(AudioEngine.select(mode: .driverless, driver: .installed("1.3.4"), speakers: speakers), .aggregate)
        for status in [DriverStatus.notInstalled, .incompatible("1.3.4"), .updateAvailable(installed: "1", bundled: "2")] {
            XCTAssertEqual(AudioEngine.select(mode: .automatic, driver: status, speakers: speakers), .aggregate)
        }
    }

    func testVirtualOutputsCannotImpersonateDisplaysByNameOrModel() {
        for (physical, aggregate) in [(false, false), (true, true), (false, true)] {
            XCTAssertFalse(DeviceMatching.isPhysicalStudioAudio(
                name: "Studio Display", manufacturer: "Apple", model: "USB:05AC:1114",
                uid: "OtherVirtualOutput", physicalTransport: physical, aggregate: aggregate
            ))
        }
        for uid in AudioIdentifiers.virtualOutputs {
            XCTAssertFalse(DeviceMatching.isPhysicalStudioAudio(
                name: "Studio Display", manufacturer: "Apple", model: "", uid: uid,
                physicalTransport: true, aggregate: false
            ))
        }
    }

    func testRecognizesRenamedUSBDisplayButDoesNotClaimOtherSpeakers() {
        func recognized(_ name: String, _ model: String) -> Bool {
            DeviceMatching.isPhysicalStudioAudio(name: name, manufacturer: "Apple", model: model,
                                                 uid: "speaker", physicalTransport: true, aggregate: false)
        }
        XCTAssertTrue(recognized("Desk", "USB:05ac:1114"))
        XCTAssertTrue(recognized("Studio Display XDR", ""))
        XCTAssertFalse(recognized("Display Audio", "USB"))
    }

    func testManualTestOutputsVirtualAndDuplicateDevicesFallBack() {
        let first = endpoint("A", 1)
        var input = endpoint("B", 2)
        input.hasOutput = false
        for other in [first, input, endpoint("A", 2), endpoint("B", 1), endpoint("B", 0),
                      endpoint("B", 2, studio: false), endpoint(AudioIdentifiers.device, 2)] {
            XCTAssertEqual(AudioEngine.select(mode: .automatic, driver: .installed("1.3.4"),
                                              speakers: [first, other]), .aggregate)
        }
    }

    func testManualDefaultPausesAndSelectingHALResumes() {
        var route = OutputRoute()
        route.didSelect(AudioIdentifiers.device, replacing: "builtin")
        route.observe(currentID: "headphones", managedDeviceAvailable: true)
        XCTAssertTrue(route.isPaused)
        route.observe(currentID: AudioIdentifiers.device, managedDeviceAvailable: true)
        XCTAssertFalse(route.isPaused)
        route.didSelect(AudioIdentifiers.device, replacing: AudioIdentifiers.device)
        XCTAssertEqual(route.previousID, "headphones")
    }

    func testSwitchingEnginesPreservesOriginalDefault() {
        var route = OutputRoute()
        route.didSelect(OutputRoute.aggregateID, replacing: "builtin")
        route.didSelect(AudioIdentifiers.device, replacing: OutputRoute.aggregateID)
        route.didSelect(OutputRoute.aggregateID, replacing: AudioIdentifiers.device)
        XCTAssertEqual(route.restoreID(currentID: OutputRoute.aggregateID, available: ["builtin"]), "builtin")
    }

    func testRecoveryNeverSelectsAPreparedOrVirtualOutput() {
        for id in Array(AudioIdentifiers.virtualOutputs) + ["A", "B", ""] {
            XCTAssertNil(PlaybackPolicy.recoveryOutput(id, targets: ["A", "B"]))
        }
        XCTAssertEqual(PlaybackPolicy.recoveryOutput("builtin", targets: ["A", "B"]), "builtin")
        XCTAssertNil(PlaybackPolicy.recoveryOutput(nil, targets: []))
    }

    func testOnlyDisplayPlaybackOutsideThisDriverIsBusy() {
        let clients: [RouterConnectionHandoff.Playback] = [
            .init(processID: 1, outputUIDs: ["A", "B"]),
            .init(processID: 2, outputUIDs: ["B", "elsewhere"]),
            .init(processID: 3, outputUIDs: [AudioIdentifiers.device])
        ]
        XCTAssertEqual(PlaybackPolicy.busyDisplays(["A", "B"], playback: clients, host: 1), ["B"])
        XCTAssertEqual(PlaybackPolicy.busyDisplays(["A", "B"], playback: clients, host: nil), ["A", "B"])
    }

    func testRouterVolumeContinuityAndFirstCapture() {
        let levels = [DisplayLevel(volume: 0.4, muted: false), DisplayLevel(volume: 1, muted: true)]
        XCTAssertEqual(RouterVolume.activation(saved: nil, current: nil, captured: levels), 0.2)
        XCTAssertEqual(RouterVolume.activation(saved: 0.3, current: .nan, captured: levels), 0.3)
        XCTAssertEqual(RouterVolume.activation(saved: 0.3, current: 0.8, captured: levels), 0.8)
        XCTAssertEqual(RouterVolume.activation(saved: nil, current: nil, captured: []), 0.5)
    }

    func testDisplayCurveIsNotLinearAndRoundTrips() {
        XCTAssertEqual(RouterVolume.decibels(0.25), -31.75)
        XCTAssertEqual(RouterVolume.decibels(1), 0)
        for step in 0...100 {
            let value = Float(step) / 100
            XCTAssertEqual(RouterVolume.scalar(RouterVolume.decibels(value)), value, accuracy: 0.00001)
        }
    }

    func testCharacterCalibrationStopsAndLabels() {
        XCTAssertEqual(RouterCharacter.allCases.map(\.title), ["Studio Display", "Warm", "Balanced", "Neutral"])
        XCTAssertEqual(RouterCharacter.allCases.map(\.amount), [0, 1.0/3, 2.0/3, 1])
        for stop in RouterCharacter.allCases { XCTAssertEqual(RouterCharacter(amount: stop.amount), stop) }
    }

    func testCharacterRoundsClampsAndRejectsNonFinite() {
        XCTAssertEqual(RouterCharacter(amount: 0.49), .warm)
        XCTAssertEqual(RouterCharacter(amount: 0.5), .balanced)
        XCTAssertEqual(RouterCharacter(amount: 1.2), .neutral)
        for amount in [-1.0, .nan, .infinity] { XCTAssertEqual(RouterCharacter(amount: amount), .studioDisplay) }
    }
}
