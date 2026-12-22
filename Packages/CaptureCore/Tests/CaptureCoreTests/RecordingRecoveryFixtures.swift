import AVFoundation
import CoreMedia
import CoreVideo
import CryptoKit
import Foundation

@testable import CaptureCore

/// Builders shared by the recovery catalog and adoption tests.
enum RecordingRecoveryFixtures {
    /// Creates one isolated recording root with a `.SnapGlassSessions` folder.
    static func makeRoot(_ name: String) throws -> URL {
        let root = TestTemporaryDirectory.root(name)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent(".SnapGlassSessions", isDirectory: true),
            withIntermediateDirectories: true
        )
        return root
    }

    /// Index cache location for a test root.
    static func indexURL(root: URL) -> URL {
        root.appendingPathComponent(".SnapGlassSessions/recording-index.json")
    }

    /// Creates the session directory for `sessionID` under `root`.
    static func makeSessionDirectory(root: URL, sessionID: UUID) throws -> URL {
        let directory =
            root
            .appendingPathComponent(".SnapGlassSessions", isDirectory: true)
            .appendingPathComponent(sessionID.uuidString.lowercased(), isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// Writes a real, decodable 48 kHz / 2-channel CAF of `seconds` length.
    @discardableResult
    static func writeSilentCAF(at url: URL, seconds: Double = 1) throws -> URL {
        guard
            let format = AVAudioFormat(
                standardFormatWithSampleRate: 48_000,
                channels: 2
            )
        else {
            throw FixtureError.audioFormatUnavailable
        }
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let frames = AVAudioFrameCount((seconds * 48_000).rounded())
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else {
            throw FixtureError.audioBufferUnavailable
        }
        buffer.frameLength = frames
        try file.write(from: buffer)
        return url
    }

    /// Fixture construction failures.
    enum FixtureError: Error {
        case audioFormatUnavailable
        case audioBufferUnavailable
        case videoPixelBufferFailed(CVReturn)
        case videoFormatFailed(OSStatus)
        case videoSampleBufferFailed(OSStatus)
    }

    /// Registers a session through the real ledger and returns its session root.
    @discardableResult
    static func makeRegisteredSession(
        root: URL,
        sessionID: UUID,
        kind: RecordingKind = .audio,
        layout: AudioOutputLayout = .mixed
    ) async throws -> URL {
        let sessionRoot = try makeSessionDirectory(root: root, sessionID: sessionID)
        let ledger = try RecordingSessionLedger(
            sessionRoot: sessionRoot,
            indexURL: indexURL(root: root),
            sessionID: sessionID
        )
        try await ledger.register(
            RecordingSessionRecord(
                id: sessionID,
                kind: kind,
                layout: layout,
                startedAt: Date(timeIntervalSince1970: 1_800_000_000),
                segments: []
            ))
        return sessionRoot
    }

    /// Registers a session, writes a CAF, and journals one valid checkpoint for segment 0.
    static func makeCheckpointedSession(
        root: URL,
        sessionID: UUID,
        seconds: Double = 1
    ) async throws {
        let sessionRoot = try await makeRegisteredSession(root: root, sessionID: sessionID)
        let ledger = try RecordingSessionLedger(
            sessionRoot: sessionRoot,
            indexURL: indexURL(root: root),
            sessionID: sessionID
        )
        try await ledger.commit(
            checkpoint(in: sessionRoot, seconds: seconds)
        )
    }

    /// Writes a CAF inside `segment-*/` and returns the commit that journals it.
    static func checkpoint(in sessionRoot: URL, seconds: Double = 1) throws -> CheckpointCommit {
        let segmentDirectory = sessionRoot.appendingPathComponent("segment-00000000", isDirectory: true)
        try FileManager.default.createDirectory(at: segmentDirectory, withIntermediateDirectories: true)
        let caf = segmentDirectory.appendingPathComponent("mixed-0001.caf")
        try writeSilentCAF(at: caf, seconds: seconds)
        return CheckpointCommit(
            checkpointID: UUID(),
            segmentIndex: 0,
            range: SampleRange(startSample: 0, sampleCount: Int64((seconds * 48_000).rounded())),
            trackURLs: [.mixed: caf],
            committedAt: Date()
        )
    }

    /// Corrupts a session journal so replay must reject it.
    static func corruptJournal(sessionRoot: URL) throws {
        try Data("{\"core\":{\"payload\":".utf8).write(
            to: sessionRoot.appendingPathComponent("journal.ndjson")
        )
    }

    /// Writes a real, decodable video-only MP4 chunk of `seconds` length.
    @discardableResult
    static func writeVideoChunk(
        at url: URL,
        seconds: Double = 1,
        baseSeconds: Double = 0
    ) async throws -> URL {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        let dimensions = CGSize(width: 64, height: 64)
        let bridge = try ScreenVideoWriterBridge(
            destinationURL: url,
            configuration: RecordingConfiguration(resolutionLimit: dimensions),
            dimensions: dimensions
        )
        let fps = 30
        let frameCount = max(1, Int((seconds * Double(fps)).rounded()))
        let baseFrame = Int((baseSeconds * Double(fps)).rounded())
        for index in 0..<frameCount {
            let sample = try makeVideoSample(
                dimensions: dimensions, frameIndex: baseFrame + index, fps: fps
            )
            _ = try bridge.append(video: sample)
        }
        _ = try await bridge.finish()
        return url
    }

    /// Commits one closed screen checkpoint with a real video chunk and audio tracks.
    @discardableResult
    // swiftlint:disable:next function_parameter_count
    static func commitScreenCheckpoint(
        ledger: RecordingSessionLedger,
        sessionRoot: URL,
        segmentIndex: Int,
        chunkIndex: Int,
        startSample: Int64,
        sampleCount: Int64,
        audioRoles: [RecordingTrackRole] = [.system],
        videoReadable: Bool = true
    ) async throws -> ScreenCheckpointRecord {
        let segmentDirectory = sessionRoot.appendingPathComponent(
            String(format: "segment-%08d", segmentIndex), isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: segmentDirectory, withIntermediateDirectories: true
        )
        let videoURL = segmentDirectory.appendingPathComponent(
            String(format: "chunk-%08d.mp4", chunkIndex)
        )
        if videoReadable {
            _ = try await writeVideoChunk(
                at: videoURL,
                seconds: Double(sampleCount) / 48_000,
                baseSeconds: Double(startSample) / 48_000
            )
        } else {
            try Data("not a video".utf8).write(to: videoURL)
        }
        let videoRelative = try RecordingLedgerFileSystem.validateChild(
            videoURL, under: sessionRoot
        )
        var hashes = [videoRelative: try RecordingLedgerFileSystem.sha256(of: videoURL)]
        var trackFiles: [String: String] = [:]
        var tracks: [RecordingTrackCoverage] = []
        for role in audioRoles {
            let roleName = roleToken(role)
            let cafURL = segmentDirectory.appendingPathComponent(
                "\(roleName)-\(String(format: "%04d", chunkIndex + 1)).caf"
            )
            try writeSilentCAF(at: cafURL, seconds: Double(sampleCount) / 48_000)
            let relative = try RecordingLedgerFileSystem.validateChild(
                cafURL, under: sessionRoot
            )
            trackFiles[roleName] = relative
            hashes[relative] = try RecordingLedgerFileSystem.sha256(of: cafURL)
            tracks.append(
                RecordingTrackCoverage(
                    role: roleName,
                    sampleRate: 48_000,
                    channelCount: 2,
                    wasActive: true,
                    firstSample: startSample,
                    lastSample: startSample + sampleCount,
                    missingRanges: [],
                    writerSynthesizedSilenceFrames: 0
                ))
        }
        let audioCheckpoint: ScreenAudioCheckpointDTO? =
            audioRoles.isEmpty
            ? nil
            : ScreenAudioCheckpointDTO(
                checkpointID: UUID(),
                segmentIndex: segmentIndex,
                startSample: startSample,
                sampleCount: sampleCount,
                trackFiles: trackFiles,
                committedAt: Date(timeIntervalSince1970: 1_800_000_001)
            )
        let coverage = RecordingSegmentCoverage(
            segmentIndex: segmentIndex,
            segmentStartSample: startSample,
            segmentEndSample: startSample + sampleCount,
            tracks: tracks
        )
        let record = ScreenCheckpointRecord(
            segmentIndex: segmentIndex,
            chunkIndex: chunkIndex,
            videoURL: videoURL,
            videoRange: RecordingSampleRange(startSample: startSample, sampleCount: sampleCount),
            audioCheckpoint: audioCheckpoint,
            coverage: coverage,
            contentHashes: hashes
        )
        try await ledger.commitScreenCheckpoint(record)
        return record
    }

    /// Commits one audio checkpoint with a real CAF per requested role.
    @discardableResult
    // swiftlint:disable:next function_parameter_count
    static func commitAudioCheckpoint(
        ledger: RecordingSessionLedger,
        sessionRoot: URL,
        segmentIndex: Int,
        ordinal: Int,
        startSample: Int64,
        sampleCount: Int64,
        roles: [RecordingTrackRole] = [.mixed]
    ) async throws -> CheckpointCommit {
        let segmentDirectory = sessionRoot.appendingPathComponent(
            String(format: "segment-%08d", segmentIndex), isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: segmentDirectory, withIntermediateDirectories: true
        )
        var trackURLs: [RecordingTrackRole: URL] = [:]
        for role in roles {
            let url = segmentDirectory.appendingPathComponent(
                "\(roleToken(role))-\(String(format: "%04d", ordinal)).caf"
            )
            try writeSilentCAF(at: url, seconds: Double(sampleCount) / 48_000)
            trackURLs[role] = url
        }
        let commit = CheckpointCommit(
            checkpointID: UUID(),
            segmentIndex: segmentIndex,
            range: SampleRange(startSample: startSample, sampleCount: sampleCount),
            trackURLs: trackURLs,
            committedAt: Date(timeIntervalSince1970: 1_800_000_001)
        )
        try await ledger.commit(commit)
        return commit
    }

    /// Journals one ordinary published screen segment in the recording root.
    @discardableResult
    // swiftlint:disable:next function_parameter_count
    static func publishScreenSegment(
        root: URL,
        ledger: RecordingSessionLedger,
        sessionID: UUID,
        segmentIndex: Int,
        startSample: Int64,
        sampleCount: Int64,
        sourceURL: URL
    ) async throws -> PublishedSegment {
        let segmentID = UUID()
        let finalURL = root.appendingPathComponent(
            "recording-\(sessionID.uuidString.lowercased())-\(String(format: "%02d", segmentIndex)).mp4"
        )
        let stagingURL = root.appendingPathComponent(
            ".recording-\(sessionID.uuidString.lowercased())-\(String(format: "%02d", segmentIndex)).partial.mp4"
        )
        try FileManager.default.copyItem(at: sourceURL, to: stagingURL)
        let hash = try RecordingLedgerFileSystem.sha256(of: stagingURL)
        let coverage = RecordingSegmentCoverage(
            segmentIndex: segmentIndex,
            segmentStartSample: startSample,
            segmentEndSample: startSample + sampleCount,
            tracks: []
        )
        let intent = RecordingPublishIntent(
            segmentID: segmentID,
            segmentIndex: segmentIndex,
            reservedFinalURL: finalURL,
            stagingURL: stagingURL,
            isDirectory: false,
            contentHashes: [finalURL.lastPathComponent: hash],
            effectiveRange: RecordingSampleRange(
                startSample: startSample, sampleCount: sampleCount
            ),
            coverage: coverage
        )
        try await ledger.recordPublishIntent(intent)
        try FileManager.default.moveItem(at: stagingURL, to: finalURL)
        let segment = PublishedSegment(
            id: segmentID,
            index: segmentIndex,
            files: ["mixed": finalURL.lastPathComponent],
            startSample: startSample,
            sampleCount: sampleCount,
            trackMap: ["mixed": 0],
            missingRanges: [],
            state: .published,
            videoURL: finalURL,
            videoTrackIndex: 0
        )
        try await ledger.markPublished(segment)
        return segment
    }

    /// Appends one hash-chained journal payload, for legacy-journal replay tests.
    @discardableResult
    static func appendJournalPayload(
        _ payload: LedgerJournalPayload,
        sessionRoot: URL
    ) throws -> LedgerJournalLine {
        let journalURL = sessionRoot.appendingPathComponent("journal.ndjson")
        let data = try Data(contentsOf: journalURL)
        var sequence: UInt64 = 0
        var previousHash = String(repeating: "0", count: 64)
        for bytes in data.split(separator: 0x0A, omittingEmptySubsequences: true) {
            let line = try JSONDecoder().decode(LedgerJournalLine.self, from: Data(bytes))
            sequence = line.core.sequence
            previousHash = line.hash
        }
        let core = LedgerJournalCore(
            schemaVersion: 1,
            sequence: sequence + 1,
            previousHash: previousHash,
            payload: payload
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let coreData = try encoder.encode(core)
        let hash = SHA256.hash(data: coreData).map { String(format: "%02x", $0) }.joined()
        let line = LedgerJournalLine(core: core, hash: hash)
        let lineData = try encoder.encode(line) + Data([0x0A])
        let handle = try FileHandle(forWritingTo: journalURL)
        defer { try? handle.close() }
        _ = try handle.seekToEnd()
        try handle.write(contentsOf: lineData)
        return line
    }

    private static func roleToken(_ role: RecordingTrackRole) -> String {
        switch role {
        case .mixed: "mixed"
        case .system: "system"
        case .microphone: "microphone"
        }
    }

    private static func makeVideoSample(
        dimensions: CGSize,
        frameIndex: Int,
        fps: Int
    ) throws -> CMSampleBuffer {
        let attributes: [CFString: Any] = [
            kCVPixelBufferIOSurfacePropertiesKey: [CFString: Any]()
        ]
        var pixelBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            Int(dimensions.width),
            Int(dimensions.height),
            kCVPixelFormatType_32BGRA,
            attributes as CFDictionary,
            &pixelBuffer
        )
        guard status == kCVReturnSuccess, let pixelBuffer else {
            throw FixtureError.videoPixelBufferFailed(status)
        }
        var formatDescription: CMVideoFormatDescription?
        let formatStatus = CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescriptionOut: &formatDescription
        )
        guard formatStatus == noErr, let formatDescription else {
            throw FixtureError.videoFormatFailed(formatStatus)
        }
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: CMTimeScale(fps)),
            presentationTimeStamp: CMTime(value: CMTimeValue(frameIndex), timescale: CMTimeScale(fps)),
            decodeTimeStamp: .invalid
        )
        var sampleBuffer: CMSampleBuffer?
        let bufferStatus = CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescription: formatDescription,
            sampleTiming: &timing,
            sampleBufferOut: &sampleBuffer
        )
        guard bufferStatus == noErr, let sampleBuffer else {
            throw FixtureError.videoSampleBufferFailed(bufferStatus)
        }
        return sampleBuffer
    }
}
