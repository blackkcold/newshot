// swiftlint:disable type_body_length
import Foundation
import Testing

@testable import CaptureCore

struct RecordingRecoveryAdoptionTests {
    @Test func adoptMakesTheOrphanAnOrdinaryPublishedSession() async throws {
        let root = try RecordingRecoveryFixtures.makeRoot("S3-Adopt-RegisterOnly")
        defer { try? FileManager.default.removeItem(at: root) }
        let sessionID = UUID()
        let sessionRoot = try await RecordingRecoveryFixtures.makeRegisteredSession(
            root: root, sessionID: sessionID
        )
        let segmentDirectory = sessionRoot.appendingPathComponent("segment-00000000", isDirectory: true)
        try FileManager.default.createDirectory(at: segmentDirectory, withIntermediateDirectories: true)
        let caf = try RecordingRecoveryFixtures.writeSilentCAF(
            at: segmentDirectory.appendingPathComponent("mixed-0001.caf"), seconds: 2
        )
        let indexURL = RecordingRecoveryFixtures.indexURL(root: root)
        let recording = try #require(await RecordingRecoveryCatalog.scan(recordingRoot: root).first)

        let record = try await RecordingRecoveryAdoption.adopt(
            recording, recordingRoot: root, indexURL: indexURL
        )

        #expect(record.id == sessionID)
        #expect(record.segments.count == 1)
        let segment = try #require(record.segments.first)
        #expect(segment.state == .published)
        #expect(segment.startSample == 0)
        #expect(segment.sampleCount == 96_000)
        #expect(segment.materialURL == caf)
        #expect(segment.files["mixed"] == "segment-00000000/mixed-0001.caf")

        let published = try await RecordingSessionLedger.publishedSessions(
            in: root, indexURL: indexURL
        )
        #expect(published.map(\.id) == [sessionID])

        // The media is referenced, never copied: the original file is untouched.
        #expect(FileManager.default.fileExists(atPath: caf.path))
        let index = try JSONDecoder().decode(
            RecordingIndexRecord.self, from: Data(contentsOf: indexURL)
        )
        #expect(
            index.entries.first(where: { $0.sessionID == sessionID })?
                .record.segments.first?.materialURL == caf)
    }

    @Test func adoptIsIdempotentAndKeepsOneIndexEntry() async throws {
        let root = try RecordingRecoveryFixtures.makeRoot("S3-Adopt-Idempotent")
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
        let indexURL = RecordingRecoveryFixtures.indexURL(root: root)

        let firstScan = await RecordingRecoveryCatalog.scan(recordingRoot: root)
        let recording = try #require(firstScan.first)
        let first = try await RecordingRecoveryAdoption.adopt(
            recording, recordingRoot: root, indexURL: indexURL
        )
        let journalAfterFirst = try Data(
            contentsOf: sessionRoot.appendingPathComponent("journal.ndjson")
        )

        // A second recovery of the same session must not add a second entry.
        let second = try await RecordingRecoveryAdoption.adopt(
            recording, recordingRoot: root, indexURL: indexURL
        )
        let journalAfterSecond = try Data(
            contentsOf: sessionRoot.appendingPathComponent("journal.ndjson")
        )
        let published = try await RecordingSessionLedger.publishedSessions(
            in: root, indexURL: indexURL
        )

        #expect(first.id == second.id)
        #expect(first.segments == second.segments)
        #expect(published.count == 1)
        #expect(published.first?.segments.count == 1)
        #expect(journalAfterSecond == journalAfterFirst)
    }

    @Test func adoptUsesTheCheckpointSegmentIdentity() async throws {
        let root = try RecordingRecoveryFixtures.makeRoot("S3-Adopt-Checkpoint")
        defer { try? FileManager.default.removeItem(at: root) }
        let sessionID = UUID()
        try await RecordingRecoveryFixtures.makeCheckpointedSession(
            root: root, sessionID: sessionID, seconds: 1
        )
        let indexURL = RecordingRecoveryFixtures.indexURL(root: root)
        let recording = try #require(await RecordingRecoveryCatalog.scan(recordingRoot: root).first)

        let record = try await RecordingRecoveryAdoption.adopt(
            recording, recordingRoot: root, indexURL: indexURL
        )
        let reopened = try await RecordingSessionLedger.openExisting(
            sessionID: sessionID, recordingRoot: root, indexURL: indexURL
        )
        let snapshot = try await reopened.snapshot()

        #expect(record.segments.first?.state == .published)
        #expect(snapshot.segments.first?.state == .published)
        #expect(record.segments.first?.id == snapshot.segments.first?.id)
        // The checkpoint CAF is still on disk; adoption references it in place.
        let caf = sessionRootURL(root: root, sessionID: sessionID)
            .appendingPathComponent("segment-00000000/mixed-0001.caf")
        #expect(FileManager.default.fileExists(atPath: caf.path))
        #expect(record.segments.first?.materialURL == caf)
    }

    @Test func adoptedSegmentDecodesWithoutTheOptionalField() async throws {
        let segment = PublishedSegment(
            id: UUID(), index: 0, files: ["mixed": "segment-00000000/mixed-0001.caf"],
            startSample: 0, sampleCount: 48_000, trackMap: ["mixed": 0],
            missingRanges: [], state: .published
        )
        let encoded = try JSONEncoder().encode(segment)
        let object = try #require(
            JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        )
        // Older records never carried the field; nil is omitted on encode.
        #expect(object["materialURL"] == nil)

        let decoded = try JSONDecoder().decode(PublishedSegment.self, from: encoded)
        #expect(decoded.materialURL == nil)
    }

    @Test func singleCommittedScreenChunkStaysOnePublishedSegment() async throws {
        let root = try RecordingRecoveryFixtures.makeRoot("S3-Adopt-SingleScreen")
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
        let recording = try #require(await RecordingRecoveryCatalog.scan(recordingRoot: root).first)

        let outcome = try await RecordingRecoveryAdoption.adoptWithOutcome(
            recording, recordingRoot: root, indexURL: indexURL
        )
        let segment = try #require(outcome.record.segments.first)

        #expect(outcome.recoveredSegmentCount == 1)
        #expect(!outcome.hasUnprocessedMedia)
        #expect(outcome.record.segments.count == 1)
        #expect(segment.index == 0)
        #expect(segment.state == .published)
        #expect(segment.videoURL == checkpoint.videoURL)
        #expect(segment.files == ["system": "segment-00000000/system-0001.caf"])
        #expect(segment.startSample == 0)
        #expect(segment.sampleCount == 48_000)
        #expect(segment.materialURL == sessionRoot.appendingPathComponent("segment-00000000/system-0001.caf"))
        let afterRecovery = await RecordingRecoveryCatalog.scan(recordingRoot: root)
        #expect(afterRecovery.isEmpty)
    }

    @Test
    func audioCheckpointsRestoreEveryCommittedRangeInOrderAndIgnoreActiveFile() async throws {
        let root = try RecordingRecoveryFixtures.makeRoot("S3-Adopt-AudioCheckpoints")
        defer { try? FileManager.default.removeItem(at: root) }
        let sessionID = UUID()
        let sessionRoot = try await RecordingRecoveryFixtures.makeRegisteredSession(
            root: root, sessionID: sessionID
        )
        let indexURL = RecordingRecoveryFixtures.indexURL(root: root)
        let ledger = try RecordingSessionLedger(
            sessionRoot: sessionRoot, indexURL: indexURL, sessionID: sessionID
        )
        let first = try await RecordingRecoveryFixtures.commitAudioCheckpoint(
            ledger: ledger, sessionRoot: sessionRoot,
            segmentIndex: 0, ordinal: 1, startSample: 0, sampleCount: 48_000
        )
        let second = try await RecordingRecoveryFixtures.commitAudioCheckpoint(
            ledger: ledger, sessionRoot: sessionRoot,
            segmentIndex: 0, ordinal: 2, startSample: 48_000, sampleCount: 48_000
        )
        let segmentDirectory = sessionRoot.appendingPathComponent("segment-00000000")
        let activeURL = segmentDirectory.appendingPathComponent("mixed-0003.caf")
        try RecordingRecoveryFixtures.writeSilentCAF(at: activeURL, seconds: 2)
        let recording = try #require(await RecordingRecoveryCatalog.scan(recordingRoot: root).first)

        #expect(abs(recording.duration - 2) < 0.01)
        #expect(recording.materials.contains(segmentDirectory.appendingPathComponent("mixed-0001.caf")))
        #expect(recording.materials.contains(segmentDirectory.appendingPathComponent("mixed-0002.caf")))
        #expect(!recording.materials.contains(activeURL))

        let outcome = try await RecordingRecoveryAdoption.adoptWithOutcome(
            recording, recordingRoot: root, indexURL: indexURL
        )
        let segments = outcome.record.segments.sorted { $0.index < $1.index }

        #expect(outcome.recoveredSegmentCount == 2)
        #expect(!outcome.hasUnprocessedMedia)
        #expect(segments.map(\.index) == [0, 1])
        #expect(segments[0].files == ["mixed": "segment-00000000/mixed-0001.caf"])
        #expect(segments[1].files == ["mixed": "segment-00000000/mixed-0002.caf"])
        #expect(segments[0].sampleCount == 48_000)
        #expect(segments[1].sampleCount == 48_000)
        #expect(segments[0].startSample == 0)
        #expect(segments[1].startSample == 0)
        #expect(FileManager.default.fileExists(atPath: first.trackURLs[.mixed]?.path ?? ""))
        #expect(FileManager.default.fileExists(atPath: second.trackURLs[.mixed]?.path ?? ""))
        #expect(FileManager.default.fileExists(atPath: activeURL.path))
        #expect(!segments.contains { $0.files.values.contains("segment-00000000/mixed-0003.caf") })
        let afterRecovery = await RecordingRecoveryCatalog.scan(recordingRoot: root)
        #expect(afterRecovery.isEmpty)

        let journalURL = sessionRoot.appendingPathComponent("journal.ndjson")
        let journalAfterFirst = try Data(contentsOf: journalURL)
        let repeated = try await RecordingRecoveryAdoption.adoptWithOutcome(
            recording, recordingRoot: root, indexURL: indexURL
        )
        #expect(repeated.recoveredSegmentCount == 0)
        #expect(!repeated.hasUnprocessedMedia)
        #expect(try Data(contentsOf: journalURL) == journalAfterFirst)
    }

    @Test
    func partialFailureRecoversReadableChunkAndKeepsTheRestDiscoverable() async throws {
        let root = try RecordingRecoveryFixtures.makeRoot("S3-Adopt-Partial")
        defer { try? FileManager.default.removeItem(at: root) }
        let sessionID = UUID()
        let sessionRoot = try await RecordingRecoveryFixtures.makeRegisteredSession(
            root: root, sessionID: sessionID, kind: .screen, layout: .separateTracks
        )
        let indexURL = RecordingRecoveryFixtures.indexURL(root: root)
        let ledger = try RecordingSessionLedger(
            sessionRoot: sessionRoot, indexURL: indexURL, sessionID: sessionID
        )
        let readableChunk = try await RecordingRecoveryFixtures.commitScreenCheckpoint(
            ledger: ledger, sessionRoot: sessionRoot,
            segmentIndex: 0, chunkIndex: 0,
            startSample: 0, sampleCount: 48_000, audioRoles: [.system]
        )
        let brokenChunk = try await RecordingRecoveryFixtures.commitScreenCheckpoint(
            ledger: ledger, sessionRoot: sessionRoot,
            segmentIndex: 0, chunkIndex: 1,
            startSample: 48_000, sampleCount: 48_000,
            audioRoles: [.system], videoReadable: false
        )
        let recording = try #require(await RecordingRecoveryCatalog.scan(recordingRoot: root).first)

        let outcome = try await RecordingRecoveryAdoption.adoptWithOutcome(
            recording, recordingRoot: root, indexURL: indexURL
        )
        #expect(outcome.recoveredSegmentCount == 1)
        #expect(outcome.hasUnprocessedMedia)
        #expect(outcome.unprocessedMediaURLs.contains(brokenChunk.videoURL))
        #expect(outcome.record.segments.count == 1)
        #expect(outcome.record.segments.first?.videoURL == readableChunk.videoURL)
        #expect(FileManager.default.fileExists(atPath: readableChunk.videoURL.path))
        #expect(FileManager.default.fileExists(atPath: brokenChunk.videoURL.path))

        let remaining = await RecordingRecoveryCatalog.scan(recordingRoot: root)
        let leftover = try #require(remaining.first)
        #expect(remaining.count == 1)
        #expect(leftover.id == sessionID)
        #expect(leftover.materials.contains(brokenChunk.videoURL))

        let journalURL = sessionRoot.appendingPathComponent("journal.ndjson")
        let journalAfterFirst = try Data(contentsOf: journalURL)
        let repeated = try await RecordingRecoveryAdoption.adoptWithOutcome(
            leftover, recordingRoot: root, indexURL: indexURL
        )
        #expect(repeated.recoveredSegmentCount == 0)
        #expect(repeated.hasUnprocessedMedia)
        #expect(try Data(contentsOf: journalURL) == journalAfterFirst)

        let reopened = try await RecordingSessionLedger.openExisting(
            sessionID: sessionID, recordingRoot: root, indexURL: indexURL
        )
        let snapshot = try await reopened.snapshot()
        #expect(snapshot.segments.map(\.videoURL) == [readableChunk.videoURL])
    }

    @Test
    func damagedScreenAudioKeepsTheWholeChunkPendingAndRepairsInOrder() async throws {
        let root = try RecordingRecoveryFixtures.makeRoot("S3-Adopt-ScreenAudioPending")
        defer { try? FileManager.default.removeItem(at: root) }
        let sessionID = UUID()
        let sessionRoot = try await RecordingRecoveryFixtures.makeRegisteredSession(
            root: root, sessionID: sessionID, kind: .screen, layout: .separateTracks
        )
        let indexURL = RecordingRecoveryFixtures.indexURL(root: root)
        let ledger = try RecordingSessionLedger(
            sessionRoot: sessionRoot, indexURL: indexURL, sessionID: sessionID
        )
        let chunk0 = try await RecordingRecoveryFixtures.commitScreenCheckpoint(
            ledger: ledger, sessionRoot: sessionRoot,
            segmentIndex: 0, chunkIndex: 0,
            startSample: 0, sampleCount: 48_000, audioRoles: [.system]
        )
        let chunk1 = try await RecordingRecoveryFixtures.commitScreenCheckpoint(
            ledger: ledger, sessionRoot: sessionRoot,
            segmentIndex: 0, chunkIndex: 1,
            startSample: 48_000, sampleCount: 48_000, audioRoles: [.system]
        )
        let chunk2 = try await RecordingRecoveryFixtures.commitScreenCheckpoint(
            ledger: ledger, sessionRoot: sessionRoot,
            segmentIndex: 0, chunkIndex: 2,
            startSample: 96_000, sampleCount: 48_000, audioRoles: [.system]
        )
        let damagedAudio = sessionRoot.appendingPathComponent("segment-00000000/system-0002.caf")
        let originalAudio = try Data(contentsOf: damagedAudio)
        try FileManager.default.removeItem(at: damagedAudio)
        let recording = try #require(await RecordingRecoveryCatalog.scan(recordingRoot: root).first)

        let first = try await RecordingRecoveryAdoption.adoptWithOutcome(
            recording, recordingRoot: root, indexURL: indexURL
        )
        #expect(first.recoveredSegmentCount == 2)
        #expect(first.hasUnprocessedMedia)
        #expect(first.unprocessedMediaURLs.contains(chunk1.videoURL))
        #expect(!first.unprocessedMediaURLs.contains(damagedAudio))
        let firstSegments = first.record.segments.sorted { $0.index < $1.index }
        #expect(firstSegments.map(\.index) == [0, 2])
        #expect(firstSegments.compactMap(\.videoURL) == [chunk0.videoURL, chunk2.videoURL])
        #expect(!first.record.segments.contains { $0.videoURL == chunk1.videoURL })
        #expect(
            !first.record.segments.contains {
                $0.files.values.contains("segment-00000000/system-0002.caf")
            }
        )
        #expect(FileManager.default.fileExists(atPath: damagedAudio.path) == false)
        #expect(FileManager.default.fileExists(atPath: chunk1.videoURL.path))

        try originalAudio.write(to: damagedAudio)
        let leftover = try #require(await RecordingRecoveryCatalog.scan(recordingRoot: root).first)
        #expect(!leftover.canDiscard)
        let second = try await RecordingRecoveryAdoption.adoptWithOutcome(
            leftover, recordingRoot: root, indexURL: indexURL
        )
        #expect(second.recoveredSegmentCount == 1)
        #expect(!second.hasUnprocessedMedia)
        let allSegments = second.record.segments.sorted { $0.index < $1.index }
        #expect(allSegments.map(\.index) == [0, 1, 2])
        #expect(
            allSegments.compactMap(\.videoURL)
                == [chunk0.videoURL, chunk1.videoURL, chunk2.videoURL]
        )
        #expect(allSegments[1].files["system"] == "segment-00000000/system-0002.caf")
        let afterRepair = await RecordingRecoveryCatalog.scan(recordingRoot: root)
        #expect(afterRepair.isEmpty)
    }

    @Test func screenAudioTrackIsNeverAdoptedAgainAsAnAudioSegment() async throws {
        let root = try RecordingRecoveryFixtures.makeRoot("S3-Adopt-ScreenAudioOwned")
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
        let audioRelative = "segment-00000000/system-0001.caf"
        let audioURL = sessionRoot.appendingPathComponent(audioRelative)
        let duplicateAudio = LedgerCheckpoint(
            checkpointID: UUID(),
            segmentID: UUID(),
            segmentIndex: 0,
            range: RecordingSampleRange(startSample: 0, sampleCount: 48_000),
            files: [
                "system": LedgerTrackFile(
                    relativePath: audioRelative,
                    sha256: try RecordingLedgerFileSystem.sha256(of: audioURL)
                )
            ],
            committedAt: Date(timeIntervalSince1970: 1_800_000_002)
        )
        try RecordingRecoveryFixtures.appendJournalPayload(
            .committed(duplicateAudio), sessionRoot: sessionRoot
        )
        let recording = try #require(await RecordingRecoveryCatalog.scan(recordingRoot: root).first)

        let outcome = try await RecordingRecoveryAdoption.adoptWithOutcome(
            recording, recordingRoot: root, indexURL: indexURL
        )
        let segments = outcome.record.segments.sorted { $0.index < $1.index }
        #expect(outcome.recoveredSegmentCount == 1)
        #expect(!outcome.hasUnprocessedMedia)
        #expect(segments.count == 1)
        #expect(segments.first?.videoURL == chunk.videoURL)
        #expect(segments.first?.files == ["system": audioRelative])
    }

    @Test func plannerRejectsEscapingAndSymlinkedMediaWithoutExposingThem() async throws {
        let root = try RecordingRecoveryFixtures.makeRoot("S3-Plan-PathSafety")
        defer { try? FileManager.default.removeItem(at: root) }
        let outside = TestTemporaryDirectory.root("S3-Plan-Outside")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outside) }
        let outsideVideo = outside.appendingPathComponent("outside.mp4")
        try Data("outside media".utf8).write(to: outsideVideo)
        let outsideHash = try RecordingLedgerFileSystem.sha256(of: outsideVideo)
        let sessionID = UUID()
        let sessionRoot = try RecordingRecoveryFixtures.makeSessionDirectory(
            root: root, sessionID: sessionID
        )
        let escapedRecord = ScreenCheckpointRecord(
            segmentIndex: 0,
            chunkIndex: 0,
            videoURL: outsideVideo,
            videoRange: RecordingSampleRange(startSample: 0, sampleCount: 48_000),
            audioCheckpoint: nil,
            coverage: RecordingSegmentCoverage(
                segmentIndex: 0, segmentStartSample: 0, segmentEndSample: 48_000, tracks: []
            ),
            contentHashes: [outsideVideo.path: outsideHash]
        )
        let symlinkDirectory = sessionRoot.appendingPathComponent("segment-00000001")
        try FileManager.default.createSymbolicLink(
            at: symlinkDirectory, withDestinationURL: outside
        )
        let symlinkVideoURL = symlinkDirectory.appendingPathComponent("outside.mp4")
        let symlinkRecord = ScreenCheckpointRecord(
            segmentIndex: 1,
            chunkIndex: 0,
            videoURL: symlinkVideoURL,
            videoRange: RecordingSampleRange(startSample: 48_000, sampleCount: 48_000),
            audioCheckpoint: nil,
            coverage: RecordingSegmentCoverage(
                segmentIndex: 1, segmentStartSample: 48_000, segmentEndSample: 96_000, tracks: []
            ),
            contentHashes: ["segment-00000001/outside.mp4": outsideHash]
        )
        let record = RecordingSessionRecord(
            id: sessionID, kind: .screen, layout: .separateTracks,
            startedAt: Date(timeIntervalSince1970: 1_800_000_000), segments: []
        )
        let snapshot = RecoveryLedgerSnapshot(
            record: record,
            screenCheckpoints: [escapedRecord, symlinkRecord],
            audioCheckpoints: [],
            publishedSegments: [],
            adoptedSegments: [],
            publishIntents: []
        )

        let plan = await RecordingRecoveryPlanner.makePlan(
            snapshot: snapshot, sessionRoot: sessionRoot
        )
        let exposed =
            plan.recoverableUnits.flatMap(\.mediaURLs)
            + plan.displayMediaURLs + plan.unprocessedMediaURLs + plan.remainingMediaURLs
        #expect(plan.recoverableUnits.isEmpty)
        #expect(!exposed.contains { $0.path.contains(outside.path) })
        #expect(!exposed.contains { $0.path.contains("segment-00000001") })
        #expect(exposed.allSatisfy { $0.path.hasPrefix(sessionRoot.path) })
    }

    @Test func changedTrackDoesNotMakeOtherCommittedChunksUnreadable() async throws {
        let root = try RecordingRecoveryFixtures.makeRoot("S3-CorruptTrack")
        defer { try? FileManager.default.removeItem(at: root) }
        let id = UUID()
        let session = try await RecordingRecoveryFixtures.makeRegisteredSession(
            root: root, sessionID: id, kind: .screen, layout: .separateTracks
        )
        let index = RecordingRecoveryFixtures.indexURL(root: root)
        let ledger = try RecordingSessionLedger(sessionRoot: session, indexURL: index, sessionID: id)
        for ordinal in 0..<2 {
            _ = try await RecordingRecoveryFixtures.commitScreenCheckpoint(
                ledger: ledger, sessionRoot: session, segmentIndex: 0, chunkIndex: ordinal,
                startSample: Int64(ordinal) * 48_000, sampleCount: 48_000, audioRoles: [.system]
            )
        }
        let damaged = session.appendingPathComponent("segment-00000000/system-0001.caf")
        try Data("not the committed track".utf8).write(to: damaged)
        let selection = try #require(await RecordingRecoveryCatalog.scan(recordingRoot: root).first)
        let result = try await RecordingRecoveryAdoption.adoptWithOutcome(
            selection, recordingRoot: root, indexURL: index
        )
        #expect(result.recoveredSegmentCount == 1)
        #expect(result.record.segments.filter { $0.state == .published }.map(\.index) == [1])
        #expect(result.unprocessedMediaURLs.contains(damaged))
        #expect(result.hasUnprocessedMedia)
    }

    @Test func plannerRejectsOverflowingCheckpointRanges() async throws {
        let root = try RecordingRecoveryFixtures.makeRoot("S3-Plan-Overflow")
        defer { try? FileManager.default.removeItem(at: root) }
        let sessionID = UUID()
        let sessionRoot = try RecordingRecoveryFixtures.makeSessionDirectory(
            root: root, sessionID: sessionID
        )
        let videoURL = sessionRoot.appendingPathComponent("segment-00000000/chunk-00000000.mp4")
        _ = try await RecordingRecoveryFixtures.writeVideoChunk(at: videoURL, seconds: 1)
        let relative = try RecordingLedgerFileSystem.validateChild(videoURL, under: sessionRoot)
        let record = ScreenCheckpointRecord(
            segmentIndex: 0,
            chunkIndex: 0,
            videoURL: videoURL,
            videoRange: RecordingSampleRange(
                startSample: Int64.max - 10, sampleCount: 48_000
            ),
            audioCheckpoint: nil,
            coverage: RecordingSegmentCoverage(
                segmentIndex: 0,
                segmentStartSample: Int64.max - 10,
                segmentEndSample: Int64.max,
                tracks: []
            ),
            contentHashes: [relative: try RecordingLedgerFileSystem.sha256(of: videoURL)]
        )
        let snapshot = RecoveryLedgerSnapshot(
            record: RecordingSessionRecord(
                id: sessionID, kind: .screen, layout: .separateTracks,
                startedAt: Date(timeIntervalSince1970: 1_800_000_000), segments: []
            ),
            screenCheckpoints: [record],
            audioCheckpoints: [],
            publishedSegments: [],
            adoptedSegments: [],
            publishIntents: []
        )

        let plan = await RecordingRecoveryPlanner.makePlan(
            snapshot: snapshot, sessionRoot: sessionRoot
        )
        #expect(plan.recoverableUnits.isEmpty)
        #expect(plan.displayMediaURLs.isEmpty)
        #expect(plan.unprocessedMediaURLs.isEmpty)
        let ledger = try RecordingSessionLedger(
            sessionRoot: sessionRoot,
            indexURL: RecordingRecoveryFixtures.indexURL(root: root),
            sessionID: sessionID
        )
        try await ledger.register(try #require(snapshot.record))
        await #expect(throws: RecordingSessionLedgerError.invalidCheckpoint) {
            try await ledger.commitScreenCheckpoint(record)
        }
    }

    @Test
    func missingCheckpointMediaDoesNotKeepPublishedSessionBlockedOrDiscoverable() async throws {
        let root = try RecordingRecoveryFixtures.makeRoot("S3-Plan-MissingPublished")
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
        let product = try #require(published.videoURL)
        let audio = sessionRoot.appendingPathComponent("segment-00000000/system-0001.caf")
        try FileManager.default.removeItem(at: product)
        try FileManager.default.removeItem(at: chunk.videoURL)
        try FileManager.default.removeItem(at: audio)

        let record = try await ledger.snapshot()
        #expect(record.segments.first?.state == .missing)
        let plan = await RecordingRecoveryPlanner.makePlan(
            snapshot: await ledger.recoverySnapshot(), sessionRoot: sessionRoot
        )
        #expect(plan.recoverableUnits.isEmpty)
        #expect(plan.unprocessedMediaURLs.isEmpty)
        #expect(plan.displayMediaURLs.isEmpty)
        #expect(!plan.hasRemainingWork)
        let canDelete = await RecordingRecoveryCatalog.canDeletePublishedSession(
            in: root, sessionID: sessionID, startedAt: record.startedAt,
            segmentIDs: Set(record.segments.map(\.id))
        )
        #expect(canDelete)
        let recordings = await RecordingRecoveryCatalog.scan(recordingRoot: root)
        #expect(recordings.isEmpty)
        #expect(RecordingLedgerFileSystem.isDirectory(sessionRoot))
    }

    @Test
    func legacyCrossChunkAdoptedSegmentDoesNotLeavePermanentPendingMedia() async throws {
        let root = try RecordingRecoveryFixtures.makeRoot("S3-Plan-LegacyAdopted")
        defer { try? FileManager.default.removeItem(at: root) }
        let sessionID = UUID()
        let sessionRoot = try await RecordingRecoveryFixtures.makeRegisteredSession(
            root: root, sessionID: sessionID, kind: .screen, layout: .separateTracks
        )
        let indexURL = RecordingRecoveryFixtures.indexURL(root: root)
        let ledger = try RecordingSessionLedger(
            sessionRoot: sessionRoot, indexURL: indexURL, sessionID: sessionID
        )
        let chunk0 = try await RecordingRecoveryFixtures.commitScreenCheckpoint(
            ledger: ledger, sessionRoot: sessionRoot,
            segmentIndex: 0, chunkIndex: 0,
            startSample: 0, sampleCount: 48_000, audioRoles: [.system]
        )
        let chunk1 = try await RecordingRecoveryFixtures.commitScreenCheckpoint(
            ledger: ledger, sessionRoot: sessionRoot,
            segmentIndex: 0, chunkIndex: 1,
            startSample: 48_000, sampleCount: 48_000, audioRoles: [.system]
        )
        let chunk0Audio = sessionRoot.appendingPathComponent("segment-00000000/system-0001.caf")
        let chunk1Audio = sessionRoot.appendingPathComponent("segment-00000000/system-0002.caf")
        let legacy = PublishedSegment(
            id: UUID(), index: 0,
            files: ["system": "segment-00000000/system-0002.caf"],
            startSample: 0, sampleCount: 48_000, trackMap: ["system": 0],
            missingRanges: [], state: .published,
            videoURL: chunk0.videoURL, videoTrackIndex: 0, materialURL: chunk1Audio
        )
        _ = try await ledger.adoptPublishedSegment(legacy)

        let plan = await RecordingRecoveryPlanner.makePlan(
            snapshot: await ledger.recoverySnapshot(), sessionRoot: sessionRoot
        )
        #expect(plan.recoverableUnits.isEmpty)
        #expect(plan.unprocessedMediaURLs.isEmpty)
        #expect(!plan.hasRemainingWork)
        let recordings = await RecordingRecoveryCatalog.scan(recordingRoot: root)
        #expect(recordings.isEmpty)
        let record = try await ledger.snapshot()
        let canDelete = await RecordingRecoveryCatalog.canDeletePublishedSession(
            in: root, sessionID: sessionID, startedAt: record.startedAt,
            segmentIDs: Set(record.segments.map(\.id))
        )
        #expect(canDelete)
        // Retained originals are untouched; no automatic deletion accompanies the skip.
        #expect(FileManager.default.fileExists(atPath: chunk0Audio.path))
        #expect(FileManager.default.fileExists(atPath: chunk1.videoURL.path))
    }

    @Test
    func missingLeftoverCheckpointDoesNotKeepPartialRecoveryOpen() async throws {
        let root = try RecordingRecoveryFixtures.makeRoot("S3-Adopt-MissingLeftover")
        defer { try? FileManager.default.removeItem(at: root) }
        let sessionID = UUID()
        let sessionRoot = try await RecordingRecoveryFixtures.makeRegisteredSession(
            root: root, sessionID: sessionID
        )
        let indexURL = RecordingRecoveryFixtures.indexURL(root: root)
        let ledger = try RecordingSessionLedger(
            sessionRoot: sessionRoot, indexURL: indexURL, sessionID: sessionID
        )
        let first = try await RecordingRecoveryFixtures.commitAudioCheckpoint(
            ledger: ledger, sessionRoot: sessionRoot,
            segmentIndex: 0, ordinal: 1, startSample: 0, sampleCount: 48_000
        )
        let second = try await RecordingRecoveryFixtures.commitAudioCheckpoint(
            ledger: ledger, sessionRoot: sessionRoot,
            segmentIndex: 0, ordinal: 2, startSample: 48_000, sampleCount: 48_000
        )
        let missingSecond = try #require(second.trackURLs[.mixed])
        try FileManager.default.removeItem(at: missingSecond)
        let recording = try #require(await RecordingRecoveryCatalog.scan(recordingRoot: root).first)
        let outcome = try await RecordingRecoveryAdoption.adoptWithOutcome(
            recording, recordingRoot: root, indexURL: indexURL
        )
        #expect(outcome.recoveredSegmentCount == 1)
        #expect(!outcome.hasUnprocessedMedia)
        #expect(outcome.unprocessedMediaURLs.isEmpty)
        #expect(outcome.record.segments.count == 1)
        #expect(outcome.record.segments.first?.materialURL == first.trackURLs[.mixed])
        #expect(await RecordingRecoveryCatalog.scan(recordingRoot: root).isEmpty)
    }

    private func sessionRootURL(root: URL, sessionID: UUID) -> URL {
        root.appendingPathComponent(".SnapGlassSessions", isDirectory: true)
            .appendingPathComponent(sessionID.uuidString.lowercased(), isDirectory: true)
    }
}
// swiftlint:enable type_body_length
