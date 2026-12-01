import CoreGraphics
import Foundation

/// The user-selectable overall size of the fog quick menu.
///
/// A size is one geometry multiplier applied to
/// ``FogMenuVisualStyle/standard`` before small-screen fitting. It is not a
/// second set of tokens: the panel, ring, dead zone, hit area, icon, and label
/// width all scale together, so the layout invariants stay true at every
/// choice; the label font stays at the product size for readability.
public enum FogMenuSize: String, CaseIterable, Sendable, Hashable {
    /// The smallest preset, for a tighter menu around the pointer.
    case compact
    /// The size the menu shipped with.
    case standard
    /// The largest preset, for a roomier ring.
    case large

    /// The product default: the size the menu shipped with.
    public static let `default`: FogMenuSize = .standard

    /// Multiplier applied to every geometric length token.
    public var scale: CGFloat {
        switch self {
        case .compact: 0.75
        case .standard: 1.0
        case .large: 1.04
        }
    }

    /// Localization key naming the choice in Settings.
    public var localizationKey: String {
        switch self {
        case .compact: "Compact"
        case .standard: "Ring Size Standard"
        case .large: "Large"
        }
    }
}
