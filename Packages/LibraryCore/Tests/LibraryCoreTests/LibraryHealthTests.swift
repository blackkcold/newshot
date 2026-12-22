import CaptureCore
import Foundation
import HistoryCore
import Testing

@testable import LibraryCore

struct LibraryHealthTests {
    // MARK: - Empty library

    @Test func emptyFoldersReportZero() async throws {
        let support = try makeSupportRoot("empty")
        defer { try? FileManager.default.removeItem(at: support) }

        let service = LibraryHealthService(
            supportPath: support,
            recordingRoots: [],
            legacySupportPaths: []
        )
        let report = await service.check(now: Date(timeIntervalSince1970: 1_000))

        #expect(report.screenshotEntries == 0)
        #expect(report.screenshotImages == 0)
        #expect(report.screenshotThumbs == 0)
        #expect(report.decodableScreenshots == 0)
        #expect(report.recordingRoots.isEmpty)
        #expect(report.publishedSessions == 0)
        #expect(report.unpublishedSessions == 0)
        #expect(report.looseMedia.isEmpty)
        #expect(report.metadataFilePresent == false)
        #expect(report.legacySupportPaths.isEmpty)
        #expect(report.supportPath == support.standardizedFileURL.path)
    }

    // MARK: - Screenshot history

    @Test func countsHistoryFilesAndDecodableEntries() async throws {
        let support = try makeSupportRoot("history")
        defer { try? FileManager.default.removeItem(at: support) }

        let history = try HistoryActor(baseURL: support)
        try await history.save(
            HistoryEntry(timestamp: Date(), textContent: "one", ocrConfidence: 1, captureMode: "area")
        )
        try await history.save(
            HistoryEntry(timestamp: Date(), textContent: "two", ocrConfidence: 1, captureMode: "window")
        )

        let historyRoot = support.appendingPathComponent("History/v2", isDirectory: true)
        try writeFiles(
            count: 3,
            named: "image",
            fileExtension: "enc",
            in: historyRoot.appendingPathComponent("images", isDirectory: true)
        )
        try writeFiles(
            count: 2,
            named: "thumb",
            fileExtension: "png",
            in: historyRoot.appendingPathComponent("thumbs", isDirectory: true)
        )

        let service = LibraryHealthService(
            supportPath: support,
            recordingRoots: [],
            legacySupportPaths: []
        )
        let report = await service.check()

        #expect(report.screenshotEntries == 2)
        #expect(report.screenshotImages == 3)
        #expect(report.screenshotThumbs == 2)
        #expect(report.decodableScreenshots == 2)
        #expect(report.metadataFilePresent == false)
    }

    @Test func metadataPresenceUsesTheCanonicalLibraryFile() async throws {
        let support = try makeSupportRoot("metadata")
        defer { try? FileManager.default.removeItem(at: support) }

        let metadataURL =
            support
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent(RecordingLibraryStore.defaultFileName)
        try FileManager.default.createDirectory(
            at: metadataURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("{}".utf8).write(to: metadataURL)

        let service = LibraryHealthService(
            supportPath: support,
            recordingRoots: [],
            legacySupportPaths: []
        )
        let report = await service.check()

        #expect(report.metadataFilePresent)
    }

    // MARK: - Recordings

    @Test func separatesPublishedAndUnpublishedSessions() async throws {
        let root = try makeRecordingRoot("sessions")
        defer { try? FileManager.default.removeItem(at: root) }

        let publishedAudio = UUID()
        let publishedVideo = UUID()
        let unpublished = UUID()
        try await registerPublishedSession(
            root: root, sessionID: publishedAudio, relativePath: "segment-00000000/mixed-0001.caf"
        )
        try await registerPublishedSession(
            root: root, sessionID: publishedVideo, kind: .screen,
            relativePath: "segment-00000000/mixed-0001.caf"
        )
        try FileManager.default.createDirectory(
            at: sessionsDirectory(root).appendingPathComponent(unpublished.uuidString.lowercased()),
            withIntermediateDirectories: true
        )

        let service = LibraryHealthService(
            supportPath: root.appendingPathComponent("Support", isDirectory: true),
            recordingRoots: [LibraryRoot(kind: .screen, root: root)],
            legacySupportPaths: []
        )
        let report = await service.check()

        #expect(report.publishedSessions == 2)
        #expect(report.unpublishedSessions == 1)
        #expect(report.recordingRoots == [root.standardizedFileURL.path])
    }

    @Test func deletionRechecksForUnrecoveredMediaEvenWhenOnlyPublishedSegmentsAreVisible() async throws {
        let root = try makeRecordingRoot("partial-delete")
        defer { try? FileManager.default.removeItem(at: root) }
        let id = UUID()
        let relative = "segment-00000000/mixed-0001.caf"
        try await registerPublishedSession(root: root, sessionID: id, relativePath: relative)
        let metadata = RecordingLibraryStore(fileURL: root.appendingPathComponent("metadata.json"))
        let service = RecordingLibraryService(roots: [LibraryRoot(kind: .audio, root: root)], metadataStore: metadata)
        let stale = try #require(await service.scan().groups.first)
        let sessions = sessionsDirectory(root)
        let session = sessions.appendingPathComponent(id.uuidString.lowercased(), isDirectory: true)
        let pending = session.appendingPathComponent("segment-00000000/mixed-0002.caf")
        try Data("not recovered".utf8).write(to: pending)
        let ledger = try RecordingSessionLedger(
            sessionRoot: session, indexURL: sessions.appendingPathComponent("recording-index.json"), sessionID: id
        )
        try await ledger.commit(
            CheckpointCommit(
                checkpointID: UUID(), segmentIndex: 0,
                range: SampleRange(startSample: 48_000, sampleCount: 48_000),
                trackURLs: [.mixed: pending], committedAt: Date()
            ))

        let report = await RecordingDeletionService(metadataStore: metadata).delete(stale)
        #expect(!report.succeeded)
        #expect(report.deletedSessionCount == 0)
        #expect(report.trashedURLs.isEmpty)
        #expect(FileManager.default.fileExists(atPath: pending.path))
        #expect(FileManager.default.fileExists(atPath: session.appendingPathComponent(relative).path))
    }

    @Test func looseMediaSkipsReferencedAndHiddenSessionFiles() async throws {
        let root = try makeRecordingRoot("loose")
        defer { try? FileManager.default.removeItem(at: root) }

        let publishedID = UUID()
        let publishedRelative = "published/voice.m4a"
        try await registerPublishedSession(
            root: root,
            sessionID: publishedID,
            relativePath: publishedRelative
        )
        // The library resolves a published product both under the root and
        // under the session folder; the root copy must not be reported as loose.
        let referencedAtRoot = root.appendingPathComponent(publishedRelative)
        try FileManager.default.createDirectory(
            at: referencedAtRoot.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("published".utf8).write(to: referencedAtRoot)

        try Data("loose audio".utf8).write(to: root.appendingPathComponent("voice-note.m4a"))
        try Data("loose video".utf8).write(to: root.appendingPathComponent("clip.mov"))
        try Data("ignored".utf8).write(to: root.appendingPathComponent("notes.txt"))

        let sessionFile = sessionsDirectory(root)
            .appendingPathComponent(publishedID.uuidString.lowercased(), isDirectory: true)
            .appendingPathComponent("orphan.m4a")
        try Data("inside".utf8).write(to: sessionFile)

        let service = LibraryHealthService(
            supportPath: root.appendingPathComponent("Support", isDirectory: true),
            recordingRoots: [LibraryRoot(kind: .screen, root: root)],
            legacySupportPaths: []
        )
        let report = await service.check()

        let names = Set(report.looseMedia.map(\.url.lastPathComponent))
        #expect(names == ["voice-note.m4a", "clip.mov"])
        #expect(report.looseMedia.first(where: { $0.url.lastPathComponent == "voice-note.m4a" })?.kind == .audio)
        #expect(report.looseMedia.first(where: { $0.url.lastPathComponent == "clip.mov" })?.kind == .video)
        #expect(report.looseMedia.allSatisfy { $0.byteSize > 0 })
        #expect(report.looseMedia.allSatisfy { $0.modifiedAt != nil })
    }

    // MARK: - Legacy folders

    @Test func defaultLegacySupportPathsKeepOldCandidatesForNormalInstances() {
        let home = URL(fileURLWithPath: "/Users/synthetic", isDirectory: true)
        let applicationSupport =
            home
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
        let containerSupport =
            home
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Containers", isDirectory: true)
            .appendingPathComponent("com.snapglass.app", isDirectory: true)
            .appendingPathComponent("Data", isDirectory: true)
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
        let expected = ["SnapGlass", "NewShot"].flatMap { name in
            [
                applicationSupport.appendingPathComponent(name, isDirectory: true),
                containerSupport.appendingPathComponent(name, isDirectory: true),
            ]
        }

        let paths = LibraryHealthService.defaultLegacySupportPaths(
            homeDirectory: home,
            isolationEnabled: false
        )
        #expect(paths == expected)
    }

    @Test func defaultLegacySupportPathsAreEmptyForIsolatedInstances() {
        let home = URL(fileURLWithPath: "/Users/synthetic", isDirectory: true)
        let paths = LibraryHealthService.defaultLegacySupportPaths(
            homeDirectory: home,
            isolationEnabled: true
        )
        #expect(paths.isEmpty)
    }

    @Test func reportsOnlyLegacyFoldersThatStillHoldLibraryData() async throws {
        let base = try makeSupportRoot("legacy")
        defer { try? FileManager.default.removeItem(at: base) }

        let canonical = base.appendingPathComponent("SnapGlass", isDirectory: true)
        let oldName = base.appendingPathComponent("NewShot", isDirectory: true)
        let empty = base.appendingPathComponent("Empty", isDirectory: true)
        try FileManager.default.createDirectory(
            at: canonical.appendingPathComponent("History", isDirectory: true),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: oldName.appendingPathComponent("Library", isDirectory: true),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)

        let service = LibraryHealthService(
            supportPath: canonical,
            recordingRoots: [],
            legacySupportPaths: [canonical, oldName, empty]
        )
        let report = await service.check()

        #expect(report.legacySupportPaths == [oldName.standardizedFileURL.path])
    }

    // MARK: - Metadata rebuild

    @Test func rebuildCreatesMissingMetadata() async throws {
        let base = try makeSupportRoot("rebuild-missing")
        defer { try? FileManager.default.removeItem(at: base) }
        let metadataURL =
            base
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent(RecordingLibraryStore.defaultFileName)

        let rebuilder = LibraryMetadataRebuilder(metadataURL: metadataURL)
        let outcome = try await rebuilder.rebuildIfNeeded()

        #expect(outcome == .created)
        #expect(FileManager.default.fileExists(atPath: metadataURL.path))
        let decoded = try decodeMetadata(at: metadataURL)
        #expect(decoded == RecordingLibraryMetadata.empty)
    }

    @Test func rebuildSkipsMetadataThatHoldsUserFields() async throws {
        let base = try makeSupportRoot("rebuild-existing")
        defer { try? FileManager.default.removeItem(at: base) }
        let metadataURL =
            base
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent(RecordingLibraryStore.defaultFileName)
        try FileManager.default.createDirectory(
            at: metadataURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        let store = RecordingLibraryStore(fileURL: metadataURL)
        let sessionID = UUID()
        await store.setDisplayName("Keep me", for: sessionID)
        await store.saveNow()
        let before = try Data(contentsOf: metadataURL)

        let outcome = try await LibraryMetadataRebuilder(metadataURL: metadataURL)
            .rebuildIfNeeded(now: Date(timeIntervalSince1970: 1_700_000_000))

        #expect(outcome == .skippedExisting)
        #expect(try Data(contentsOf: metadataURL) == before)
    }

    @Test func rebuildBacksUpAnEmptyFileBeforeReplacingIt() async throws {
        let base = try makeSupportRoot("rebuild-empty")
        defer { try? FileManager.default.removeItem(at: base) }
        let metadataURL =
            base
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent(RecordingLibraryStore.defaultFileName)
        try FileManager.default.createDirectory(
            at: metadataURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data().write(to: metadataURL)

        let outcome = try await LibraryMetadataRebuilder(metadataURL: metadataURL)
            .rebuildIfNeeded(now: Date(timeIntervalSince1970: 1_700_000_000))

        guard case .replacedEmpty(let backupURL) = outcome else {
            Issue.record("Expected replacedEmpty, got \(outcome)")
            return
        }
        #expect(FileManager.default.fileExists(atPath: backupURL.path))
        #expect(try Data(contentsOf: backupURL).isEmpty)
        let decoded = try decodeMetadata(at: metadataURL)
        #expect(decoded == RecordingLibraryMetadata.empty)
    }

    // MARK: - Fixtures

    private func makeSupportRoot(_ name: String) throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("snapglass-library-health-\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    /// Recording roots live under the caches directory because the ledger
    /// rejects `/var`, which `standardizedFileURL` resolves to a symlinked path.
    private func makeRecordingRoot(_ name: String) throws -> URL {
        let base =
            FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let root =
            base
            .appendingPathComponent("SnapGlassTests", isDirectory: true)
            .appendingPathComponent("LibraryHealth-\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: sessionsDirectory(root),
            withIntermediateDirectories: true
        )
        return root
    }

    private func sessionsDirectory(_ root: URL) -> URL {
        root.appendingPathComponent(".SnapGlassSessions", isDirectory: true)
    }

    /// Registers a session and adopts one published segment in place.
    ///
    /// The ledger rebuilds its record from journal events, so a segment supplied
    /// to `register` alone is not visible to `publishedSessions`; adoption is the
    /// public path that journals a published segment with existing media.
    private func registerPublishedSession(
        root: URL,
        sessionID: UUID,
        kind: RecordingKind = .audio,
        relativePath: String
    ) async throws {
        let sessions = sessionsDirectory(root)
        let sessionRoot = sessions.appendingPathComponent(
            sessionID.uuidString.lowercased(),
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: sessionRoot, withIntermediateDirectories: true)

        let ledger = try RecordingSessionLedger(
            sessionRoot: sessionRoot,
            indexURL: sessions.appendingPathComponent("recording-index.json"),
            sessionID: sessionID
        )
        try await ledger.register(
            RecordingSessionRecord(
                id: sessionID,
                kind: kind,
                layout: .mixed,
                startedAt: Date(timeIntervalSince1970: 1_800_000_000),
                segments: []
            ))

        let mediaURL = sessionRoot.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(
            at: mediaURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("published media".utf8).write(to: mediaURL)

        let segment = PublishedSegment(
            id: UUID(),
            index: 0,
            files: ["mixed": relativePath],
            startSample: 0,
            sampleCount: 48_000,
            trackMap: ["mixed": 0],
            missingRanges: [],
            state: .published,
            materialURL: mediaURL
        )
        try await ledger.adoptPublishedSegment(segment)
    }

    private func writeFiles(count: Int, named prefix: String, fileExtension ext: String, in directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for index in 0..<count {
            try Data("fixture".utf8).write(
                to: directory.appendingPathComponent("\(prefix)-\(index).\(ext)")
            )
        }
    }

    private func decodeMetadata(at url: URL) throws -> RecordingLibraryMetadata {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(RecordingLibraryMetadata.self, from: Data(contentsOf: url))
    }
}
