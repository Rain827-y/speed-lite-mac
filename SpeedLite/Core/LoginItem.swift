import ServiceManagement

protocol LoginItemService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItemService {}

extension LoginItemService {
    // The menu may have been open while the user changed Login Items elsewhere.
    // Apply the choice they saw, using macOS as the single source of truth.
    func setLoginEnabled(_ enabled: Bool) throws -> SMAppService.Status {
        let current = status
        if enabled && (current == .enabled || current == .requiresApproval) { return current }
        if !enabled && (current == .notRegistered || current == .notFound) { return current }

        do {
            if enabled { try register() }
            else { try unregister() }
        } catch {
            // macOS may return a launch-denied error when approval is pending.
            if enabled && status == .requiresApproval { return .requiresApproval }
            throw error
        }
        return status
    }
}
