import AVFoundation
import CoreMedia
import Foundation

/// Durable facts a ledger exposes to recovery planning.
struct RecoveryLedgerSnapshot: Sendable {
    let record: RecordingSessionRecord?
    let screenCheckpoints: [ScreenCheckpointRecord]
    let audioCheckpoints: [LedgerCheckpoint]
    let publishedSegments: [PublishedSegment]
    let adoptedSegments: [PublishedSegment]
    let publishIntents: [RecordingPublishIntent]
}

/// One committed checkpoint range that recovery can adopt in place.
struct RecoveryPlanUnit: Sendable {
    let assignedIndex: Int
    let originalSegmentIndex: Int
    let files: [String: String]
    let videoURL: URL?
    let materialURL: URL?
    let sampleCount: Int64
    let mediaURLs: [URL]
}

/// Committed recovery work derived from a journal and current media state.
struct RecoveryPlan: Sendable {
    let recoverableUnits: [RecoveryPlanUnit]
    let unprocessedMediaURLs: [URL]
    let displayMediaURLs: [URL]
    let totalDurationSeconds: Double
    let hasCommittedCheckpointRecords: Bool
    /// Slots reserved for every valid uncovered checkpoint, including pending ones.
    let reservedIndexes: Set<Int>

    var hasRemainingWork: Bool {
        !recoverableUnits.isEmpty || !unprocessedMediaURLs.isEmpty
    }

    var remainingMediaURLs: [URL] {
        var seen: Set<String> = []
        return (recoverableUnits.flatMap(\.mediaURLs) + unprocessedMediaURLs).filter {
            seen.insert($0.standardizedFileURL.path).inserted
        }
    }
}

// swiftlint:disable type_body_length
/// Builds the ordered recovery plan shared by catalog discovery and adoption.
enum RecordingRecoveryPlanner {
    private static let roleOrder = ["mixed", "system", "microphone"]

    private struct ResolvedAudioFile {
        let role: String
        let relative: String
        let url: URL
        let hash: String
    }

    private struct Entry {
        let segmentIndex: Int
        let secondaryOrder: Int
        let startSample: Int64
        let tieBreaker: String
        let screen: ScreenCheckpointRecord?
        let audio: LedgerCheckpoint?

        var sampleCount: Int64 {
            if let screen { return screen.videoRange.sampleCount }
            return audio?.range.sampleCount ?? 0
        }
    }

    private struct ResolvedMedia {
        let relative: String
        let url: URL
    }

    private struct CommittedMedia {
        let relativePath: String
        let url: URL
    }

    // swiftlint:disable:next function_body_length cyclomatic_complexity
    static func makePlan(
        snapshot: RecoveryLedgerSnapshot,
        sessionRoot: URL
    ) async -> RecoveryPlan {
        let screenOwnedPaths = screenMediaRelativePaths(
            snapshot.screenCheckpoints, sessionRoot: sessionRoot
        )
        var entries: [Entry] = []
        for checkpoint in snapshot.screenCheckpoints {
            entries.append(
                Entry(
                    segmentIndex: checkpoint.segmentIndex,
                    secondaryOrder: checkpoint.chunkIndex,
                    startSample: checkpoint.videoRange.startSample,
                    tieBreaker: checkpoint.videoURL.path,
                    screen: checkpoint,
                    audio: nil
                ))
        }
        for checkpoint in snapshot.audioCheckpoints {
            // A screen checkpoint owns its paired audio tracks; never adopt the
            // same file again as an independent audio segment.
            guard
                !checkpoint.files.values.contains(where: {
                    screenOwnedPaths.contains($0.relativePath)
                })
            else { continue }
            entries.append(
                Entry(
                    segmentIndex: checkpoint.segmentIndex,
                    secondaryOrder: 0,
                    startSample: checkpoint.range.startSample,
                    tieBreaker:
                        "\(checkpoint.committedAt.timeIntervalSince1970)-\(checkpoint.checkpointID.uuidString)",
                    screen: nil,
                    audio: checkpoint
                ))
        }
        entries.sort { lhs, rhs in
            if lhs.segmentIndex != rhs.segmentIndex { return lhs.segmentIndex < rhs.segmentIndex }
            if lhs.startSample != rhs.startSample { return lhs.startSample < rhs.startSample }
            if lhs.secondaryOrder != rhs.secondaryOrder {
                return lhs.secondaryOrder < rhs.secondaryOrder
            }
            return lhs.tieBreaker < rhs.tieBreaker
        }

        let hasCommittedCheckpointRecords = !entries.isEmpty
        guard hasCommittedCheckpointRecords else {
            return RecoveryPlan(
                recoverableUnits: [],
                unprocessedMediaURLs: [],
                displayMediaURLs: [],
                totalDurationSeconds: 0,
                hasCommittedCheckpointRecords: false,
                reservedIndexes: []
            )
        }

        let referenced = referencedRelativePaths(snapshot: snapshot, sessionRoot: sessionRoot)
        let published = validPublishedSegments(snapshot: snapshot)
        let fixedOccupied = Set(snapshot.publishedSegments.map(\.index))
            .union(snapshot.publishIntents.map(\.segmentIndex))

        var recoverableUnits: [RecoveryPlanUnit] = []
        var candidateCoveredPaths: Set<String> = []
        var allEntries: [[CommittedMedia]] = []
        var totalDurationSeconds = 0.0
        var reservedIndexes: Set<Int> = []
        var nextSlot = 0

        for entry in entries {
            guard let range = safeRange(start: entry.startSample, count: entry.sampleCount) else {
                continue
            }
            guard
                !isCoveredByPublished(
                    range: range, segmentIndex: entry.segmentIndex, published: published
                )
            else {
                continue
            }
            let prefixFloor: Int
            if let maxPrefix = fixedOccupied.filter({ $0 <= entry.segmentIndex }).max() {
                guard let afterPrefix = safeIncrement(maxPrefix) else { continue }
                prefixFloor = afterPrefix
            } else {
                prefixFloor = 0
            }
            var slot = max(nextSlot, prefixFloor)
            while fixedOccupied.contains(slot) {
                guard let incremented = safeIncrement(slot) else { break }
                slot = incremented
            }
            guard !fixedOccupied.contains(slot), let followingSlot = safeIncrement(slot) else {
                continue
            }
            reservedIndexes.insert(slot)
            nextSlot = followingSlot

            let result: ([CommittedMedia], RecoveryPlanUnit?)
            if let screen = entry.screen {
                result = await planScreenEntry(
                    screen,
                    assignedIndex: slot,
                    referenced: referenced,
                    sessionRoot: sessionRoot
                )
            } else if let audio = entry.audio {
                result = planAudioEntry(
                    audio,
                    assignedIndex: slot,
                    referenced: referenced,
                    sessionRoot: sessionRoot
                )
            } else {
                continue
            }
            let committed = result.0
            let candidate = result.1

            if let candidate {
                recoverableUnits.append(candidate)
                candidateCoveredPaths.formUnion(candidate.files.values)
                if let relative = candidate.videoURL.flatMap({
                    try? RecordingLedgerFileSystem.validateChild(
                        $0, under: sessionRoot, allowingMissing: true
                    )
                }) {
                    candidateCoveredPaths.insert(relative)
                }
            }
            allEntries.append(committed)
            let hasUnrepresentedMedia = committed.contains { media in
                !referenced.contains(media.relativePath)
                    && !candidateCoveredPaths.contains(media.relativePath)
            }
            if candidate != nil || hasUnrepresentedMedia {
                totalDurationSeconds += Double(range.end - range.start) / 48_000
            }
        }

        var unprocessedMediaURLs: [URL] = []
        var unprocessedSeen: Set<String> = []
        for committed in allEntries {
            for media in committed {
                guard !referenced.contains(media.relativePath),
                    !candidateCoveredPaths.contains(media.relativePath)
                else { continue }
                let path = media.url.standardizedFileURL.path
                if unprocessedSeen.insert(path).inserted {
                    unprocessedMediaURLs.append(media.url)
                }
            }
        }

        var displayMediaURLs: [URL] = []
        var displaySeen: Set<String> = []
        for mediaURL in recoverableUnits.flatMap(\.mediaURLs) + unprocessedMediaURLs {
            let path = mediaURL.standardizedFileURL.path
            if displaySeen.insert(path).inserted {
                displayMediaURLs.append(mediaURL)
            }
        }

        return RecoveryPlan(
            recoverableUnits: recoverableUnits,
            unprocessedMediaURLs: unprocessedMediaURLs,
            displayMediaURLs: displayMediaURLs,
            totalDurationSeconds: totalDurationSeconds,
            hasCommittedCheckpointRecords: true,
            reservedIndexes: reservedIndexes
        )
    }

    private static func screenMediaRelativePaths(
        _ checkpoints: [ScreenCheckpointRecord],
        sessionRoot: URL
    ) -> Set<String> {
        var result: Set<String> = []
        for checkpoint in checkpoints {
            if let relative = try? RecordingLedgerFileSystem.validateChild(
                checkpoint.videoURL, under: sessionRoot, allowingMissing: true
            ) {
                result.insert(relative)
            }
            if let audio = checkpoint.audioCheckpoint {
                for relative in audio.trackFiles.values
                where (try? RecordingLedgerFileSystem.validateRelativePath(relative)) != nil {
                    result.insert(relative)
                }
            }
        }
        return result
    }

    private static func referencedRelativePaths(
        snapshot: RecoveryLedgerSnapshot,
        sessionRoot: URL
    ) -> Set<String> {
        var result: Set<String> = []
        for segment in snapshot.adoptedSegments {
            for relative in segment.files.values
            where (try? RecordingLedgerFileSystem.validateRelativePath(relative)) != nil {
                result.insert(relative)
            }
            if let videoURL = segment.videoURL,
                let relative = try? RecordingLedgerFileSystem.validateChild(
                    videoURL, under: sessionRoot, allowingMissing: true
                )
            {
                result.insert(relative)
            }
            if let materialURL = segment.materialURL,
                let relative = try? RecordingLedgerFileSystem.validateChild(
                    materialURL, under: sessionRoot, allowingMissing: true
                )
            {
                result.insert(relative)
            }
        }
        return result
    }

    private static func validPublishedSegments(snapshot: RecoveryLedgerSnapshot) -> [PublishedSegment] {
        let publishedIDs = Set(
            (snapshot.record?.segments ?? [])
                .filter { $0.state == .published }
                .map(\.id)
        )
        return snapshot.publishedSegments.filter { publishedIDs.contains($0.id) }
    }

    // swiftlint:disable:next function_body_length cyclomatic_complexity
    private static func planScreenEntry(
        _ record: ScreenCheckpointRecord,
        assignedIndex: Int,
        referenced: Set<String>,
        sessionRoot: URL
    ) async -> ([CommittedMedia], RecoveryPlanUnit?) {
        var committed: [CommittedMedia] = []
        let videoMedia = resolvedAbsolute(record.videoURL, sessionRoot: sessionRoot)
        if let videoMedia {
            committed.append(CommittedMedia(relativePath: videoMedia.relative, url: videoMedia.url))
        }

        var audioRoles: [(role: String, media: ResolvedMedia)] = []
        var audioIsMalformed =
            record.audioCheckpoint != nil
            && record.audioCheckpoint?.trackFiles.isEmpty == true
        var seenRoles: Set<String> = []
        if let audio = record.audioCheckpoint {
            let keys = audio.trackFiles.keys.sorted { lhs, rhs in
                let lhsIndex = roleSortIndex(canonicalRoleName(lhs))
                let rhsIndex = roleSortIndex(canonicalRoleName(rhs))
                if lhsIndex != rhsIndex { return lhsIndex < rhsIndex }
                return lhs < rhs
            }
            for key in keys {
                guard let relative = audio.trackFiles[key] else {
                    audioIsMalformed = true
                    continue
                }
                guard let canonical = canonicalRoleName(key),
                    seenRoles.insert(canonical).inserted,
                    let media = resolvedRelative(relative, sessionRoot: sessionRoot)
                else {
                    audioIsMalformed = true
                    continue
                }
                audioRoles.append((role: canonical, media: media))
                committed.append(
                    CommittedMedia(relativePath: media.relative, url: media.url)
                )
            }
        }

        let allMedia = [videoMedia].compactMap { $0 } + audioRoles.map { $0.media }
        // A legacy adopted segment may reference only part of a chunk (for
        // example video from chunk 0 and audio from chunk 1). Treat any
        // overlapping checkpoint as covered by that earlier segment; its
        // unreferenced leftovers cannot be paired safely and must not keep the
        // session permanently pending.
        if allMedia.contains(where: { referenced.contains($0.relative) }) {
            return ([], nil)
        }
        guard !audioIsMalformed, let videoMedia else {
            return (committed.filter { !referenced.contains($0.relativePath) }, nil)
        }

        // A damaged associated audio track keeps the whole screen chunk pending so
        // video is never adopted apart from audio and can be retried after repair.
        for track in audioRoles {
            guard
                mediaHashMatches(
                    url: track.media.url,
                    expectedHash: record.contentHashes[track.media.relative]
                ), audioIsReadable(track.media.url)
            else {
                return (committed.filter { !referenced.contains($0.relativePath) }, nil)
            }
        }
        guard
            mediaHashMatches(
                url: videoMedia.url,
                expectedHash: record.contentHashes[videoMedia.relative]
            ), await videoIsReadable(videoMedia.url)
        else {
            return (committed.filter { !referenced.contains($0.relativePath) }, nil)
        }

        var files: [String: String] = [:]
        for track in audioRoles {
            files[track.role] = track.media.relative
        }
        var materialURL: URL?
        if files.isEmpty {
            // A video-only adopted segment still needs a previewable file map, matching
            // the legacy adoption shape.
            files["mixed"] = videoMedia.relative
            materialURL = videoMedia.url
        } else {
            for role in roleOrder {
                if let track = audioRoles.first(where: { $0.role == role }) {
                    materialURL = track.media.url
                    break
                }
            }
            materialURL = materialURL ?? audioRoles.first?.media.url
        }
        return (
            committed,
            RecoveryPlanUnit(
                assignedIndex: assignedIndex,
                originalSegmentIndex: record.segmentIndex,
                files: files,
                videoURL: videoMedia.url,
                materialURL: materialURL,
                sampleCount: record.videoRange.sampleCount,
                mediaURLs: committed.map(\.url)
            )
        )
    }

    private static func planAudioEntry(
        _ checkpoint: LedgerCheckpoint,
        assignedIndex: Int,
        referenced: Set<String>,
        sessionRoot: URL
    ) -> ([CommittedMedia], RecoveryPlanUnit?) {
        var committed: [CommittedMedia] = []
        var resolved: [ResolvedAudioFile] = []
        var isMalformed = checkpoint.files.isEmpty
        var seenRoles: Set<String> = []
        let keys = checkpoint.files.keys.sorted { lhs, rhs in
            let lhsIndex = roleSortIndex(canonicalRoleName(lhs))
            let rhsIndex = roleSortIndex(canonicalRoleName(rhs))
            if lhsIndex != rhsIndex { return lhsIndex < rhsIndex }
            return lhs < rhs
        }
        for key in keys {
            guard let item = checkpoint.files[key],
                let canonical = canonicalRoleName(key),
                seenRoles.insert(canonical).inserted,
                let media = resolvedRelative(item.relativePath, sessionRoot: sessionRoot)
            else {
                isMalformed = true
                continue
            }
            resolved.append(
                ResolvedAudioFile(
                    role: canonical, relative: media.relative, url: media.url, hash: item.sha256
                )
            )
            committed.append(
                CommittedMedia(relativePath: media.relative, url: media.url)
            )
        }

        let referencedCount = resolved.filter { referenced.contains($0.relative) }.count
        if resolved.isEmpty || referencedCount > 0 {
            return ([], nil)
        }
        if isMalformed {
            return (committed, nil)
        }
        for file in resolved {
            guard mediaHashMatches(url: file.url, expectedHash: file.hash),
                audioIsReadable(file.url)
            else {
                return (committed, nil)
            }
        }
        guard checkpoint.range.sampleCount > 0 else {
            return (committed, nil)
        }
        var files: [String: String] = [:]
        for file in resolved {
            files[file.role] = file.relative
        }
        var materialURL: URL?
        for role in roleOrder {
            if let file = resolved.first(where: { $0.role == role }) {
                materialURL = file.url
                break
            }
        }
        materialURL = materialURL ?? resolved.first?.url
        return (
            committed,
            RecoveryPlanUnit(
                assignedIndex: assignedIndex,
                originalSegmentIndex: checkpoint.segmentIndex,
                files: files,
                videoURL: nil,
                materialURL: materialURL,
                sampleCount: checkpoint.range.sampleCount,
                mediaURLs: committed.map(\.url)
            )
        )
    }

    private static func resolvedAbsolute(_ url: URL, sessionRoot: URL) -> ResolvedMedia? {
        guard
            let relative = try? RecordingLedgerFileSystem.validateChild(
                url, under: sessionRoot, allowingMissing: true
            )
        else { return nil }
        guard
            let resolved = try? RecordingLedgerFileSystem.resolve(
                relative, under: sessionRoot, allowingMissing: true
            ), RecordingLedgerFileSystem.isRegularFile(resolved)
        else { return nil }
        return ResolvedMedia(relative: relative, url: resolved)
    }

    private static func resolvedRelative(
        _ relative: String,
        sessionRoot: URL
    ) -> ResolvedMedia? {
        guard (try? RecordingLedgerFileSystem.validateRelativePath(relative)) != nil else {
            return nil
        }
        guard
            let resolved = try? RecordingLedgerFileSystem.resolve(
                relative, under: sessionRoot, allowingMissing: true
            ), RecordingLedgerFileSystem.isRegularFile(resolved)
        else { return nil }
        return ResolvedMedia(relative: relative, url: resolved)
    }

    private static func mediaHashMatches(url: URL, expectedHash: String?) -> Bool {
        guard let expectedHash, RecordingLedgerFileSystem.isRegularFile(url) else { return false }
        guard let digest = try? RecordingLedgerFileSystem.sha256(of: url) else { return false }
        return digest == expectedHash
    }

    private static func audioIsReadable(_ url: URL) -> Bool {
        guard let file = try? AVAudioFile(forReading: url), file.length > 0 else { return false }
        let rate = file.processingFormat.sampleRate
        let channels = file.processingFormat.channelCount
        return rate.isFinite && rate > 0 && channels > 0
    }

    private static func videoIsReadable(_ url: URL) async -> Bool {
        guard RecordingLedgerFileSystem.isRegularFile(url) else { return false }
        let asset = AVURLAsset(url: url)
        do {
            let tracks = try await asset.loadTracks(withMediaType: .video)
            guard !tracks.isEmpty else { return false }
            let duration = try await asset.load(.duration)
            let seconds = CMTimeGetSeconds(duration)
            return seconds.isFinite && seconds > 0
        } catch {
            return false
        }
    }

    private static func canonicalRoleName(_ raw: String) -> String? {
        switch raw.lowercased() {
        case "mixed": "mixed"
        case "system": "system"
        case "microphone", "mic": "microphone"
        default: nil
        }
    }

    private static func roleSortIndex(_ role: String?) -> Int {
        guard let role else { return Int.max }
        return roleOrder.firstIndex(of: role) ?? Int.max
    }

    private static func safeRange(
        start: Int64,
        count: Int64
    ) -> (start: Int64, end: Int64)? {
        guard start >= 0, count > 0 else { return nil }
        let (end, overflow) = start.addingReportingOverflow(count)
        return overflow ? nil : (start, end)
    }

    private static func isCoveredByPublished(
        range: (start: Int64, end: Int64),
        segmentIndex: Int,
        published: [PublishedSegment]
    ) -> Bool {
        published.contains { segment in
            guard segment.index == segmentIndex,
                let publishedRange = safeRange(
                    start: segment.startSample, count: segment.sampleCount
                )
            else { return false }
            return range.start >= publishedRange.start && range.end <= publishedRange.end
        }
    }

    private static func safeIncrement(_ value: Int) -> Int? {
        guard value >= 0, value < Int.max else { return nil }
        return value + 1
    }
}
// swiftlint:enable type_body_length
