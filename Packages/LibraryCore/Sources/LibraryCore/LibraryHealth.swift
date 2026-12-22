import CaptureCore
import Foundation
import HistoryCore
import SharedKit

// MARK: - Report models

/// One audio or video file found under a recording root that the library does
/// not reference.
///
/// Loose media is reported, never adopted or moved: the health check only tells
/// the user that the file exists on disk.
public struct LibraryLooseMedia: Sendable, Equatable, Identifiable {
    /// Standardized location of the file.
    public let url: URL
    /// Media kind derived from the file extension.
    public let kind: LibraryMediaKind
    /// Size of the file in bytes, or `0` when it cannot be read.
    public let byteSize: Int64
    /// Last modification time, when the file system reports one.
    public let modifiedAt: Date?

    /// Stable identity for lists; the standardized path is unique per file.
    public var id: String { url.path }

    /// Creates a loose-media description.
    ///
    /// - Parameters:
    ///   - url: Location of the file.
    ///   - kind: Media kind of the file.
    ///   - byteSize: Size of the file in bytes.
    ///   - modifiedAt: Last modification time, or `nil` when unknown.
    public init(url: URL, kind: LibraryMediaKind, byteSize: Int64, modifiedAt: Date?) {
        self.url = url
        self.kind = kind
        self.byteSize = byteSize
        self.modifiedAt = modifiedAt
    }
}

/// A read-only snapshot of what the app can see on disk.
///
/// The report compares the canonical screenshot history and recording roots
/// with what the library actually reads, so a missing window entry can be told
/// apart from a missing file. No field is mutated by the check itself.
public struct LibraryHealthReport: Sendable, Equatable {
    /// Time the scan finished.
    public var checkedAt: Date
    /// Canonical Application Support folder used by this build.
    public var supportPath: String
    /// Number of encrypted history entry files under `History/v2/entries`.
    public var screenshotEntries: Int
    /// Number of files under `History/v2/images`.
    public var screenshotImages: Int
    /// Number of files under `History/v2/thumbs`.
    public var screenshotThumbs: Int
    /// Number of history entries that decrypt and decode successfully.
    public var decodableScreenshots: Int
    /// Recording roots included in the scan.
    public var recordingRoots: [String]
    /// Sessions the library projects into the unified library.
    public var publishedSessions: Int
    /// Session directories that are not published yet.
    public var unpublishedSessions: Int
    /// Audio and video files that the library does not reference.
    public var looseMedia: [LibraryLooseMedia]
    /// Whether `Library/recording-library.json` exists under the support folder.
    public var metadataFilePresent: Bool
    /// Other Application Support folders that still contain `History` or
    /// `Library` data.
    public var legacySupportPaths: [String]

    /// Creates a report with the given values.
    ///
    /// - Parameters:
    ///   - checkedAt: Time the scan finished.
    ///   - supportPath: Canonical Application Support folder.
    ///   - screenshotEntries: Number of encrypted history entry files.
    ///   - screenshotImages: Number of files in the history image folder.
    ///   - screenshotThumbs: Number of files in the history thumbnail folder.
    ///   - decodableScreenshots: Number of history entries that decrypt.
    ///   - recordingRoots: Recording roots included in the scan.
    ///   - publishedSessions: Sessions projected into the library.
    ///   - unpublishedSessions: Session directories not yet published.
    ///   - looseMedia: Media files the library does not reference.
    ///   - metadataFilePresent: Whether the recording metadata file exists.
    ///   - legacySupportPaths: Other folders that still hold library data.
    public init(
        checkedAt: Date,
        supportPath: String,
        screenshotEntries: Int,
        screenshotImages: Int,
        screenshotThumbs: Int,
        decodableScreenshots: Int,
        recordingRoots: [String],
        publishedSessions: Int,
        unpublishedSessions: Int,
        looseMedia: [LibraryLooseMedia],
        metadataFilePresent: Bool,
        legacySupportPaths: [String]
    ) {
        self.checkedAt = checkedAt
        self.supportPath = supportPath
        self.screenshotEntries = screenshotEntries
        self.screenshotImages = screenshotImages
        self.screenshotThumbs = screenshotThumbs
        self.decodableScreenshots = decodableScreenshots
        self.recordingRoots = recordingRoots
        self.publishedSessions = publishedSessions
        self.unpublishedSessions = unpublishedSessions
        self.looseMedia = looseMedia
        self.metadataFilePresent = metadataFilePresent
        self.legacySupportPaths = legacySupportPaths
    }
}

// MARK: - Read-only service

/// Reads the on-disk library state without changing it.
///
/// The service counts files directly, asks `HistoryActor` how many entries
/// decrypt, and reuses `RecordingLibraryService` with an empty temporary
/// metadata store. It never writes titles, favourites or journals into the
/// user's library.
public struct LibraryHealthService: Sendable {
    /// Canonical Application Support folder.
    private let supportPath: URL
    /// Recording roots to scan, in priority order.
    private let recordingRoots: [LibraryRoot]
    /// Other Application Support folders checked for leftover data.
    private let legacySupportPaths: [URL]

    /// File manager used for every folder probe.
    private var fileManager: FileManager { .default }

    /// Creates a health service.
    ///
    /// - Parameters:
    ///   - supportPath: Canonical Application Support folder. Tests pass a
    ///     temporary directory; the app uses the value from `URL.appSupportDirectory`.
    ///   - recordingRoots: Recording roots to scan.
    ///   - legacySupportPaths: Other Application Support candidates to report.
    ///     Defaults to the known `SnapGlass` and `NewShot` locations, including
    ///     the sandbox container.
    public init(
        supportPath: URL = URL.appSupportDirectory,
        recordingRoots: [LibraryRoot],
        legacySupportPaths: [URL]? = nil
    ) {
        self.supportPath = supportPath.standardizedFileURL
        self.recordingRoots = recordingRoots
        self.legacySupportPaths =
            legacySupportPaths
            ?? Self.defaultLegacySupportPaths()
    }

    /// Scans the canonical folders and returns what is present.
    ///
    /// - Parameter now: Timestamp recorded in the report; defaults to the
    ///   current time.
    /// - Returns: The read-only health report.
    public func check(now: Date = Date()) async -> LibraryHealthReport {
        let screenshotCounts = countScreenshotFiles()
        let decodable = await countDecodableScreenshots()
        let recordings = await scanRecordings()

        return LibraryHealthReport(
            checkedAt: now,
            supportPath: supportPath.path,
            screenshotEntries: screenshotCounts.entries,
            screenshotImages: screenshotCounts.images,
            screenshotThumbs: screenshotCounts.thumbs,
            decodableScreenshots: decodable,
            recordingRoots: recordingRoots.map(\.root.path),
            publishedSessions: recordings.published,
            unpublishedSessions: recordings.unpublished,
            looseMedia: collectLooseMedia(referencing: recordings.referenced),
            metadataFilePresent: fileManager.fileExists(atPath: metadataURL.path),
            legacySupportPaths: existingLegacyPaths()
        )
    }

    /// Whether the recording metadata file exists.
    public var metadataURL: URL {
        supportPath
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent(RecordingLibraryStore.defaultFileName)
    }

    // MARK: Screenshots

    private struct ScreenshotFileCounts {
        var entries: Int
        var images: Int
        var thumbs: Int
    }

    private func countScreenshotFiles() -> ScreenshotFileCounts {
        let history =
            supportPath
            .appendingPathComponent("History", isDirectory: true)
            .appendingPathComponent("v2", isDirectory: true)
        return ScreenshotFileCounts(
            entries: countFiles(in: history.appendingPathComponent("entries", isDirectory: true)) {
                $0.pathExtension == "enc"
            },
            images: countFiles(in: history.appendingPathComponent("images", isDirectory: true)) { _ in true },
            thumbs: countFiles(in: history.appendingPathComponent("thumbs", isDirectory: true)) { _ in true }
        )
    }

    private func countFiles(in directory: URL, matching include: (URL) -> Bool) -> Int {
        guard
            let files = try? fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            )
        else { return 0 }
        return files.filter { file in
            guard include(file) else { return false }
            let values = try? file.resourceValues(forKeys: [.isRegularFileKey])
            return values?.isRegularFile ?? true
        }.count
    }

    private func countDecodableScreenshots() async -> Int {
        // Creating a `HistoryActor` creates the encryption key when it is
        // missing. A health check must not write to a support folder that has
        // no history at all, so a missing key means there is nothing to read.
        let keyURL =
            supportPath
            .appendingPathComponent("Security", isDirectory: true)
            .appendingPathComponent("history-v2.key")
        guard fileManager.fileExists(atPath: keyURL.path) else { return 0 }
        guard
            let history = try? HistoryActor(
                cleanupPolicy: CleanupPolicy(),
                baseURL: supportPath
            )
        else { return 0 }
        return await history.count()
    }

    // MARK: Recordings

    private struct RecordingScan {
        var published: Int
        var unpublished: Int
        var referenced: Set<String>
    }

    private func scanRecordings() async -> RecordingScan {
        let temporaryRoot = fileManager.temporaryDirectory
            .appendingPathComponent("snapglass-library-health-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: temporaryRoot) }

        let store = RecordingLibraryStore(
            fileURL: temporaryRoot.appendingPathComponent(RecordingLibraryStore.defaultFileName),
            fileManager: fileManager
        )
        let service = RecordingLibraryService(
            roots: recordingRoots,
            metadataStore: store,
            fileManager: fileManager
        )
        let snapshot = await service.scan()

        let publishedIDs = Set(snapshot.sessionGroups.map(\.sessionID))
        let sessionIDs = sessionDirectoryIDs()
        let referenced = Set(
            snapshot.groups
                .flatMap(\.segments)
                .flatMap(\.mediaURLs)
                .map { $0.standardizedFileURL.path }
        )
        return RecordingScan(
            published: publishedIDs.count,
            unpublished: sessionIDs.subtracting(publishedIDs).count,
            referenced: referenced
        )
    }

    private func sessionDirectoryIDs() -> Set<UUID> {
        var ids = Set<UUID>()
        for root in recordingRoots {
            let sessions = root.root
                .appendingPathComponent(ProductPaths.sessionsDirectoryName, isDirectory: true)
            guard
                let children = try? fileManager.contentsOfDirectory(
                    at: sessions,
                    includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles]
                )
            else { continue }
            for child in children {
                guard
                    let values = try? child.resourceValues(forKeys: [.isDirectoryKey]),
                    values.isDirectory == true,
                    let id = UUID(uuidString: child.lastPathComponent)
                else { continue }
                ids.insert(id)
            }
        }
        return ids
    }

    // MARK: Loose media

    private func collectLooseMedia(referencing referenced: Set<String>) -> [LibraryLooseMedia] {
        let mediaExtensions: Set<String> = ["mp4", "m4a", "mov"]
        var seenRoots = Set<String>()
        var items: [LibraryLooseMedia] = []

        for root in recordingRoots {
            let rootPath = root.root.standardizedFileURL.path
            guard seenRoots.insert(rootPath).inserted else { continue }
            guard
                let enumerator = fileManager.enumerator(
                    at: root.root,
                    includingPropertiesForKeys: [
                        .isRegularFileKey,
                        .fileSizeKey,
                        .contentModificationDateKey,
                    ],
                    options: [.skipsHiddenFiles]
                )
            else { continue }

            for case let file as URL in enumerator {
                guard mediaExtensions.contains(file.pathExtension.lowercased()) else { continue }
                guard !file.pathComponents.contains(ProductPaths.sessionsDirectoryName) else {
                    continue
                }
                let values = try? file.resourceValues(
                    forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
                )
                guard values?.isRegularFile == true else { continue }
                let standardized = file.standardizedFileURL
                guard !referenced.contains(standardized.path) else { continue }
                items.append(
                    LibraryLooseMedia(
                        url: standardized,
                        kind: standardized.pathExtension.lowercased() == "m4a" ? .audio : .video,
                        byteSize: Int64(values?.fileSize ?? 0),
                        modifiedAt: values?.contentModificationDate
                    ))
            }
        }

        return items.sorted { lhs, rhs in
            let left = lhs.modifiedAt ?? .distantPast
            let right = rhs.modifiedAt ?? .distantPast
            if left == right { return lhs.url.path < rhs.url.path }
            return left > right
        }
    }

    // MARK: Legacy folders

    private func existingLegacyPaths() -> [String] {
        var seen = Set<String>()
        var paths: [String] = []
        for candidate in legacySupportPaths {
            let standardized = candidate.standardizedFileURL
            guard standardized.path != supportPath.path else { continue }
            guard seen.insert(standardized.path).inserted else { continue }
            guard fileManager.fileExists(atPath: standardized.path) else { continue }
            let hasHistory = fileManager.fileExists(
                atPath: standardized.appendingPathComponent("History", isDirectory: true).path
            )
            let hasLibrary = fileManager.fileExists(
                atPath: standardized.appendingPathComponent("Library", isDirectory: true).path
            )
            guard hasHistory || hasLibrary else { continue }
            paths.append(standardized.path)
        }
        return paths.sorted()
    }

    /// Known Application Support folders used by earlier names of the app.
    ///
    /// Both the plain user folder and the sandbox container are checked; a
    /// folder only appears in the report when it still holds `History` or
    /// `Library` data. Isolated storage namespaces return no legacy candidates.
    ///
    /// - Parameter fileManager: File manager used to locate the home folder.
    /// - Returns: Candidate folders, including the canonical one so the caller
    ///   can verify that it is excluded from the legacy list.
    public static func defaultLegacySupportPaths(
        fileManager: FileManager = .default
    ) -> [URL] {
        defaultLegacySupportPaths(
            homeDirectory: fileManager.homeDirectoryForCurrentUser,
            isolationEnabled: ProductPaths.currentStorageNamespace.isIsolated
        )
    }

    static func defaultLegacySupportPaths(
        homeDirectory: URL,
        isolationEnabled: Bool
    ) -> [URL] {
        guard !isolationEnabled else { return [] }
        let applicationSupport =
            homeDirectory
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
        let containerSupport =
            homeDirectory
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Containers", isDirectory: true)
            .appendingPathComponent("com.snapglass.app", isDirectory: true)
            .appendingPathComponent("Data", isDirectory: true)
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)

        return ["SnapGlass", "NewShot"].flatMap { name in
            [
                applicationSupport.appendingPathComponent(name, isDirectory: true),
                containerSupport.appendingPathComponent(name, isDirectory: true),
            ]
        }
    }
}

// MARK: - Metadata rebuild

/// Result of a metadata rebuild request.
public enum LibraryMetadataRebuildOutcome: Sendable, Equatable {
    /// The metadata file was missing and an empty one was created.
    case created
    /// An empty or unreadable metadata file was backed up and replaced.
    case replacedEmpty(backupURL: URL)
    /// The metadata file already holds titles, favourites, tags or groups, so
    /// nothing was changed.
    case skippedExisting
}

/// Errors raised while rebuilding the recording metadata file.
public enum LibraryMetadataRebuildError: Error, Equatable {
    /// The new metadata file could not be written.
    case writeFailed(URL)
    /// An existing file could not be copied to its backup location.
    case backupFailed(URL)
}

/// Recreates the recording metadata file without touching recording media.
///
/// The metadata file only holds titles, favourites, tags, notes and manual
/// groups. Rebuilding it restores the library's ability to save those fields;
/// it never changes, moves or deletes a recording.
public struct LibraryMetadataRebuilder: Sendable {
    private let metadataURL: URL

    /// File manager used for reads, writes and backups.
    private var fileManager: FileManager { .default }

    /// Creates a rebuilder for a metadata file.
    ///
    /// - Parameter metadataURL: Location of `recording-library.json`; defaults
    ///   to the canonical library path.
    public init(metadataURL: URL = LibraryPaths.metadataFileURL) {
        self.metadataURL = metadataURL.standardizedFileURL
    }

    /// Creates the metadata file when it is missing, and repairs one that is
    /// empty or unreadable after copying it aside.
    ///
    /// A file that decodes with at least one session or group is left untouched.
    ///
    /// - Parameter now: Timestamp used in the backup file name.
    /// - Returns: What the rebuild did.
    /// - Throws: ``LibraryMetadataRebuildError`` when the backup or write fails.
    public func rebuildIfNeeded(now: Date = Date()) async throws -> LibraryMetadataRebuildOutcome {
        if fileManager.fileExists(atPath: metadataURL.path) {
            let data = try? Data(contentsOf: metadataURL)
            let decoded = data.flatMap { try? Self.decoder.decode(RecordingLibraryMetadata.self, from: $0) }
            if let decoded, !decoded.sessions.isEmpty || !decoded.groups.isEmpty {
                return .skippedExisting
            }

            let backupURL = backupDestination(now: now)
            do {
                try fileManager.copyItem(at: metadataURL, to: backupURL)
            } catch {
                throw LibraryMetadataRebuildError.backupFailed(metadataURL)
            }

            if decoded != nil {
                // The store owns the canonical encoding and atomic write. Its
                // initializer reads the still-empty file without moving it.
                let store = RecordingLibraryStore(
                    fileURL: metadataURL,
                    fileManager: fileManager
                )
                await store.saveNow()
            } else {
                // The store's loader would move an unreadable file aside; the
                // backup above already preserves it, so write the replacement
                // directly and leave the original in place.
                try writeEmptyMetadata()
            }
            guard fileManager.fileExists(atPath: metadataURL.path) else {
                throw LibraryMetadataRebuildError.writeFailed(metadataURL)
            }
            return .replacedEmpty(backupURL: backupURL)
        }

        let store = RecordingLibraryStore(fileURL: metadataURL, fileManager: fileManager)
        await store.saveNow()
        guard fileManager.fileExists(atPath: metadataURL.path) else {
            throw LibraryMetadataRebuildError.writeFailed(metadataURL)
        }
        return .created
    }

    private func writeEmptyMetadata() throws {
        do {
            try fileManager.createDirectory(
                at: metadataURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let data = try RecordingLibraryStore.encodedMetadata(.empty)
            try data.write(to: metadataURL, options: [.atomic])
        } catch {
            throw LibraryMetadataRebuildError.writeFailed(metadataURL)
        }
    }

    private func backupDestination(now: Date) -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: now)
        let directory = metadataURL.deletingLastPathComponent()
        let baseName = "\(metadataURL.lastPathComponent).bak-\(stamp)"

        var candidate = directory.appendingPathComponent(baseName)
        var suffix = 2
        while fileManager.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(baseName)-\(suffix)")
            suffix += 1
        }
        return candidate
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
