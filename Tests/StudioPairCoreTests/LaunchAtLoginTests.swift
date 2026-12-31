import Foundation
import XCTest
@testable import StudioPairCore

final class LaunchAtLoginTests: XCTestCase {
    private struct Denied: LocalizedError {
        var errorDescription: String? { "Denied by macOS." }
    }

    private final class Service: LoginItemService {
        var status: LoginItemStatus = .notRegistered
        var onRegister: LoginItemStatus = .enabled
        var onUnregister: LoginItemStatus = .notRegistered
        var fails = false
        var calls: [String] = []

        func register() throws {
            calls.append("register")
            status = onRegister
            if fails { throw Denied() }
        }

        func unregister() throws {
            calls.append("unregister")
            status = onUnregister
            if fails { throw Denied() }
        }
    }

    func testRegisterAndUnregisterFollowReportedState() {
        let service = Service()
        let enabled = LaunchAtLoginState.setEnabled(true, using: service)
        XCTAssertTrue(enabled.isEnabled)
        XCTAssertTrue(enabled.isRequested)
        XCTAssertNil(enabled.errorMessage)
        let disabled = LaunchAtLoginState.setEnabled(false, using: service)
        XCTAssertEqual(disabled, LaunchAtLoginState(status: .notRegistered))
        XCTAssertFalse(disabled.isRequested)
        XCTAssertEqual(service.calls, ["register", "unregister"])
    }

    func testRedundantRequestsDoNotCallService() {
        let service = Service()
        for status in [LoginItemStatus.notRegistered, .enabled, .requiresApproval] {
            service.status = status
            let result = LaunchAtLoginState.setEnabled(status != .notRegistered, using: service)
            XCTAssertEqual(result.status, status)
            XCTAssertNil(result.errorMessage)
        }
        XCTAssertTrue(service.calls.isEmpty)
    }

    func testPendingApprovalIsCancellableAndDistinctFromEnabled() {
        let service = Service()
        service.onRegister = .requiresApproval
        let pending = LaunchAtLoginState.setEnabled(true, using: service)
        XCTAssertEqual(pending.status, .requiresApproval)
        XCTAssertTrue(pending.isRequested)
        XCTAssertFalse(pending.isEnabled)
        XCTAssertNil(pending.errorMessage)
        XCTAssertFalse(LaunchAtLoginState.setEnabled(false, using: service).isRequested)
        XCTAssertEqual(service.calls, ["register", "unregister"])
    }

    func testExternalApprovalAndRevocationRefreshWithoutRegistering() {
        let service = Service()
        var state = LaunchAtLoginState(status: .requiresApproval)
        service.status = .enabled
        state = state.refreshed(from: service)
        XCTAssertTrue(state.isEnabled)
        service.status = .requiresApproval
        state = state.refreshed(from: service)
        XCTAssertFalse(state.isEnabled)
        XCTAssertEqual(state.status, .requiresApproval)
        service.status = .notRegistered
        XCTAssertFalse(state.refreshed(from: service).isRequested)
        XCTAssertTrue(service.calls.isEmpty)
    }

    func testRegistrationErrorSurvivesPollingUntilStatusChanges() {
        let service = Service()
        service.onRegister = .notRegistered
        service.fails = true
        let result = LaunchAtLoginState.setEnabled(true, using: service)
        XCTAssertFalse(result.isRequested)
        XCTAssertTrue(result.errorMessage?.contains("enable") == true)
        XCTAssertTrue(result.errorMessage?.contains("Denied by macOS.") == true)
        XCTAssertEqual(result.refreshed(from: service), result)
        service.status = .enabled
        XCTAssertNil(result.refreshed(from: service).errorMessage)
    }

    func testUnregistrationErrorKeepsSwitchOnAndRetryClearsIt() {
        let service = Service()
        service.status = .enabled
        service.onUnregister = .enabled
        service.fails = true
        let result = LaunchAtLoginState.setEnabled(false, using: service)
        XCTAssertTrue(result.isEnabled)
        XCTAssertTrue(result.errorMessage?.contains("disable") == true)
        service.onUnregister = .notRegistered
        service.fails = false
        XCTAssertEqual(LaunchAtLoginState.setEnabled(false, using: service), LaunchAtLoginState(status: .notRegistered))
    }

    func testThrowStillReadsBackApprovalState() {
        let service = Service()
        service.onRegister = .requiresApproval
        service.fails = true
        let result = LaunchAtLoginState.setEnabled(true, using: service)
        XCTAssertEqual(result.status, .requiresApproval)
        XCTAssertNotNil(result.errorMessage)
    }

    func testSilentRegistrationFailureAndUnknownStatesAreNotSuccess() {
        for reported in [LoginItemStatus.notRegistered, .notFound, .unavailable] {
            let service = Service()
            service.onRegister = reported
            let result = LaunchAtLoginState.setEnabled(true, using: service)
            XCTAssertEqual(result.status, reported)
            XCTAssertFalse(result.isRequested)
            XCTAssertNotNil(result.errorMessage)
        }
    }

    func testSilentUnregistrationFailureSurfacesPendingRequest() {
        let service = Service()
        service.status = .enabled
        service.onUnregister = .requiresApproval
        let result = LaunchAtLoginState.setEnabled(false, using: service)
        XCTAssertTrue(result.isRequested)
        XCTAssertFalse(result.isEnabled)
        XCTAssertNotNil(result.errorMessage)
    }
}
