import CaptureCore
import Foundation

/// Bounded conversion between the recording session grid and a media file.
///
/// The capture layer records audio on a fixed 48 kHz session grid and gives every
/// segment a sample range on it. A published product starts its own file timeline
/// at a media origin, and its player knows nothing about the session grid. Mixing
/// the two is what produces "clicked 84.2 s, heard 14.2 s" bugs, so every
/// conversion goes through this type:
///
/// - segment-local time: seconds from the segment's first sample,
/// - file position: seconds a player seeks to inside one media file,
/// - session time: seconds from the start of the whole recording.
///
/// All sample arithmetic is 64-bit integer math with overflow checks. A range that
/// is empty, out of bounds, or overlaps a recorded hole is rejected instead of
/// clamped, so later words never shift forward to hide a gap.
public struct MediaTimeline: Sendable, Hashable {
    /// Fixed sample rate of the session grid.
    public static let sessionSampleRate: Int64 = 48_000

    /// Largest value accepted for a segment or a media origin.
    ///
    /// Eight hours is far above a real recording and keeps a corrupt journal from
    /// driving a Double conversion or a seek to a nonsensical position.
    public static let maximumSeconds: Double = 8 * 60 * 60

    /// The segment facts needed to place a passage.
    public struct Segment: Sendable, Hashable {
        /// Zero-based publication index of the segment.
        public let index: Int
        /// First sample of the segment on the session grid.
        public let startSample: Int64
        /// Number of samples the segment covers.
        public let sampleCount: Int64
        /// Session-grid ranges the active tracks do not cover.
        public let missingRanges: [RecordingSampleRange]

        /// Creates the segment description.
        ///
        /// - Parameters:
        ///   - index: Publication index.
        ///   - startSample: First sample on the session grid.
        ///   - sampleCount: Covered sample count.
        ///   - missingRanges: Session-grid gaps.
        public init(
            index: Int,
            startSample: Int64,
            sampleCount: Int64,
            missingRanges: [RecordingSampleRange]
        ) {
            self.index = index
            self.startSample = startSample
            self.sampleCount = sampleCount
            self.missingRanges = missingRanges
        }
    }

    /// One resolved position for a sample range.
    public struct Mapping: Sendable, Hashable {
        /// The session-grid range that was mapped.
        public let sampleRange: RecordingSampleRange
        /// Seconds from the segment's first sample.
        public let inSegmentSeconds: Double
        /// Seconds a player seeks to inside the segment's media file.
        public let fileSeconds: Double
        /// Seconds from the start of the whole recording.
        public let sessionSeconds: Double

        /// Creates a mapping.
        ///
        /// - Parameters:
        ///   - sampleRange: The mapped session-grid range.
        ///   - inSegmentSeconds: Segment-local seconds.
        ///   - fileSeconds: File position in seconds.
        ///   - sessionSeconds: Session time in seconds.
        public init(
            sampleRange: RecordingSampleRange,
            inSegmentSeconds: Double,
            fileSeconds: Double,
            sessionSeconds: Double
        ) {
            self.sampleRange = sampleRange
            self.inSegmentSeconds = inSegmentSeconds
            self.fileSeconds = fileSeconds
            self.sessionSeconds = sessionSeconds
        }
    }

    /// Why a range cannot be placed.
    public enum MappingError: Error, Equatable, Sendable {
        /// The segment description itself is unusable.
        case invalidSegment
        /// The range is empty, so it names no word.
        case emptyRange
        /// The range starts before the segment does.
        case negativeOffset
        /// The range extends past the segment's coverage.
        case outOfBounds
        /// The range overlaps a hole where no track recorded anything.
        case overlapsMissingAudio
        /// The media origin is not a finite, non-negative duration.
        case invalidOrigin
        /// The file position would be negative or not finite.
        case invalidFileTime
    }

    /// Maps a session-grid sample range to segment, file and session seconds.
    ///
    /// - Parameters:
    ///   - sampleRange: Range on the 48 kHz session grid; the range is session-global,
    ///     matching how ``RecordingSampleRange`` is journaled for missing audio.
    ///   - segment: Segment that should contain the range.
    ///   - origin: Media origin of the segment's track, in seconds.
    /// - Returns: The mapped position.
    /// - Throws: A ``MappingError`` when the range is empty, out of bounds, or
    ///   overlaps a recorded hole.
    public static func map(
        sampleRange: RecordingSampleRange,
        segment: Segment,
        origin: Double
    ) throws -> Mapping {
        guard segment.index >= 0, segment.startSample >= 0, segment.sampleCount > 0,
            segment.sampleCount <= sampleLimit
        else { throw MappingError.invalidSegment }
        guard origin.isFinite, origin >= 0, origin <= maximumSeconds else {
            throw MappingError.invalidOrigin
        }
        guard sampleRange.sampleCount > 0, sampleRange.sampleCount <= sampleLimit else {
            throw MappingError.emptyRange
        }
        guard sampleRange.startSample >= 0 else { throw MappingError.negativeOffset }
        let (rangeEnd, rangeOverflow) = sampleRange.startSample
            .addingReportingOverflow(sampleRange.sampleCount)
        guard !rangeOverflow else { throw MappingError.outOfBounds }
        let (segmentEnd, segmentOverflow) = segment.startSample
            .addingReportingOverflow(segment.sampleCount)
        guard !segmentOverflow else { throw MappingError.invalidSegment }
        guard sampleRange.startSample >= segment.startSample, rangeEnd <= segmentEnd else {
            throw MappingError.outOfBounds
        }
        for gap in segment.missingRanges {
            guard gap.startSample >= 0, gap.sampleCount > 0, gap.sampleCount <= sampleLimit else {
                throw MappingError.invalidSegment
            }
            let (gapEnd, gapOverflow) = gap.startSample.addingReportingOverflow(gap.sampleCount)
            guard !gapOverflow else { throw MappingError.invalidSegment }
            if sampleRange.startSample < gapEnd, gap.startSample < rangeEnd {
                throw MappingError.overlapsMissingAudio
            }
        }
        let offset = sampleRange.startSample - segment.startSample
        let inSegmentSeconds = Double(offset) / Double(sessionSampleRate)
        let fileSeconds = origin + inSegmentSeconds
        guard fileSeconds.isFinite, fileSeconds >= 0 else { throw MappingError.invalidFileTime }
        return Mapping(
            sampleRange: sampleRange,
            inSegmentSeconds: inSegmentSeconds,
            fileSeconds: fileSeconds,
            sessionSeconds: Double(sampleRange.startSample) / Double(sessionSampleRate)
        )
    }

    /// Converts a file-timed span into a session-grid range.
    ///
    /// Speech recognition reports positions on the file timeline it was given, so
    /// this is the only place that decides which samples a word covers. The result
    /// still has to be validated with ``map(sampleRange:segment:origin:)`` before it
    /// is used, which is what rejects words that fall into a recorded hole.
    ///
    /// - Parameters:
    ///   - fileSeconds: Start of the span as a file position in seconds.
    ///   - durationSeconds: Length of the span in seconds.
    ///   - segment: Segment that should contain the span.
    ///   - origin: Media origin of the segment's track, in seconds.
    /// - Returns: The session-grid range the span covers.
    /// - Throws: A ``MappingError`` when the span is not usable.
    public static func sampleRange(
        fileSeconds: Double,
        durationSeconds: Double,
        segment: Segment,
        origin: Double
    ) throws -> RecordingSampleRange {
        guard origin.isFinite, origin >= 0, origin <= maximumSeconds else {
            throw MappingError.invalidOrigin
        }
        guard fileSeconds.isFinite, fileSeconds >= 0, fileSeconds <= maximumSeconds else {
            throw MappingError.invalidFileTime
        }
        guard durationSeconds.isFinite, durationSeconds > 0, durationSeconds <= maximumSeconds else {
            throw MappingError.emptyRange
        }
        let inSegmentSeconds = fileSeconds - origin
        guard inSegmentSeconds.isFinite, inSegmentSeconds >= 0 else {
            throw MappingError.invalidFileTime
        }
        guard inSegmentSeconds <= maximumSeconds else { throw MappingError.outOfBounds }
        let offset = Int64((inSegmentSeconds * Double(sessionSampleRate)).rounded())
        let count = max(1, Int64((durationSeconds * Double(sessionSampleRate)).rounded()))
        guard offset >= 0, offset <= segment.sampleCount else { throw MappingError.outOfBounds }
        let (start, overflow) = segment.startSample.addingReportingOverflow(offset)
        guard !overflow else { throw MappingError.outOfBounds }
        return RecordingSampleRange(startSample: start, sampleCount: count)
    }

    /// Converts a file position to segment-local seconds.
    ///
    /// - Parameters:
    ///   - fileSeconds: File position in seconds.
    ///   - origin: Media origin of the segment's track, in seconds.
    /// - Returns: Seconds from the segment's first sample, or `nil` when the input is
    ///   not a usable finite value before the origin.
    public static func inSegmentSeconds(fileSeconds: Double, origin: Double) -> Double? {
        guard fileSeconds.isFinite, fileSeconds >= 0, origin.isFinite, origin >= 0 else { return nil }
        let value = fileSeconds - origin
        guard value.isFinite, value >= 0 else { return nil }
        return value
    }

    /// Upper bound for a sample count, chosen so seconds and samples stay exact
    /// inside `Int64` and inside a `Double`.
    static let sampleLimit: Int64 = Int64(maximumSeconds) * sessionSampleRate
}
