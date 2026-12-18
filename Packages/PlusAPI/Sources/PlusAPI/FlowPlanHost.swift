import SwiftUI

/// The one seam between Settings and an optional hosted subscription surface.
///
/// The free core owns the settings page and cannot compile against a storefront
/// that is not part of public source. It asks this seam for a view instead and
/// shows an honest "no cloud service in this build" card while the seam is empty.
/// No plan, price, or quota is invented here.
///
/// A linked closed extension installs its view during startup:
///
/// ```swift
/// FlowPlanHost.install { AnyView(PlanSurfaceView()) }
/// ```
///
/// Until that line runs, every cloud switch stays off and nothing can be charged.
@MainActor
public enum FlowPlanHost {
    /// Builds the hosted plan surface.
    public typealias PlanViewBuilder = () -> AnyView

    /// The installed builder, or `nil` when no hosted extension is linked.
    public private(set) static var builder: PlanViewBuilder?

    /// Whether a hosted plan surface is available in this build.
    public static var isAvailable: Bool { builder != nil }

    /// Installs the hosted plan surface, replacing any earlier one.
    public static func install(_ builder: @escaping PlanViewBuilder) {
        self.builder = builder
    }

    /// Removes the hosted plan surface, for example after a debug reset.
    public static func remove() {
        builder = nil
    }
}
