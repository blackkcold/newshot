import Foundation
import PlusAPI

/// Whether this build can reach a hosted service at all.
///
/// Settings must never claim a plan, a price, or a quota on its own. The hosted
/// module owns the real state and installs it here once it exists; until then the
/// default describes a build with no cloud service, which keeps every cloud switch
/// off and makes charging impossible.
@MainActor
public enum FlowCloudStatus {
    /// The one fact Settings needs: is a service configured, and may it charge.
    public typealias Snapshot = PlusServiceSnapshot

    /// The current build's cloud state.
    public private(set) static var current: Snapshot = .notConfigured

    /// Replaces the state once the hosted module knows the truth.
    public static func install(_ snapshot: Snapshot) {
        current = snapshot
    }
}
