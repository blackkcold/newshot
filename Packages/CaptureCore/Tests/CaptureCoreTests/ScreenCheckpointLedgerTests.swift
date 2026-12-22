import CryptoKit
import Foundation
import Testing

@testable import CaptureCore

struct ScreenCheckpointLedgerTests {
    @Test func screenCheckpointCodableReadbackSurvivesLedgerRecoveryWithoutAudio() async throws {
        let root = TestTemporaryDirectory.root("ScreenCheckpointLedgerTests")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let sessionID = UUID()
        let sessionRoot = root.appendingPathComponent(".SnapGlassSessions", isDirectory: true)
            .appendingPathComponent(sessionID.uuidString.lowercased(), isDirectory: true)
        try FileManager.default.createDirectory(at: sessionRoot, withIntermediateDirectories: true)
        let indexURL = root.appendingPathComponent("recording-index.json")
        let ledger = try RecordingSessionLedger(
            sessionRoot: sessionRoot,
            indexURL: indexURL,
            sessionID: sessionID
        )
        try await ledger.register(
            RecordingSessionRecord(
                id: sessionID,
                kind: .screen,
                layout: .separateTracks,
                startedAt: Date(timeIntervalSince1970: 1_800_000_000),
                segments: []
            ))

        let media = Data([0x53, 0x43, 0x4b])
        let videoURL = sessionRoot.appendingPathComponent("chunk-000000.mp4")
        try media.write(to: videoURL)
        let hash = SHA256.hash(data: media).map { String(format: "%02x", $0) }.joined()
        let record = ScreenCheckpointRecord(
            segmentIndex: 0,
            chunkIndex: 0,
            videoURL: videoURL,
            videoRange: RecordingSampleRange(startSample: 0, sampleCount: 480),
            audioCheckpoint: nil,
            coverage: RecordingSegmentCoverage(
                segmentIndex: 0,
                segmentStartSample: 0,
                segmentEndSample: 480,
                tracks: []
            ),
            contentHashes: ["chunk-000000.mp4": hash]
        )

        try await ledger.commitScreenCheckpoint(record)
        let decoded = try JSONDecoder().decode(ScreenCheckpointRecord.self, from: JSONEncoder().encode(record))
        let reopened = try await RecordingSessionLedger.openExisting(
            sessionID: sessionID,
            recordingRoot: root,
            indexURL: indexURL
        )
        let recovered = try await reopened.screenCheckpoints(sessionID: sessionID)

        #expect(decoded == record)
        #expect(recovered == [record])
        #expect(recovered.first?.audioCheckpoint == nil)
    }

    @Test func screenCheckpointsProjectIntoSnapshotAndRecoveryDetails() async throws {
        let root = try RecordingRecoveryFixtures.makeRoot("ScreenCheckpointLedgerProjectionTests")
        defer { try? FileManager.default.removeItem(at: root) }
        let sessionID = UUID()
        let sessionRoot = try await RecordingRecoveryFixtures.makeRegisteredSession(
            root: root, sessionID: sessionID, kind: .screen, layout: .separateTracks
        )
        let indexURL = RecordingRecoveryFixtures.indexURL(root: root)
        let ledger = try RecordingSessionLedger(
            sessionRoot: sessionRoot, indexURL: indexURL, sessionID: sessionID
        )
        _ = try await RecordingRecoveryFixtures.commitScreenCheckpoint(
            ledger: ledger, sessionRoot: sessionRoot,
            segmentIndex: 0, chunkIndex: 0,
            startSample: 0, sampleCount: 48_000, audioRoles: [.system]
        )

        let snapshot = try await ledger.snapshot()
        let segment = try #require(snapshot.segments.first)
        let reopened = try await RecordingSessionLedger.openExisting(
            sessionID: sessionID, recordingRoot: root, indexURL: indexURL
        )
        let reopenedSnapshot = try await reopened.snapshot()
        let recoverable = try await RecordingSessionLedger.recoverableSessions(
            in: root, indexURL: indexURL
        )

        #expect(snapshot.segments.count == 1)
        #expect(segment.index == 0)
        #expect(segment.state == .recording)
        #expect(segment.startSample == 0)
        #expect(segment.sampleCount == 48_000)
        #expect(reopenedSnapshot.segments.first?.id == segment.id)
        #expect(recoverable.count == 1)
        #expect(recoverable.first?.segmentIndex == 0)
        #expect(abs((recoverable.first?.estimatedSeconds ?? 0) - 1) < 0.01)
    }

    @Test func legacyAdoptedScreenJournalWithDifferentUUIDStillReplays() async throws {
        let root = try RecordingRecoveryFixtures.makeRoot("ScreenLegacyAdoptedReplay")
        defer { try? FileManager.default.removeItem(at: root) }
        let sessionID = UUID()
        let sessionRoot = try await RecordingRecoveryFixtures.makeRegisteredSession(
            root: root, sessionID: sessionID, kind: .screen, layout: .separateTracks
        )
        let indexURL = RecordingRecoveryFixtures.indexURL(root: root)
        let ledger = try RecordingSessionLedger(
            sessionRoot: sessionRoot, indexURL: indexURL, sessionID: sessionID
        )
        let checkpoint = try await RecordingRecoveryFixtures.commitScreenCheckpoint(
            ledger: ledger, sessionRoot: sessionRoot,
            segmentIndex: 0, chunkIndex: 0,
            startSample: 0, sampleCount: 48_000, audioRoles: [.system]
        )
        let audioRelative = "segment-00000000/system-0001.caf"
        let audioURL = sessionRoot.appendingPathComponent(audioRelative)
        let legacyAdoptedID = UUID()
        let legacySegment = PublishedSegment(
            id: legacyAdoptedID,
            index: 0,
            files: ["system": audioRelative],
            startSample: 0,
            sampleCount: 48_000,
            trackMap: ["system": 0],
            missingRanges: [],
            state: .published,
            videoURL: checkpoint.videoURL,
            videoTrackIndex: 0,
            materialURL: audioURL
        )
        try RecordingRecoveryFixtures.appendJournalPayload(
            .adopted(legacySegment), sessionRoot: sessionRoot
        )

        let reopened = try await RecordingSessionLedger.openExisting(
            sessionID: sessionID, recordingRoot: root, indexURL: indexURL
        )
        let snapshot = try await reopened.snapshot()
        let segment = try #require(snapshot.segments.first)

        #expect(snapshot.segments.count == 1)
        #expect(segment.id == legacyAdoptedID)
        #expect(segment.state == .published)
        #expect(segment.videoURL == checkpoint.videoURL)
        #expect(segment.materialURL == audioURL)
    }

    @Test func screenCheckpointDoesNotPoisonAudioCheckpointIdentity() async throws {
        let root = try RecordingRecoveryFixtures.makeRoot("ScreenAudioIdentityReplay")
        defer { try? FileManager.default.removeItem(at: root) }
        let sessionID = UUID()
        let sessionRoot = try await RecordingRecoveryFixtures.makeRegisteredSession(
            root: root, sessionID: sessionID, kind: .screen, layout: .separateTracks
        )
        let indexURL = RecordingRecoveryFixtures.indexURL(root: root)
        let ledger = try RecordingSessionLedger(
            sessionRoot: sessionRoot, indexURL: indexURL, sessionID: sessionID
        )
        _ = try await RecordingRecoveryFixtures.commitScreenCheckpoint(
            ledger: ledger, sessionRoot: sessionRoot,
            segmentIndex: 0, chunkIndex: 0,
            startSample: 0, sampleCount: 48_000, audioRoles: []
        )
        let audioRelative = "segment-00000000/mixed-0001.caf"
        let audioURL = sessionRoot.appendingPathComponent(audioRelative)
        try RecordingRecoveryFixtures.writeSilentCAF(at: audioURL, seconds: 1)
        let audioID = UUID()
        let checkpoint = LedgerCheckpoint(
            checkpointID: UUID(),
            segmentID: audioID,
            segmentIndex: 0,
            range: RecordingSampleRange(startSample: 0, sampleCount: 48_000),
            files: [
                "mixed": LedgerTrackFile(
                    relativePath: audioRelative,
                    sha256: try RecordingLedgerFileSystem.sha256(of: audioURL)
                )
            ],
            committedAt: Date(timeIntervalSince1970: 1_800_000_001)
        )
        try RecordingRecoveryFixtures.appendJournalPayload(
            .committed(checkpoint), sessionRoot: sessionRoot
        )

        let reopened = try await RecordingSessionLedger.openExisting(
            sessionID: sessionID, recordingRoot: root, indexURL: indexURL
        )
        let snapshot = try await reopened.snapshot()
        let segment = try #require(snapshot.segments.first)

        #expect(snapshot.segments.count == 1)
        #expect(segment.id == audioID)
        #expect(segment.state == .recording)
        #expect(segment.sampleCount == 48_000)
    }

    @Test func screenCheckpointDoesNotPoisonClosedIdentity() async throws {
        let root = try RecordingRecoveryFixtures.makeRoot("ScreenClosedIdentityReplay")
        defer { try? FileManager.default.removeItem(at: root) }
        let sessionID = UUID()
        let sessionRoot = try await RecordingRecoveryFixtures.makeRegisteredSession(
            root: root, sessionID: sessionID, kind: .screen, layout: .separateTracks
        )
        let indexURL = RecordingRecoveryFixtures.indexURL(root: root)
        let ledger = try RecordingSessionLedger(
            sessionRoot: sessionRoot, indexURL: indexURL, sessionID: sessionID
        )
        _ = try await RecordingRecoveryFixtures.commitScreenCheckpoint(
            ledger: ledger, sessionRoot: sessionRoot,
            segmentIndex: 0, chunkIndex: 0,
            startSample: 0, sampleCount: 48_000, audioRoles: []
        )
        let closedID = UUID()
        let closed = LedgerClosedSegment(
            segmentID: closedID,
            coverage: RecordingSegmentCoverage(
                segmentIndex: 0,
                segmentStartSample: 0,
                segmentEndSample: 48_000,
                tracks: []
            )
        )
        try RecordingRecoveryFixtures.appendJournalPayload(
            .closed(closed), sessionRoot: sessionRoot
        )

        let reopened = try await RecordingSessionLedger.openExisting(
            sessionID: sessionID, recordingRoot: root, indexURL: indexURL
        )
        let snapshot = try await reopened.snapshot()
        let segment = try #require(snapshot.segments.first)

        #expect(snapshot.segments.count == 1)
        #expect(segment.id == closedID)
        #expect(segment.state == .recording)
        #expect(segment.sampleCount == 48_000)
    }

    @Test func normalScreenPublishIntentStillOwnsThePublishedIdentity() async throws {
        let root = try RecordingRecoveryFixtures.makeRoot("ScreenPublishIdentity")
        defer { try? FileManager.default.removeItem(at: root) }
        let sessionID = UUID()
        let sessionRoot = try await RecordingRecoveryFixtures.makeRegisteredSession(
            root: root, sessionID: sessionID, kind: .screen, layout: .separateTracks
        )
        let indexURL = RecordingRecoveryFixtures.indexURL(root: root)
        let ledger = try RecordingSessionLedger(
            sessionRoot: sessionRoot, indexURL: indexURL, sessionID: sessionID
        )
        let chunk = try await RecordingRecoveryFixtures.commitScreenCheckpoint(
            ledger: ledger, sessionRoot: sessionRoot,
            segmentIndex: 0, chunkIndex: 0,
            startSample: 0, sampleCount: 48_000, audioRoles: [.system]
        )
        let published = try await RecordingRecoveryFixtures.publishScreenSegment(
            root: root, ledger: ledger, sessionID: sessionID,
            segmentIndex: 0, startSample: 0, sampleCount: 48_000,
            sourceURL: chunk.videoURL
        )
        let reopened = try await RecordingSessionLedger.openExisting(
            sessionID: sessionID, recordingRoot: root, indexURL: indexURL
        )
        let snapshot = try await reopened.snapshot()
        let segment = try #require(snapshot.segments.first)

        #expect(segment.id == published.id)
        #expect(segment.state == .published)
        #expect(segment.videoURL == published.videoURL)
    }

    @Test func adoptedScreenMediaIsNotRehashedOnReopenOrScan() async throws {
        let root = try RecordingRecoveryFixtures.makeRoot("ScreenAdoptedNoHash")
        defer { try? FileManager.default.removeItem(at: root) }
        let sessionID = UUID()
        let sessionRoot = try await RecordingRecoveryFixtures.makeRegisteredSession(
            root: root, sessionID: sessionID, kind: .screen, layout: .separateTracks
        )
        let indexURL = RecordingRecoveryFixtures.indexURL(root: root)
        let ledger = try RecordingSessionLedger(
            sessionRoot: sessionRoot, indexURL: indexURL, sessionID: sessionID
        )
        let chunk = try await RecordingRecoveryFixtures.commitScreenCheckpoint(
            ledger: ledger, sessionRoot: sessionRoot,
            segmentIndex: 0, chunkIndex: 0,
            startSample: 0, sampleCount: 48_000, audioRoles: [.system]
        )
        let recording = try #require(await RecordingRecoveryCatalog.scan(recordingRoot: root).first)
        let outcome = try await RecordingRecoveryAdoption.adoptWithOutcome(
            recording, recordingRoot: root, indexURL: indexURL
        )
        #expect(!outcome.hasUnprocessedMedia)

        try Data("changed after adoption".utf8).write(to: chunk.videoURL)

        let reopened = try await RecordingSessionLedger.openExisting(
            sessionID: sessionID, recordingRoot: root, indexURL: indexURL
        )
        let snapshot = try await reopened.snapshot()
        let scanned = await RecordingRecoveryCatalog.scan(recordingRoot: root)
        #expect(snapshot.segments.count == 1)
        #expect(snapshot.segments.first?.videoURL == chunk.videoURL)
        #expect(scanned.isEmpty)
    }
}
