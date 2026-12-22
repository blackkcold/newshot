// swiftlint:disable type_body_length
import Foundation
import Testing

@testable import SharedKit

struct ScreenshotShelfPreferencesTests {
    @Test func missingValuesUseScreenshotShelfDefaults() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(ScreenshotShelfPreferences.isEnabled(in: defaults))
        #expect(ScreenshotShelfPreferences.count(in: defaults) == 3)
        #expect(ScreenshotShelfPreferences.cardHeight(in: defaults) == 96)
        #expect(ScreenshotShelfPreferences.imageOpacity(in: defaults) == 0.92)
        #expect(ScreenshotShelfPreferences.anchor(in: defaults) == .top)
        #expect(ScreenshotShelfPreferences.collapseToRail(in: defaults))
        #expect(ScreenshotShelfPreferences.showsCountBadge(in: defaults))
        #expect(ScreenshotShelfPreferences.idleAppearance(in: defaults) == .rail)
        #expect(ScreenshotShelfPreferences.blurRadius(in: defaults) == 16)
        #expect(ScreenshotShelfPreferences.shadowStrength(in: defaults) == 1)
        #expect(ScreenshotShelfPreferences.glassEngine(in: defaults) == .auto)
    }

    /// The two new appearance knobs keep the shipped look until the user moves them.
    @Test func blurAndShadowStrengthKeepTheShippedDefaults() {
        #expect(PreferenceKeys.screenshotShelfBlurRadius == "screenshotShelf_blurRadius")
        #expect(PreferenceKeys.screenshotShelfShadowStrength == "screenshotShelf_shadowStrength")
        #expect(PreferenceDefaults.screenshotShelfBlurRadius == 16.0)
        #expect(PreferenceDefaults.screenshotShelfShadowStrength == 1.0)
    }

    @Test(
        arguments: [
            (0.0, 0.0), (16.0, 16.0), (32.0, 32.0), (-4.0, 0.0), (99.0, 32.0),
        ]
    )
    func blurRadiusIsClampedToTheSupportedRange(raw: Double, expected: Double) throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(raw, forKey: PreferenceKeys.screenshotShelfBlurRadius)

        #expect(ScreenshotShelfPreferences.blurRadius(in: defaults) == expected)
        #expect(defaults.double(forKey: PreferenceKeys.screenshotShelfBlurRadius) == expected)
    }

    @Test(
        arguments: [
            (0.0, 0.0), (0.5, 0.5), (1.0, 1.0), (-0.4, 0.0), (3.0, 1.0),
        ]
    )
    func shadowStrengthIsClampedToZeroThroughOne(raw: Double, expected: Double) throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(raw, forKey: PreferenceKeys.screenshotShelfShadowStrength)

        #expect(ScreenshotShelfPreferences.shadowStrength(in: defaults) == expected)
        #expect(defaults.double(forKey: PreferenceKeys.screenshotShelfShadowStrength) == expected)
    }

    @Test func nonNumericBlurAndStrengthFallBackToTheDefaults() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("very frosty", forKey: PreferenceKeys.screenshotShelfBlurRadius)
        defaults.set("strong", forKey: PreferenceKeys.screenshotShelfShadowStrength)

        #expect(ScreenshotShelfPreferences.blurRadius(in: defaults) == 16)
        #expect(ScreenshotShelfPreferences.shadowStrength(in: defaults) == 1)
    }

    @Test func persistedIdleAppearanceRoundTrips() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set(
            ScreenshotShelfIdleAppearance.tongue.rawValue,
            forKey: PreferenceKeys.screenshotShelfIdleAppearance
        )
        #expect(ScreenshotShelfPreferences.idleAppearance(in: defaults) == .tongue)

        defaults.set(
            ScreenshotShelfIdleAppearance.rail.rawValue,
            forKey: PreferenceKeys.screenshotShelfIdleAppearance
        )
        #expect(ScreenshotShelfPreferences.idleAppearance(in: defaults) == .rail)
    }

    @Test func invalidIdleAppearanceFallsBackToRail() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set("hammock", forKey: PreferenceKeys.screenshotShelfIdleAppearance)
        #expect(ScreenshotShelfPreferences.idleAppearance(in: defaults) == .rail)
        #expect(
            defaults.string(forKey: PreferenceKeys.screenshotShelfIdleAppearance)
                == ScreenshotShelfIdleAppearance.rail.rawValue
        )
        #expect(ScreenshotShelfIdleAppearance.allCases == [.rail, .tongue])
    }

    @Test func persistedCollapseToRailRoundTrips() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set(false, forKey: PreferenceKeys.screenshotShelfCollapseToRail)
        #expect(!ScreenshotShelfPreferences.collapseToRail(in: defaults))

        defaults.set(true, forKey: PreferenceKeys.screenshotShelfCollapseToRail)
        #expect(ScreenshotShelfPreferences.collapseToRail(in: defaults))
    }

    @Test func showsCountBadgeDefaultsOnAndRoundTripsThroughTheSetter() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(ScreenshotShelfPreferences.showsCountBadge(in: defaults))

        ScreenshotShelfPreferences.setShowsCountBadge(false, in: defaults)
        #expect(!ScreenshotShelfPreferences.showsCountBadge(in: defaults))

        ScreenshotShelfPreferences.setShowsCountBadge(true, in: defaults)
        #expect(ScreenshotShelfPreferences.showsCountBadge(in: defaults))
    }

    @Test func persistedAnchorRoundTripsAndInvalidValuesFallBackToTop() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set(ScreenshotShelfAnchor.topTrailing.rawValue, forKey: PreferenceKeys.screenshotShelfAnchor)
        #expect(ScreenshotShelfPreferences.anchor(in: defaults) == .topTrailing)

        defaults.set("left-ish", forKey: PreferenceKeys.screenshotShelfAnchor)
        #expect(ScreenshotShelfPreferences.anchor(in: defaults) == .top)
        #expect(defaults.string(forKey: PreferenceKeys.screenshotShelfAnchor) == ScreenshotShelfAnchor.top.rawValue)
    }

    @Test func topAnchorsRemainAvailableAlongsideTheTwoEdges() {
        #expect(ScreenshotShelfAnchor.allCases.count == 5)
        #expect(
            Set(ScreenshotShelfAnchor.allCases.map(\.rawValue))
                == ["topLeading", "top", "topTrailing", "leading", "trailing"]
        )
    }

    @Test(arguments: ["bottomLeading", "bottom", "bottomTrailing"])
    func removedBottomAnchorsMigrateToTop(_ legacyValue: String) throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set(legacyValue, forKey: PreferenceKeys.screenshotShelfAnchor)

        #expect(ScreenshotShelfPreferences.anchor(in: defaults) == .top)
        #expect(defaults.string(forKey: PreferenceKeys.screenshotShelfAnchor) == ScreenshotShelfAnchor.top.rawValue)
    }

    @Test func persistedValuesAreClampedAndNormalizedOnRead() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(9, forKey: PreferenceKeys.screenshotShelfCount)
        defaults.set(200.0, forKey: PreferenceKeys.screenshotShelfCardHeight)
        defaults.set(0.05, forKey: PreferenceKeys.screenshotShelfImageOpacity)

        #expect(ScreenshotShelfPreferences.count(in: defaults) == 6)
        #expect(ScreenshotShelfPreferences.cardHeight(in: defaults) == 160)
        #expect(ScreenshotShelfPreferences.imageOpacity(in: defaults) == 0.2)
        #expect(defaults.integer(forKey: PreferenceKeys.screenshotShelfCount) == 6)
        #expect(defaults.double(forKey: PreferenceKeys.screenshotShelfCardHeight) == 160)
        #expect(defaults.double(forKey: PreferenceKeys.screenshotShelfImageOpacity) == 0.2)
    }

    @Test func recordingPreferenceDefaultsMatchTheNativeCaptureBaseline() {
        #expect(PreferenceDefaults.recordingVideoCodec == "h264")
        #expect(PreferenceDefaults.recordingResolution == "1080p")
        #expect(PreferenceDefaults.recordingFrameRate == 30)
        #expect(PreferenceDefaults.recordingAverageVideoBitrate == 8_000_000)
        #expect(!PreferenceDefaults.recordingSystemAudio)
    }

    @Test func recordingDestinationDefaultsToMoviesWithoutCreatingIt() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let fileManager = FileManager.default
        let moviesDirectory = fileManager.temporaryDirectory
            .appendingPathComponent("RecordingDestinationPreferencesTests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("Movies", isDirectory: true)
        let expected =
            moviesDirectory
            .appendingPathComponent("SnapGlass", isDirectory: true)
            .appendingPathComponent("Recordings", isDirectory: true)

        #expect(!fileManager.fileExists(atPath: expected.path))
        #expect(RecordingDestinationPreferences.directory(in: defaults, moviesDirectory: moviesDirectory) == expected)
        #expect(!fileManager.fileExists(atPath: expected.path))
    }

    @Test func recordingDestinationRemembersAndResetsWithoutMovingExistingFiles() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let fileManager = FileManager.default
        let testRoot = fileManager.temporaryDirectory
            .appendingPathComponent("RecordingDestinationPreferencesTests-\(UUID().uuidString)", isDirectory: true)
        let customDirectory = testRoot.appendingPathComponent("Custom", isDirectory: true)
        let existingFile = customDirectory.appendingPathComponent("existing.mp4")
        let moviesDirectory = testRoot.appendingPathComponent("Movies", isDirectory: true)
        defer { try? fileManager.removeItem(at: testRoot) }
        try fileManager.createDirectory(at: customDirectory, withIntermediateDirectories: true)
        try Data("keep this recording".utf8).write(to: existingFile)

        RecordingDestinationPreferences.setCustomDirectory(customDirectory, in: defaults)
        let expectedVolumeUUID =
            (try? customDirectory.resourceValues(
                forKeys: [.volumeUUIDStringKey]
            ))?.volumeUUIDString
        #expect(
            RecordingDestinationPreferences.customDirectoryVolumeUUID(in: defaults)
                == expectedVolumeUUID
        )
        let resolved = RecordingDestinationPreferences.directory(
            in: defaults,
            moviesDirectory: moviesDirectory
        )
        #expect(resolved == customDirectory)

        RecordingDestinationPreferences.reset(in: defaults)
        #expect(RecordingDestinationPreferences.customDirectoryVolumeUUID(in: defaults) == nil)
        #expect(
            RecordingDestinationPreferences.directory(in: defaults, moviesDirectory: moviesDirectory)
                == moviesDirectory
                .appendingPathComponent("SnapGlass", isDirectory: true)
                .appendingPathComponent("Recordings", isDirectory: true)
        )
        #expect(try Data(contentsOf: existingFile) == Data("keep this recording".utf8))
    }

    @Test func isolatedRecordingDestinationDefaultsToIsolatedMoviesDirectory() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let namespace = isolatedNamespace()
        let moviesDirectory = syntheticMoviesDirectory
        let expected =
            moviesDirectory
            .appendingPathComponent("SnapGlass-com.example.variant", isDirectory: true)
            .appendingPathComponent("Recordings", isDirectory: true)

        #expect(
            RecordingDestinationPreferences.directory(
                for: .screen,
                in: defaults,
                moviesDirectory: moviesDirectory,
                namespace: namespace
            ) == expected
        )
        #expect(
            RecordingDestinationPreferences.directory(
                for: .audio,
                in: defaults,
                moviesDirectory: moviesDirectory,
                namespace: namespace
            ) == expected
        )
    }

    @Test func isolatedRecordingDestinationIgnoresStoredLegacyDefaultOverride() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let namespace = isolatedNamespace()
        let moviesDirectory = syntheticMoviesDirectory
        let legacyDefault =
            moviesDirectory
            .appendingPathComponent("SnapGlass", isDirectory: true)
            .appendingPathComponent("Recordings", isDirectory: true)
        defaults.set(
            legacyDefault.path,
            forKey: PreferenceKeys.recordingScreenCustomOutputDirectory
        )
        defaults.set(
            legacyDefault.path,
            forKey: PreferenceKeys.recordingAudioCustomOutputDirectory
        )
        defaults.set(
            "synthetic-volume-uuid",
            forKey: PreferenceKeys.recordingScreenCustomOutputVolumeUUID
        )
        defaults.set(true, forKey: PreferenceKeys.recordingPerKindPreferencesSeeded)

        #expect(
            RecordingDestinationPreferences.customDirectory(
                for: .screen,
                in: defaults,
                moviesDirectory: moviesDirectory,
                namespace: namespace
            ) == nil
        )
        #expect(
            RecordingDestinationPreferences.customDirectory(
                for: .audio,
                in: defaults,
                moviesDirectory: moviesDirectory,
                namespace: namespace
            ) == nil
        )
        #expect(
            RecordingDestinationPreferences.customDirectoryVolumeUUID(
                for: .screen,
                in: defaults,
                moviesDirectory: moviesDirectory,
                namespace: namespace
            ) == nil
        )

        let expected =
            moviesDirectory
            .appendingPathComponent("SnapGlass-com.example.variant", isDirectory: true)
            .appendingPathComponent("Recordings", isDirectory: true)
        #expect(
            RecordingDestinationPreferences.directory(
                for: .screen,
                in: defaults,
                moviesDirectory: moviesDirectory,
                namespace: namespace
            ) == expected
        )
    }

    @Test func isolatedNamespaceDoesNotSeedOrScanLegacySharedOverride() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let namespace = isolatedNamespace()
        let moviesDirectory = syntheticMoviesDirectory
        let legacyDefault =
            moviesDirectory
            .appendingPathComponent("SnapGlass", isDirectory: true)
            .appendingPathComponent("Recordings", isDirectory: true)
        defaults.set(
            legacyDefault.path,
            forKey: PreferenceKeys.recordingCustomOutputDirectory
        )

        RecordingDestinationPreferences.seedLegacySharedValuesIfNeeded(
            in: defaults,
            moviesDirectory: moviesDirectory,
            namespace: namespace
        )

        #expect(
            defaults.string(forKey: PreferenceKeys.recordingScreenCustomOutputDirectory) == nil
        )
        #expect(
            defaults.string(forKey: PreferenceKeys.recordingAudioCustomOutputDirectory) == nil
        )
        #expect(defaults.bool(forKey: PreferenceKeys.recordingPerKindPreferencesSeeded))
        #expect(
            RecordingDestinationPreferences.knownDirectories(
                in: defaults,
                moviesDirectory: moviesDirectory,
                namespace: namespace
            ).isEmpty
        )
    }

    @Test func isolatedNamespaceKeepsExplicitCustomAndKnownDirectories() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let namespace = isolatedNamespace()
        let moviesDirectory = syntheticMoviesDirectory
        let legacyDefault =
            moviesDirectory
            .appendingPathComponent("SnapGlass", isDirectory: true)
            .appendingPathComponent("Recordings", isDirectory: true)
        let customDirectory = URL(
            fileURLWithPath: "/Users/synthetic/Recordings",
            isDirectory: true
        )
        let otherKnownDirectory = URL(
            fileURLWithPath: "/Users/synthetic/Exports",
            isDirectory: true
        )
        defaults.set(
            customDirectory.path,
            forKey: PreferenceKeys.recordingScreenCustomOutputDirectory
        )
        defaults.set(
            [legacyDefault.path, otherKnownDirectory.path],
            forKey: PreferenceKeys.recordingKnownOutputRoots
        )

        #expect(
            RecordingDestinationPreferences.customDirectory(
                for: .screen,
                in: defaults,
                moviesDirectory: moviesDirectory,
                namespace: namespace
            ) == customDirectory.standardizedFileURL
        )
        #expect(
            RecordingDestinationPreferences.directory(
                for: .screen,
                in: defaults,
                moviesDirectory: moviesDirectory,
                namespace: namespace
            ) == customDirectory.standardizedFileURL
        )
        #expect(
            RecordingDestinationPreferences.knownDirectories(
                in: defaults,
                moviesDirectory: moviesDirectory,
                namespace: namespace
            ) == [otherKnownDirectory.standardizedFileURL]
        )
    }

    @Test func isolatedNamespaceBlocksLegacyPathMatchingCaseWithoutOverwritingPreference() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let namespace = isolatedNamespace()
        let moviesDirectory = syntheticMoviesDirectory
        let validDirectory = URL(
            fileURLWithPath: "/Users/synthetic/Recordings",
            isDirectory: true
        )
        let blockedDirectory = URL(
            fileURLWithPath: "/users/SYNTHETIC/movies/SNAPGLASS/Recordings",
            isDirectory: true
        )
        defaults.set(
            validDirectory.path,
            forKey: PreferenceKeys.recordingScreenCustomOutputDirectory
        )
        defaults.set(
            "synthetic-existing-volume",
            forKey: PreferenceKeys.recordingScreenCustomOutputVolumeUUID
        )

        RecordingDestinationPreferences.setCustomDirectory(
            blockedDirectory,
            for: .screen,
            in: defaults,
            moviesDirectory: moviesDirectory,
            namespace: namespace
        )

        #expect(
            defaults.string(forKey: PreferenceKeys.recordingScreenCustomOutputDirectory)
                == validDirectory.path
        )
        #expect(
            defaults.string(forKey: PreferenceKeys.recordingScreenCustomOutputVolumeUUID)
                == "synthetic-existing-volume"
        )
        #expect(
            RecordingDestinationPreferences.customDirectory(
                for: .screen,
                in: defaults,
                moviesDirectory: moviesDirectory,
                namespace: namespace
            ) == validDirectory.standardizedFileURL
        )
        #expect(
            RecordingDestinationPreferences.directory(
                for: .screen,
                in: defaults,
                moviesDirectory: moviesDirectory,
                namespace: namespace
            ) == validDirectory.standardizedFileURL
        )
    }

    @Test func isolatedNamespaceBlocksSymlinkToLegacyRootWithoutOverwritingPreference() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "RecordingDestinationPreferencesTests-\(UUID().uuidString)",
                isDirectory: true
            )
        defer { try? FileManager.default.removeItem(at: root) }
        let moviesDirectory = root.appendingPathComponent("Movies", isDirectory: true)
        let legacyRoot = moviesDirectory.appendingPathComponent("SnapGlass", isDirectory: true)
        let legacyRecordings =
            legacyRoot
            .appendingPathComponent("Recordings", isDirectory: true)
        try FileManager.default.createDirectory(
            at: legacyRecordings,
            withIntermediateDirectories: true
        )
        let legacyLink = root.appendingPathComponent("LegacyLink", isDirectory: true)
        try FileManager.default.createSymbolicLink(
            at: legacyLink,
            withDestinationURL: legacyRoot
        )
        let linkedDirectory = legacyLink.appendingPathComponent("Recordings", isDirectory: true)
        let namespace = isolatedNamespace()
        let validDirectory = URL(
            fileURLWithPath: "/Users/synthetic/Recordings",
            isDirectory: true
        )
        defaults.set(
            validDirectory.path,
            forKey: PreferenceKeys.recordingScreenCustomOutputDirectory
        )
        defaults.set(
            "synthetic-existing-volume",
            forKey: PreferenceKeys.recordingScreenCustomOutputVolumeUUID
        )

        RecordingDestinationPreferences.setCustomDirectory(
            linkedDirectory,
            for: .screen,
            in: defaults,
            moviesDirectory: moviesDirectory,
            namespace: namespace
        )

        #expect(
            defaults.string(forKey: PreferenceKeys.recordingScreenCustomOutputDirectory)
                == validDirectory.path
        )
        #expect(
            defaults.string(forKey: PreferenceKeys.recordingScreenCustomOutputVolumeUUID)
                == "synthetic-existing-volume"
        )
        #expect(
            RecordingDestinationPreferences.customDirectory(
                for: .screen,
                in: defaults,
                moviesDirectory: moviesDirectory,
                namespace: namespace
            ) == validDirectory.standardizedFileURL
        )

        let (blockedDefaults, blockedSuiteName) = try makeDefaults()
        defer { blockedDefaults.removePersistentDomain(forName: blockedSuiteName) }
        blockedDefaults.set(
            linkedDirectory.path,
            forKey: PreferenceKeys.recordingScreenCustomOutputDirectory
        )
        blockedDefaults.set(true, forKey: PreferenceKeys.recordingPerKindPreferencesSeeded)
        #expect(
            RecordingDestinationPreferences.customDirectory(
                for: .screen,
                in: blockedDefaults,
                moviesDirectory: moviesDirectory,
                namespace: namespace
            ) == nil
        )
    }

    @Test func legacyNamespaceStillHonorsExplicitLegacyRecordingDirectory() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let moviesDirectory = syntheticMoviesDirectory
        let legacyDefault =
            moviesDirectory
            .appendingPathComponent("SnapGlass", isDirectory: true)
            .appendingPathComponent("Recordings", isDirectory: true)

        RecordingDestinationPreferences.setCustomDirectory(
            legacyDefault,
            for: .screen,
            in: defaults,
            moviesDirectory: moviesDirectory,
            namespace: .legacy
        )

        #expect(
            RecordingDestinationPreferences.customDirectory(
                for: .screen,
                in: defaults,
                moviesDirectory: moviesDirectory,
                namespace: .legacy
            ) == legacyDefault.standardizedFileURL
        )
        #expect(
            RecordingDestinationPreferences.directory(
                for: .screen,
                in: defaults,
                moviesDirectory: moviesDirectory,
                namespace: .legacy
            ) == legacyDefault.standardizedFileURL
        )
    }

    private var syntheticMoviesDirectory: URL {
        URL(fileURLWithPath: "/Users/synthetic/Movies", isDirectory: true)
    }

    private func isolatedNamespace() -> ProductPaths.StorageNamespace {
        ProductPaths.storageNamespace(
            isolationEnabled: true,
            bundleIdentifier: "com.example.variant"
        )
    }

    private func makeDefaults() throws -> (UserDefaults, String) {
        let suiteName = "ScreenshotShelfPreferencesTests-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            throw CocoaError(.fileReadUnknown)
        }
        return (defaults, suiteName)
    }
}
// swiftlint:enable type_body_length
