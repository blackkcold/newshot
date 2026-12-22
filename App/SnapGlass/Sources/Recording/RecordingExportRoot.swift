import CaptureCore
import Foundation
import SharedKit

/// One destination folder scanned by the recordings window.
///
/// `kind` labels the folder that owned the setting; a session's own
/// `RecordingSessionRecord.kind` remains authoritative for display and export.
struct RecordingExportRoot: Sendable, Hashable {
    let kind: RecordingKind
    let root: URL
    let indexURL: URL
    /// Whether this is the folder new recordings are written to, as opposed to a
    /// previously used folder kept for discovery. Storage reporting only warns
    /// about a missing folder that is actually configured now.
    let isCurrent: Bool

    init(
        kind: RecordingKind,
        root: URL,
        indexURL: URL? = nil,
        isCurrent: Bool = true,
        namespace: ProductPaths.StorageNamespace = ProductPaths.currentStorageNamespace
    ) {
        let standardizedRoot = root.standardizedFileURL
        self.kind = kind
        self.root = standardizedRoot
        self.isCurrent = isCurrent
        self.indexURL =
            indexURL?.standardizedFileURL
            ?? standardizedRoot
            .appendingPathComponent(namespace.sessionsDirectoryName, isDirectory: true)
            .appendingPathComponent("recording-index.json")
    }
}

/// Builds the folders worth scanning for completed recordings.
enum RecordingExportRoots {
    /// Current audio and screen folders, then previously used folders.
    ///
    /// Remembered and legacy folders are discovery-only: they never change where
    /// the next recording is written. Duplicate standardized paths are scanned once.
    static func current(
        in defaults: UserDefaults = .standard,
        fileManager: FileManager = .default,
        moviesDirectory: URL? = nil,
        namespace: ProductPaths.StorageNamespace = ProductPaths.currentStorageNamespace,
        agentRoot: URL? = AgentIsolation.recordingRoot()
    ) -> [RecordingExportRoot] {
        // The agent channel never scans or writes the user's library: every
        // export/scan path resolves the isolated root instead.
        if let agentRoot {
            return [RecordingExportRoot(kind: .screen, root: agentRoot, namespace: namespace)]
        }

        RecordingDestinationPreferences.seedLegacySharedValuesIfNeeded(
            in: defaults,
            moviesDirectory: moviesDirectory,
            namespace: namespace,
            fileManager: fileManager
        )

        var roots: [RecordingExportRoot] = []
        var seenPaths = Set<String>()

        func append(kind: RecordingKind, directory: URL?, isCurrent: Bool = true) {
            guard let directory else { return }
            let standardized = directory.standardizedFileURL
            guard seenPaths.insert(standardized.path).inserted else { return }
            roots.append(
                RecordingExportRoot(
                    kind: kind,
                    root: standardized,
                    isCurrent: isCurrent,
                    namespace: namespace
                )
            )
        }

        // Screen first so a shared folder keeps the plan's single `.screen` label.
        append(
            kind: .screen,
            directory: RecordingDestinationPreferences.directory(
                for: .screen,
                in: defaults,
                moviesDirectory: moviesDirectory,
                namespace: namespace,
                fileManager: fileManager
            )
        )
        append(
            kind: .audio,
            directory: RecordingDestinationPreferences.directory(
                for: .audio,
                in: defaults,
                moviesDirectory: moviesDirectory,
                namespace: namespace,
                fileManager: fileManager
            )
        )
        for directory in RecordingDestinationPreferences.knownDirectories(
            in: defaults,
            moviesDirectory: moviesDirectory,
            namespace: namespace,
            fileManager: fileManager
        ) {
            append(kind: .screen, directory: directory, isCurrent: false)
        }

        if roots.isEmpty {
            let resolvedMoviesDirectory =
                moviesDirectory
                ?? fileManager.homeDirectoryForCurrentUser
                .appendingPathComponent("Movies", isDirectory: true)
            let fallback =
                resolvedMoviesDirectory
                .appendingPathComponent(namespace.recordingsDirectoryName, isDirectory: true)
                .appendingPathComponent("Recordings", isDirectory: true)
            roots.append(
                RecordingExportRoot(
                    kind: .screen,
                    root: fallback,
                    namespace: namespace
                )
            )
        }
        return roots
    }
}

extension RecordingKind {
    /// Maps a capture kind to its kind-agnostic preference domain.
    var outputKind: RecordingOutputKind {
        self == .audio ? .audio : .screen
    }
}
