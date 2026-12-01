import Foundation
import Testing

@testable import SharedKit

/// Pins the persisted shape of the fog quick menu: 4–8 visible actions, all
/// eight actions present exactly once, and a preference layer that never
/// writes when it is only reading.
struct FogMenuConfigurationTests {
    /// Visible actions stay inside the documented 4–8 range.
    @Test(arguments: [-3, 0, 3, 4, 5, 8, 9, 99])
    func sanitizedClampsItemCount(_ requested: Int) {
        let configuration = FogMenuConfiguration(
            isEnabled: true,
            itemCount: requested,
            order: FogMenuActionID.defaultOrder
        ).sanitized()

        #expect(
            (FogMenuConfiguration.minimumItemCount...FogMenuConfiguration.maximumItemCount)
                .contains(configuration.itemCount))
        #expect(configuration.visibleActions.count == configuration.itemCount)
        if requested < FogMenuConfiguration.minimumItemCount {
            #expect(configuration.itemCount == FogMenuConfiguration.minimumItemCount)
        }
        if requested > FogMenuConfiguration.maximumItemCount {
            #expect(configuration.itemCount == FogMenuConfiguration.maximumItemCount)
        }
        if (4...8).contains(requested) {
            #expect(configuration.itemCount == requested)
        }
    }

    /// Duplicates are dropped (first occurrence wins) and missing actions are
    /// appended in declaration order, so the history action cannot be lost or
    /// duplicated by a damaged stored value.
    @Test func sanitizedDropsDuplicatesAndAppendsMissingActions() {
        let configuration = FogMenuConfiguration(
            isEnabled: false,
            itemCount: 8,
            order: [.history, .area, .history, .area]
        ).sanitized()

        #expect(configuration.order.count == FogMenuActionID.allCases.count)
        #expect(Set(configuration.order).count == FogMenuActionID.allCases.count)
        #expect(configuration.order.filter { $0 == .history }.count == 1)
        #expect(Array(configuration.order.prefix(2)) == [.history, .area])
        #expect(
            configuration.order == [.history, .area]
                + FogMenuActionID.allCases.filter {
                    $0 != .history && $0 != .area
                })
        #expect(!configuration.isEnabled)
    }

    /// An empty order is repaired to the product default.
    @Test func sanitizedRepairsAnEmptyOrder() {
        let configuration = FogMenuConfiguration(
            isEnabled: true,
            itemCount: 8,
            order: []
        ).sanitized()

        #expect(configuration.order == FogMenuActionID.defaultOrder)
    }

    /// Only the first `itemCount` actions are visible; the rest stay in `order`.
    @Test func visibleActionsUseOnlyTheConfiguredPrefix() {
        let configuration = FogMenuConfiguration(
            isEnabled: true,
            itemCount: 4,
            order: [
                .history, .area, .window, .fullscreen, .screenRecording, .audioRecording,
                .clipboardOCR, .screenshotShelf,
            ]
        )
        // The value was built unsanitized; the accessor still respects the count.
        #expect(configuration.visibleActions == [.history, .area, .window, .fullscreen])

        let sanitized = configuration.sanitized()
        #expect(sanitized.visibleActions == [.history, .area, .window, .fullscreen])
        #expect(sanitized.order.count == 8)
    }

    /// The product default is already in its canonical form.
    @Test func defaultConfigurationIsAlreadySanitized() {
        let configuration = FogMenuConfiguration.default
        #expect(configuration == configuration.sanitized())
        #expect(configuration.isEnabled)
        #expect(configuration.itemCount == 8)
        #expect(configuration.order == FogMenuActionID.allCases)
    }

    /// The default order is exactly the declaration order, with stable raw values.
    @Test func actionCatalogIsStable() {
        #expect(FogMenuActionID.defaultOrder == FogMenuActionID.allCases)
        #expect(FogMenuActionID.allCases.count == 8)
        #expect(Set(FogMenuActionID.allCases.map(\.rawValue)).count == 8)
        #expect(Set(FogMenuActionID.allCases.map(\.localizationKey)).count == 8)
        #expect(FogMenuActionID.allCases.contains(.history))
    }

    /// A missing key set loads the product default without writing anything.
    @Test func loadUsesDefaultsWhenNothingIsStored() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let configuration = FogMenuPreferences.load(from: defaults)

        #expect(configuration == FogMenuConfiguration.default)
        #expect(defaults.object(forKey: PreferenceKeys.fogMenuEnabled) == nil)
        #expect(defaults.object(forKey: PreferenceKeys.fogMenuItemCount) == nil)
        #expect(defaults.object(forKey: PreferenceKeys.fogMenuActionOrder) == nil)
    }

    /// Save/load round-trips a custom order and count.
    @Test func customConfigurationRoundTrips() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let custom = FogMenuConfiguration(
            isEnabled: false,
            itemCount: 5,
            order: [
                .history, .screenshotShelf, .area, .window, .fullscreen, .screenRecording,
                .audioRecording, .clipboardOCR,
            ]
        )
        FogMenuPreferences.save(custom, to: defaults)

        #expect(FogMenuPreferences.load(from: defaults) == custom.sanitized())
        #expect(defaults.integer(forKey: PreferenceKeys.fogMenuItemCount) == 5)
        #expect(defaults.bool(forKey: PreferenceKeys.fogMenuEnabled) == false)
    }

    /// Saving an out-of-range count stores the clamped value.
    @Test func savePersistsTheSanitizedCount() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        FogMenuPreferences.save(
            FogMenuConfiguration(isEnabled: true, itemCount: 99, order: []),
            to: defaults
        )

        #expect(defaults.integer(forKey: PreferenceKeys.fogMenuItemCount) == 8)
        #expect(FogMenuPreferences.load(from: defaults).itemCount == 8)
        #expect(FogMenuPreferences.load(from: defaults).order == FogMenuActionID.allCases)

        FogMenuPreferences.save(
            FogMenuConfiguration(isEnabled: true, itemCount: 1, order: []),
            to: defaults
        )
        #expect(defaults.integer(forKey: PreferenceKeys.fogMenuItemCount) == 4)
        #expect(FogMenuPreferences.load(from: defaults).itemCount == 4)
    }

    /// Unknown, blank, and duplicated entries in the stored order are repaired.
    @Test func damagedStoredOrderIsRepairedOnLoad() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set(
            "history, ,notAnAction,history,area",
            forKey: PreferenceKeys.fogMenuActionOrder
        )

        let configuration = FogMenuPreferences.load(from: defaults)

        #expect(configuration.order.first == .history)
        #expect(configuration.order.dropFirst().first == .area)
        #expect(configuration.order.count == 8)
        #expect(Set(configuration.order).count == 8)
        #expect(configuration.order.filter { $0 == .history }.count == 1)
    }

    /// A stored count of zero or a non-numeric value falls back to the default
    /// count rather than showing an empty ring.
    @Test func damagedItemCountFallsBackToTheDefault() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set("not a number", forKey: PreferenceKeys.fogMenuItemCount)
        #expect(
            FogMenuPreferences.load(from: defaults).itemCount
                == PreferenceDefaults.fogMenuItemCount)

        defaults.set(0, forKey: PreferenceKeys.fogMenuItemCount)
        #expect(
            FogMenuPreferences.load(from: defaults).itemCount
                == FogMenuConfiguration.minimumItemCount)
    }

    /// The persisted raw values are a compatibility contract.
    @Test func sizeRawValuesAreStable() {
        #expect(FogMenuSize.allCases.map(\.rawValue) == ["compact", "standard", "large"])
        #expect(Set(FogMenuSize.allCases.map(\.localizationKey)).count == FogMenuSize.allCases.count)
    }

    /// The size preset defaults to standard, round-trips, and rejects damage.
    @Test func sizePresetRoundTripsAndDefaultsToStandard() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(FogMenuPreferences.size(in: defaults) == .standard)

        FogMenuPreferences.setSize(.compact, in: defaults)
        #expect(FogMenuPreferences.size(in: defaults) == .compact)

        defaults.set("gigantic", forKey: PreferenceKeys.fogMenuSize)
        #expect(FogMenuPreferences.size(in: defaults) == .standard)
    }

    /// The blur radius defaults to the calibrated value and clamps at the ends.
    @Test func blurRadiusDefaultsAndClamps() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(FogMenuPreferences.blurRadius(in: defaults) == FogMenuPreferences.defaultBlurRadius)

        FogMenuPreferences.setBlurRadius(24, in: defaults)
        #expect(FogMenuPreferences.blurRadius(in: defaults) == 24)

        defaults.set(1_000, forKey: PreferenceKeys.fogMenuBlurRadius)
        #expect(FogMenuPreferences.blurRadius(in: defaults) == FogMenuPreferences.maximumBlurRadius)

        defaults.set(-5, forKey: PreferenceKeys.fogMenuBlurRadius)
        #expect(FogMenuPreferences.blurRadius(in: defaults) == FogMenuPreferences.minimumBlurRadius)

        defaults.set("not a number", forKey: PreferenceKeys.fogMenuBlurRadius)
        #expect(FogMenuPreferences.blurRadius(in: defaults) == FogMenuPreferences.defaultBlurRadius)

        // A hand-edited or downgraded plist can store a non-finite number.
        defaults.set(Double.nan, forKey: PreferenceKeys.fogMenuBlurRadius)
        #expect(FogMenuPreferences.blurRadius(in: defaults) == FogMenuPreferences.defaultBlurRadius)
    }

    /// A non-finite radius is ignored on write instead of poisoning the filter.
    @Test func nonFiniteBlurRadiusIsIgnoredOnWrite() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        FogMenuPreferences.setBlurRadius(24, in: defaults)
        FogMenuPreferences.setBlurRadius(.nan, in: defaults)
        #expect(FogMenuPreferences.blurRadius(in: defaults) == 24)
    }

    /// Reset clears the appearance choices but keeps the explicit blur consent.
    @Test func resetClearsAppearanceButKeepsBlurConsent() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set(true, forKey: PreferenceKeys.fogMenuBackdropBlurEnabled)
        FogMenuPreferences.setMaterial(.underWindowBackground, in: defaults)
        FogMenuPreferences.setSize(.large, in: defaults)
        FogMenuPreferences.setBlurRadius(30, in: defaults)
        FogMenuPreferences.reset(in: defaults)

        #expect(FogMenuPreferences.size(in: defaults) == .standard)
        #expect(FogMenuPreferences.blurRadius(in: defaults) == FogMenuPreferences.defaultBlurRadius)
        #expect(FogMenuPreferences.material(in: defaults) == FogMenuMaterial.default)
        #expect(defaults.object(forKey: PreferenceKeys.fogMenuSize) == nil)
        #expect(defaults.object(forKey: PreferenceKeys.fogMenuBlurRadius) == nil)
        #expect(defaults.object(forKey: PreferenceKeys.fogMenuMaterial) == nil)
        #expect(defaults.bool(forKey: PreferenceKeys.fogMenuBackdropBlurEnabled))
    }

    /// Reset removes every stored key so the next load is the default again.
    @Test func resetReturnsToTheProductDefault() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        FogMenuPreferences.save(
            FogMenuConfiguration(isEnabled: false, itemCount: 4, order: [.history]),
            to: defaults
        )
        FogMenuPreferences.reset(in: defaults)

        #expect(FogMenuPreferences.load(from: defaults) == FogMenuConfiguration.default)

        // Saving after a reset works normally again.
        FogMenuPreferences.save(FogMenuConfiguration.default, to: defaults)
        #expect(FogMenuPreferences.load(from: defaults) == FogMenuConfiguration.default)
    }

    // MARK: - Helpers

    private func makeDefaults() throws -> (UserDefaults, String) {
        let suiteName = "FogMenuConfigurationTests-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            throw CocoaError(.fileReadUnknown)
        }
        return (defaults, suiteName)
    }
}
