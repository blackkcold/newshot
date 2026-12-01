import Foundation

/// A system material the fog surface may use behind its content.
///
/// Both cases are public `NSVisualEffectView` semantic materials available on
/// macOS 13. The choice is a preference, not a judgment: this type never claims
/// one is clearer or better, and it stores no color or sampled value.
public enum FogMenuMaterial: String, CaseIterable, Sendable, Hashable {
    /// The current HUD material, dark and slightly emphasized.
    case hudWindow
    /// The material drawn under the window background.
    case underWindowBackground

    /// The product default: the material already in use before this option existed.
    public static let `default`: FogMenuMaterial = .hudWindow

    /// Localization key naming the candidate in Settings and the preview.
    public var localizationKey: String {
        switch self {
        case .hudWindow: "HUD material"
        case .underWindowBackground: "Under window background"
        }
    }
}
