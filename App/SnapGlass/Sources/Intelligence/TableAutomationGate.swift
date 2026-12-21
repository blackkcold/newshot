import Combine
import Foundation
import OCRCore
import PlusAPI

/// The result of checking table automation authorization for one entry path.
enum TableAutomationDecision: Equatable, Sendable {
    /// The capability is authorized and normal table work may run.
    case authorized
    /// A provider is installed but access is currently locked.
    case locked(PlusCapabilityStatus)
    /// This build has no table automation provider.
    case unavailable(PlusCapabilityStatus)

    /// Whether a caller may construct a `ReviewBoardModel` or open a table surface.
    var allowsModelConstruction: Bool {
        if case .authorized = self { return true }
        return false
    }

    /// Whether the caller must present the neutral or provider-owned locked view.
    var showsLockedView: Bool { !allowsModelConstruction }

    /// The effective capability status behind this decision.
    var status: PlusCapabilityStatus {
        switch self {
        case .authorized:
            return PlusCapabilityStatus(state: .authorized)
        case .locked(let status), .unavailable(let status):
            return status
        }
    }
}

/// One product surface that starts or resumes table automation work.
enum TableAutomationSurface: Equatable, Sendable {
    case captureAction
    case inlineTable
    case tableEditor
    case reviewBoard
    case liftBoard
}

/// Pure presenter decision so AppKit presenters and headless checks share one rule.
enum TableAutomationPresenterDecision: Equatable, Sendable {
    case present
    case showLockedView

    /// Resolves whether `surface` may construct a model and present normally.
    static func resolve(
        status: PlusCapabilityStatus,
        surface: TableAutomationSurface
    ) -> TableAutomationPresenterDecision {
        _ = surface
        return status.state == .authorized ? .present : .showLockedView
    }
}

/// Pure live decision for executing a capture-time table action.
///
/// Capture actions can carry stale lock metadata while visible; execution must
/// always consult the live capability gate instead of that stale bit.
enum TableAutomationExecutionDecision: Equatable, Sendable {
    case openTable
    case showLockedView

    /// Resolves a table-action click from the current live authorization state.
    static func reviewTable(authorized: Bool) -> TableAutomationExecutionDecision {
        authorized ? .openTable : .showLockedView
    }
}

/// The single public authorization gate for table automation.
///
/// Production code reads ``PlusCapabilityRegistry/shared``; tests can inject an
/// isolated registry or a status closure without mutating process-wide state.
@MainActor
struct TableAutomationGate {
    /// The registry this gate reads, when it was built from one.
    let registry: PlusCapabilityRegistry?
    private let statusProvider: @MainActor () -> PlusCapabilityStatus

    /// Creates a gate backed by a registry (shared by default).
    init(
        registry: PlusCapabilityRegistry = .shared,
        capability: PlusCapabilityID = .tableAutomation
    ) {
        self.registry = registry
        self.statusProvider = { registry.status(for: capability) }
    }

    /// Creates a gate backed by a custom status closure.
    init(status: @escaping @MainActor () -> PlusCapabilityStatus) {
        self.registry = nil
        self.statusProvider = status
    }

    /// Returns the current capability status.
    func status() -> PlusCapabilityStatus {
        statusProvider()
    }

    /// Whether table automation may run right now.
    var isAuthorized: Bool {
        status().state == .authorized
    }

    /// The current decision including the neutral locked/unavailable reason.
    var decision: TableAutomationDecision {
        let status = status()
        switch status.state {
        case .authorized:
            return .authorized
        case .locked:
            return .locked(status)
        case .unavailable:
            return .unavailable(status)
        }
    }

    /// Resolves a presenter entry point for one surface.
    func presenterDecision(for surface: TableAutomationSurface) -> TableAutomationPresenterDecision {
        TableAutomationPresenterDecision.resolve(status: status(), surface: surface)
    }
}

/// Public neutral copy keys for capability states and settings/action labels.
///
/// Provider messages, brand names, prices and endpoints never live here.
enum TableAutomationCopy {
    /// Returns the neutral localization key for a locked/unavailable status.
    static func lockedMessageKey(for status: PlusCapabilityStatus) -> String {
        switch status.reason {
        case .notInstalled:
            return "Table automation is unavailable in this build."
        case .serviceUnavailable:
            return "Table automation is not available right now."
        case .signedOut:
            return "Sign in to use table automation."
        case .subscriptionInactive:
            return "Table automation requires an active subscription."
        case .revoked:
            return "Table automation access was revoked."
        case .offlineExpired:
            return "The offline grace period has ended. Reconnect to restore table automation."
        case .invalidResponse:
            return "Table automation could not be verified right now."
        case .offlineGrace, .unavailable, .none:
            return "Table automation is currently locked."
        }
    }

    /// Localized accessibility suffix used for a locked capture action.
    static func lockedActionTitle(_ title: String) -> String {
        AppLocalization.string("%@ · Locked", title)
    }
}

/// A deterministic remaining-time breakdown for the Settings offline notice.
enum TableAutomationRemaining: Equatable, Sendable {
    /// One duration unit with a stable localization key.
    enum Component: Equatable, Sendable {
        case days(Int)
        case hours(Int)
        case minutes(Int)

        /// Localization key for this unit.
        var key: String {
            switch self {
            case .days: return "%d days"
            case .hours: return "%d hours"
            case .minutes: return "%d minutes"
            }
        }

        /// Numeric value passed to the localized format.
        var value: Int {
            switch self {
            case .days(let value), .hours(let value), .minutes(let value):
                return value
            }
        }
    }

    case unknown
    case expired
    case lessThanMinute
    case duration([Component])

    /// Resolves remaining seconds into concise, deterministic day/hour/minute parts.
    static func resolve(seconds: TimeInterval) -> TableAutomationRemaining {
        let total = Int(seconds.rounded(.down))
        guard total > 0 else { return .expired }
        if total >= 86_400 {
            let days = total / 86_400
            let hours = (total % 86_400) / 3_600
            var components: [Component] = [.days(days)]
            if hours > 0 { components.append(.hours(hours)) }
            return .duration(components)
        }
        if total >= 3_600 {
            let hours = total / 3_600
            let minutes = (total % 3_600) / 60
            var components: [Component] = [.hours(hours)]
            if minutes > 0 { components.append(.minutes(minutes)) }
            return .duration(components)
        }
        if total >= 60 {
            return .duration([.minutes(total / 60)])
        }
        return .lessThanMinute
    }
}

/// Pure Settings-card status categories, including offline grace countdown.
enum TableAutomationSettingsStatus: Equatable, Sendable {
    case authorizedOnline
    case authorizedOfflineGrace(TableAutomationRemaining)
    case lockedOfflineExpired
    case lockedOffline(TableAutomationRemaining)
    case locked
    case unavailable

    /// Whether the settings picker may stay interactive.
    var isAuthorized: Bool {
        switch self {
        case .authorizedOnline, .authorizedOfflineGrace:
            return true
        case .lockedOfflineExpired, .lockedOffline, .locked, .unavailable:
            return false
        }
    }

    /// Resolves a capability status into the Settings-only presentation category.
    static func resolve(
        status: PlusCapabilityStatus,
        now: Date = Date()
    ) -> TableAutomationSettingsStatus {
        let remaining = remaining(for: status, now: now)
        if status.state == .authorized {
            if status.reason == .offlineGrace {
                return .authorizedOfflineGrace(remaining)
            }
            return .authorizedOnline
        }
        if status.state == .unavailable {
            return .unavailable
        }
        switch status.reason {
        case .offlineExpired:
            return .lockedOfflineExpired
        case .offlineGrace:
            return .lockedOffline(remaining)
        default:
            return .locked
        }
    }

    private static func remaining(
        for status: PlusCapabilityStatus,
        now: Date
    ) -> TableAutomationRemaining {
        let seconds: TimeInterval?
        if let remaining = status.remaining {
            seconds = remaining
        } else if let expiresAt = status.expiresAt {
            seconds = expiresAt.timeIntervalSince(now)
        } else {
            seconds = nil
        }
        guard let seconds else { return .unknown }
        return TableAutomationRemaining.resolve(seconds: seconds)
    }
}

/// Pure mapping from a save attempt outcome to the review-board notice.
enum TableAutomationSaveDecision {
    static func notice(
        for outcome: TableTransfer.SaveOutcome,
        authorized: Bool
    ) -> TableReviewNotice? {
        guard authorized else { return .locked }
        switch outcome {
        case .saved:
            return .saved
        case .denied:
            return .locked
        case .failed:
            return .saveFailed
        case .cancelled:
            return nil
        }
    }
}

/// Pure settings-card preference rules so locked state never writes `@AppStorage`.
enum TableEnginePreferenceGate {
    /// Sanitizes a stored or selected engine value against the available catalog.
    static func sanitizedSelection(_ rawValue: String, choices: [TableEngineChoice]) -> String {
        choices.contains { $0.rawValue == rawValue }
            ? rawValue
            : TableStructureEngineID.automatic.rawValue
    }

    /// Returns a replacement value on appear only while authorized and only when
    /// the stored value is no longer valid. Returns `nil` when nothing may be written.
    static func reconciledValue(
        engineRawValue: String,
        choices: [TableEngineChoice],
        authorized: Bool
    ) -> String? {
        guard authorized else { return nil }
        let sanitized = sanitizedSelection(engineRawValue, choices: choices)
        return sanitized == engineRawValue ? nil : sanitized
    }

    /// Returns the value a picker may commit, or `nil` when locked.
    static func acceptedSelection(
        _ newValue: String,
        choices: [TableEngineChoice],
        authorized: Bool
    ) -> String? {
        guard authorized else { return nil }
        return sanitizedSelection(newValue, choices: choices)
    }
}
