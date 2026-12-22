import AVFoundation
import Foundation
import SharedKit

/// Why an interrupted recording could not be adopted into the index.
public enum RecordingRecoveryAdoptionError: Error, Equatable, Sendable {
    /// The session directory (or its journal) is no longer readable.
    case sessionUnavailable
    /// The journal rejects its hash chain or cannot be replayed.
    case journalUnreadable
    /// The session has no media this build can reference in place.
    case noUsableMedia
    /// Another segment already owns a requested recovery segment index.
    case segmentConflict
}

/// The result of adopting every readable committed range of one session.
public struct RecordingRecoveryOutcome: Sendable, Hashable {
    /// The session record as the ledger projects it after adoption.
    public let record: RecordingSessionRecord
    /// Number of newly adopted segments appended by this call; zero on a repeat.
    public let recoveredSegmentCount: Int
    /// Whether committed or adopted leftovers still need attention or another retry.
    public let hasUnprocessedMedia: Bool
    /// Media files that remain unprocessed or unrecovered after this call.
    public let unprocessedMediaURLs: [URL]

    /// Creates a recovery outcome.
    ///
    /// - Parameters:
    ///   - record: Projected session record after adoption.
    ///   - recoveredSegmentCount: Newly adopted segments in this call.
    ///   - hasUnprocessedMedia: Whether work remains for a later retry or review.
    ///   - unprocessedMediaURLs: Remaining media URLs, in ledger order.
    public init(
        record: RecordingSessionRecord,
        recoveredSegmentCount: Int,
        hasUnprocessedMedia: Bool,
        unprocessedMediaURLs: [URL]
    ) {
        self.record = record
        self.recoveredSegmentCount = recoveredSegmentCount
        self.hasUnprocessedMedia = hasUnprocessedMedia
        self.unprocessedMediaURLs = unprocessedMediaURLs
    }
}

/// Turns an interrupted session into ordinary index entries without touching media.
///
/// Adoption only journals metadata: it references the files the recorder already
/// wrote, so no byte is copied or re-encoded and the original folder stays the
/// single source of truth. Each readable durable checkpoint becomes an ordered
/// published segment in place; published segments keep their index and raw media
/// is never moved or rewritten.
public enum RecordingRecoveryAdoption {
    /// File extensions treated as audio material.
    private static let audioExtensions: Set<String> = ["caf", "wav", "aif", "aiff", "m4a"]
    /// File extensions treated as video material.
    private static let videoExtensions: Set<String> = ["mp4", "mov"]
    /// Session sample rate used by every recording path.
    private static let sessionSampleRate: Int64 = 48_000

    /// Adopts one recoverable recording into the index of its own root.
    ///
    /// - Parameters:
    ///   - recording: Catalog entry to adopt.
    ///   - recordingRoot: Root that contains the session's `.SnapGlassSessions`.
    ///   - indexURL: Index cache for that root; the journal stays authoritative.
    ///   - fileManager: File manager used for reads and journal writes.
    /// - Returns: The session record as the index now reports it.
    /// - Throws: ``RecordingRecoveryAdoptionError`` when the session cannot be adopted.
    public static func adopt(
        _ recording: RecoverableRecording,
        recordingRoot: URL,
        indexURL: URL,
        fileManager: FileManager = .default
    ) async throws -> RecordingSessionRecord {
        try await adoptWithOutcome(
            recording, recordingRoot: recordingRoot, indexURL: indexURL, fileManager: fileManager
        ).record
    }

    /// Adopts every readable committed range and reports whether anything remains.
    ///
    /// Existing published segments keep their index. Each readable committed
    /// checkpoint after them becomes its own ordered published segment referencing
    /// its original video and audio files in place. Unreadable or missing committed
    /// media is never referenced as complete; it stays in the returned remaining
    /// URLs and in the catalog so the caller can retry instead of reporting success.
    ///
    /// - Parameters:
    ///   - recording: Catalog entry to adopt.
    ///   - recordingRoot: Root that contains the session's `.SnapGlassSessions`.
    ///   - indexURL: Index cache for that root; the journal stays authoritative.
    ///   - fileManager: File manager used for reads and journal writes.
    /// - Returns: The projected record plus counts and remaining media URLs.
    /// - Throws: ``RecordingRecoveryAdoptionError`` when the session cannot be adopted.
    @discardableResult
    // swiftlint:disable:next function_body_length
    public static func adoptWithOutcome(
        _ recording: RecoverableRecording,
        recordingRoot: URL,
        indexURL: URL,
        fileManager: FileManager = .default
    ) async throws -> RecordingRecoveryOutcome {
        let root: URL
        do {
            root = try RecordingLedgerFileSystem.canonicalDirectory(recordingRoot, create: false)
        } catch {
            throw RecordingRecoveryAdoptionError.sessionUnavailable
        }

        let sessionRoot =
            root
            .appendingPathComponent(ProductPaths.sessionsDirectoryName, isDirectory: true)
            .appendingPathComponent(recording.id.uuidString.lowercased(), isDirectory: true)
        guard RecordingLedgerFileSystem.isDirectory(sessionRoot),
            (try? RecordingLedgerFileSystem.validateNoSymlink(sessionRoot)) != nil,
            RecordingRecoveryCatalog.verifiedSessionDirectory(for: recording)?.path == sessionRoot.path
        else {
            throw RecordingRecoveryAdoptionError.sessionUnavailable
        }

        let ledger: RecordingSessionLedger
        do {
            ledger = try RecordingSessionLedger(
                sessionRoot: sessionRoot,
                indexURL: indexURL,
                sessionID: recording.id,
                fileManager: RecordingSendableFileManager(fileManager),
                now: { Date() },
                readOnly: false
            )
        } catch RecordingSessionLedgerError.journalCorrupt {
            throw RecordingRecoveryAdoptionError.journalUnreadable
        } catch {
            throw RecordingRecoveryAdoptionError.sessionUnavailable
        }

        let existingSnapshot = try? await ledger.snapshot()
        if existingSnapshot == nil {
            // No `register` line survived: adopt the media and register the kind
            // the catalog resolved, which is what a normal session would have done.
            do {
                try await ledger.register(
                    RecordingSessionRecord(
                        id: recording.id,
                        kind: recording.kind == .audio ? .audio : .screen,
                        layout: recording.kind == .audio ? .mixed : .separateTracks,
                        startedAt: recording.createdAt,
                        segments: []
                    ))
            } catch {
                throw RecordingRecoveryAdoptionError.journalUnreadable
            }
        }
        let beforeSegmentCount = (try? await ledger.snapshot())?.segments.count ?? 0
        let recoverySnapshot = await ledger.recoverySnapshot()
        let plan = await RecordingRecoveryPlanner.makePlan(
            snapshot: recoverySnapshot, sessionRoot: sessionRoot
        )
        if plan.hasCommittedCheckpointRecords {
            return try await adoptCommittedPlan(
                plan,
                ledger: ledger,
                sessionRoot: sessionRoot
            )
        }

        let legacyPlan = try materialPlan(
            recording: recording, sessionRoot: sessionRoot, fileManager: fileManager
        )
        let segment = PublishedSegment(
            id: UUID(),
            index: 0,
            files: legacyPlan.files,
            startSample: 0,
            sampleCount: legacyPlan.sampleCount,
            trackMap: Dictionary(uniqueKeysWithValues: legacyPlan.files.keys.map { ($0, 0) }),
            missingRanges: [],
            state: .published,
            videoURL: legacyPlan.videoURL,
            videoTrackIndex: legacyPlan.videoURL == nil ? nil : 0,
            materialURL: legacyPlan.materialURL
        )
        do {
            _ = try await ledger.adoptPublishedSegment(segment)
            let record = try await ledger.snapshot()
            return RecordingRecoveryOutcome(
                record: record,
                recoveredSegmentCount: max(0, record.segments.count - beforeSegmentCount),
                hasUnprocessedMedia: false,
                unprocessedMediaURLs: []
            )
        } catch RecordingSessionLedgerError.idempotencyConflict {
            throw RecordingRecoveryAdoptionError.segmentConflict
        } catch {
            throw RecordingRecoveryAdoptionError.journalUnreadable
        }
    }

    private static func adoptCommittedPlan(
        _ plan: RecoveryPlan,
        ledger: RecordingSessionLedger,
        sessionRoot: URL
    ) async throws -> RecordingRecoveryOutcome {
        var recoveredCount = 0
        var sawConflict = false
        for unit in plan.recoverableUnits {
            guard
                let index = await ledger.nextRecoverySegmentIndex(
                    preferring: unit.assignedIndex,
                    reserved: plan.reservedIndexes
                )
            else {
                throw RecordingRecoveryAdoptionError.segmentConflict
            }
            let segment = PublishedSegment(
                id: UUID(),
                index: index,
                files: unit.files,
                startSample: 0,
                sampleCount: unit.sampleCount,
                trackMap: Dictionary(uniqueKeysWithValues: unit.files.keys.map { ($0, 0) }),
                missingRanges: [],
                state: .published,
                videoURL: unit.videoURL,
                videoTrackIndex: unit.videoURL == nil ? nil : 0,
                materialURL: unit.materialURL
            )
            do {
                _ = try await ledger.adoptPublishedSegment(segment)
                recoveredCount += 1
            } catch RecordingSessionLedgerError.idempotencyConflict {
                sawConflict = true
                continue
            } catch RecordingSessionLedgerError.invalidPublication,
                RecordingSessionLedgerError.invalidCheckpoint
            {
                continue
            } catch {
                throw RecordingRecoveryAdoptionError.journalUnreadable
            }
        }

        let record: RecordingSessionRecord
        do {
            record = try await ledger.snapshot()
        } catch {
            throw RecordingRecoveryAdoptionError.journalUnreadable
        }
        if recoveredCount == 0 {
            if plan.recoverableUnits.isEmpty, plan.unprocessedMediaURLs.isEmpty {
                return RecordingRecoveryOutcome(
                    record: record,
                    recoveredSegmentCount: 0,
                    hasUnprocessedMedia: false,
                    unprocessedMediaURLs: []
                )
            }
            let hasUsableSegment = record.segments.contains {
                $0.state == .published || $0.state == .missing
            }
            if !hasUsableSegment {
                if sawConflict { throw RecordingRecoveryAdoptionError.segmentConflict }
                throw RecordingRecoveryAdoptionError.noUsableMedia
            }
        }
        let remaining = await remainingPlan(ledger: ledger, sessionRoot: sessionRoot)
        let hasUnprocessed = remaining.hasRemainingWork || (!plan.recoverableUnits.isEmpty && recoveredCount == 0)
        return RecordingRecoveryOutcome(
            record: record,
            recoveredSegmentCount: recoveredCount,
            hasUnprocessedMedia: hasUnprocessed,
            unprocessedMediaURLs: remaining.remainingMediaURLs
        )
    }

    private static func remainingPlan(
        ledger: RecordingSessionLedger,
        sessionRoot: URL
    ) async -> RecoveryPlan {
        let snapshot = await ledger.recoverySnapshot()
        return await RecordingRecoveryPlanner.makePlan(
            snapshot: snapshot, sessionRoot: sessionRoot
        )
    }

    // MARK: Material mapping

    private struct MaterialPlan {
        let files: [String: String]
        let sampleCount: Int64
        let materialURL: URL?
        let videoURL: URL?
    }

    private static func materialPlan(
        recording: RecoverableRecording,
        sessionRoot: URL,
        fileManager: FileManager
    ) throws -> MaterialPlan {
        var files: [String: String] = [:]
        var framesByRole: [String: Int64] = [:]
        var materialURL: URL?
        var videoURL: URL?

        for material in recording.materials {
            guard let relative = try? RecordingLedgerFileSystem.validateChild(material, under: sessionRoot),
                RecordingLedgerFileSystem.isRegularFile(material)
            else { continue }
            let ext = material.pathExtension.lowercased()
            if videoExtensions.contains(ext) {
                if videoURL == nil { videoURL = material }
                continue
            }
            guard audioExtensions.contains(ext) else { continue }
            let role = role(forFileName: material.lastPathComponent) ?? .mixed
            let name = roleName(role)
            guard let frames = audioFrameCount(of: material), frames > 0 else { continue }
            // Register-only legacy fallback: sessions with durable checkpoint
            // records are handled by RecordingRecoveryPlanner instead.
            if let existingFrames = framesByRole[name], existingFrames >= frames { continue }
            files[name] = relative
            framesByRole[name] = frames
            if materialURL == nil { materialURL = material }
        }

        if files.isEmpty, let videoURL,
            let relative =
                try? RecordingLedgerFileSystem
                .validateChild(videoURL, under: sessionRoot)
        {
            // A screen session whose only media is the video container mirrors a
            // normal screen publication: the video file is both video and audio.
            files["mixed"] = relative
            materialURL = videoURL
        }
        guard !files.isEmpty else { throw RecordingRecoveryAdoptionError.noUsableMedia }

        // Every track of one segment must be readable for the same range, so the
        // adopted span is the shortest chosen file.
        var sampleCount = framesByRole.values.min() ?? 0
        if sampleCount == 0, let videoURL {
            sampleCount = max(1, Int64((videoDuration(of: videoURL) * Double(sessionSampleRate)).rounded(.down)))
        }
        guard sampleCount > 0 else { throw RecordingRecoveryAdoptionError.noUsableMedia }
        return MaterialPlan(
            files: files,
            sampleCount: sampleCount,
            materialURL: materialURL ?? videoURL,
            videoURL: videoURL
        )
    }

    private static func role(forFileName name: String) -> RecordingTrackRole? {
        let token = name.split(separator: "-", maxSplits: 1).first.map(String.init)?.lowercased()
        switch token {
        case "mixed": return .mixed
        case "system": return .system
        case "mic", "microphone": return .microphone
        default: return nil
        }
    }

    private static func roleName(_ role: RecordingTrackRole) -> String {
        switch role {
        case .mixed: "mixed"
        case .system: "system"
        case .microphone: "microphone"
        }
    }

    /// Exact frame count of a PCM container, or `nil` when it cannot be decoded.
    private static func audioFrameCount(of url: URL) -> Int64? {
        guard let file = try? AVAudioFile(forReading: url), file.length > 0 else { return nil }
        return Int64(file.length)
    }

    private static func videoDuration(of url: URL) -> TimeInterval {
        let asset = AVURLAsset(url: url)
        guard let duration = try? asset.duration else { return 0 }
        let seconds = CMTimeGetSeconds(duration)
        return seconds.isFinite && seconds > 0 ? seconds : 0
    }
}
