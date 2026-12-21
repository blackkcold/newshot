import Combine
import Foundation
import SwiftUI

/// A local capability the public core can gate without knowing any closed
/// implementation. The identifier is neutral and stable across releases.
public enum PlusCapabilityID: String, Sendable, Hashable, CaseIterable {
    /// Table recognition, review, editing and delivery.
    case tableAutomation
}

/// The effective authorization state of a capability in this build.
public enum PlusCapabilityState: String, Sendable, Hashable {
    /// The capability may run.
    case authorized
    /// The capability is present but blocked by policy or entitlement.
    case locked
    /// This build has no provider for the capability (for example the public build).
    case unavailable
}

/// A neutral, stable reason the UI can localize and test without leaking any
/// closed-service identifier, endpoint, price, or test fixture name.
public enum PlusCapabilityReason: String, Sendable, Hashable {
    /// No provider is installed in this build.
    case notInstalled
    /// A provider is installed but its service is not configured or not ready.
    case serviceUnavailable
    /// The user has no verified account session.
    case signedOut
    /// The subscription is inactive (expired, refunded, revoked, or unpaid).
    case subscriptionInactive
    /// Access was revoked by the provider or server.
    case revoked
    /// The capability is usable during the bounded offline grace window.
    case offlineGrace
    /// The offline grace window has elapsed.
    case offlineExpired
    /// The provider returned an invalid or unverifiable response.
    case invalidResponse
    /// The provider failed for a reason without a more specific public reason.
    case unavailable
}

/// A value snapshot describing one capability's current state.
///
/// `expiresAt` and `remaining` are optional so a provider can expose a
/// countdown (for example the offline grace deadline) to Settings without
/// putting private wording in public source. `providerMessage` is an optional
/// already-localized detail from an installed extension; when it is `nil`, the
/// public UI uses its own neutral string for ``reason``.
public struct PlusCapabilityStatus: Equatable, Sendable {
    /// Effective state.
    public let state: PlusCapabilityState
    /// Stable neutral reason for ``state``.
    public let reason: PlusCapabilityReason?
    /// Optional absolute deadline for a bounded grant/grace window.
    public let expiresAt: Date?
    /// Optional remaining time, useful for countdown presentation.
    public let remaining: TimeInterval?
    /// Optional provider-supplied localized explanation.
    public let providerMessage: String?

    /// Creates a capability status value.
    public init(
        state: PlusCapabilityState,
        reason: PlusCapabilityReason? = nil,
        expiresAt: Date? = nil,
        remaining: TimeInterval? = nil,
        providerMessage: String? = nil
    ) {
        self.state = state
        self.reason = reason
        self.expiresAt = expiresAt
        self.remaining = remaining
        self.providerMessage = providerMessage
    }

    /// Convenience unavailable status used when no provider exists.
    public static let unavailableInThisBuild = PlusCapabilityStatus(
        state: .unavailable,
        reason: .notInstalled
    )
}

/// Closures supplied by an installed extension for one capability.
///
/// The public core only stores and publishes these closures. It never imports
/// or names the closed implementation. Tests install fake entries; the public
/// build leaves the registry empty and therefore reports `.unavailable`.
public struct PlusCapabilityEntry {
    /// Current status callback.
    public let status: @MainActor (PlusCapabilityID) -> PlusCapabilityStatus
    /// Optional provider-owned unlock/subscription surface.
    public let makeUnlockView: @MainActor (PlusCapabilityID) -> AnyView?
    /// Asks the provider to refresh its authorization state. The registry
    /// publishes after this returns, regardless of whether status changed.
    public let refresh: @MainActor (PlusCapabilityID) async -> Void

    /// Creates an installed capability contribution.
    public init(
        status: @escaping @MainActor (PlusCapabilityID) -> PlusCapabilityStatus,
        makeUnlockView: @escaping @MainActor (PlusCapabilityID) -> AnyView? = { _ in nil },
        refresh: @escaping @MainActor (PlusCapabilityID) async -> Void = { _ in }
    ) {
        self.status = status
        self.makeUnlockView = makeUnlockView
        self.refresh = refresh
    }
}

/// Main-actor registry bridging public entry points to an optional extension.
///
/// The registry is default-deny: an unknown capability, an absent provider, or
/// a removed provider always reports
/// ``PlusCapabilityStatus/unavailableInThisBuild``.
/// Installing, removing, or refreshing publishes `objectWillChange` so open
/// views re-read status immediately.
@MainActor
public final class PlusCapabilityRegistry: ObservableObject {
    /// Process-wide registry read by public UI.
    public static let shared = PlusCapabilityRegistry()

    @Published private var installedEntries: [PlusCapabilityID: PlusCapabilityEntry] = [:]

    /// Creates an isolated registry; production uses ``shared``.
    public init() {}

    /// Returns the installed contribution for a capability, if any.
    public func entry(for id: PlusCapabilityID) -> PlusCapabilityEntry? {
        installedEntries[id]
    }

    /// Returns the effective status. Defaults to `.unavailable`/`.notInstalled`
    /// whenever no provider is installed.
    public func status(for id: PlusCapabilityID) -> PlusCapabilityStatus {
        guard let entry = installedEntries[id] else {
            return .unavailableInThisBuild
        }
        return entry.status(id)
    }

    /// Whether the capability is currently authorized.
    public func isAuthorized(_ id: PlusCapabilityID) -> Bool {
        status(for: id).state == .authorized
    }

    /// Installs or clears one capability contribution. Passing `nil` removes
    /// the provider and restores default-deny behavior.
    public func install(_ entry: PlusCapabilityEntry?, for id: PlusCapabilityID) {
        installedEntries[id] = entry
    }

    /// Removes a provider for a capability.
    public func remove(for id: PlusCapabilityID) {
        installedEntries.removeValue(forKey: id)
    }

    /// Invokes the provider's refresh and notifies observers even when the
    /// provider has no work to do.
    public func refresh(_ id: PlusCapabilityID) async {
        guard let entry = installedEntries[id] else {
            objectWillChange.send()
            return
        }
        await entry.refresh(id)
        objectWillChange.send()
    }

    /// Asks observers to re-read current status after an external state change.
    public func notifyChanged() {
        objectWillChange.send()
    }
}
