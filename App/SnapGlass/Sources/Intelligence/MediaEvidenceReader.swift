import CaptureCore
import Foundation
import LibraryCore

/// What one evidence read actually covered.
///
/// A search that found nothing must be able to say what it looked at. The report
/// separates "this segment was skipped" from "speech is not available on this
/// machine", so the library never presents a blank result as "it never happened".
public struct MediaEvidenceReport: Sendable {
    /// Passages in segment order, then file-time order.
    public let passages: [MediaPassage]
    /// Segments the read actually opened.
    public let coveredSegmentIDs: [UUID]
    /// Segments it could not read, with the reason kept for the caller.
    public let skippedSegments: [SkippedSegment]
    /// Whether on-device speech was usable for this read.
    public let speech: MediaSpeechAvailability
    /// How many frames were sampled across the whole read.
    public let sampledFrameCount: Int
    /// Whether a per-read budget stopped sampling before the media ended.
    public let truncated: Bool

    /// One segment the read did not cover.
    public struct SkippedSegment: Sendable, Hashable {
        /// Segment identity.
        public let segmentID: UUID
        /// Why it was skipped; a short machine code, never passage text.
        public let reason: String

        /// Creates a skipped-segment record.
        ///
        /// - Parameters:
        ///   - segmentID: Segment identity.
        ///   - reason: Short machine-readable reason.
        public init(segmentID: UUID, reason: String) {
            self.segmentID = segmentID
            self.reason = reason
        }
    }
}

/// The one place higher layers obtain evidence from recorded media.
///
/// The reader owns the whole path from a library row to words on a screen: it picks
/// which audio roles to trust, leases the segment through the capture ledger,
/// decodes on-device, and maps every word back to a file position and a session
/// time. It deliberately offers no way to get a URL out: callers read passages, or
/// they play inside ``withPlayback(group:passage:play:)`` where the lease covers the
/// playback closure.
///
/// Guarantees this type keeps:
///
/// - **Verifiable media only.** Segments are resolved through their publish intent,
///   role map and real container tracks. An adopted, recovered, missing or offline
///   product is skipped instead of guessed.
/// - **No network.** Speech runs with `requiresOnDeviceRecognition`; nothing here
///   can reach a server, and a machine without an on-device model simply produces
///   fewer passages.
/// - **No permission prompts.** A missing usage description or an undecided user
///   makes speech unavailable; authorization stays an explicit user action.
/// - **No plaintext cache.** Recognized words are returned and never written to
///   disk, logs or the thumbnail cache, and frames live only in memory.
/// - **Honest time.** A word that overlaps a recorded hole is dropped, never moved,
///   so a later word cannot pretend to be the one the user remembers.
public actor MediaEvidenceReader {
    /// Reader shared by the library, title generation and search.
    public static let shared = MediaEvidenceReader()

    /// Naming reads at most three speech chunks of twenty seconds per segment.
    static let namingSpeechChunkLimit = 3
    /// Naming reads at most sixty seconds of speech for the whole recording.
    static let namingSpeechSecondLimit: Double = 60
    /// Naming samples at most twelve frames for the whole recording.
    static let namingFrameLimit = 12
    /// A search read samples at most this many frames per dispatch.
    static let searchFrameLimit = 120
    /// A search read recognizes at most this many speech chunks per dispatch.
    static let searchSpeechChunkLimit = 120
    /// A search read recognizes at most this much speech per dispatch.
    static let searchSpeechSecondLimit: Double = 7_200

    private let speechAdapter = MediaSpeechAdapter()
    private let frameSampler = MediaFrameSampler()

    /// Creates a reader.
    public init() {}

    /// Reads evidence passages for one library row.
    ///
    /// - Parameters:
    ///   - group: Library row, automatic or manual. Each member session is checked
    ///     on its own; a manual group never borrows one session's rights for another.
    ///   - speech: Whether to transcribe audio on this machine.
    ///   - frames: Whether to recognize text from screen frames.
    ///   - full: `true` builds a search-sized sample; `false` uses the naming budget.
    /// - Returns: Passages whose `seconds` is a file position inside their segment.
    /// - Throws: ``MediaEvidenceError/sourceOffline`` when the row's media is gone,
    ///   ``PublishedSegmentAccessError`` when a segment cannot be verified, and
    ///   `CancellationError` when the caller cancels.
    public func read(
        group: LibraryRecordingGroup,
        speech: Bool,
        frames: Bool,
        full: Bool
    ) async throws -> [MediaPassage] {
        try await readReport(group: group, speech: speech, frames: frames, full: full).passages
    }

    /// Reads evidence and reports what was covered.
    ///
    /// - Parameters:
    ///   - group: Library row to read.
    ///   - speech: Whether to transcribe audio on this machine.
    ///   - frames: Whether to recognize text from screen frames.
    ///   - full: `true` builds a search-sized sample; `false` uses the naming budget.
    /// - Returns: The passages plus the coverage the caller should show.
    /// - Throws: The same errors as ``read(group:speech:frames:full:)``.
    public func readReport(
        group: LibraryRecordingGroup,
        speech: Bool,
        frames: Bool,
        full: Bool
    ) async throws -> MediaEvidenceReport {
        let speechAvailability = speechAdapter.availability()
        guard group.state != .offline else { throw MediaEvidenceError.sourceOffline }
        guard speech || frames else {
            return MediaEvidenceReport(
                passages: [],
                coveredSegmentIDs: [],
                skippedSegments: [],
                speech: speechAvailability,
                sampledFrameCount: 0,
                truncated: false
            )
        }
        var budget = MediaReadBudget(full: full, speech: speech, frames: frames)
        var accumulator = MediaReadAccumulator()
        let ocrLanguages = Self.ocrLanguages()
        let ordered = group.segments.sorted(by: Self.segmentOrder)
        for (position, segment) in ordered.enumerated() {
            try Task.checkCancellation()
            guard
                let plan = budget.plan(
                    for: segment,
                    layout: group.layout,
                    usableSpeech: speechAvailability.isAvailable,
                    remainingSegments: ordered.count - position
                )
            else {
                accumulator.skip(segment.id, reason: budget.skipReason(for: segment))
                continue
            }
            do {
                let outcome = try await readSegment(
                    plan,
                    group: group,
                    ocrLanguages: ocrLanguages
                )
                accumulator.record(outcome, plan: plan)
                budget.consume(plan)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                accumulator.skip(segment.id, reason: "unverified-source")
            }
        }
        accumulator.markTruncated(if: budget.exhausted)
        return accumulator.report(speech: speechAvailability)
    }

    /// Plays one passage while its lease is held.
    ///
    /// The URL handed to `play` is re-derived from the journal and re-verified
    /// inside the lease, so a passage from a previous read, an earlier search or a
    /// stale row can never open a different file. The lease is released when `play`
    /// returns, throws or the task is cancelled.
    ///
    /// - Parameters:
    ///   - group: Library row the passage belongs to.
    ///   - passage: Passage to play.
    ///   - play: Work that presents the media; it runs on the main actor so the UI
    ///     decides when audio actually starts.
    /// - Throws: ``MediaEvidenceError`` for an unusable passage, and
    ///   ``PublishedSegmentAccessError`` when the segment cannot be verified.
    public func withPlayback(
        group: LibraryRecordingGroup,
        passage: MediaPassage,
        play: @escaping @MainActor @Sendable (URL, Double) async -> Void
    ) async throws {
        guard group.state != .offline else { throw MediaEvidenceError.sourceOffline }
        guard passage.seconds.isFinite, passage.seconds >= 0 else {
            throw MediaEvidenceError.invalidPassageTime
        }
        guard let segment = group.segments.first(where: { $0.id == passage.segmentID }) else {
            throw MediaEvidenceError.segmentUnavailable
        }
        guard segment.state == .published else { throw MediaEvidenceError.segmentUnavailable }
        let journalRole = passage.journalAudioRole
        guard passage.isFrame || journalRole != nil else {
            throw MediaEvidenceError.unsupportedRole(passage.role)
        }
        try Task.checkCancellation()
        let request = VerifiedSegmentRequest(
            sessionID: segment.sessionID,
            segmentID: segment.id,
            audioRoles: journalRole.map { [$0] } ?? [],
            includesVideo: passage.isFrame
        )
        try await PublishedSegmentAccess.withVerifiedSegment(
            request,
            roots: group.roots,
            kind: group.kind,
            leaseDuration: 600
        ) { media in
            try Task.checkCancellation()
            let target = try Self.playbackTarget(
                passage: passage,
                journalRole: journalRole,
                media: media
            )
            await play(target.url, target.seconds)
        }
    }

    // MARK: Reading one segment

    private func readSegment(
        _ plan: MediaSegmentPlan,
        group: LibraryRecordingGroup,
        ocrLanguages: [String]
    ) async throws -> MediaSegmentOutcome {
        let request = VerifiedSegmentRequest(
            sessionID: plan.segment.sessionID,
            segmentID: plan.segment.id,
            audioRoles: plan.wantsSpeech ? plan.roles : [],
            includesVideo: plan.wantsFrames
        )
        let speechAdapter = self.speechAdapter
        let frameSampler = self.frameSampler
        return try await PublishedSegmentAccess.withVerifiedSegment(
            request,
            roots: group.roots,
            kind: group.kind,
            leaseDuration: 300
        ) { media in
            try await Self.readVerified(
                media: media,
                plan: plan,
                ocrLanguages: ocrLanguages,
                speechAdapter: speechAdapter,
                frameSampler: frameSampler
            )
        }
    }

    private static func readVerified(
        media: VerifiedSegmentMedia,
        plan: MediaSegmentPlan,
        ocrLanguages: [String],
        speechAdapter: MediaSpeechAdapter,
        frameSampler: MediaFrameSampler
    ) async throws -> MediaSegmentOutcome {
        try Task.checkCancellation()
        let timeline = MediaTimeline.Segment(
            index: media.segmentIndex,
            startSample: media.startSample,
            sampleCount: media.sampleCount,
            missingRanges: media.missingRanges
        )
        var outcome = MediaSegmentOutcome()
        if plan.wantsSpeech {
            outcome.passages = try await speechPassages(
                media: media,
                plan: plan,
                timeline: timeline,
                adapter: speechAdapter
            )
        }
        if plan.wantsFrames, let video = media.video {
            let frames = try await framePassages(
                media: media,
                plan: plan,
                video: video,
                ocrLanguages: ocrLanguages,
                sampler: frameSampler
            )
            outcome.passages.append(contentsOf: frames)
            outcome.sampledFrames = plan.frameTimes.count
        }
        return outcome
    }

    private static func speechPassages(
        media: VerifiedSegmentMedia,
        plan: MediaSegmentPlan,
        timeline: MediaTimeline.Segment,
        adapter: MediaSpeechAdapter
    ) async throws -> [MediaPassage] {
        var passages: [MediaPassage] = []
        for role in plan.roles {
            try Task.checkCancellation()
            guard let track = media.audioTrack(role: role) else { continue }
            let utterances: [MediaSpeechAdapter.Utterance]
            do {
                utterances = try await adapter.transcribe(
                    url: track.url,
                    trackID: track.trackID,
                    chunks: plan.chunks
                )
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as MediaSpeechError {
                // A wedged recognizer will wedge every later track too, so stop
                // instead of spending another timeout per role. Any other failure
                // leaves fewer passages, never a fabricated one.
                if case .timedOut = error { return passages }
                continue
            } catch {
                continue
            }
            passages.append(
                contentsOf: utterances.compactMap {
                    audioPassage(
                        utterance: $0,
                        track: track,
                        timeline: timeline,
                        role: role,
                        segmentID: media.segmentID
                    )
                }
            )
        }
        return passages
    }

    private static func framePassages(
        media: VerifiedSegmentMedia,
        plan: MediaSegmentPlan,
        video: VerifiedVideoTrack,
        ocrLanguages: [String],
        sampler: MediaFrameSampler
    ) async throws -> [MediaPassage] {
        do {
            let frames = try await sampler.sample(
                url: video.url,
                times: plan.frameTimes,
                languages: ocrLanguages
            )
            return frames.map {
                MediaPassage(
                    segmentID: media.segmentID,
                    role: MediaPassageRole.video,
                    seconds: $0.seconds,
                    text: $0.text
                )
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // Unreadable frames are a coverage gap the report already records.
            return []
        }
    }

    private static func audioPassage(
        utterance: MediaSpeechAdapter.Utterance,
        track: VerifiedAudioTrack,
        timeline: MediaTimeline.Segment,
        role: String,
        segmentID: UUID
    ) -> MediaPassage? {
        guard
            let range = try? MediaTimeline.sampleRange(
                fileSeconds: utterance.fileSeconds,
                durationSeconds: utterance.durationSeconds,
                segment: timeline,
                origin: track.mediaOriginSeconds
            ),
            let mapping = try? MediaTimeline.map(
                sampleRange: range,
                segment: timeline,
                origin: track.mediaOriginSeconds
            )
        else { return nil }
        let text = MediaTextNormalizer.normalize(utterance.text)
        guard !text.isEmpty else { return nil }
        return MediaPassage(
            segmentID: segmentID,
            role: MediaPassageRole.audio(role),
            seconds: mapping.fileSeconds,
            text: text
        )
    }

    private static func playbackTarget(
        passage: MediaPassage,
        journalRole: String?,
        media: VerifiedSegmentMedia
    ) throws -> (url: URL, seconds: Double) {
        if passage.isFrame {
            guard let video = media.video else { throw MediaEvidenceError.segmentUnavailable }
            return (video.url, min(passage.seconds, max(0, video.mediaDurationSeconds - 0.001)))
        }
        guard let journalRole, let track = media.audioTrack(role: journalRole) else {
            throw MediaEvidenceError.segmentUnavailable
        }
        return (track.url, min(passage.seconds, max(0, track.mediaDurationSeconds - 0.001)))
    }

    // MARK: Ordering

    static func segmentOrder(
        _ lhs: LibraryRecordingSegment,
        _ rhs: LibraryRecordingSegment
    ) -> Bool {
        if lhs.index == rhs.index { return lhs.id.uuidString < rhs.id.uuidString }
        return lhs.index < rhs.index
    }

    // MARK: Sampling plans

    /// Plans the file-time chunks one segment should be recognized from.
    ///
    /// Naming takes the beginning, middle and end of the segment, each at most
    /// twenty seconds and never overlapping. A search read walks the whole file in
    /// thirty-second chunks with a one-second overlap.
    ///
    /// - Parameters:
    ///   - duration: Segment duration in seconds.
    ///   - full: Whether this is a search read.
    ///   - chunkLimit: Remaining chunk allowance for this read.
    ///   - secondLimit: Remaining speech-seconds allowance for this read.
    /// - Returns: Chunks in file-time order.
    static func speechChunks(
        duration: Double,
        full: Bool,
        chunkLimit: Int,
        secondLimit: Double
    ) -> [MediaSpeechAdapter.Chunk] {
        guard duration > 1, chunkLimit > 0, secondLimit >= 1 else { return [] }
        if full {
            return searchChunks(duration: duration, chunkLimit: chunkLimit, secondLimit: secondLimit)
        }
        return namingChunks(duration: duration, chunkLimit: chunkLimit, secondLimit: secondLimit)
    }

    private static func searchChunks(
        duration: Double,
        chunkLimit: Int,
        secondLimit: Double
    ) -> [MediaSpeechAdapter.Chunk] {
        var chunks: [MediaSpeechAdapter.Chunk] = []
        var used = 0.0
        var start = 0.0
        while start < duration, chunks.count < chunkLimit {
            let length = min(30, duration - start)
            guard length >= 1, used + length <= secondLimit else { break }
            chunks.append(.init(startSeconds: start, durationSeconds: length))
            used += length
            start += 29
        }
        return chunks
    }

    private static func namingChunks(
        duration: Double,
        chunkLimit: Int,
        secondLimit: Double
    ) -> [MediaSpeechAdapter.Chunk] {
        let window: Double
        let starts: [Double]
        if duration > 60 {
            window = 20
            starts = [0, duration / 2 - window / 2, duration - window]
        } else {
            // Never count a short utterance twice just to fill three windows.
            let count = min(3, Int(duration.rounded(.down)))
            window = duration / Double(count)
            starts = (0..<count).map { Double($0) * window }
        }
        var chunks: [MediaSpeechAdapter.Chunk] = []
        var used = 0.0
        for start in starts {
            guard chunks.count < chunkLimit else { break }
            let clamped = min(max(0, start), max(0, duration - 1))
            let length = min(window, duration - clamped)
            guard length >= 1, used + length <= secondLimit else { break }
            chunks.append(.init(startSeconds: clamped, durationSeconds: length))
            used += length
        }
        return chunks
    }

    /// Plans the file times one segment should be sampled at.
    ///
    /// - Parameters:
    ///   - duration: Segment duration in seconds.
    ///   - full: Whether this is a search read.
    ///   - limit: Remaining frame allowance for this read.
    /// - Returns: File times in ascending order.
    static func frameTimes(duration: Double, full: Bool, limit: Int) -> [Double] {
        guard duration > 0.2, limit > 0 else { return [] }
        let safeEnd = max(0, duration - 0.05)
        if full {
            var times: [Double] = []
            var time = min(2.5, safeEnd)
            while times.count < limit {
                times.append(time)
                time += 5
                if time > safeEnd { break }
            }
            return times
        }
        let count = min(limit, Self.namingFrameLimit)
        return (0..<count).map { index in
            let fraction = (Double(index) + 0.5) / Double(count)
            return min(max(0, fraction * duration), safeEnd)
        }
    }

    /// Recognition languages for frame text, led by the user's own languages.
    ///
    /// - Returns: At most three Vision language identifiers.
    static func ocrLanguages() -> [String] {
        var result: [String] = []
        for code in Locale.preferredLanguages.prefix(2) {
            let lowered = code.lowercased()
            let mapped: String
            if lowered.hasPrefix("zh-hant") || lowered.hasPrefix("zh-tw") || lowered.hasPrefix("zh-hk") {
                mapped = "zh-Hant"
            } else if lowered.hasPrefix("zh") {
                mapped = "zh-Hans"
            } else if lowered.hasPrefix("ja") {
                mapped = "ja"
            } else if lowered.hasPrefix("ko") {
                mapped = "ko"
            } else {
                mapped = "en"
            }
            if !result.contains(mapped) { result.append(mapped) }
        }
        for fallback in ["zh-Hans", "en"] where !result.contains(fallback) {
            result.append(fallback)
        }
        return Array(result.prefix(3))
    }
}

/// What one segment should be read for.
struct MediaSegmentPlan: Sendable {
    let segment: LibraryRecordingSegment
    let roles: [String]
    let chunks: [MediaSpeechAdapter.Chunk]
    let frameTimes: [Double]

    var isEmpty: Bool { chunks.isEmpty && frameTimes.isEmpty }
    var wantsSpeech: Bool { !chunks.isEmpty }
    var wantsFrames: Bool { !frameTimes.isEmpty }
}

/// What one segment produced.
struct MediaSegmentOutcome: Sendable {
    var passages: [MediaPassage] = []
    var sampledFrames = 0
}

/// Per-read sampling allowance.
///
/// Naming and search share one background slot in the product, so the budgets live
/// here rather than at each call site: a caller cannot ask for more than the
/// contract allows by passing different flags.
struct MediaReadBudget {
    let full: Bool
    let speech: Bool
    let frames: Bool
    private(set) var speechChunksLeft: Int
    private(set) var speechSecondsLeft: Double
    private(set) var framesLeft: Int

    init(full: Bool, speech: Bool, frames: Bool) {
        func chunkLimit(_ full: Bool) -> Int {
            full
                ? MediaEvidenceReader.searchSpeechChunkLimit
                : MediaEvidenceReader.namingSpeechChunkLimit
        }
        func secondLimit(_ full: Bool) -> Double {
            full
                ? MediaEvidenceReader.searchSpeechSecondLimit
                : MediaEvidenceReader.namingSpeechSecondLimit
        }
        func frameLimit(_ full: Bool) -> Int {
            full
                ? MediaEvidenceReader.searchFrameLimit
                : MediaEvidenceReader.namingFrameLimit
        }
        self.full = full
        self.speech = speech
        self.frames = frames
        speechChunksLeft = chunkLimit(full)
        speechSecondsLeft = secondLimit(full)
        framesLeft = frames ? frameLimit(full) : 0
    }

    /// Plans one segment, or returns `nil` when there is nothing legal to read.
    ///
    /// The remaining allowance is shared between the segments still to read, so a
    /// long multi-segment recording does not spend the whole budget on segment one.
    ///
    /// - Parameters:
    ///   - segment: Segment to plan.
    ///   - layout: Audio layout the session was recorded with.
    ///   - usableSpeech: Whether on-device speech may run for this read.
    ///   - remainingSegments: Segments still to read, including this one.
    /// - Returns: The plan, or `nil` when the segment has nothing to read.
    func plan(
        for segment: LibraryRecordingSegment,
        layout: AudioOutputLayout,
        usableSpeech: Bool,
        remainingSegments: Int
    ) -> MediaSegmentPlan? {
        guard segment.state == .published, !segment.mediaURLs.isEmpty else { return nil }
        let share = max(1, remainingSegments)
        let roles = MediaPassageRole.preferredAudioRoles(
            journalRoles: segment.audioRoles,
            layout: layout
        )
        let wantsSpeech = usableSpeech && speech && !roles.isEmpty && speechChunksLeft > 0
        let wantsFrames = frames && segment.videoURL != nil && framesLeft > 0
        guard wantsSpeech || wantsFrames else { return nil }
        let chunks =
            wantsSpeech
            ? MediaEvidenceReader.speechChunks(
                duration: segment.duration,
                full: full,
                chunkLimit: max(1, speechChunksLeft / share),
                secondLimit: max(1, speechSecondsLeft / Double(share))
            )
            : []
        let times =
            wantsFrames
            ? MediaEvidenceReader.frameTimes(
                duration: segment.duration,
                full: full,
                limit: min(framesLeft, max(1, framesLeft / share))
            )
            : []
        let plan = MediaSegmentPlan(
            segment: segment,
            roles: roles,
            chunks: chunks,
            frameTimes: times
        )
        return plan.isEmpty ? nil : plan
    }

    mutating func consume(_ plan: MediaSegmentPlan) {
        speechChunksLeft = max(0, speechChunksLeft - plan.chunks.count)
        speechSecondsLeft = max(
            0,
            speechSecondsLeft - plan.chunks.reduce(0) { $0 + $1.durationSeconds }
        )
        framesLeft = max(0, framesLeft - plan.frameTimes.count)
    }

    func skipReason(for segment: LibraryRecordingSegment) -> String {
        if segment.state != .published || segment.mediaURLs.isEmpty { return "unpublished" }
        if speechChunksLeft == 0 && framesLeft == 0 { return "budget-exhausted" }
        return "no-requested-media"
    }

    /// Whether a budget, not the media, ended the read.
    var exhausted: Bool {
        (speech && speechSecondsLeft < 1 && speechChunksLeft == 0)
            || (frames && framesLeft == 0)
    }

    static func frameLimit(full: Bool) -> Int {
        full ? MediaEvidenceReader.searchFrameLimit : MediaEvidenceReader.namingFrameLimit
    }
}

/// Passages and coverage collected across segments.
struct MediaReadAccumulator {
    private var passages: [MediaPassage] = []
    private var covered: [UUID] = []
    private var skipped: [MediaEvidenceReport.SkippedSegment] = []
    private var seenKeys: Set<String> = []
    private var sampledFrames = 0
    private var truncated = false

    mutating func record(_ outcome: MediaSegmentOutcome, plan: MediaSegmentPlan) {
        covered.append(plan.segment.id)
        sampledFrames += outcome.sampledFrames
        for passage in outcome.passages {
            let key = MediaTextNormalizer.deduplicationKey(
                segmentID: passage.segmentID,
                role: passage.role,
                text: passage.text
            )
            guard seenKeys.insert(key).inserted else { continue }
            passages.append(passage)
        }
    }

    mutating func skip(_ segmentID: UUID, reason: String) {
        skipped.append(.init(segmentID: segmentID, reason: reason))
    }

    mutating func markTruncated(if needed: Bool) {
        if needed { truncated = true }
    }

    func report(speech: MediaSpeechAvailability) -> MediaEvidenceReport {
        MediaEvidenceReport(
            passages: passages.sorted(by: Self.passageOrder),
            coveredSegmentIDs: covered,
            skippedSegments: skipped,
            speech: speech,
            sampledFrameCount: sampledFrames,
            truncated: truncated
        )
    }

    static func passageOrder(_ lhs: MediaPassage, _ rhs: MediaPassage) -> Bool {
        if lhs.segmentID == rhs.segmentID {
            if lhs.seconds == rhs.seconds { return lhs.role < rhs.role }
            return lhs.seconds < rhs.seconds
        }
        return lhs.segmentID.uuidString < rhs.segmentID.uuidString
    }
}
