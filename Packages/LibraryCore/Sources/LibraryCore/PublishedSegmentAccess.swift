import CaptureCore
import Foundation
import SharedKit

/// One segment whose verified media a caller wants to read.
///
/// A request names exactly what the caller will read: the audio roles and whether
/// the screen product's video track is needed. The access layer returns the same
/// set or nothing, so a caller can never mistake a partial result for the whole
/// segment.
public struct VerifiedSegmentRequest: Sendable, Hashable {
    /// Session that owns the segment.
    public let sessionID: UUID
    /// Segment to read.
    public let segmentID: UUID
    /// Journaled audio roles the caller needs, empty when the caller wants video only.
    public let audioRoles: [String]
    /// Whether the screen product's video track is needed.
    public let includesVideo: Bool

    /// Creates a request.
    ///
    /// - Parameters:
    ///   - sessionID: Session that owns the segment.
    ///   - segmentID: Segment to read.
    ///   - audioRoles: Journaled audio roles such as `mixed` or `microphone`.
    ///   - includesVideo: Whether the video track is required.
    public init(sessionID: UUID, segmentID: UUID, audioRoles: [String], includesVideo: Bool) {
        self.sessionID = sessionID
        self.segmentID = segmentID
        self.audioRoles = audioRoles
        self.includesVideo = includesVideo
    }
}

/// A verified audio track of one published segment.
public struct VerifiedAudioTrack: Sendable, Hashable {
    /// Journaled role name.
    public let role: String
    /// File that holds the track.
    public let url: URL
    /// Container track index confirmed against the real file.
    public let containerTrackIndex: Int
    /// Container track identifier.
    public let trackID: Int32
    /// Natural time scale of the track.
    public let timescale: Int32
    /// Container playback start in seconds; the media origin of the segment.
    public let mediaOriginSeconds: Double
    /// Track duration in seconds.
    public let mediaDurationSeconds: Double
    /// Whether the file content matched the journal's hash.
    public let isContentVerified: Bool
}

/// A verified video track of one published screen segment.
public struct VerifiedVideoTrack: Sendable, Hashable {
    /// File that holds the video.
    public let url: URL
    /// Container track index confirmed against the real file.
    public let containerTrackIndex: Int
    /// Container track identifier.
    public let trackID: Int32
    /// Natural time scale of the track.
    public let timescale: Int32
    /// Container playback start in seconds.
    public let mediaOriginSeconds: Double
    /// Track duration in seconds.
    public let mediaDurationSeconds: Double
    /// Whether the file content matched the journal's hash.
    public let isContentVerified: Bool
}

/// The verified media of one segment, valid only inside the access closure.
///
/// The URLs are intentionally not meant to be stored: their authority comes from
/// the lease that produced them, and the lease is released when the closure
/// returns, throws or is cancelled.
public struct VerifiedSegmentMedia: Sendable, Hashable {
    /// Session that owns the segment.
    public let sessionID: UUID
    /// Segment identity.
    public let segmentID: UUID
    /// Zero-based publication index.
    public let segmentIndex: Int
    /// First sample of the segment on the 48 kHz session grid.
    public let startSample: Int64
    /// Covered sample count.
    public let sampleCount: Int64
    /// Segment-global ranges the active tracks do not cover.
    public let missingRanges: [RecordingSampleRange]
    /// Verified audio tracks, in requested order.
    public let audioTracks: [VerifiedAudioTrack]
    /// Verified video track, when it was requested.
    public let video: VerifiedVideoTrack?
    /// Identity of the lease that authorizes these URLs.
    public let leaseID: UUID
    /// Time after which the lease must not be used.
    public let expiresAt: Date

    init(lease: EvidenceLease) {
        sessionID = lease.sessionID
        segmentID = lease.segmentID
        segmentIndex = lease.segmentIndex
        startSample = lease.startSample
        sampleCount = lease.sampleCount
        missingRanges = lease.missingRanges
        audioTracks = lease.audioTracks.map {
            VerifiedAudioTrack(
                role: $0.role,
                url: $0.url,
                containerTrackIndex: $0.containerTrackIndex,
                trackID: $0.trackID,
                timescale: $0.timescale,
                mediaOriginSeconds: $0.mediaOriginSeconds,
                mediaDurationSeconds: $0.mediaDurationSeconds,
                isContentVerified: $0.isContentVerified
            )
        }
        video = lease.videoTrack.map {
            VerifiedVideoTrack(
                url: $0.url,
                containerTrackIndex: $0.containerTrackIndex,
                trackID: $0.trackID,
                timescale: $0.timescale,
                mediaOriginSeconds: $0.mediaOriginSeconds,
                mediaDurationSeconds: $0.mediaDurationSeconds,
                isContentVerified: $0.isContentVerified
            )
        }
        leaseID = lease.id
        expiresAt = lease.expiresAt
    }

    /// Returns the verified audio track for a role.
    ///
    /// - Parameter role: Journaled role name.
    /// - Returns: The track, or `nil` when the segment has no such role.
    public func audioTrack(role: String) -> VerifiedAudioTrack? {
        audioTracks.first { $0.role == role }
    }

    func matches(_ request: VerifiedSegmentRequest) -> Bool {
        guard sessionID == request.sessionID, segmentID == request.segmentID else { return false }
        guard Set(audioTracks.map(\.role)) == Set(request.audioRoles) else { return false }
        return (video != nil) == request.includesVideo
    }
}

/// Failures the verified-segment access layer reports.
public enum PublishedSegmentAccessError: Error, Equatable, Sendable {
    /// No root on disk still holds the session.
    case offline
    /// Several roots claim the same session identity, so its media is ambiguous.
    case ambiguousRoot
    /// The journal does not publish the requested media as requested.
    case unexpectedMediaSet
    /// The session journal could not be opened.
    case ledgerUnavailable
    /// The evidence lease refused the segment; the payload says why.
    case evidence(EvidenceLeaseError)
}

/// The only supported way for the app layer to read published recording media.
///
/// Every read resolves one session against the root that actually holds it,
/// leases its segment through the capture ledger, and releases the lease when the
/// closure finishes. No URL is handed out that outlives its lease, and a failure
/// on one segment never leaves another segment's lease held.
public struct PublishedSegmentAccess: Sendable {
    /// Reads one published segment inside a verified lease.
    ///
    /// - Parameters:
    ///   - request: Session, segment, roles and video need.
    ///   - roots: Candidate library roots; exactly one may hold the session.
    ///   - leaseDuration: Requested lease length in seconds.
    ///   - body: Work that runs while the lease is held.
    /// - Returns: Whatever `body` returns.
    /// - Throws: ``PublishedSegmentAccessError`` when the root or segment cannot be
    ///   verified, or when a leased file changed between issuance and use;
    ///   `CancellationError` when the task is cancelled; and rethrows any error
    ///   `body` throws after releasing the lease.
    public static func withVerifiedSegment<T: Sendable>(
        _ request: VerifiedSegmentRequest,
        roots: [LibraryRoot],
        leaseDuration: TimeInterval = 120,
        _ body: @Sendable (VerifiedSegmentMedia) async throws -> T
    ) async throws -> T {
        try Task.checkCancellation()
        let root = try resolveRoot(sessionID: request.sessionID, roots: roots)
        let ledger = try await ledger(for: request.sessionID, root: root)
        let lease: EvidenceLease
        do {
            lease = try await ledger.leaseEvidence(
                forSession: request.sessionID,
                segmentID: request.segmentID,
                audioRoles: request.audioRoles,
                includeVideo: request.includesVideo,
                duration: leaseDuration
            )
        } catch {
            throw mapLeaseFailure(error)
        }
        // Checks the lease before the body can read it, and releases it on failure.
        let media = try await verifiedMedia(for: request, lease: lease, ledger: ledger)
        do {
            let value = try await body(media)
            await ledger.releaseEvidenceLease(media.leaseID)
            return value
        } catch {
            await ledger.releaseEvidenceLease(media.leaseID)
            throw error
        }
    }

    /// Checks a freshly issued lease against the request and against the files on disk.
    ///
    /// The lease is released on every failure, so a rejected read cannot keep media
    /// alive; the caller owns the lease only once this returns.
    ///
    /// - Parameters:
    ///   - request: What the caller asked to read.
    ///   - lease: Lease just issued for that request.
    ///   - ledger: Ledger that issued the lease.
    /// - Returns: The verified media, still covered by `lease`.
    /// - Throws: ``PublishedSegmentAccessError`` when the lease does not cover the
    ///   request, or when a leased file changed after the lease was issued.
    static func verifiedMedia(
        for request: VerifiedSegmentRequest,
        lease: EvidenceLease,
        ledger: RecordingSessionLedger
    ) async throws -> VerifiedSegmentMedia {
        let media = VerifiedSegmentMedia(lease: lease)
        guard media.matches(request) else {
            await ledger.releaseEvidenceLease(lease.id)
            throw PublishedSegmentAccessError.unexpectedMediaSet
        }
        do {
            // Re-checks size, inode, device and modification time of every leased
            // file, so a product replaced between issuance and use is refused
            // instead of handed to the reader.
            _ = try await ledger.revalidateEvidenceLease(lease.id)
        } catch {
            await ledger.releaseEvidenceLease(lease.id)
            throw mapLeaseFailure(error)
        }
        return media
    }

    /// Maps a ledger failure onto the access layer's error vocabulary.
    ///
    /// Cancellation is not a ledger failure: it is passed through unchanged so the
    /// caller stops the read instead of recording an unverified source.
    ///
    /// - Parameter error: Error thrown while leasing or re-checking one segment.
    /// - Returns: `CancellationError`, an `.evidence(_:)` failure, or
    ///   ``PublishedSegmentAccessError/ledgerUnavailable``.
    static func mapLeaseFailure(_ error: any Error) -> any Error {
        if error is CancellationError { return CancellationError() }
        if let leaseError = error as? EvidenceLeaseError {
            return PublishedSegmentAccessError.evidence(leaseError)
        }
        return PublishedSegmentAccessError.ledgerUnavailable
    }

    /// Reads one published segment inside a verified lease, given plain roots.
    ///
    /// Convenience for callers that hold a library group and know its kind.
    ///
    /// - Parameters:
    ///   - request: Session, segment, roles and video need.
    ///   - roots: Candidate destination roots.
    ///   - kind: Recording kind the roots belong to.
    ///   - leaseDuration: Requested lease length in seconds.
    ///   - body: Work that runs while the lease is held.
    /// - Returns: Whatever `body` returns.
    /// - Throws: The same errors as ``withVerifiedSegment(_:roots:leaseDuration:_:)``.
    public static func withVerifiedSegment<T: Sendable>(
        _ request: VerifiedSegmentRequest,
        roots: [URL],
        kind: RecordingKind,
        leaseDuration: TimeInterval = 120,
        _ body: @Sendable (VerifiedSegmentMedia) async throws -> T
    ) async throws -> T {
        let libraryRoots = roots.map { LibraryRoot(kind: kind, root: $0) }
        return try await withVerifiedSegment(
            request,
            roots: libraryRoots,
            leaseDuration: leaseDuration,
            body
        )
    }

    /// Counts evidence leases the access layer still holds.
    ///
    /// - Returns: Number of unexpired leases across every cached session ledger.
    public static func activeLeaseCount() async -> Int {
        await VerifiedSegmentLeasePool.shared.activeLeaseCount()
    }

    /// Releases every lease the access layer still holds.
    ///
    /// Used by teardown and by the acceptance check that a finished path leaves no
    /// active lease behind.
    public static func releaseAllLeases() async {
        await VerifiedSegmentLeasePool.shared.releaseAllLeases()
    }

    // MARK: Resolution

    private static func resolveRoot(sessionID: UUID, roots: [LibraryRoot]) throws -> LibraryRoot {
        let folder = sessionID.uuidString.lowercased()
        let candidates = roots.filter { root in
            let sessionRoot = root.root
                .appendingPathComponent(ProductPaths.sessionsDirectoryName, isDirectory: true)
                .appendingPathComponent(folder, isDirectory: true)
            var isDirectory: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: sessionRoot.path, isDirectory: &isDirectory)
            return exists && isDirectory.boolValue
        }
        if candidates.count > 1 { throw PublishedSegmentAccessError.ambiguousRoot }
        guard let root = candidates.first else { throw PublishedSegmentAccessError.offline }
        return root
    }

    private static func ledger(
        for sessionID: UUID,
        root: LibraryRoot
    ) async throws -> RecordingSessionLedger {
        do {
            return try await VerifiedSegmentLeasePool.shared.ledger(
                sessionID: sessionID,
                root: root.root,
                indexURL: root.indexURL
            )
        } catch {
            throw PublishedSegmentAccessError.ledgerUnavailable
        }
    }
}

/// Keeps one read-only ledger per session so leases stay countable across calls.
private actor VerifiedSegmentLeasePool {
    static let shared = VerifiedSegmentLeasePool()

    private struct Key: Hashable {
        let sessionID: UUID
        let rootPath: String
    }

    private var ledgers: [Key: RecordingSessionLedger] = [:]
    private var insertionOrder: [Key] = []
    private let capacity = 8

    func ledger(sessionID: UUID, root: URL, indexURL: URL) async throws -> RecordingSessionLedger {
        let key = Key(sessionID: sessionID, rootPath: root.path)
        if let existing = ledgers[key] { return existing }
        let opened = try await RecordingSessionLedger.openExisting(
            sessionID: sessionID,
            recordingRoot: root,
            indexURL: indexURL
        )
        ledgers[key] = opened
        insertionOrder.append(key)
        await trim()
        return opened
    }

    func activeLeaseCount() async -> Int {
        var total = 0
        for ledger in ledgers.values {
            total += await ledger.activeEvidenceLeaseCount()
        }
        return total
    }

    func releaseAllLeases() async {
        for ledger in ledgers.values {
            await ledger.releaseAllEvidenceLeases()
        }
    }

    private func trim() async {
        while ledgers.count > capacity {
            guard let key = insertionOrder.first else { return }
            insertionOrder.removeFirst()
            guard let ledger = ledgers[key] else { continue }
            guard await ledger.activeEvidenceLeaseCount() == 0 else {
                insertionOrder.append(key)
                return
            }
            ledgers[key] = nil
        }
    }
}
