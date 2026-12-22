import Foundation
import Testing

@testable import CaptureCore

struct RecordingRecoveryCatalogTests {
    @Test func registerOnlySessionWithCAFIsDiscovered() async throws {
        let root = try RecordingRecoveryFixtures.makeRoot("S3-Catalog-RegisterOnly")
        defer { try? FileManager.default.removeItem(at: root) }
        let sessionID = UUID()
        let sessionRoot = try await RecordingRecoveryFixtures.makeRegisteredSession(
            root: root, sessionID: sessionID
        )
        let segmentDirectory = sessionRoot.appendingPathComponent("segment-00000000", isDirectory: true)
        try FileManager.default.createDirectory(at: segmentDirectory, withIntermediateDirectories: true)
        let caf = segmentDirectory.appendingPathComponent("mixed-0001.caf")
        try RecordingRecoveryFixtures.writeSilentCAF(at: caf, seconds: 2)

        let recordings = await RecordingRecoveryCatalog.scan(recordingRoot: root)

        #expect(recordings.count == 1)
        let recording = try #require(recordings.first)
        #expect(recording.id == sessionID)
        #expect(recording.kind == .audio)
        #expect(recording.condition == .unregistered)
        #expect(recording.materials == [caf])
        #expect(abs(recording.duration - 2) < 0.01)
        #expect(recording.discardedByteCount == 0)
    }

    @Test func sessionWithCheckpointButNoPublishIsInterrupted() async throws {
        let root = try RecordingRecoveryFixtures.makeRoot("S3-Catalog-Checkpoint")
        defer { try? FileManager.default.removeItem(at: root) }
        let sessionID = UUID()
        try await RecordingRecoveryFixtures.makeCheckpointedSession(
            root: root, sessionID: sessionID, seconds: 1.5
        )

        let recordings = await RecordingRecoveryCatalog.scan(recordingRoot: root)

        let recording = try #require(recordings.first)
        #expect(recording.id == sessionID)
        #expect(recording.condition == .interrupted)
        #expect(abs(recording.duration - 1.5) < 0.01)
        #expect(recording.materials.count == 1)
    }

    @Test func zeroByteVideoIsNotRecoverable() async throws {
        let root = try RecordingRecoveryFixtures.makeRoot("S3-Catalog-ZeroByte")
        defer { try? FileManager.default.removeItem(at: root) }
        let sessionID = UUID()
        let sessionRoot = try await RecordingRecoveryFixtures.makeRegisteredSession(
            root: root, sessionID: sessionID, kind: .screen, layout: .separateTracks
        )
        let segmentDirectory = sessionRoot.appendingPathComponent("segment-00000000", isDirectory: true)
        try FileManager.default.createDirectory(at: segmentDirectory, withIntermediateDirectories: true)
        try Data().write(to: segmentDirectory.appendingPathComponent("chunk-00000000.mp4"))

        let recordings = await RecordingRecoveryCatalog.scan(recordingRoot: root)

        #expect(recordings.isEmpty)
    }

    @Test func corruptJournalIsSkippedWithoutHidingOtherSessions() async throws {
        let root = try RecordingRecoveryFixtures.makeRoot("S3-Catalog-Corrupt")
        defer { try? FileManager.default.removeItem(at: root) }
        let healthyID = UUID()
        let sessionRoot = try await RecordingRecoveryFixtures.makeRegisteredSession(
            root: root, sessionID: healthyID
        )
        let segmentDirectory = sessionRoot.appendingPathComponent("segment-00000000", isDirectory: true)
        try FileManager.default.createDirectory(at: segmentDirectory, withIntermediateDirectories: true)
        try RecordingRecoveryFixtures.writeSilentCAF(
            at: segmentDirectory.appendingPathComponent("mixed-0001.caf"), seconds: 1
        )

        let corruptID = UUID()
        let corruptRoot = try await RecordingRecoveryFixtures.makeRegisteredSession(
            root: root, sessionID: corruptID
        )
        try RecordingRecoveryFixtures.corruptJournal(sessionRoot: corruptRoot)

        let recordings = await RecordingRecoveryCatalog.scan(recordingRoot: root)

        #expect(recordings.count == 1)
        #expect(recordings.first?.id == healthyID)
    }

    @Test func scanDoesNotModifyTheSessionDirectory() async throws {
        let root = try RecordingRecoveryFixtures.makeRoot("S3-Catalog-ReadOnly")
        defer { try? FileManager.default.removeItem(at: root) }
        let sessionID = UUID()
        let sessionRoot = try await RecordingRecoveryFixtures.makeRegisteredSession(
            root: root, sessionID: sessionID
        )
        let segmentDirectory = sessionRoot.appendingPathComponent("segment-00000000", isDirectory: true)
        try FileManager.default.createDirectory(at: segmentDirectory, withIntermediateDirectories: true)
        let caf = try RecordingRecoveryFixtures.writeSilentCAF(
            at: segmentDirectory.appendingPathComponent("mixed-0001.caf"), seconds: 1
        )
        let journalURL = sessionRoot.appendingPathComponent("journal.ndjson")
        let journalBefore = try Data(contentsOf: journalURL)

        _ = await RecordingRecoveryCatalog.scan(recordingRoot: root)

        #expect(try Data(contentsOf: journalURL) == journalBefore)
        #expect(FileManager.default.fileExists(atPath: caf.path))
    }

    @Test func publishedSessionIsNotOfferedAgain() async throws {
        let root = try RecordingRecoveryFixtures.makeRoot("S3-Catalog-Published")
        defer { try? FileManager.default.removeItem(at: root) }
        let sessionID = UUID()
        let sessionRoot = try await RecordingRecoveryFixtures.makeRegisteredSession(
            root: root, sessionID: sessionID
        )
        let segmentDirectory = sessionRoot.appendingPathComponent("segment-00000000", isDirectory: true)
        try FileManager.default.createDirectory(at: segmentDirectory, withIntermediateDirectories: true)
        try RecordingRecoveryFixtures.writeSilentCAF(
            at: segmentDirectory.appendingPathComponent("mixed-0001.caf"), seconds: 1
        )
        let initial = await RecordingRecoveryCatalog.scan(recordingRoot: root)
        let recording = try #require(initial.first)
        _ = try await RecordingRecoveryAdoption.adopt(
            recording,
            recordingRoot: root,
            indexURL: RecordingRecoveryFixtures.indexURL(root: root)
        )

        let afterAdoption = await RecordingRecoveryCatalog.scan(recordingRoot: root)

        #expect(afterAdoption.isEmpty)
    }

    @Test func missingRootReturnsEmptyList() async {
        let missing = FileManager.default.temporaryDirectory
            .appendingPathComponent("snapglass-missing-\(UUID().uuidString)", isDirectory: true)
        let recordings = await RecordingRecoveryCatalog.scan(recordingRoot: missing)
        #expect(recordings.isEmpty)
    }

    @Test
    // swiftlint:disable:next function_body_length
    func publishedPrefixDoesNotHideLaterCommittedScreenChunks() async throws {
        let root = try RecordingRecoveryFixtures.makeRoot("S3-Catalog-PublishedPrefix")
        defer { try? FileManager.default.removeItem(at: root) }
        let sessionID = UUID()
        let sessionRoot = try await RecordingRecoveryFixtures.makeRegisteredSession(
            root: root, sessionID: sessionID, kind: .screen, layout: .separateTracks
        )
        let indexURL = RecordingRecoveryFixtures.indexURL(root: root)
        let ledger = try RecordingSessionLedger(
            sessionRoot: sessionRoot, indexURL: indexURL, sessionID: sessionID
        )
        let publishedChunk = try await RecordingRecoveryFixtures.commitScreenCheckpoint(
            ledger: ledger, sessionRoot: sessionRoot,
            segmentIndex: 0, chunkIndex: 0,
            startSample: 0, sampleCount: 48_000, audioRoles: [.system]
        )
        _ = try await RecordingRecoveryFixtures.publishScreenSegment(
            root: root, ledger: ledger, sessionID: sessionID,
            segmentIndex: 0, startSample: 0, sampleCount: 48_000,
            sourceURL: publishedChunk.videoURL
        )
        let firstLaterChunk = try await RecordingRecoveryFixtures.commitScreenCheckpoint(
            ledger: ledger, sessionRoot: sessionRoot,
            segmentIndex: 1, chunkIndex: 0,
            startSample: 48_000, sampleCount: 48_000,
            audioRoles: [.system, .microphone]
        )
        let secondLaterChunk = try await RecordingRecoveryFixtures.commitScreenCheckpoint(
            ledger: ledger, sessionRoot: sessionRoot,
            segmentIndex: 1, chunkIndex: 1,
            startSample: 96_000, sampleCount: 48_000,
            audioRoles: [.system]
        )
        let segmentDirectory = sessionRoot.appendingPathComponent("segment-00000001")
        let activeChunk = segmentDirectory.appendingPathComponent("chunk-00000002.mp4")
        try Data("active uncommitted chunk".utf8).write(to: activeChunk)

        let recordings = await RecordingRecoveryCatalog.scan(recordingRoot: root)
        let recording = try #require(recordings.first)
        #expect(recordings.count == 1)
        #expect(recording.id == sessionID)
        #expect(recording.kind == .screen)
        #expect(recording.condition == .interrupted)
        #expect(abs(recording.duration - 2) < 0.01)
        #expect(recording.materials.contains(firstLaterChunk.videoURL))
        #expect(recording.materials.contains(secondLaterChunk.videoURL))
        #expect(!recording.materials.contains(activeChunk))
        #expect(!recording.materials.contains(publishedChunk.videoURL))

        let outcome = try await RecordingRecoveryAdoption.adoptWithOutcome(
            recording, recordingRoot: root, indexURL: indexURL
        )
        let segments = outcome.record.segments.sorted { $0.index < $1.index }
        #expect(outcome.recoveredSegmentCount == 2)
        #expect(!outcome.hasUnprocessedMedia)
        #expect(outcome.unprocessedMediaURLs.isEmpty)
        #expect(segments.map(\.index) == [0, 1, 2])
        #expect(segments.allSatisfy { $0.state == .published })
        #expect(segments[0].index == 0)
        #expect(segments[0].videoURL?.standardizedFileURL != publishedChunk.videoURL.standardizedFileURL)
        #expect(segments[1].videoURL == firstLaterChunk.videoURL)
        #expect(segments[1].files["system"] == "segment-00000001/system-0001.caf")
        #expect(segments[1].files["microphone"] == "segment-00000001/microphone-0001.caf")
        #expect(segments[1].startSample == 0)
        #expect(segments[1].sampleCount == 48_000)
        #expect(segments[2].videoURL == secondLaterChunk.videoURL)
        #expect(segments[2].files["system"] == "segment-00000001/system-0002.caf")
        #expect(segments[2].startSample == 0)
        #expect(segments[2].sampleCount == 48_000)
        #expect(
            !segments.contains { segment in
                segment.videoURL?.standardizedFileURL == activeChunk.standardizedFileURL
                    || segment.files.values.contains("segment-00000001/chunk-00000002.mp4")
            }
        )
        #expect(FileManager.default.fileExists(atPath: firstLaterChunk.videoURL.path))
        #expect(FileManager.default.fileExists(atPath: secondLaterChunk.videoURL.path))
        #expect(FileManager.default.fileExists(atPath: activeChunk.path))

        let reopened = try await RecordingSessionLedger.openExisting(
            sessionID: sessionID, recordingRoot: root, indexURL: indexURL
        )
        let snapshot = try await reopened.snapshot()
        #expect(snapshot.segments.sorted { $0.index < $1.index } == segments)

        let preview = await reopened.makePreviewService()
        let lease = try await preview.leasePreview(for: segments[1].id)
        #expect(lease.mediaURLs.contains(segmentDirectory.appendingPathComponent("system-0001.caf")))
        #expect(lease.mediaURLs.contains(segmentDirectory.appendingPathComponent("microphone-0001.caf")))

        let destination = root.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let thirdAudioURL = segmentDirectory.appendingPathComponent("system-0002.caf")
        let selection = ExportSelection(
            segmentIDs: [segments[1].id, segments[2].id],
            includeVideo: false,
            destination: ExportDestination(directory: destination, stem: "recovered-chunks")
        )
        let plan = try RecordingExportPlanner.plan(
            session: outcome.record,
            selection: selection,
            audioSourcesBySegment: [
                segments[1].id: .recoveredMedia(lease.mediaURLs),
                segments[2].id: .recoveredMedia([thirdAudioURL]),
            ]
        )
        #expect(plan.clips.map(\.index) == [1, 2])
        #expect(plan.clips.map(\.effectiveRange.startSample) == [0, 0])
        #expect(plan.estimatedDuration > 1.9)

        let journalURL = sessionRoot.appendingPathComponent("journal.ndjson")
        let journalAfterFirst = try Data(contentsOf: journalURL)
        let repeated = try await RecordingRecoveryAdoption.adoptWithOutcome(
            recording, recordingRoot: root, indexURL: indexURL
        )
        #expect(repeated.recoveredSegmentCount == 0)
        #expect(!repeated.hasUnprocessedMedia)
        #expect(repeated.record.segments.sorted { $0.index < $1.index } == segments)
        #expect(try Data(contentsOf: journalURL) == journalAfterFirst)
        let afterRecovery = await RecordingRecoveryCatalog.scan(recordingRoot: root)
        #expect(afterRecovery.isEmpty)
    }
}
