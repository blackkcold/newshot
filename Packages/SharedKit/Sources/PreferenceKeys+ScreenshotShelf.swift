import Foundation

extension PreferenceKeys {
    /// Whether the recent screenshot shelf is enabled.
    public static let screenshotShelfEnabled = "screenshotShelf_enabled"
    /// Maximum number of screenshots shown in the recent screenshot shelf.
    public static let screenshotShelfCount = "screenshotShelf_count"
    /// Screenshot shelf card height in points.
    public static let screenshotShelfCardHeight = "screenshotShelf_cardHeight"
    /// Opacity applied to screenshot shelf images.
    public static let screenshotShelfImageOpacity = "screenshotShelf_imageOpacity"
    /// Screen anchor used to place the screenshot shelf.
    public static let screenshotShelfAnchor = "screenshotShelf_anchor"
    /// Whether the shelf folds down to a rail tab when idle.
    public static let screenshotShelfCollapseToRail = "screenshotShelf_collapseToRail"
    /// Whether the collapsed shelf shows the waiting-capture count beside its rail.
    public static let screenshotShelfShowsCountBadge = "screenshotShelf_showsCountBadge"
    /// Idle appearance of the shelf: the hanging rail or the edge tongue.
    public static let screenshotShelfIdleAppearance = "screenshotShelf_idleAppearance"
    /// Whether the shelf's glass casts a dropshadow.
    public static let screenshotShelfShadow = "screenshotShelf_shadow"
    /// Blur radius of the shelf's glass, in points.
    public static let screenshotShelfBlurRadius = "screenshotShelf_blurRadius"
    /// Multiplier applied to the shelf's drop shadow opacity, from 0 to 1.
    public static let screenshotShelfShadowStrength = "screenshotShelf_shadowStrength"
    /// Glass material of the shelf: automatic, clear, or solid.
    public static let screenshotShelfMaterial = "screenshotShelf_material"
    /// Surface treatment of the shelf's tongue: glass or wallpaper-only Menu Bar.
    public static let screenshotShelfSurfaceStyle = "screenshotShelf_surfaceStyle"
    /// Renderer for the glass tongue: automatic or custom.
    public static let screenshotShelfGlassEngine = "screenshotShelf_glassEngine"
}

extension PreferenceDefaults {
    /// Enable the recent screenshot shelf by default.
    public static let screenshotShelfEnabled = true
    /// Show the three most recent screenshots by default.
    public static let screenshotShelfCount = 3
    /// Use a 96-point shelf card height by default.
    public static let screenshotShelfCardHeight = 96.0
    /// Render shelf images at 92% opacity by default.
    public static let screenshotShelfImageOpacity = 0.92
    /// Keep the shelf centered below the menu bar by default.
    public static let screenshotShelfAnchor = ScreenshotShelfAnchor.top.rawValue
    /// Collapse the shelf to its rail tab after the pointer leaves.
    public static let screenshotShelfCollapseToRail = true
    /// Show the waiting-capture count beside the collapsed rail by default.
    public static let screenshotShelfShowsCountBadge = true
    /// Keep the shipping hanging-rail appearance while idle.
    public static let screenshotShelfIdleAppearance = ScreenshotShelfIdleAppearance.rail.rawValue
    /// Let the shelf's glass cast a dropshadow.
    public static let screenshotShelfShadow = true
    /// Blur the shelf's glass by 16 points, the radius the shelf shipped with.
    public static let screenshotShelfBlurRadius = 16.0
    /// Cast the shelf's drop shadow at full strength.
    public static let screenshotShelfShadowStrength = 1.0
    /// Pick the glass material from the system appearance.
    public static let screenshotShelfMaterial = ScreenshotShelfMaterial.auto.rawValue
    /// Draw the tongue with the glass treatment.
    public static let screenshotShelfSurfaceStyle = ScreenshotShelfSurfaceStyle.glass.rawValue
    /// Let the glass use the system material when it can and the custom engine otherwise.
    public static let screenshotShelfGlassEngine = ScreenshotShelfGlassEngine.auto.rawValue
}

/// Reads and normalizes the persisted screenshot-shelf preferences.
public enum ScreenshotShelfPreferences {}

extension ScreenshotShelfPreferences {
    /// Returns whether the screenshot shelf is enabled, defaulting to `true`.
    public static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: PreferenceKeys.screenshotShelfEnabled) != nil else {
            return PreferenceDefaults.screenshotShelfEnabled
        }
        return defaults.bool(forKey: PreferenceKeys.screenshotShelfEnabled)
    }

    /// Returns the configured shelf count, clamped to `1...6` and persisted when corrected.
    public static func count(in defaults: UserDefaults = .standard) -> Int {
        let key = PreferenceKeys.screenshotShelfCount
        guard let storedValue = defaults.object(forKey: key) as? NSNumber else {
            return PreferenceDefaults.screenshotShelfCount
        }

        let rawValue = storedValue.doubleValue
        let normalizedValue = Int(min(max(rawValue.isNaN ? 3 : rawValue, 1), 6))
        if rawValue != Double(normalizedValue) {
            defaults.set(normalizedValue, forKey: key)
        }
        return normalizedValue
    }

    /// Returns the card height, clamped to `64...160` points and persisted when corrected.
    public static func cardHeight(in defaults: UserDefaults = .standard) -> Double {
        normalizedDouble(
            forKey: PreferenceKeys.screenshotShelfCardHeight,
            defaultValue: PreferenceDefaults.screenshotShelfCardHeight,
            range: 64...160,
            in: defaults
        )
    }

    /// Returns the image opacity, clamped to `0.2...1` and persisted when corrected.
    public static func imageOpacity(in defaults: UserDefaults = .standard) -> Double {
        normalizedDouble(
            forKey: PreferenceKeys.screenshotShelfImageOpacity,
            defaultValue: PreferenceDefaults.screenshotShelfImageOpacity,
            range: 0.2...1,
            in: defaults
        )
    }

    /// Returns the screen anchor for the shelf, falling back to `top` when the stored value is invalid.
    ///
    /// Removed `bottom*` anchors and other invalid legacy values are written back as `top` so the
    /// Settings picker always has a visible selection.
    public static func anchor(in defaults: UserDefaults = .standard) -> ScreenshotShelfAnchor {
        let key = PreferenceKeys.screenshotShelfAnchor
        guard let rawValue = defaults.string(forKey: key) else {
            return ScreenshotShelfAnchor.top
        }
        guard let anchor = ScreenshotShelfAnchor(rawValue: rawValue) else {
            defaults.set(ScreenshotShelfAnchor.top.rawValue, forKey: key)
            return .top
        }
        return anchor
    }

    /// Returns whether the shelf folds down to its rail tab when idle, defaulting to `true`.
    public static func collapseToRail(in defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: PreferenceKeys.screenshotShelfCollapseToRail) != nil else {
            return PreferenceDefaults.screenshotShelfCollapseToRail
        }
        return defaults.bool(forKey: PreferenceKeys.screenshotShelfCollapseToRail)
    }

    /// Returns whether the collapsed rail shows the waiting-capture count, defaulting to `true`.
    public static func showsCountBadge(in defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: PreferenceKeys.screenshotShelfShowsCountBadge) != nil else {
            return PreferenceDefaults.screenshotShelfShowsCountBadge
        }
        return defaults.bool(forKey: PreferenceKeys.screenshotShelfShowsCountBadge)
    }

    /// Persists the collapsed-rail count preference.
    public static func setShowsCountBadge(_ showsBadge: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(showsBadge, forKey: PreferenceKeys.screenshotShelfShowsCountBadge)
    }

    /// Returns how the shelf looks while idle, falling back to the hanging rail.
    ///
    /// An unknown stored value is written back as `rail` so the Settings picker always has a
    /// visible selection and a downgrade cannot leave the shelf in a half-applied appearance.
    public static func idleAppearance(
        in defaults: UserDefaults = .standard
    ) -> ScreenshotShelfIdleAppearance {
        let key = PreferenceKeys.screenshotShelfIdleAppearance
        guard let rawValue = defaults.string(forKey: key) else {
            return ScreenshotShelfIdleAppearance.rail
        }
        guard let appearance = ScreenshotShelfIdleAppearance(rawValue: rawValue) else {
            defaults.set(ScreenshotShelfIdleAppearance.rail.rawValue, forKey: key)
            return .rail
        }
        return appearance
    }

    /// Returns whether the shelf's glass casts a dropshadow, defaulting to `true`.
    public static func castsShadow(in defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: PreferenceKeys.screenshotShelfShadow) != nil else {
            return PreferenceDefaults.screenshotShelfShadow
        }
        return defaults.bool(forKey: PreferenceKeys.screenshotShelfShadow)
    }

    /// Returns the glass blur radius, clamped to `0...32` points and persisted when corrected.
    public static func blurRadius(in defaults: UserDefaults = .standard) -> Double {
        normalizedDouble(
            forKey: PreferenceKeys.screenshotShelfBlurRadius,
            defaultValue: PreferenceDefaults.screenshotShelfBlurRadius,
            range: 0...32,
            in: defaults
        )
    }

    /// Returns the drop shadow strength, clamped to `0...1` and persisted when corrected.
    ///
    /// A multiplier rather than the opacity itself, so the shadow keeps its designed
    /// opacity as the 1.0 anchor no matter how the presets change.
    public static func shadowStrength(in defaults: UserDefaults = .standard) -> Double {
        normalizedDouble(
            forKey: PreferenceKeys.screenshotShelfShadowStrength,
            defaultValue: PreferenceDefaults.screenshotShelfShadowStrength,
            range: 0...1,
            in: defaults
        )
    }

    /// Returns the shelf's glass material, falling back to `auto`.
    ///
    /// An unknown stored value is written back as `auto`, for the same reason the idle appearance
    /// is: the Settings picker must always show a selected option.
    public static func material(
        in defaults: UserDefaults = .standard
    ) -> ScreenshotShelfMaterial {
        let key = PreferenceKeys.screenshotShelfMaterial
        guard let rawValue = defaults.string(forKey: key) else {
            return ScreenshotShelfMaterial.auto
        }
        guard let material = ScreenshotShelfMaterial(rawValue: rawValue) else {
            defaults.set(ScreenshotShelfMaterial.auto.rawValue, forKey: key)
            return .auto
        }
        return material
    }

    /// Returns how the tongue's surface is drawn, falling back to the clear glass treatment.
    ///
    /// An unknown stored value is written back as `glass` for the same reason the idle appearance
    /// and material are: the Settings picker must always show a selected option.
    public static func surfaceStyle(
        in defaults: UserDefaults = .standard
    ) -> ScreenshotShelfSurfaceStyle {
        let key = PreferenceKeys.screenshotShelfSurfaceStyle
        guard let rawValue = defaults.string(forKey: key) else {
            return ScreenshotShelfSurfaceStyle.glass
        }
        guard let style = ScreenshotShelfSurfaceStyle(rawValue: rawValue) else {
            defaults.set(ScreenshotShelfSurfaceStyle.glass.rawValue, forKey: key)
            return .glass
        }
        // A preference written on macOS 26 must not leave an older system with a
        // picker that has no selected tag. Render the glass fallback there; the raw
        // value stays untouched so moving back to 26 restores Liquid Glass.
        if style == .liquidGlass,
            ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 26
        {
            return .glass
        }
        return style
    }

    /// Returns the renderer for the glass tongue, falling back to `auto`.
    ///
    /// An unknown stored value is written back as `auto` so the Settings picker always has a
    /// selected tag.
    public static func glassEngine(
        in defaults: UserDefaults = .standard
    ) -> ScreenshotShelfGlassEngine {
        let key = PreferenceKeys.screenshotShelfGlassEngine
        guard let rawValue = defaults.string(forKey: key) else {
            return .auto
        }
        guard let engine = ScreenshotShelfGlassEngine(rawValue: rawValue) else {
            defaults.set(ScreenshotShelfGlassEngine.auto.rawValue, forKey: key)
            return .auto
        }
        return engine
    }

    private static func normalizedDouble(
        forKey key: String,
        defaultValue: Double,
        range: ClosedRange<Double>,
        in defaults: UserDefaults
    ) -> Double {
        guard let storedValue = defaults.object(forKey: key) as? NSNumber else {
            return defaultValue
        }

        let rawValue = storedValue.doubleValue
        let normalizedValue = rawValue.isNaN ? defaultValue : min(max(rawValue, range.lowerBound), range.upperBound)
        if rawValue != normalizedValue {
            defaults.set(normalizedValue, forKey: key)
        }
        return normalizedValue
    }
}

extension ScreenshotShelfSurfaceStyle {
    /// The option the Settings picker shows for a stored raw value.
    ///
    /// `.liquidGlass` is a legacy raw value now served by the glass engine, and an unknown value
    /// must never leave the picker without a selected tag: both display as Glass. The stored raw
    /// value is not rewritten here, so a preference written on a newer system survives a downgrade.
    ///
    /// The Settings page reads this from its `@AppStorage` raw value rather than through
    /// `ScreenshotShelfPreferences.surfaceStyle(in:)`: that reader goes to `UserDefaults` directly
    /// and would not register the dependency the page needs to redraw.
    public static func displayStyle(forRawValue rawValue: String) -> Self {
        self.init(rawValue: rawValue) == .menuBar ? .menuBar : .glass
    }
}
