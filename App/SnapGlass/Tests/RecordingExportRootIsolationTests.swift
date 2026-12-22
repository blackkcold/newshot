import CaptureCore
import Foundation
import SharedKit
import Testing

/// Covers recording root resolution with synthetic paths and defaults only.
struct RecordingExportRootIsolationTests {
    private let syntheticMovies = URL(
        fileURLWithPath: "/Users/synthetic/Movies",
        isDirectory: true
    )
    private let isolatedNamespace = ProductPaths.storageNamespace(
        infoDictionary: [
            "IsolateLocalStorage": true,
            "CFBundleIdentifier": "com.example.variant",
        ]
    )

    @Test func isolatedFallbackUsesIsolatedRecordingRoot() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let isolatedRoot =
            syntheticMovies
            .appendingPathComponent("SnapGlass-com.example.variant", isDirectory: true)
            .appendingPathComponent("Recordings", isDirectory: true)

        let roots = RecordingExportRoots.current(
            in: defaults,
            moviesDirectory: syntheticMovies,
            namespace: isolatedNamespace,
            agentRoot: nil
        )

        #expect(roots.count == 1)
        #expect(roots.first?.root == isolatedRoot)
        #expect(roots.first?.isCurrent == true)
        let expectedIndex =
            isolatedRoot
            .appendingPathComponent(".SnapGlass-com.example.variantSessions", isDirectory: true)
            .appendingPathComponent("recording-index.json")
        #expect(roots.first?.indexURL == expectedIndex)
    }

    @Test func legacyFallbackIsByteIdenticalWhenIsolationIsOff() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let legacyRoot =
            syntheticMovies
            .appendingPathComponent("SnapGlass", isDirectory: true)
            .appendingPathComponent("Recordings", isDirectory: true)

        let roots = RecordingExportRoots.current(
            in: defaults,
            moviesDirectory: syntheticMovies,
            namespace: .legacy,
            agentRoot: nil
        )

        #expect(roots.count == 1)
        #expect(roots.first?.root == legacyRoot)
        let expectedIndex =
            legacyRoot
            .appendingPathComponent(".SnapGlassSessions", isDirectory: true)
            .appendingPathComponent("recording-index.json")
        #expect(roots.first?.indexURL == expectedIndex)
    }

    @Test func isolatedRootsDoNotScanLegacyDefaultOrDropExplicitKnownRoots() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let legacyDefault =
            syntheticMovies
            .appendingPathComponent("SnapGlass", isDirectory: true)
            .appendingPathComponent("Recordings", isDirectory: true)
        let explicitKnown = URL(
            fileURLWithPath: "/Users/synthetic/Exports/Recordings",
            isDirectory: true
        )
        let isolatedDefault =
            syntheticMovies
            .appendingPathComponent("SnapGlass-com.example.variant", isDirectory: true)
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
            [legacyDefault.path, explicitKnown.path],
            forKey: PreferenceKeys.recordingKnownOutputRoots
        )

        let roots = RecordingExportRoots.current(
            in: defaults,
            moviesDirectory: syntheticMovies,
            namespace: isolatedNamespace,
            agentRoot: nil
        )

        #expect(roots.map(\.root) == [isolatedDefault, explicitKnown.standardizedFileURL])
        #expect(roots.map(\.isCurrent) == [true, false])
        #expect(!roots.contains { $0.root == legacyDefault.standardizedFileURL })
    }

    @Test func agentRootStillWinsUnderStorageIsolation() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let agentRoot = URL(
            fileURLWithPath: "/private/tmp/synthetic-agent-root",
            isDirectory: true
        )
        defaults.set(
            syntheticMovies
                .appendingPathComponent("SnapGlass", isDirectory: true)
                .appendingPathComponent("Recordings", isDirectory: true)
                .path,
            forKey: PreferenceKeys.recordingScreenCustomOutputDirectory
        )

        let roots = RecordingExportRoots.current(
            in: defaults,
            moviesDirectory: syntheticMovies,
            namespace: isolatedNamespace,
            agentRoot: agentRoot
        )

        #expect(roots.count == 1)
        #expect(roots.first?.root == agentRoot.standardizedFileURL)
        let expectedIndex =
            agentRoot
            .appendingPathComponent(".SnapGlass-com.example.variantSessions", isDirectory: true)
            .appendingPathComponent("recording-index.json")
        #expect(roots.first?.indexURL == expectedIndex)
    }

    private func makeDefaults() throws -> (UserDefaults, String) {
        let suiteName = "RecordingExportRootIsolationTests-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            throw CocoaError(.fileReadUnknown)
        }
        return (defaults, suiteName)
    }
}
