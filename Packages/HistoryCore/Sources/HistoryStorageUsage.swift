import Foundation

/// Bytes and counts for every folder the screenshot history owns.
///
/// Settings reports storage the user can act on, so the numbers are grouped the
/// way the folders are: saved screenshots (entries plus originals plus their
/// thumbnails), the recoverable trash, and the rebuildable colour file. Temporary
/// data is counted separately — it is transient, and folding it into "screenshots"
/// would make the number jump between openings.
public struct HistoryStorageUsage: Sendable, Equatable {
    /// Saved entries on disk.
    public let entryCount: Int
    /// Encrypted entry files.
    public let entryBytes: UInt64
    /// Encrypted original images.
    public let imageBytes: UInt64
    /// Unencrypted thumbnails, cheap to rebuild.
    public let thumbnailBytes: UInt64
    /// Screenshots waiting in the app's own trash.
    public let trashBytes: UInt64
    /// Trash entries still recoverable.
    public let trashCount: Int
    /// Work-in-progress files from an interrupted write.
    public let temporaryBytes: UInt64
    /// The single encrypted colour-history file.
    public let colorBytes: UInt64
    /// True when at least one folder could not be read.
    public let isPartial: Bool

    /// Everything the user would lose by clearing the screenshot history.
    public var screenshotsBytes: UInt64 { entryBytes + imageBytes + thumbnailBytes }
    /// Screenshots plus their trash and thumbnails, the "screenshot library" total.
    public var screenshotsTotalBytes: UInt64 { screenshotsBytes + trashBytes }

    /// Creates a usage snapshot.
    public init(
        entryCount: Int,
        entryBytes: UInt64,
        imageBytes: UInt64,
        thumbnailBytes: UInt64,
        trashBytes: UInt64,
        trashCount: Int,
        temporaryBytes: UInt64,
        colorBytes: UInt64,
        isPartial: Bool
    ) {
        self.entryCount = entryCount
        self.entryBytes = entryBytes
        self.imageBytes = imageBytes
        self.thumbnailBytes = thumbnailBytes
        self.trashBytes = trashBytes
        self.trashCount = trashCount
        self.temporaryBytes = temporaryBytes
        self.colorBytes = colorBytes
        self.isPartial = isPartial
    }
}

extension HistoryActor {
    /// Measures the history folders without decrypting a single entry.
    ///
    /// Directory sizes are what the user can reclaim, and reading them keeps
    /// Settings honest even when the encryption key is unavailable. A folder that
    /// cannot be listed is reported as `isPartial` instead of silently reading 0.
    ///
    /// - Returns: A snapshot of the history storage.
    public func storageUsage() -> HistoryStorageUsage {
        let entries = Self.measure(entriesDir)
        let images = Self.measure(imagesDir)
        let thumbs = Self.measure(thumbsDir)
        let trash = Self.measure(trashDirectory)
        let temp = Self.measure(tempDir)
        let trashCount = Self.countSubdirectories(trashDirectory)

        return HistoryStorageUsage(
            entryCount: entries.fileCount,
            entryBytes: entries.bytes,
            imageBytes: images.bytes,
            thumbnailBytes: thumbs.bytes,
            trashBytes: trash.bytes,
            trashCount: trashCount,
            temporaryBytes: temp.bytes,
            colorBytes: 0,
            isPartial: entries.isPartial || images.isPartial || thumbs.isPartial || trash.isPartial
                || temp.isPartial
        )
    }

    /// Sizes a folder without following package or symlink tricks.
    ///
    /// - Parameter url: Folder to measure.
    /// - Returns: Total bytes, file count and whether the listing failed.
    static func measure(_ url: URL) -> FolderMeasurement {
        let manager = FileManager.default

        // A folder that has never been created is empty, not unreadable. A
        // folder that exists but cannot be listed is reported as partial.
        var isDirectory: ObjCBool = false
        guard manager.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            return FolderMeasurement(bytes: 0, fileCount: 0, isPartial: false)
        }
        guard isDirectory.boolValue else {
            return FolderMeasurement(bytes: 0, fileCount: 0, isPartial: true)
        }

        var enumerationFailed = false
        guard
            let enumerator = manager.enumerator(
                at: url,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                options: [.skipsHiddenFiles],
                errorHandler: { _, _ in
                    enumerationFailed = true
                    return true
                }
            )
        else {
            return FolderMeasurement(bytes: 0, fileCount: 0, isPartial: true)
        }

        var bytes: UInt64 = 0
        var count = 0
        for case let file as URL in enumerator {
            guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                values.isRegularFile == true
            else { continue }
            bytes += UInt64(values.fileSize ?? 0)
            count += 1
        }
        return FolderMeasurement(bytes: bytes, fileCount: count, isPartial: enumerationFailed)
    }

    /// Counts immediate subdirectories, one per item rather than one per file.
    ///
    /// The trash stores `entry.enc`, the media file and a marker inside one folder
    /// per deleted screenshot; counting files would report three items for one.
    ///
    /// - Parameter url: Folder whose direct children are counted.
    /// - Returns: The number of subdirectories, or zero when unreadable.
    static func countSubdirectories(_ url: URL) -> Int {
        guard
            let names = try? FileManager.default.contentsOfDirectory(atPath: url.path)
        else { return 0 }
        var isDirectory: ObjCBool = false
        return names.reduce(into: 0) { count, name in
            let child = url.appendingPathComponent(name, isDirectory: true)
            guard FileManager.default.fileExists(atPath: child.path, isDirectory: &isDirectory),
                isDirectory.boolValue
            else { return }
            count += 1
        }
    }
}

/// One folder's measurement; a struct rather than a tuple so every call site
/// names what it reads.
struct FolderMeasurement: Sendable {
    let bytes: UInt64
    let fileCount: Int
    let isPartial: Bool
}

extension ColorHistoryStore {
    /// Size of the colour-history file, read without decrypting it.
    ///
    /// - Returns: Bytes on disk and the number of stored colours.
    public func storageUsage() -> (bytes: UInt64, count: Int) {
        let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path)
        let size = (attributes?[.size] as? NSNumber)?.uint64Value ?? 0
        return (size, count())
    }
}
