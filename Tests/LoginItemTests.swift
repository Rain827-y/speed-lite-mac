import ServiceManagement
import XCTest
@testable import SpeedLiteCore

final class LoginItemTests: XCTestCase {
    // Exercise the actual menu operation without changing the developer's login items.
    private final class Service: LoginItemService {
        enum Failure: Error { case denied }
        var status = SMAppService.Status.notRegistered
        var registrationResult = SMAppService.Status.enabled
        var throwOnRegister = false
        var throwOnUnregister = false
        var calls = [String]()

        func register() throws {
            calls.append("register")
            status = registrationResult
            if throwOnRegister { throw Failure.denied }
        }

        func unregister() throws {
            calls.append("unregister")
            if throwOnUnregister { throw Failure.denied }
            status = .notRegistered
        }
    }

    func testRegisterThenUnregister() throws {
        let service = Service()
        XCTAssertEqual(try service.setLoginEnabled(true), .enabled)
        XCTAssertEqual(try service.setLoginEnabled(false), .notRegistered)
        XCTAssertEqual(service.calls, ["register", "unregister"])
    }

    func testSettingsChangedWhileMenuWasOpen() throws {
        let service = Service()
        service.status = .enabled
        XCTAssertEqual(try service.setLoginEnabled(true), .enabled)
        service.status = .notRegistered
        XCTAssertEqual(try service.setLoginEnabled(false), .notRegistered)
        XCTAssertTrue(service.calls.isEmpty)
    }

    func testPendingApprovalDoesNotRegisterTwice() throws {
        let service = Service()
        service.registrationResult = .requiresApproval
        XCTAssertEqual(try service.setLoginEnabled(true), .requiresApproval)
        XCTAssertEqual(try service.setLoginEnabled(true), .requiresApproval)
        XCTAssertEqual(service.calls, ["register"])
    }

    func testLaunchDeniedWithPendingApproval() throws {
        let service = Service()
        service.registrationResult = .requiresApproval
        service.throwOnRegister = true
        XCTAssertEqual(try service.setLoginEnabled(true), .requiresApproval)
    }

    func testRegistrationErrorsDoNotChangeTheReportedState() {
        let service = Service()
        service.registrationResult = .notRegistered
        service.throwOnRegister = true
        XCTAssertThrowsError(try service.setLoginEnabled(true))
        XCTAssertEqual(service.status, .notRegistered)
        service.status = .enabled
        service.throwOnUnregister = true
        XCTAssertThrowsError(try service.setLoginEnabled(false))
        XCTAssertEqual(service.status, .enabled)
    }
}
