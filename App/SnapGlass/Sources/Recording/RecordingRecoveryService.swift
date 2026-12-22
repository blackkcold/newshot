import CaptureCore
import Foundation
import OSLog
import SharedKit

/// Finds, adopts, and discards interrupted recordings that still have media on disk.
///
/// Scanning is read-only and safe to run at launch. Adoption only happens when the
/// user asks for it, and it journals a reference to the existing media instead of
/// copying or re-encoding anything. Discarding moves the session folder to the
/// Trash so the action stays reversible until the Trash is emptied.
actor RecordingRecoveryService {
    /// Shared instance used by the app; tests create their own.
    static let shared = RecordingRecoveryService()

    /// Readable failures surfaced to the recordings window.
    enum ServiceError: Error, Equatable, Sendable {
        /// The session folder is gone or was replaced by another path.
        case sessionUnavailable
        /// The journal cannot be replayed (hash chain or schema).
        case journalUnreadable
        /// The session has no media this build can reference in place.
        case noUsableMedia
        /// The requested segment index is already published or publishing.
        case segmentConflict
        /// Moving the folder to the Trash failed.
        case discardFailed
    }

    private let logger = Logger(subsystem: "com.snapglass", category: "recording.recovery")
    // Adoption suspends while reading media. Don't let a second window move
    // the folder or open a second writable ledger during those suspension points.
    private var recoveringDirectories: Set<URL> = []

    /// Scans every configured root and merges duplicate session IDs.
    ///
    /// - Parameter roots: Roots to scan; defaults to the app's current recording folders.
    /// - Returns: Recoverable sessions, newest first.
    @discardableResult
    func scan(roots: [RecordingExportRoot]? = nil) async -> [RecoverableRecording] {
        let roots = roots ?? RecordingExportRoots.current(in: .standard)
        var byID: [UUID: RecoverableRecording] = [:]
        for root in roots where isDirectory(root.root) {
            // The catalog builds its own file manager, so no non-Sendable value
            // crosses the actor boundary here.
            let found = await RecordingRecoveryCatalog.scan(recordingRoot: root.root)
            for recording in found {
                if let existing = byID[recording.id], existing.createdAt >= recording.createdAt { continue }
                byID[recording.id] = recording
            }
        }
        let merged: [RecoverableRecording] = byID.values
            .sorted { lhs, rhs in
                if lhs.createdAt == rhs.createdAt {
                    return lhs.id.uuidString < rhs.id.uuidString
                }
                return lhs.createdAt > rhs.createdAt
            }
        logger.notice("recovery scan found \(merged.count, privacy: .public) recoverable session(s)")
        return merged
    }

    /// Adopts one interrupted session into the index of its own root.
    ///
    /// The original media stays in place. A retry reuses any segments already journaled.
    ///
    /// - Parameter recording: Session chosen by the user.
    /// - Returns: The session record the list will now show.
    /// - Throws: ``ServiceError/sessionUnavailable`` when the session folder is
    ///   gone, and the mapped adoption failure (``ServiceError/journalUnreadable``,
    ///   ``ServiceError/noUsableMedia``, or ``ServiceError/segmentConflict``) when
    ///   the journal cannot be replayed or its media cannot be referenced.
    func recover(_ recording: RecoverableRecording) async throws -> RecordingSessionRecord {
        try await recoverWithOutcome(recording).record
    }

    /// Adopts every readable committed range and reports whether work remains.
    ///
    /// A partial result keeps the original session folder and the unprocessed
    /// media discoverable; the caller keeps the recoverable row so the user can
    /// retry instead of being told the whole recording was recovered.
    ///
    /// - Parameter recording: Session chosen by the user.
    /// - Returns: The projected record, newly recovered segment count, and remaining media.
    /// - Throws: The same mapped failures as ``recover(_:)``.
    @discardableResult
    func recoverWithOutcome(_ recording: RecoverableRecording) async throws -> RecordingRecoveryOutcome {
        guard let directory = RecordingRecoveryCatalog.verifiedSessionDirectory(for: recording),
            recoveringDirectories.insert(directory).inserted
        else { throw ServiceError.sessionUnavailable }
        defer { recoveringDirectories.remove(directory) }
        let root = RecordingExportRoot(
            kind: recording.kind == .audio ? .audio : .screen,
            root: directory.deletingLastPathComponent().deletingLastPathComponent()
        )
        do {
            let outcome = try await RecordingRecoveryAdoption.adoptWithOutcome(
                recording,
                recordingRoot: root.root,
                indexURL: root.indexURL
            )
            logger.notice("recovery adopted session \(recording.id.uuidString, privacy: .public)")
            logger.notice("recovery outcome segments=\(outcome.recoveredSegmentCount, privacy: .public)")
            logger.notice("recovery outcome remaining=\(outcome.hasUnprocessedMedia, privacy: .public)")
            return outcome
        } catch let error as RecordingRecoveryAdoptionError {
            logger.error("recovery adopt failed: \(String(describing: error), privacy: .public)")
            throw Self.map(error)
        } catch {
            logger.error("recovery adopt failed unexpectedly: \(String(describing: error), privacy: .public)")
            throw ServiceError.journalUnreadable
        }
    }

    /// Moves one interrupted session folder to the Trash.
    ///
    /// Nothing is deleted permanently and no other session is touched.
    ///
    /// - Parameter recording: Session chosen by the user.
    /// - Throws: ``ServiceError/sessionUnavailable`` when the session folder is
    ///   gone, and ``ServiceError/discardFailed`` when the folder cannot be moved
    ///   to the Trash.
    func discard(_ recording: RecoverableRecording) async throws {
        guard let directory = RecordingRecoveryCatalog.verifiedSessionDirectory(for: recording, forDiscard: true),
            !recoveringDirectories.contains(directory)
        else { throw ServiceError.sessionUnavailable }
        do {
            try FileManager.default.trashItem(at: directory, resultingItemURL: nil)
        } catch {
            logger.error("recovery discard failed: \(String(describing: error), privacy: .public)")
            throw ServiceError.discardFailed
        }
        logger.notice("recovery moved session \(recording.id.uuidString, privacy: .public) to the Trash")
    }

    private func isDirectory(_ url: URL) -> Bool {
        var isDirectory = ObjCBool(false)
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }

    private static func map(_ error: RecordingRecoveryAdoptionError) -> ServiceError {
        switch error {
        case .sessionUnavailable: .sessionUnavailable
        case .journalUnreadable: .journalUnreadable
        case .noUsableMedia: .noUsableMedia
        case .segmentConflict: .segmentConflict
        }
    }
}
