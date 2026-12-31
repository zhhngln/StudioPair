import XCTest
@testable import StudioPairCore

final class RoutingDiagnosticsTests: XCTestCase {
    private func report(_ status: DriverStatus, engine: AudioEngine? = .hal, count: Int = 3) -> String {
        func endpoint(_ id: UInt32) -> AudioEndpoint {
            AudioEndpoint(id: "secret-\(id)", deviceID: id, name: "Studio Display Jane", isStudioDisplay: true,
                          hasOutput: true, hasInput: true, outputChannelCount: 2)
        }
        return DiagnosticSummary.format(
            version: "1.0.0", build: "10", displays: [],
            audio: .paired(mode: .stereo, left: endpoint(1), right: endpoint(2), manual: false),
            balance: 0.02, launchAtLogin: .enabled, lastReconnect: .connected,
            routing: .init(engine: engine, mode: .automatic, driver: status, character: .warm, appCount: count)
        )
    }

    func testActiveHALReportsVirtualChannelsAndRoutingCounts() {
        let text = report(.installed("1.3.4"))
        for expected in ["Engine: HAL (Automatic)", "Driver: Installed v1.3.4", "Character: Warm",
                         "Routed apps: 3", "R → Studio Display 2 (ch 2)"] {
            XCTAssertTrue(text.contains(expected))
        }
        XCTAssertFalse(text.contains("Jane"))
        XCTAssertFalse(text.contains("secret"))
    }

    func testAggregateVersionAndMapping() {
        let text = report(.updateAvailable(installed: "1", bundled: "1.3.4"), engine: .aggregate)
        XCTAssertTrue(text.contains("Engine: Aggregate"))
        XCTAssertTrue(text.contains("Update available v1 → v1.3.4"))
        XCTAssertTrue(text.contains("R → Studio Display 2 (ch 3)"))
    }

    func testUntrustedDriverMetadataCannotReachClipboard() {
        let privateText = "/Users/Jane\ncom.secret.app\nSerial 123456"
        for driver in [DriverStatus.installed(privateText), .incompatible(privateText),
                       .updateAvailable(installed: privateText, bundled: privateText)] {
            let text = report(driver, engine: nil, count: -2)
            XCTAssertEqual(text.split(separator: "\n").count, 12)
            XCTAssertTrue(text.contains("Engine: Inactive"))
            XCTAssertTrue(text.contains("Routed apps: 0"))
            for secret in ["Users", "Jane", "secret", "Serial", "123456"] {
                XCTAssertFalse(text.contains(secret))
            }
        }
    }
}
