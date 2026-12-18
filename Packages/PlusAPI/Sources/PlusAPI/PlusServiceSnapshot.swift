import Foundation

/// Whether the current build can reach an optionally linked cloud service.
///
/// The free core only publishes this read-only fact. A closed Plus extension
/// owns the real state and installs it before settings are first read; until
/// then the default describes a build with no cloud service.
public struct PlusServiceSnapshot: Sendable, Equatable {
    /// A service is configured for this build and region.
    public let isConfigured: Bool
    /// Charging is possible for this build. Always false without a linked extension.
    public let canCharge: Bool

    /// No service is configured; cloud choices are unavailable.
    public static let notConfigured = PlusServiceSnapshot(isConfigured: false, canCharge: false)

    /// Creates a snapshot of the build's cloud service availability.
    public init(isConfigured: Bool, canCharge: Bool) {
        self.isConfigured = isConfigured
        self.canCharge = canCharge
    }

    /// Whether cloud choices may be turned on at all.
    public var isAvailable: Bool { isConfigured }
}
