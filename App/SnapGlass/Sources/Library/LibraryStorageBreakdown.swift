import CaptureCore
import Foundation
import HistoryCore
import LibraryCore
import SharedKit

/// What the library occupies on disk, split the way a user thinks about it.
///
/// Read-only by construction: measuring never deletes, never decrypts and never
/// builds a second writable library store. Recording bytes are measured from the
/// files themselves, so a corrupt metadata file cannot make the total lie.
struct LibraryStorageBreakdown: Equatable, Sendable {
    /// Encrypted entries, originals and their thumbnails.
    var screenshotsBytes: UInt64 = 0
    /// Saved screenshot entries.
    var screenshotCount: Int = 0
    /// Recording audio files.
    var audioBytes: UInt64 = 0
    /// Recording video files.
    var videoBytes: UInt64 = 0
    /// Media files found across recording roots.
    var mediaFileCount: Int = 0
    /// The encrypted colour-history file.
    var colorBytes: UInt64 = 0
    /// Colours stored in that file.
    var colorCount: Int = 0
    /// Screenshots waiting in the app's own trash.
    var trashBytes: UInt64 = 0
    /// Trash entries still recoverable.
    var trashCount: Int = 0
    /// Rebuildable recording thumbnails.
    var cacheBytes: UInt64 = 0
    /// Recording library metadata.
    var metadataBytes: UInt64 = 0
    /// True when a folder or root could not be read; totals are then a lower bound.
    var isPartial: Bool = false
    /// When the figures were read.
    var scannedAt: Date = .distantPast

    /// Sum of every category shown to the user, each file counted once.
    var totalBytes: UInt64 {
        screenshotsBytes + audioBytes + videoBytes + colorBytes + trashBytes + cacheBytes + metadataBytes
    }

    /// Nothing has ever been saved.
    var isEmpty: Bool {
        screenshotCount == 0 && mediaFileCount == 0 && colorCount == 0 && trashCount == 0
    }
}

/// Measures the library without opening its mutable store.
enum LibraryStorageScanner {
    /// Extensions attributed to audio in a recording root.
    private static let audioExtensions: Set<String> = ["caf", "m4a", "wav", "aiff", "flac", "mp3"]
    /// Everything else the recorder writes is treated as video.
    private static let videoExtensions: Set<String> = ["mp4", "mov", "m4v"]

    /// Reads every category.
    ///
    /// - Parameters:
    ///   - history: Screenshot store, or `nil` when it failed to initialise.
    ///   - colors: Colour store, or `nil` when it failed to initialise.
    ///   - roots: Recording folders to scan.
    ///   - fileManager: File manager used for the scan.
    /// - Returns: A snapshot; unreadable folders set `isPartial` instead of zero.
    static func scan(
        history: HistoryActor?,
        colors: ColorHistoryStore?,
        roots: [RecordingExportRoot],
        fileManager: FileManager = .default
    ) async -> LibraryStorageBreakdown {
        var result = LibraryStorageBreakdown()
        result.scannedAt = Date()

        if let history {
            let usage = await history.storageUsage()
            result.screenshotsBytes = usage.screenshotsBytes
            result.screenshotCount = usage.entryCount
            result.trashBytes = usage.trashBytes
            result.trashCount = usage.trashCount
            result.isPartial = result.isPartial || usage.isPartial
        } else {
            // The store failed to open (missing key or permissions). The folders
            // may still hold data, so the total is a lower bound, not zero.
            result.isPartial = true
        }

        if let colors {
            let usage = await colors.storageUsage()
            result.colorBytes = usage.bytes
            result.colorCount = usage.count
        } else {
            result.isPartial = true
        }

        let support = URL.appSupportDirectory
        let cache = support.appendingPathComponent("Library/Thumbnails", isDirectory: true)
        let metadata = support.appendingPathComponent("Library/recording-library.json")
        let cacheMeasure = measureDirectory(cache, fileManager: fileManager)
        result.cacheBytes = cacheMeasure.bytes
        result.isPartial = result.isPartial || cacheMeasure.isPartial
        if let size = fileSize(metadata, fileManager: fileManager) {
            result.metadataBytes = size
        }

        var seen = Set<String>()
        for root in roots {
            let scan = scanRecordings(
                root.root,
                isCurrent: root.isCurrent,
                seen: &seen,
                fileManager: fileManager
            )
            result.audioBytes += scan.audioBytes
            result.videoBytes += scan.videoBytes
            result.mediaFileCount += scan.fileCount
            result.isPartial = result.isPartial || scan.isPartial
        }

        return result
    }

    // MARK: - Recording roots

    private struct RecordingScan {
        var audioBytes: UInt64 = 0
        var videoBytes: UInt64 = 0
        var fileCount = 0
        var isPartial = false
    }

    private static func scanRecordings(
        _ root: URL,
        isCurrent: Bool,
        seen: inout Set<String>,
        fileManager: FileManager
    ) -> RecordingScan {
        var scan = RecordingScan()
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: root.path, isDirectory: &isDirectory) else {
            // A configured root that is not mounted must read as "unknown", not
            // as zero. The untouched default folder and a folder the user stopped
            // using are simply empty.
            if isCurrent, !isDefaultRecordingsRoot(root) {
                scan.isPartial = true
            }
            return scan
        }
        guard isDirectory.boolValue else {
            scan.isPartial = true
            return scan
        }

        // The index is the library's own list of published products, including
        // directory-form screen recordings. Measuring it counts exactly what the
        // user sees in the library, without the raw segments of unfinished
        // sessions and without unrelated files the user keeps in the folder.
        if scanIndexedRecordings(root, seen: &seen, fileManager: fileManager, scan: &scan) {
            return scan
        }

        // A missing or unreadable index falls back to the product names NewShot
        // writes. Only its own stems are considered.
        scanProductNamedChildren(root, seen: &seen, fileManager: fileManager, scan: &scan)
        return scan
    }

    /// Sums the files the recording index points at.
    ///
    /// - Returns: `true` when the index was read and decoded.
    private static func scanIndexedRecordings(
        _ root: URL,
        seen: inout Set<String>,
        fileManager: FileManager,
        scan: inout RecordingScan
    ) -> Bool {
        let indexURL =
            root
            .appendingPathComponent(ProductPaths.sessionsDirectoryName, isDirectory: true)
            .appendingPathComponent("recording-index.json")

        guard let data = try? Data(contentsOf: indexURL),
            let index = try? JSONDecoder().decode(RecordingIndexRecord.self, from: data)
        else {
            return false
        }

        for entry in index.entries {
            for segment in entry.record.segments {
                for relative in segment.files.values {
                    let file = root.appendingPathComponent(relative)
                    addMedia(file, seen: &seen, scan: &scan)
                }
                if let videoURL = segment.videoURL {
                    addMedia(videoURL, seen: &seen, scan: &scan)
                }
                if let materialURL = segment.materialURL {
                    addMedia(materialURL, seen: &seen, scan: &scan)
                }
            }
        }
        return true
    }

    /// Measures root children whose names NewShot generates.
    ///
    /// Directory-form products are enumerated so a screen recording that is a
    /// package (video plus audio tracks) still counts as one item.
    private static func scanProductNamedChildren(
        _ root: URL,
        seen: inout Set<String>,
        fileManager: FileManager,
        scan: inout RecordingScan
    ) {
        var enumerationFailed = false
        guard
            let children = try? fileManager.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            )
        else {
            scan.isPartial = true
            return
        }

        for child in children {
            let name = child.lastPathComponent
            let isProduct =
                name.hasPrefix("Recording-") || name.hasPrefix(ProductPaths.recordingFilePrefix)
            guard isProduct else { continue }

            if let values = try? child.resourceValues(forKeys: [.isDirectoryKey]),
                values.isDirectory == true
            {
                guard
                    let enumerator = fileManager.enumerator(
                        at: child,
                        includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                        options: [],
                        errorHandler: { _, _ in
                            enumerationFailed = true
                            return true
                        }
                    )
                else {
                    scan.isPartial = true
                    continue
                }
                for case let file as URL in enumerator {
                    addMedia(file, seen: &seen, scan: &scan)
                }
            } else {
                addMedia(child, seen: &seen, scan: &scan)
            }
        }

        if enumerationFailed {
            scan.isPartial = true
        }
    }

    private static func addMedia(_ file: URL, seen: inout Set<String>, scan: inout RecordingScan) {
        let path = file.standardizedFileURL.path
        guard seen.insert(path).inserted else { return }

        guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
            values.isRegularFile == true
        else { return }

        let ext = file.pathExtension.lowercased()
        guard audioExtensions.contains(ext) || videoExtensions.contains(ext) else { return }

        let bytes = UInt64(values.fileSize ?? 0)
        if audioExtensions.contains(ext) {
            scan.audioBytes += bytes
        } else {
            scan.videoBytes += bytes
        }
        scan.fileCount += 1
    }

    private static func isDefaultRecordingsRoot(_ url: URL) -> Bool {
        let fallback =
            FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Movies", isDirectory: true)
            .appendingPathComponent(ProductPaths.recordingsDirectoryName, isDirectory: true)
            .appendingPathComponent("Recordings", isDirectory: true)
        return url.standardizedFileURL.path == fallback.standardizedFileURL.path
    }

    // MARK: - Helpers

    private static func measureDirectory(
        _ url: URL,
        fileManager: FileManager
    ) -> (bytes: UInt64, isPartial: Bool) {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            return (0, false)
        }
        guard isDirectory.boolValue else { return (0, true) }

        var enumerationFailed = false
        guard
            let enumerator = fileManager.enumerator(
                at: url,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                options: [.skipsHiddenFiles],
                errorHandler: { _, _ in
                    enumerationFailed = true
                    return true
                }
            )
        else {
            return (0, true)
        }

        var bytes: UInt64 = 0
        for case let file as URL in enumerator {
            guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                values.isRegularFile == true
            else { continue }
            bytes += UInt64(values.fileSize ?? 0)
        }
        return (bytes, enumerationFailed)
    }

    private static func fileSize(_ url: URL, fileManager: FileManager) -> UInt64? {
        guard let attributes = try? fileManager.attributesOfItem(atPath: url.path),
            let size = attributes[.size] as? NSNumber
        else {
            return nil
        }
        return size.uint64Value
    }
}
