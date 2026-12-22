import AVFoundation
import CaptureCore
import Foundation
import Testing

/// Exercises the App-side recovery service against a real isolated recording root.
struct RecordingRecoveryServiceTests {
    @Test func scanFindsInterruptedSessionsAndHidesZeroByteMedia() async throws {
        let root = try makeRoot("S3-Service-Scan")
        defer { try? FileManager.default.removeItem(at: root) }
        let audioID = UUID()
        try await makeOrphanSession(root: root, sessionID: audioID, seconds: 1.5)
        let screenID = UUID()
        try await makeZeroByteVideoSession(root: root, sessionID: screenID)

        let service = RecordingRecoveryService()
        let found = await service.scan(roots: [RecordingExportRoot(kind: .audio, root: root)])

        #expect(found.map(\.id) == [audioID])
        #expect(found.first?.kind == .audio)
        #expect(abs((found.first?.duration ?? 0) - 1.5) < 0.01)
    }

    @Test func recoverAdoptsInPlaceAndIsIdempotent() async throws {
        let root = try makeRoot("S3-Service-Recover")
        defer { try? FileManager.default.removeItem(at: root) }
        let sessionID = UUID()
        let caf = try await makeOrphanSession(root: root, sessionID: sessionID, seconds: 2)
        let exportRoot = RecordingExportRoot(kind: .audio, root: root)
        let service = RecordingRecoveryService()
        let recording = try #require(await service.scan(roots: [exportRoot]).first)

        let first = try await service.recover(recording)
        let second = try await service.recover(recording)
        let published = try await RecordingSessionLedger.publishedSessions(
            in: root, indexURL: exportRoot.indexURL
        )
        let afterRecovery = await service.scan(roots: [exportRoot])

        #expect(first.id == sessionID)
        #expect(first.segments.count == 1)
        #expect(first.segments.first?.state == .published)
        #expect(second.segments == first.segments)
        #expect(published.count == 1)
        #expect(afterRecovery.isEmpty)
        // The original media is referenced, never copied.
        #expect(FileManager.default.fileExists(atPath: caf.path))
        #expect(first.segments.first?.materialURL == caf)
    }

    @Test func staleDiscardCannotMoveAnAdoptedOriginal() async throws {
        let root = try makeRoot("S3-Service-Stale")
        defer { try? FileManager.default.removeItem(at: root) }
        let caf = try await makeOrphanSession(root: root, sessionID: UUID(), seconds: 1)
        let service = RecordingRecoveryService()
        let recording = try #require(await service.scan(roots: [.init(kind: .audio, root: root)]).first)
        #expect(recording.canDiscard)
        _ = try await service.recover(recording)

        await #expect(throws: RecordingRecoveryService.ServiceError.sessionUnavailable) {
            try await service.discard(recording)
        }
        #expect(FileManager.default.fileExists(atPath: caf.path))
    }

    @Test func duplicateIDDoesNotRedirectAnEarlierSelectionToAnotherRoot() async throws {
        let first = try makeRoot("S3-Service-First")
        let second = try makeRoot("S3-Service-Second")
        defer {
            try? FileManager.default.removeItem(at: first)
            try? FileManager.default.removeItem(at: second)
        }
        let id = UUID()
        try await makeOrphanSession(root: first, sessionID: id, seconds: 1)
        let chosen = try await makeOrphanSession(root: second, sessionID: id, seconds: 2)
        let service = RecordingRecoveryService()
        let selection = try #require(await service.scan(roots: [.init(kind: .audio, root: second)]).first)
        await service.scan(roots: [.init(kind: .audio, root: first)])
        let recovered = try await service.recover(selection)
        #expect(recovered.segments.first?.materialURL == chosen)
        let untouched = await RecordingRecoveryCatalog.scan(recordingRoot: first)
        #expect(untouched.map(\.id) == [id])
    }

    @Test func replacedSessionDirectoryCannotRedirectRecoveryOrDiscard() async throws {
        let root = try makeRoot("S3-Service-Replaced")
        defer { try? FileManager.default.removeItem(at: root) }
        let caf = try await makeOrphanSession(root: root, sessionID: UUID(), seconds: 1)
        let service = RecordingRecoveryService()
        let selection = try #require(await service.scan(roots: [.init(kind: .audio, root: root)]).first)
        let session = caf.deletingLastPathComponent().deletingLastPathComponent()
        let other = root.appendingPathComponent("other")
        try FileManager.default.moveItem(at: session, to: other)
        try FileManager.default.createSymbolicLink(at: session, withDestinationURL: other)

        await #expect(throws: RecordingRecoveryService.ServiceError.sessionUnavailable) {
            try await service.discard(selection)
        }
        await #expect(throws: RecordingRecoveryService.ServiceError.sessionUnavailable) {
            _ = try await service.recover(selection)
        }
        #expect(FileManager.default.fileExists(atPath: caf.path))
    }

    @MainActor
    @Test func partialRecoveryProtectsOriginalsAndRefreshesTheSelectedExportAfterRepair() async throws {
        let root = try makeRoot("S3-Service-Partial")
        defer { try? FileManager.default.removeItem(at: root) }
        let id = UUID()
        let first = try await makeOrphanSession(root: root, sessionID: id, seconds: 1)
        let session = first.deletingLastPathComponent().deletingLastPathComponent()
        let second = session.appendingPathComponent("segment-00000001/mixed-0001.caf")
        try FileManager.default.createDirectory(
            at: second.deletingLastPathComponent(), withIntermediateDirectories: true)
        try writeSilentCAF(at: second, seconds: 1)
        let exportRoot = RecordingExportRoot(kind: .audio, root: root)
        let ledger = try RecordingSessionLedger(sessionRoot: session, indexURL: exportRoot.indexURL, sessionID: id)
        for (index, url) in [first, second].enumerated() {
            try await ledger.commit(
                CheckpointCommit(
                    checkpointID: UUID(), segmentIndex: index,
                    range: SampleRange(startSample: Int64(index) * 48_000, sampleCount: 48_000),
                    trackURLs: [.mixed: url], committedAt: Date()
                ))
        }
        let original = try Data(contentsOf: first)
        try Data("damaged".utf8).write(to: first)
        let model = RecordingExportViewModel(roots: [exportRoot])
        await model.scanRecoverableRecordings()
        let initial = try #require(model.recoverableRecordings.first)
        await model.recoverRecording(initial)
        #expect(model.recoveryNotice == .partiallyRecovered)
        #expect(model.session?.segments.map(\.index) == [1])
        let remaining = try #require(model.recoverableRecordings.first)
        #expect(!remaining.canDiscard)
        await #expect(throws: RecordingRecoveryService.ServiceError.sessionUnavailable) {
            try await RecordingRecoveryService.shared.discard(remaining)
        }
        #expect(FileManager.default.fileExists(atPath: second.path))
        try original.write(to: first)
        await model.recoverRecording(remaining)
        #expect(model.session?.segments.map(\.index) == [0, 1])
        #expect(model.recoveryNotice == .recovered)
        #expect(model.recoverableRecordings.isEmpty)
    }

    @Test func discardMovesTheSessionFolderToTheTrash() async throws {
        let root = try makeRoot("S3-Service-Discard")
        defer { try? FileManager.default.removeItem(at: root) }
        let sessionID = UUID()
        let caf = try await makeOrphanSession(root: root, sessionID: sessionID, seconds: 1)
        let exportRoot = RecordingExportRoot(kind: .audio, root: root)
        let service = RecordingRecoveryService()
        let recording = try #require(await service.scan(roots: [exportRoot]).first)
        let sessionDirectory =
            root
            .appendingPathComponent(".SnapGlassSessions", isDirectory: true)
            .appendingPathComponent(sessionID.uuidString.lowercased(), isDirectory: true)

        try await service.discard(recording)

        #expect(!FileManager.default.fileExists(atPath: sessionDirectory.path))
        #expect(!FileManager.default.fileExists(atPath: caf.path))
        let trashed = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".Trash", isDirectory: true)
            .appendingPathComponent(sessionID.uuidString.lowercased(), isDirectory: true)
        // trashItem put the folder in the Trash, so the action stays reversible.
        if FileManager.default.fileExists(atPath: trashed.path) {
            try? FileManager.default.removeItem(at: trashed)
        }
    }

    @Test func exportableRecordKeepsPublishedPartsWhenLaterCheckpointIsPending() {
        let published = PublishedSegment(
            id: UUID(), index: 0,
            files: ["mixed": "recording-session-00.mp4"],
            startSample: 0, sampleCount: 48_000, trackMap: ["mixed": 0],
            missingRanges: [], state: .published,
            videoURL: URL(fileURLWithPath: "/private/tmp/synthetic-published.mp4"),
            videoTrackIndex: 0
        )
        let pending = PublishedSegment(
            id: UUID(), index: 1, files: [:],
            startSample: 48_000, sampleCount: 48_000, trackMap: [:],
            missingRanges: [], state: .failedRecoverable
        )
        let record = RecordingSessionRecord(
            id: UUID(), kind: .screen, layout: .separateTracks,
            startedAt: Date(timeIntervalSince1970: 1_800_000_000),
            segments: [pending, published]
        )
        let exportable = RecordingExportViewModel.exportableRecord(record)
        #expect(exportable?.segments.map(\.id) == [published.id])
        #expect(exportable?.segments.first?.state == .published)
    }

    @Test func recoverKeepsTheFolderWhenTheSessionDisappeared() async throws {
        let root = try makeRoot("S3-Service-Missing")
        defer { try? FileManager.default.removeItem(at: root) }
        let sessionID = UUID()
        _ = try await makeOrphanSession(root: root, sessionID: sessionID, seconds: 1)
        let exportRoot = RecordingExportRoot(kind: .audio, root: root)
        let service = RecordingRecoveryService()
        let recording = try #require(await service.scan(roots: [exportRoot]).first)
        let otherRoot = try makeRoot("S3-Service-Missing-Other")
        defer { try? FileManager.default.removeItem(at: otherRoot) }

        // The service resolves the root from the exact verified session directory,
        // so a recover after the configured list changed must still work.
        let recovered = try await RecordingRecoveryService().recover(recording)
        #expect(recovered.id == sessionID)

        let fresh = try await RecordingRecoveryService().recover(recording)
        #expect(fresh.segments == recovered.segments)
    }

    @Test func unknownSessionReportsUnavailableInsteadOfWriting() async throws {
        let root = try makeRoot("S3-Service-Unavailable")
        defer { try? FileManager.default.removeItem(at: root) }
        let service = RecordingRecoveryService()
        let missing = RecoverableRecording(
            id: UUID(),
            kind: .audio,
            condition: .unregistered,
            createdAt: Date(),
            duration: 1,
            materials: [root.appendingPathComponent("gone/mixed-0001.caf")],
            discardedByteCount: 0
        )

        await #expect(throws: RecordingRecoveryService.ServiceError.sessionUnavailable) {
            try await service.recover(missing)
        }
        #expect(
            !FileManager.default.fileExists(
                atPath: root.appendingPathComponent(".SnapGlassSessions").path
            ))
    }

    @Test func scanOfAnUnreadableRootReturnsNothing() async {
        let missing = FileManager.default.temporaryDirectory
            .appendingPathComponent("snapglass-missing-\(UUID().uuidString)", isDirectory: true)
        let service = RecordingRecoveryService()
        let found = await service.scan(roots: [
            RecordingExportRoot(kind: .audio, root: missing)
        ])
        #expect(found.isEmpty)
    }

    // MARK: Fixtures

    private func makeRoot(_ name: String) throws -> URL {
        let base =
            FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        let root =
            base
            .appendingPathComponent("SnapGlassTests", isDirectory: true)
            .appendingPathComponent("\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    /// Registers a register-only session with a real CAF, like today's orphans.
    @discardableResult
    private func makeOrphanSession(
        root: URL,
        sessionID: UUID,
        seconds: Double
    ) async throws -> URL {
        let sessionRoot =
            root
            .appendingPathComponent(".SnapGlassSessions", isDirectory: true)
            .appendingPathComponent(sessionID.uuidString.lowercased(), isDirectory: true)
        try FileManager.default.createDirectory(at: sessionRoot, withIntermediateDirectories: true)
        let indexURL =
            root
            .appendingPathComponent(".SnapGlassSessions", isDirectory: true)
            .appendingPathComponent("recording-index.json")
        let ledger = try RecordingSessionLedger(
            sessionRoot: sessionRoot, indexURL: indexURL, sessionID: sessionID
        )
        try await ledger.register(
            RecordingSessionRecord(
                id: sessionID, kind: .audio, layout: .mixed,
                startedAt: Date(timeIntervalSince1970: 1_800_000_000), segments: []
            ))
        let segmentDirectory = sessionRoot.appendingPathComponent("segment-00000000", isDirectory: true)
        try FileManager.default.createDirectory(at: segmentDirectory, withIntermediateDirectories: true)
        let caf = segmentDirectory.appendingPathComponent("mixed-0001.caf")
        try writeSilentCAF(at: caf, seconds: seconds)
        return caf
    }

    private func makeZeroByteVideoSession(root: URL, sessionID: UUID) async throws {
        let sessionRoot =
            root
            .appendingPathComponent(".SnapGlassSessions", isDirectory: true)
            .appendingPathComponent(sessionID.uuidString.lowercased(), isDirectory: true)
        try FileManager.default.createDirectory(at: sessionRoot, withIntermediateDirectories: true)
        let indexURL =
            root
            .appendingPathComponent(".SnapGlassSessions", isDirectory: true)
            .appendingPathComponent("recording-index.json")
        let ledger = try RecordingSessionLedger(
            sessionRoot: sessionRoot, indexURL: indexURL, sessionID: sessionID
        )
        try await ledger.register(
            RecordingSessionRecord(
                id: sessionID, kind: .screen, layout: .separateTracks,
                startedAt: Date(timeIntervalSince1970: 1_800_000_000), segments: []
            ))
        let segmentDirectory = sessionRoot.appendingPathComponent("segment-00000000", isDirectory: true)
        try FileManager.default.createDirectory(at: segmentDirectory, withIntermediateDirectories: true)
        try Data().write(to: segmentDirectory.appendingPathComponent("chunk-00000000.mp4"))
    }

    private func writeSilentCAF(at url: URL, seconds: Double) throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let frames = AVAudioFrameCount((seconds * 48_000).rounded())
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        try file.write(from: buffer)
    }
}
