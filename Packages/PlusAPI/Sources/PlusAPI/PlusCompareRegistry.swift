import Combine
import CoreGraphics
import SwiftUI

/// One optional cloud comparison contribution supplied by a closed extension.
///
/// The free core's review board stays complete on its own. It only shows the
/// cloud entry when a linked extension reports availability and can build its
/// own sheet view; no hosted client types or endpoints enter the open source.
public struct PlusCompareEntry {
    /// Whether the cloud comparison entry should be offered now.
    public let isAvailable: () -> Bool
    /// Builds the comparison sheet for the given images and local summary.
    public let makeSheet: ([CGImage], String?) -> AnyView

    /// Creates a new contribution.
    public init(
        isAvailable: @escaping () -> Bool,
        makeSheet: @escaping ([CGImage], String?) -> AnyView
    ) {
        self.isAvailable = isAvailable
        self.makeSheet = makeSheet
    }
}

/// Main-actor registry bridging the free review board to an optional extension.
///
/// The registry starts empty. A closed extension installs its contribution at
/// startup; the open source test suite verifies the empty and installed states
/// with a fake contribution and never needs the hosted implementation.
@MainActor
public final class PlusCompareRegistry: ObservableObject {
    /// Process-wide registry read by the review board.
    public static let shared = PlusCompareRegistry()

    /// The currently installed contribution, or `nil` for the free build.
    @Published public var entry: PlusCompareEntry?

    /// Creates a registry; production uses ``shared``, tests may create isolates.
    public init() {}

    /// Installs or clears the contribution.
    public func install(_ entry: PlusCompareEntry?) {
        self.entry = entry
    }

    /// Asks observers to re-read ``entry`` after an external entitlement/state
    /// change. The extension owns the actual availability; the public core only
    /// republishes so open review boards update immediately.
    public func refreshAvailability() {
        objectWillChange.send()
    }
}
