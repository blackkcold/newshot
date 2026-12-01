import CoreGraphics
import Foundation

/// Persisted shape of the fog quick menu.
///
/// The configuration always carries all eight actions in ``order``; the first
/// ``itemCount`` entries are the ones drawn. ``sanitized()`` is the only place
/// that guarantees the invariants, so every read and write goes through it.
public struct FogMenuConfiguration: Equatable, Sendable {
    /// Fewest actions the menu may show.
    public static let minimumItemCount = 4
    /// Most actions the menu may show.
    public static let maximumItemCount = 8

    /// Whether the global shortcut and the menu bar entry are active.
    public var isEnabled: Bool
    /// How many actions are drawn; the rest stay in ``order`` but hidden.
    public var itemCount: Int
    /// All eight actions in display order, never empty for a sanitized value.
    public var order: [FogMenuActionID]

    /// Creates a configuration exactly as given; call ``sanitized()`` before use.
    ///
    /// - Parameters:
    ///   - isEnabled: Whether the menu is active.
    ///   - itemCount: Requested number of visible actions.
    ///   - order: Requested action order.
    public init(isEnabled: Bool, itemCount: Int, order: [FogMenuActionID]) {
        self.isEnabled = isEnabled
        self.itemCount = itemCount
        self.order = order
    }

    /// The actions currently drawn, in order.
    public var visibleActions: [FogMenuActionID] {
        Array(order.prefix(max(0, itemCount)))
    }

    /// Product default: enabled, eight actions, in ``FogMenuActionID/defaultOrder``.
    public static let `default` = FogMenuConfiguration(
        isEnabled: PreferenceDefaults.fogMenuEnabled,
        itemCount: PreferenceDefaults.fogMenuItemCount,
        order: FogMenuActionID.defaultOrder
    )

    /// Returns a configuration that satisfies every invariant.
    ///
    /// Order matters and follows the spec:
    /// 1. `itemCount` is clamped to `4...8`.
    /// 2. Unknown raw values are already dropped by ``FogMenuPreferences``; here
    ///    duplicate actions are removed, keeping the first occurrence.
    /// 3. Missing actions are appended in ``FogMenuActionID/allCases`` order.
    /// 4. The result always contains all eight actions exactly once.
    ///
    /// - Returns: A normalized copy of this configuration.
    public func sanitized() -> FogMenuConfiguration {
        var seen = Set<FogMenuActionID>()
        var normalized: [FogMenuActionID] = []
        normalized.reserveCapacity(FogMenuActionID.allCases.count)

        for action in order where !seen.contains(action) {
            seen.insert(action)
            normalized.append(action)
        }
        for action in FogMenuActionID.allCases where !seen.contains(action) {
            seen.insert(action)
            normalized.append(action)
        }

        let clampedCount = min(max(itemCount, Self.minimumItemCount), Self.maximumItemCount)
        return FogMenuConfiguration(isEnabled: isEnabled, itemCount: clampedCount, order: normalized)
    }
}

/// Reads and writes the fog quick menu preferences.
///
/// Reading never writes: a missing or damaged value falls back to the product
/// default, while the sanitized configuration is only persisted when the user
/// changes something. There is no migration because the feature is new.
public enum FogMenuPreferences {
    /// Returns the stored configuration, sanitized and defaulted per field.
    ///
    /// - Parameter defaults: Defaults store to read; `.standard` in the app.
    /// - Returns: A configuration that always contains all eight actions.
    public static func load(from defaults: UserDefaults = .standard) -> FogMenuConfiguration {
        let isEnabled: Bool
        if defaults.object(forKey: PreferenceKeys.fogMenuEnabled) == nil {
            isEnabled = PreferenceDefaults.fogMenuEnabled
        } else {
            isEnabled = defaults.bool(forKey: PreferenceKeys.fogMenuEnabled)
        }

        let itemCount =
            (defaults.object(forKey: PreferenceKeys.fogMenuItemCount) as? NSNumber)?.intValue
            ?? PreferenceDefaults.fogMenuItemCount
        let storedOrder =
            defaults.string(forKey: PreferenceKeys.fogMenuActionOrder)
            ?? PreferenceDefaults.fogMenuActionOrder

        return FogMenuConfiguration(
            isEnabled: isEnabled,
            itemCount: itemCount,
            order: actions(from: storedOrder)
        ).sanitized()
    }

    /// Persists a configuration, normalizing it first.
    ///
    /// - Parameters:
    ///   - configuration: The value to store.
    ///   - defaults: Defaults store to write; `.standard` in the app.
    public static func save(_ configuration: FogMenuConfiguration, to defaults: UserDefaults = .standard) {
        let sanitized = configuration.sanitized()
        defaults.set(sanitized.isEnabled, forKey: PreferenceKeys.fogMenuEnabled)
        defaults.set(sanitized.itemCount, forKey: PreferenceKeys.fogMenuItemCount)
        defaults.set(serializedOrder(sanitized.order), forKey: PreferenceKeys.fogMenuActionOrder)
    }

    /// Removes the stored quick-menu keys so the next load returns the defaults.
    ///
    /// The desktop-blur consent key is deliberately left untouched: an explicit
    /// privacy choice must not be reset by a layout reset. Size, blur radius,
    /// and material are appearance choices, so they reset with the rest.
    ///
    /// - Parameter defaults: Defaults store to clear; `.standard` in the app.
    public static func reset(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: PreferenceKeys.fogMenuEnabled)
        defaults.removeObject(forKey: PreferenceKeys.fogMenuItemCount)
        defaults.removeObject(forKey: PreferenceKeys.fogMenuActionOrder)
        defaults.removeObject(forKey: PreferenceKeys.fogMenuMaterial)
        defaults.removeObject(forKey: PreferenceKeys.fogMenuSize)
        defaults.removeObject(forKey: PreferenceKeys.fogMenuBlurRadius)
    }

    /// Returns the stored surface material, or the product default.
    ///
    /// A missing or unrecognized raw value falls back to ``FogMenuMaterial/default``
    /// rather than guessing, so a downgraded or damaged preference cannot pick an
    /// unexpected surface.
    ///
    /// - Parameter defaults: Defaults store to read; `.standard` in the app.
    /// - Returns: The stored material, or the default.
    public static func material(in defaults: UserDefaults = .standard) -> FogMenuMaterial {
        guard let raw = defaults.string(forKey: PreferenceKeys.fogMenuMaterial),
            let material = FogMenuMaterial(rawValue: raw)
        else {
            return FogMenuMaterial.default
        }
        return material
    }

    /// Stores only the surface-material choice.
    ///
    /// - Parameters:
    ///   - material: The user's choice.
    ///   - defaults: Defaults store to write; `.standard` in the app.
    public static func setMaterial(_ material: FogMenuMaterial, in defaults: UserDefaults = .standard) {
        defaults.set(material.rawValue, forKey: PreferenceKeys.fogMenuMaterial)
    }

    /// Smallest live-blur radius Settings offers, in points.
    ///
    /// The low end stays inside the range the private filter was probed at
    /// (10/30/50) rather than shipping an unvalidated edge.
    public static let minimumBlurRadius: CGFloat = 10
    /// Largest live-blur radius Settings offers, in points.
    public static let maximumBlurRadius: CGFloat = 36
    /// The calibrated radius used when no preference is stored.
    public static let defaultBlurRadius = CGFloat(PreferenceDefaults.fogMenuBlurRadius)

    /// Returns the stored overall size, or the product default.
    ///
    /// A missing or unrecognized raw value falls back to
    /// ``FogMenuSize/default`` rather than guessing, so a downgraded or damaged
    /// preference cannot pick an unexpected size.
    ///
    /// - Parameter defaults: Defaults store to read; `.standard` in the app.
    /// - Returns: The stored size, or the default.
    public static func size(in defaults: UserDefaults = .standard) -> FogMenuSize {
        guard let raw = defaults.string(forKey: PreferenceKeys.fogMenuSize),
            let size = FogMenuSize(rawValue: raw)
        else {
            return FogMenuSize.default
        }
        return size
    }

    /// Stores only the overall size choice.
    ///
    /// - Parameters:
    ///   - size: The user's choice.
    ///   - defaults: Defaults store to write; `.standard` in the app.
    public static func setSize(_ size: FogMenuSize, in defaults: UserDefaults = .standard) {
        defaults.set(size.rawValue, forKey: PreferenceKeys.fogMenuSize)
    }

    /// Returns the stored live-blur radius, clamped to the supported range.
    ///
    /// A missing, non-numeric, or non-finite value returns
    /// ``defaultBlurRadius``; an out-of-range value is clamped instead of
    /// reaching the private filter unguarded.
    ///
    /// - Parameter defaults: Defaults store to read; `.standard` in the app.
    /// - Returns: A finite radius inside ``minimumBlurRadius``...``maximumBlurRadius``.
    public static func blurRadius(in defaults: UserDefaults = .standard) -> CGFloat {
        guard let stored = defaults.object(forKey: PreferenceKeys.fogMenuBlurRadius) as? NSNumber
        else {
            return defaultBlurRadius
        }
        let radius = CGFloat(stored.doubleValue)
        guard radius.isFinite else { return defaultBlurRadius }
        return min(max(radius, minimumBlurRadius), maximumBlurRadius)
    }

    /// Stores only the live-blur radius, clamped and finite.
    ///
    /// A non-finite value is ignored rather than written, so a programmatic
    /// mistake cannot persist a NaN that the filter would reject later.
    ///
    /// - Parameters:
    ///   - radius: The user's choice, in points.
    ///   - defaults: Defaults store to write; `.standard` in the app.
    public static func setBlurRadius(_ radius: CGFloat, in defaults: UserDefaults = .standard) {
        guard radius.isFinite else { return }
        let clamped = min(max(radius, minimumBlurRadius), maximumBlurRadius)
        defaults.set(Double(clamped), forKey: PreferenceKeys.fogMenuBlurRadius)
    }

    /// Returns whether the user allowed the one-shot desktop blur.
    ///
    /// A missing, non-boolean, or unreadable value returns the product default
    /// (`false`), so a damaged preference can never turn capture on.
    ///
    /// - Parameter defaults: Defaults store to read; `.standard` in the app.
    /// - Returns: The stored consent, or `false`.
    public static func isBackdropBlurEnabled(in defaults: UserDefaults = .standard) -> Bool {
        guard let stored = defaults.object(forKey: PreferenceKeys.fogMenuBackdropBlurEnabled) else {
            return PreferenceDefaults.fogMenuBackdropBlurEnabled
        }
        guard let number = stored as? NSNumber else { return false }
        return number.boolValue
    }

    /// Stores only the consent boolean for the desktop blur.
    ///
    /// - Parameters:
    ///   - enabled: The user's explicit choice.
    ///   - defaults: Defaults store to write; `.standard` in the app.
    public static func setBackdropBlurEnabled(
        _ enabled: Bool,
        in defaults: UserDefaults = .standard
    ) {
        defaults.set(enabled, forKey: PreferenceKeys.fogMenuBackdropBlurEnabled)
    }

    /// Parses a stored comma-separated order, dropping unknown and blank entries.
    ///
    /// Duplicates and missing actions are handled by ``FogMenuConfiguration/sanitized()``.
    ///
    /// - Parameter storedOrder: Raw value list, as written by ``save(_:to:)``.
    /// - Returns: Recognized actions in stored order.
    static func actions(from storedOrder: String) -> [FogMenuActionID] {
        storedOrder.split(separator: ",").compactMap { entry in
            FogMenuActionID(rawValue: entry.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    private static func serializedOrder(_ order: [FogMenuActionID]) -> String {
        order.map(\.rawValue).joined(separator: ",")
    }
}
