import SharedKit

/// Which screenshot-shelf appearance controls can affect the surface on screen.
///
/// The Settings page has three axes that are easy to get wrong: whether the tongue is drawn at
/// all (the rail idle appearance has no glass), which surface style is selected, and whether the
/// glass material is the solid board. Keeping the matrix here makes the view's disabled states
/// testable without hosting SwiftUI, and keeps a control from silently doing nothing.
public enum ScreenshotShelfSettingsPolicy {
    /// Whether the shelf draws the tongue/glass surface instead of the hanging rail.
    ///
    /// A side-attached shelf always uses the tongue, even when the saved idle appearance is rail.
    public static func usesTongueSurface(
        anchor: ScreenshotShelfAnchor,
        idleAppearance: ScreenshotShelfIdleAppearance
    ) -> Bool {
        anchor.edge != .top || idleAppearance == .tongue
    }

    /// Whether the Surface picker can change what is on screen.
    public static func isSurfaceEnabled(
        shelfEnabled: Bool,
        usesTongueSurface: Bool
    ) -> Bool {
        shelfEnabled && usesTongueSurface
    }

    /// Whether the glass material picker applies to the current surface.
    public static func isMaterialEnabled(
        shelfEnabled: Bool,
        style: ScreenshotShelfSurfaceStyle,
        usesTongueSurface: Bool
    ) -> Bool {
        shelfEnabled && usesTongueSurface && style == .glass
    }

    /// Whether Frost changes the current surface.
    ///
    /// Menu Bar uses a fixed blur, Liquid Glass owns its own material, the solid board bypasses
    /// the live blur, and the rail has no glass at all.
    public static func isFrostEnabled(
        shelfEnabled: Bool,
        style: ScreenshotShelfSurfaceStyle,
        material: ScreenshotShelfMaterial,
        usesTongueSurface: Bool
    ) -> Bool {
        shelfEnabled
            && usesTongueSurface
            && style == .glass
            && material != .solid
    }

    /// Whether the shelf can cast a drop shadow.
    ///
    /// Liquid Glass has its own rim, and the Menu Bar surface must fuse with the bar without a
    /// lifted-panel shadow; only the clear glass keeps the switch.
    public static func isShadowEnabled(
        shelfEnabled: Bool,
        style: ScreenshotShelfSurfaceStyle,
        usesTongueSurface: Bool
    ) -> Bool {
        shelfEnabled && usesTongueSurface && style == .glass
    }

    /// Whether Shadow strength changes the current shadow.
    public static func isShadowStrengthEnabled(
        shelfEnabled: Bool,
        style: ScreenshotShelfSurfaceStyle,
        shadowEnabled: Bool,
        usesTongueSurface: Bool
    ) -> Bool {
        isShadowEnabled(
            shelfEnabled: shelfEnabled,
            style: style,
            usesTongueSurface: usesTongueSurface
        ) && shadowEnabled
    }

    // MARK: - Visibility

    /// Whether the material picker belongs on the page at all.
    ///
    /// Menu Bar and Liquid Glass own their surface, so their controls are removed instead of
    /// greyed out: a disabled control still reads as "this should do something".
    public static func showsMaterial(
        style: ScreenshotShelfSurfaceStyle,
        usesTongueSurface: Bool
    ) -> Bool {
        usesTongueSurface && style == .glass
    }

    /// Whether the Frost slider belongs on the page at all.
    public static func showsFrost(
        style: ScreenshotShelfSurfaceStyle,
        material: ScreenshotShelfMaterial,
        usesTongueSurface: Bool
    ) -> Bool {
        showsMaterial(style: style, usesTongueSurface: usesTongueSurface) && material != .solid
    }

    /// Whether the shadow switch belongs on the page at all.
    public static func showsShadow(
        style: ScreenshotShelfSurfaceStyle,
        usesTongueSurface: Bool
    ) -> Bool {
        showsMaterial(style: style, usesTongueSurface: usesTongueSurface)
    }

    /// Whether the shadow-strength slider belongs on the page at all.
    public static func showsShadowStrength(
        style: ScreenshotShelfSurfaceStyle,
        shadowEnabled: Bool,
        usesTongueSurface: Bool
    ) -> Bool {
        showsShadow(style: style, usesTongueSurface: usesTongueSurface) && shadowEnabled
    }
}
