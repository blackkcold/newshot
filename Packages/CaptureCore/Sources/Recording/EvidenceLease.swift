import AVFoundation
import Foundation

/// The media kind carried by one leased container track.
///
/// `other` keeps its position in the container: a text or metadata track still
/// occupies an index, and the journal's `trackMap` numbers every track in file
/// order, so dropping such a track would shift every later index.
public enum EvidenceTrackKind: String, Sendable, Hashable, Codable {
    case audio
    case video
    case other
}

/// A cheap identity snapshot of one media file.
///
/// The journal records a SHA-256 per published file. Re-hashing a two-hour video
/// on every playback is not acceptable, so a lease also records the file's size,
/// inode, device and modification time: that catches a replaced or rewritten file
/// inside the lease window without reading the whole product.
public struct EvidenceFileSignature: Sendable, Hashable {
    /// File size in bytes.
    public let byteCount: Int64
    /// Modification time in seconds since the reference date.
    public let modificationSeconds: Double
    /// Inode number of the file.
    public let inode: UInt64
    /// Device number that holds the file.
    public let device: Int64

    /// Creates a file signature.
    ///
    /// - Parameters:
    ///   - byteCount: File size in bytes.
    ///   - modificationSeconds: Modification time in seconds.
    ///   - inode: Inode number.
    ///   - device: Device number.
    public init(byteCount: Int64, modificationSeconds: Double, inode: UInt64, device: Int64) {
        self.byteCount = byteCount
        self.modificationSeconds = modificationSeconds
        self.inode = inode
        self.device = device
    }

    /// Reads the signature of one regular file without following a final symlink.
    ///
    /// - Parameter url: File whose identity should be captured.
    /// - Returns: The signature, or `nil` when the path is not a regular file.
    public static func read(_ url: URL) -> EvidenceFileSignature? {
        var info = stat()
        let result = url.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return Darwin.lstat(path, &info)
        }
        guard result == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        return EvidenceFileSignature(
            byteCount: Int64(info.st_size),
            modificationSeconds: Double(info.st_mtimespec.tv_sec)
                + Double(info.st_mtimespec.tv_nsec) / 1_000_000_000,
            inode: UInt64(info.st_ino),
            device: Int64(info.st_dev)
        )
    }
}

/// One verified container track of a published product.
///
/// The index is the position inside the actual container, not a
/// `CMPersistentTrackID`; `trackID` carries the container's own identifier so a
/// player can select the track without guessing.
public struct EvidenceTrack: Sendable, Hashable {
    /// Journaled role name: `mixed`, `system`, `microphone` or `video`.
    public let role: String
    /// Verified file that holds this track.
    public let url: URL
    /// Product-relative path the journal recorded for this role.
    public let relativePath: String
    /// Position of the track inside the container, counted in file order.
    public let containerTrackIndex: Int
    /// Container track identifier (`CMPersistentTrackID`).
    public let trackID: Int32
    /// Media kind confirmed from the container.
    public let kind: EvidenceTrackKind
    /// Natural time scale of the track.
    public let timescale: Int32
    /// Container playback start of the track, in seconds.
    ///
    /// This is the media origin: a file position of `mediaOriginSeconds + p / 48000`
    /// points at the sample `p` after the segment start.
    public let mediaOriginSeconds: Double
    /// Track duration reported by the container, in seconds.
    public let mediaDurationSeconds: Double
    /// SHA-256 the journal recorded for this file, when it recorded one.
    public let contentHash: String?
    /// Whether the file content was hashed and matched the journal.
    ///
    /// Large products skip the full hash and rely on ``signature`` instead, so
    /// this stays `false` for them and callers must not claim content equality.
    public let isContentVerified: Bool
    /// Identity snapshot taken when the lease was issued.
    public let signature: EvidenceFileSignature
}

/// A short, read-only claim on the verified media of one published segment.
///
/// Only segments that are published through the normal publish intent can be
/// leased. Adopted segments, recovered remnants and external imports have no
/// equivalent role and track map, so they stay on the ordinary preview path.
public struct EvidenceLease: Sendable, Hashable {
    /// Identity of this lease.
    public let id: UUID
    /// Session that owns the segment.
    public let sessionID: UUID
    /// Segment the lease covers.
    public let segmentID: UUID
    /// Zero-based publication index of the segment.
    public let segmentIndex: Int
    /// First sample of the segment on the 48 kHz session grid.
    public let startSample: Int64
    /// Number of samples the segment covers.
    public let sampleCount: Int64
    /// Segment-global ranges the active tracks do not cover.
    public let missingRanges: [RecordingSampleRange]
    /// Leased audio tracks in journaled role order.
    public let audioTracks: [EvidenceTrack]
    /// Leased video track for a screen product, or `nil`.
    public let videoTrack: EvidenceTrack?
    /// Output root the product was resolved under.
    public let outputRoot: URL
    /// Wall-clock time after which the lease must not be used.
    public let expiresAt: Date

    /// Creates an evidence lease.
    ///
    /// - Parameters:
    ///   - id: Identity of the lease.
    ///   - sessionID: Owning session.
    ///   - segmentID: Covered segment.
    ///   - segmentIndex: Publication index of the segment.
    ///   - startSample: First sample on the session grid.
    ///   - sampleCount: Covered sample count.
    ///   - missingRanges: Segment-global gaps.
    ///   - audioTracks: Verified audio tracks.
    ///   - videoTrack: Verified video track, if any.
    ///   - outputRoot: Root the product lives under.
    ///   - expiresAt: Expiry time.
    public init(
        id: UUID,
        sessionID: UUID,
        segmentID: UUID,
        segmentIndex: Int,
        startSample: Int64,
        sampleCount: Int64,
        missingRanges: [RecordingSampleRange],
        audioTracks: [EvidenceTrack],
        videoTrack: EvidenceTrack?,
        outputRoot: URL,
        expiresAt: Date
    ) {
        self.id = id
        self.sessionID = sessionID
        self.segmentID = segmentID
        self.segmentIndex = segmentIndex
        self.startSample = startSample
        self.sampleCount = sampleCount
        self.missingRanges = missingRanges
        self.audioTracks = audioTracks
        self.videoTrack = videoTrack
        self.outputRoot = outputRoot
        self.expiresAt = expiresAt
    }

    /// Returns the leased audio track for a role.
    ///
    /// - Parameter role: Journaled role name such as `mixed` or `microphone`.
    /// - Returns: The verified track, or `nil` when the lease does not cover it.
    public func audioTrack(role: String) -> EvidenceTrack? {
        audioTracks.first { $0.role == role }
    }
}

/// Failures an evidence lease reports.
public enum EvidenceLeaseError: Error, Equatable, Sendable {
    /// The requested session is not the session this ledger owns.
    case sessionMismatch
    /// The requested lease length was not finite and positive.
    case invalidDuration
    /// Neither an audio role nor the video track was requested.
    case invalidRequest
    /// The segment is not a normal published product.
    case notPublished
    /// The segment was adopted in place and has no authoritative role map.
    case adoptedSegment
    /// The journal does not publish the requested role.
    case roleUnavailable(String)
    /// The product file is missing, unreadable or outside its output root.
    case materialUnavailable
    /// A path component is a symbolic link.
    case symbolicLink
    /// The journal has no content hash for the file, so its version cannot be proven.
    case identityUnprovable
    /// The container could not be read or held no tracks.
    case containerUnreadable
    /// The journal's track index does not identify exactly one matching track.
    case trackMappingUnprovable
    /// The track at the journaled index is not the expected media kind.
    case trackTypeMismatch
    /// The lease was already released.
    case leaseReleased
    /// The lease is past its expiry.
    case leaseExpired
    /// A leased file was replaced or rewritten after the lease was issued.
    case sourceChanged
}

/// One track as the actual container reports it.
public struct EvidenceContainerTrack: Sendable, Hashable {
    /// Position of the track inside the container, in file order.
    public let index: Int
    /// Container track identifier.
    public let trackID: Int32
    /// Media kind read from the container.
    public let kind: EvidenceTrackKind
    /// Natural time scale of the track.
    public let timescale: Int32
    /// Playback start of the track in the container, in seconds.
    public let startSeconds: Double
    /// Track duration in seconds.
    public let durationSeconds: Double

    /// Creates a container track description.
    ///
    /// - Parameters:
    ///   - index: Position in file order.
    ///   - trackID: Container track identifier.
    ///   - kind: Media kind.
    ///   - timescale: Natural time scale.
    ///   - startSeconds: Playback start in seconds.
    ///   - durationSeconds: Duration in seconds.
    public init(
        index: Int,
        trackID: Int32,
        kind: EvidenceTrackKind,
        timescale: Int32,
        startSeconds: Double,
        durationSeconds: Double
    ) {
        self.index = index
        self.trackID = trackID
        self.kind = kind
        self.timescale = timescale
        self.startSeconds = startSeconds
        self.durationSeconds = durationSeconds
    }
}

/// Reads the real track layout of a media container.
///
/// The lease verifies the journal's role and index map against this, so a test can
/// supply a known container without encoding media.
public protocol EvidenceContainerProbing: Sendable {
    /// Reads every track of one container in file order.
    ///
    /// - Parameter url: Local media file to inspect.
    /// - Returns: Tracks in container order, including kinds other than audio and video.
    /// - Throws: `EvidenceLeaseError.containerUnreadable` when the file cannot be read.
    func tracks(of url: URL) async throws -> [EvidenceContainerTrack]
}

/// Reads container tracks with AVFoundation.
public struct AVFoundationEvidenceProbe: EvidenceContainerProbing {
    /// Creates the probe.
    public init() {}

    /// Reads every track of one local media file.
    ///
    /// - Parameter url: Local media file to inspect.
    /// - Returns: Tracks in container order.
    /// - Throws: `EvidenceLeaseError.containerUnreadable` when the file cannot be read.
    public func tracks(of url: URL) async throws -> [EvidenceContainerTrack] {
        try await EvidenceProbeBox(url: url).readTracks()
    }
}

/// Keeps AVFoundation's non-sendable asset and track objects inside one box.
private final class EvidenceProbeBox: @unchecked Sendable {
    private let asset: AVURLAsset

    init(url: URL) {
        asset = AVURLAsset(
            url: url,
            options: [AVURLAssetPreferPreciseDurationAndTimingKey: true]
        )
    }

    func readTracks() async throws -> [EvidenceContainerTrack] {
        let tracks: [AVAssetTrack]
        do {
            tracks = try await asset.load(.tracks)
        } catch {
            throw EvidenceLeaseError.containerUnreadable
        }
        var result: [EvidenceContainerTrack] = []
        result.reserveCapacity(tracks.count)
        for (index, track) in tracks.enumerated() {
            // The async key set on this SDK has no `mediaType` or `trackID` key, so
            // both are read synchronously from the already-loaded track; neither is
            // deprecated. `timeRange` and `naturalTimeScale` do have async keys.
            let mediaType = track.mediaType
            let trackID = track.trackID
            let timeRange: CMTimeRange
            let timescale: CMTimeScale
            do {
                timeRange = try await track.load(.timeRange)
                timescale = try await track.load(.naturalTimeScale)
            } catch {
                throw EvidenceLeaseError.containerUnreadable
            }
            let start = Self.seconds(timeRange.start)
            let duration = Self.seconds(timeRange.duration)
            guard let start, let duration, duration > 0 else {
                throw EvidenceLeaseError.containerUnreadable
            }
            result.append(
                EvidenceContainerTrack(
                    index: index,
                    trackID: trackID,
                    kind: Self.kind(mediaType),
                    timescale: timescale,
                    startSeconds: start,
                    durationSeconds: duration
                )
            )
        }
        return result
    }

    private static func kind(_ mediaType: AVMediaType) -> EvidenceTrackKind {
        if mediaType == .audio { return .audio }
        if mediaType == .video { return .video }
        return .other
    }

    private static func seconds(_ time: CMTime) -> Double? {
        guard time.isValid, time.isNumeric else { return nil }
        let value = CMTimeGetSeconds(time)
        guard value.isFinite, value >= 0 else { return nil }
        return value
    }
}

/// One role's file as the journal records it, before the container is read.
struct EvidenceFileTarget: Sendable {
    let role: String
    let url: URL
    let relativePath: String
    let contentHash: String
    let declaredTrackIndex: Int?
}

extension RecordingSessionLedger {
    /// Largest product that is hashed in full when a lease is issued.
    ///
    /// A longer recording keeps its journaled hash for provenance but is verified
    /// by file signature only, which is what ``EvidenceTrack/isContentVerified``
    /// reports.
    static var evidenceContentHashByteLimit: Int64 { 256 * 1024 * 1024 }

    /// Issues a short-lived evidence lease over one published segment.
    ///
    /// The lease resolves the product through the journal's publish intent and the
    /// output root that intent reserved, verifies every requested role against the
    /// journal's file map and content hashes, and confirms that the container's
    /// real tracks match the journaled indices. A role or index that cannot be
    /// proven is rejected instead of guessed, so a caller never reads the wrong
    /// file or the wrong track.
    ///
    /// Adopted segments, recovered remnants and external imports are refused on
    /// purpose: they have no authoritative role map, so they keep the ordinary
    /// preview path.
    ///
    /// - Parameters:
    ///   - requestedSessionID: Session the caller believes it is reading.
    ///   - segmentID: Published segment to lease.
    ///   - audioRoles: Journaled audio roles to include, in the order they appear.
    ///   - includeVideo: Whether the screen product's video track is required.
    ///   - duration: Requested lease length in seconds; capped at 24 hours.
    ///   - probe: Container reader used to verify the track map.
    /// - Returns: The recorded lease with its verified tracks.
    /// - Throws: An ``EvidenceLeaseError`` describing the first unprovable fact.
    public func leaseEvidence(
        forSession requestedSessionID: UUID,
        segmentID: UUID,
        audioRoles: [String],
        includeVideo: Bool,
        duration: TimeInterval = 120,
        probe: any EvidenceContainerProbing = AVFoundationEvidenceProbe()
    ) async throws -> EvidenceLease {
        try Task.checkCancellation()
        guard requestedSessionID == sessionID else { throw EvidenceLeaseError.sessionMismatch }
        guard duration.isFinite, duration > 0 else { throw EvidenceLeaseError.invalidDuration }
        let roles = try Self.evidenceRoles(audioRoles)
        guard !roles.isEmpty || includeVideo else { throw EvidenceLeaseError.invalidRequest }
        guard state.adopted[segmentID] == nil else { throw EvidenceLeaseError.adoptedSegment }
        guard let segment = state.published[segmentID], segment.state == .published,
            let intent = state.intents[segmentID]
        else { throw EvidenceLeaseError.notPublished }

        let outputRoot = intent.reservedFinalURL.deletingLastPathComponent()
        let audioTargets = try Self.evidenceAudioTargets(
            roles: roles, segment: segment, intent: intent
        )
        let videoTarget =
            includeVideo
            ? try Self.evidenceVideoTarget(segment: segment, intent: intent)
            : nil
        let containers = try await Self.probeContainers(
            targets: audioTargets + (videoTarget.map { [$0] } ?? []),
            probe: probe
        )
        let tracks = try Self.evidenceTracks(
            audioTargets: audioTargets,
            videoTarget: videoTarget,
            containers: containers
        )
        let lease = EvidenceLease(
            id: UUID(),
            sessionID: sessionID,
            segmentID: segment.id,
            segmentIndex: segment.index,
            startSample: segment.startSample,
            sampleCount: segment.sampleCount,
            missingRanges: segment.missingRanges,
            audioTracks: tracks.audio,
            videoTrack: tracks.video,
            outputRoot: outputRoot,
            expiresAt: now().addingTimeInterval(min(duration, 24 * 60 * 60))
        )
        evidenceLeases[lease.id] = lease
        return lease
    }

    /// Re-checks a lease before it is used again.
    ///
    /// Every leased file must still be the same regular file with the same size,
    /// inode, device and modification time, and must not sit behind a symbolic
    /// link. An expired lease is dropped, so the caller cannot extend it by
    /// accident after the media became collectable.
    ///
    /// - Parameters:
    ///   - leaseID: Lease to re-check.
    ///   - date: Clock value used for the expiry test; defaults to the ledger clock.
    /// - Returns: The still-valid lease.
    /// - Throws: ``EvidenceLeaseError/leaseReleased``, ``EvidenceLeaseError/leaseExpired``,
    ///   ``EvidenceLeaseError/materialUnavailable``, ``EvidenceLeaseError/sourceChanged``
    ///   or ``EvidenceLeaseError/symbolicLink``.
    public func revalidateEvidenceLease(
        _ leaseID: UUID,
        at date: Date? = nil
    ) throws -> EvidenceLease {
        guard let lease = evidenceLeases[leaseID] else { throw EvidenceLeaseError.leaseReleased }
        guard (date ?? now()) < lease.expiresAt else {
            evidenceLeases[leaseID] = nil
            throw EvidenceLeaseError.leaseExpired
        }
        var tracks = lease.audioTracks
        if let video = lease.videoTrack { tracks.append(video) }
        for track in tracks {
            guard RecordingLedgerFileSystem.isRegularFile(track.url) else {
                throw EvidenceLeaseError.materialUnavailable
            }
            do {
                try RecordingLedgerFileSystem.validateNoSymlink(track.url)
            } catch {
                throw Self.evidencePathError(error)
            }
            guard let signature = EvidenceFileSignature.read(track.url), signature == track.signature
            else { throw EvidenceLeaseError.sourceChanged }
        }
        return lease
    }

    /// Returns one recorded evidence lease.
    ///
    /// - Parameter leaseID: Lease to look up.
    /// - Returns: The lease, or `nil` when it was released or never existed.
    public func evidenceLease(_ leaseID: UUID) -> EvidenceLease? {
        evidenceLeases[leaseID]
    }

    /// Releases an evidence lease.
    ///
    /// Releasing an unknown lease is a no-op so a caller can release in a
    /// cancellation path without tracking whether acquisition finished.
    ///
    /// - Parameter leaseID: Lease to release.
    public func releaseEvidenceLease(_ leaseID: UUID) {
        evidenceLeases[leaseID] = nil
    }

    /// Releases every evidence lease this ledger holds.
    ///
    /// This is teardown, not cancellation: a caller that wants to stop one read
    /// releases that lease by identity. The bulk release exists so a finished
    /// path can prove it left nothing behind.
    public func releaseAllEvidenceLeases() {
        evidenceLeases.removeAll()
    }

    /// Counts leases that are still usable at a given time, pruning expired ones.
    ///
    /// The acceptance check for evidence reads is that every path ends with zero
    /// active leases, so this is the observable that proves it.
    ///
    /// - Parameter date: Clock value used for the expiry test.
    /// - Returns: Number of unexpired leases still held by this ledger.
    public func activeEvidenceLeaseCount(at date: Date? = nil) -> Int {
        let current = date ?? now()
        evidenceLeases = evidenceLeases.filter { current < $0.value.expiresAt }
        return evidenceLeases.count
    }

    // MARK: Targets and containers

    static func evidenceRoles(_ requested: [String]) throws -> [String] {
        let allowed: Set<String> = ["mixed", "system", "microphone"]
        var result: [String] = []
        for role in requested where !result.contains(role) {
            guard allowed.contains(role) else { throw EvidenceLeaseError.roleUnavailable(role) }
            result.append(role)
        }
        return result
    }

    static func evidenceAudioTargets(
        roles: [String],
        segment: PublishedSegment,
        intent: RecordingPublishIntent
    ) throws -> [EvidenceFileTarget] {
        let outputRoot = intent.reservedFinalURL.deletingLastPathComponent()
        return try roles.map { role in
            guard let relative = segment.files[role] else {
                throw EvidenceLeaseError.roleUnavailable(role)
            }
            let url = try evidenceFileURL(relative, under: outputRoot)
            guard let hash = intent.contentHashes[url.lastPathComponent] else {
                throw EvidenceLeaseError.identityUnprovable
            }
            return EvidenceFileTarget(
                role: role,
                url: url,
                relativePath: relative,
                contentHash: hash,
                declaredTrackIndex: segment.trackMap[role]
            )
        }
    }

    static func evidenceVideoTarget(
        segment: PublishedSegment,
        intent: RecordingPublishIntent
    ) throws -> EvidenceFileTarget {
        let outputRoot = intent.reservedFinalURL.deletingLastPathComponent()
        guard let videoURL = segment.videoURL, let trackIndex = segment.videoTrackIndex else {
            throw EvidenceLeaseError.roleUnavailable("video")
        }
        let relative: String
        do {
            relative = try RecordingLedgerFileSystem.validateChild(videoURL, under: outputRoot)
        } catch {
            throw evidencePathError(error)
        }
        guard let hash = intent.contentHashes[videoURL.lastPathComponent] else {
            throw EvidenceLeaseError.identityUnprovable
        }
        return EvidenceFileTarget(
            role: "video",
            url: videoURL,
            relativePath: relative,
            contentHash: hash,
            declaredTrackIndex: trackIndex
        )
    }

    static func probeContainers(
        targets: [EvidenceFileTarget],
        probe: any EvidenceContainerProbing
    ) async throws -> [URL: [EvidenceContainerTrack]] {
        var containers: [URL: [EvidenceContainerTrack]] = [:]
        for url in Set(targets.map(\.url)).sorted(by: { $0.path < $1.path }) {
            try Task.checkCancellation()
            let tracks = try await probe.tracks(of: url)
            guard !tracks.isEmpty else { throw EvidenceLeaseError.containerUnreadable }
            containers[url] = tracks
        }
        return containers
    }

    // MARK: Track mapping

    static func evidenceTracks(
        audioTargets: [EvidenceFileTarget],
        videoTarget: EvidenceFileTarget?,
        containers: [URL: [EvidenceContainerTrack]]
    ) throws -> (audio: [EvidenceTrack], video: EvidenceTrack?) {
        var audio: [EvidenceTrack] = []
        for target in audioTargets {
            guard let tracks = containers[target.url] else {
                throw EvidenceLeaseError.containerUnreadable
            }
            let siblings = audioTargets.filter { $0.url == target.url }.count
            let track = try evidenceTrack(
                target: target,
                tracks: tracks,
                expectedKind: .audio,
                siblingCount: siblings
            )
            audio.append(track)
        }
        var video: EvidenceTrack?
        if let videoTarget {
            guard let tracks = containers[videoTarget.url] else {
                throw EvidenceLeaseError.containerUnreadable
            }
            video = try evidenceTrack(
                target: videoTarget,
                tracks: tracks,
                expectedKind: .video,
                siblingCount: audioTargets.filter { $0.url == videoTarget.url }.count
            )
        }
        var claimed: Set<String> = []
        for track in audio + (video.map { [$0] } ?? []) {
            guard claimed.insert("\(track.url.path)#\(track.containerTrackIndex)").inserted else {
                throw EvidenceLeaseError.trackMappingUnprovable
            }
        }
        return (audio, video)
    }

    private static func evidenceTrack(
        target: EvidenceFileTarget,
        tracks: [EvidenceContainerTrack],
        expectedKind: EvidenceTrackKind,
        siblingCount: Int
    ) throws -> EvidenceTrack {
        let position = try evidencePosition(
            declared: target.declaredTrackIndex,
            tracks: tracks,
            siblingCount: siblingCount
        )
        let track = tracks[position]
        guard track.kind == expectedKind else { throw EvidenceLeaseError.trackTypeMismatch }
        guard let signature = EvidenceFileSignature.read(target.url) else {
            throw EvidenceLeaseError.materialUnavailable
        }
        let verified = try evidenceContentVerification(
            target.url, expectedHash: target.contentHash, signature: signature
        )
        return EvidenceTrack(
            role: target.role,
            url: target.url,
            relativePath: target.relativePath,
            containerTrackIndex: track.index,
            trackID: track.trackID,
            kind: track.kind,
            timescale: track.timescale,
            mediaOriginSeconds: track.startSeconds,
            mediaDurationSeconds: track.durationSeconds,
            contentHash: target.contentHash,
            isContentVerified: verified,
            signature: signature
        )
    }

    /// Chooses the container index a role's file really holds.
    ///
    /// One role on a one-track file is the only possible mapping, so a directory
    /// product whose journal numbered tracks globally still resolves exactly. Any
    /// other shape must match the journaled index, and that index must exist.
    private static func evidencePosition(
        declared: Int?,
        tracks: [EvidenceContainerTrack],
        siblingCount: Int
    ) throws -> Int {
        if siblingCount == 1, tracks.count == 1 { return 0 }
        guard let declared, tracks.indices.contains(declared) else {
            throw EvidenceLeaseError.trackMappingUnprovable
        }
        return declared
    }

    // MARK: Paths

    static func evidenceFileURL(_ relative: String, under root: URL) throws -> URL {
        let url: URL
        do {
            url = try RecordingLedgerFileSystem.resolve(relative, under: root)
        } catch {
            throw evidencePathError(error)
        }
        guard RecordingLedgerFileSystem.isRegularFile(url) else {
            throw EvidenceLeaseError.materialUnavailable
        }
        return url
    }

    static func evidencePathError(_ error: any Error) -> EvidenceLeaseError {
        switch error as? RecordingLedgerFileError {
        case .symbolicLink: .symbolicLink
        default: .materialUnavailable
        }
    }

    private static func evidenceContentVerification(
        _ url: URL,
        expectedHash: String,
        signature: EvidenceFileSignature
    ) throws -> Bool {
        guard signature.byteCount <= evidenceContentHashByteLimit else { return false }
        let actual: String
        do {
            actual = try RecordingLedgerFileSystem.sha256(of: url)
        } catch {
            throw EvidenceLeaseError.materialUnavailable
        }
        guard actual == expectedHash else { throw EvidenceLeaseError.sourceChanged }
        return true
    }
}
