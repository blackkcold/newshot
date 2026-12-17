import Foundation
import Testing

@testable import CaptureCore

extension EvidenceLeaseTests {
    // MARK: Revalidation, release and lease counting

    @Test func revalidateRejectsExpiredLeaseAndDropsIt() async throws {
        let scene = try await EvidenceLeaseFixture.publishDirectoryProduct(
            "expired",
            roles: [
                .init(role: "mixed", fileName: "mixed-0001.caf", bytes: Data([0x43, 0x41, 0x46, 0x11]), trackIndex: 0)
            ]
        )
        defer { try? FileManager.default.removeItem(at: scene.root) }
        let clock = EvidenceLeaseFixture.clock
        let probe = EvidenceLeaseFixture.probe(
            tracks: [
                (fileName: "mixed-0001.caf", tracks: [EvidenceLeaseFixture.audio(index: 0, trackID: 161)])
            ]
        )
        let lease = try await scene.ledger.leaseEvidence(
            forSession: scene.sessionID,
            segmentID: scene.segmentID,
            audioRoles: ["mixed"],
            includeVideo: false,
            duration: 60,
            probe: probe
        )

        let stillValid = try await scene.ledger.revalidateEvidenceLease(
            lease.id, at: clock.addingTimeInterval(59)
        )
        await #expect(throws: EvidenceLeaseError.leaseExpired) {
            _ = try await scene.ledger.revalidateEvidenceLease(
                lease.id, at: clock.addingTimeInterval(60)
            )
        }

        #expect(stillValid == lease)
        #expect(await scene.ledger.evidenceLease(lease.id) == nil)
        #expect(await scene.ledger.activeEvidenceLeaseCount(at: clock.addingTimeInterval(60)) == 0)
    }

    @Test func activeCountPrunesExpiredLeasesWithoutRevalidation() async throws {
        let scene = try await EvidenceLeaseFixture.publishDirectoryProduct(
            "prune",
            roles: [
                .init(role: "mixed", fileName: "mixed-0001.caf", bytes: Data([0x43, 0x41, 0x46, 0x12]), trackIndex: 0)
            ]
        )
        defer { try? FileManager.default.removeItem(at: scene.root) }
        let clock = EvidenceLeaseFixture.clock
        let probe = EvidenceLeaseFixture.probe(
            tracks: [
                (fileName: "mixed-0001.caf", tracks: [EvidenceLeaseFixture.audio(index: 0, trackID: 171)])
            ]
        )
        let lease = try await scene.ledger.leaseEvidence(
            forSession: scene.sessionID,
            segmentID: scene.segmentID,
            audioRoles: ["mixed"],
            includeVideo: false,
            duration: 30,
            probe: probe
        )

        #expect(await scene.ledger.activeEvidenceLeaseCount(at: clock.addingTimeInterval(29)) == 1)
        #expect(await scene.ledger.activeEvidenceLeaseCount(at: clock.addingTimeInterval(31)) == 0)
        #expect(await scene.ledger.evidenceLease(lease.id) == nil)
    }

    @Test func revalidateRejectsFileRewrittenAfterTheLeaseWasIssued() async throws {
        let scene = try await EvidenceLeaseFixture.publishDirectoryProduct(
            "source-changed",
            roles: [
                .init(role: "mixed", fileName: "mixed-0001.caf", bytes: Data([0x43, 0x41, 0x46, 0x13]), trackIndex: 0)
            ]
        )
        defer { try? FileManager.default.removeItem(at: scene.root) }
        let clock = EvidenceLeaseFixture.clock
        let probe = EvidenceLeaseFixture.probe(
            tracks: [
                (fileName: "mixed-0001.caf", tracks: [EvidenceLeaseFixture.audio(index: 0, trackID: 181)])
            ]
        )
        let lease = try await scene.ledger.leaseEvidence(
            forSession: scene.sessionID,
            segmentID: scene.segmentID,
            audioRoles: ["mixed"],
            includeVideo: false,
            probe: probe
        )
        let file = scene.outputRoot.appendingPathComponent("segment-0/mixed-0001.caf")
        try Data([0x43, 0x41, 0x46, 0x13, 0x13]).write(to: file)

        await #expect(throws: EvidenceLeaseError.sourceChanged) {
            _ = try await scene.ledger.revalidateEvidenceLease(lease.id, at: clock.addingTimeInterval(1))
        }
    }

    @Test func revalidateRejectsFileDeletedAfterTheLeaseWasIssued() async throws {
        let scene = try await EvidenceLeaseFixture.publishDirectoryProduct(
            "source-gone",
            roles: [
                .init(role: "mixed", fileName: "mixed-0001.caf", bytes: Data([0x43, 0x41, 0x46, 0x14]), trackIndex: 0)
            ]
        )
        defer { try? FileManager.default.removeItem(at: scene.root) }
        let clock = EvidenceLeaseFixture.clock
        let probe = EvidenceLeaseFixture.probe(
            tracks: [
                (fileName: "mixed-0001.caf", tracks: [EvidenceLeaseFixture.audio(index: 0, trackID: 191)])
            ]
        )
        let lease = try await scene.ledger.leaseEvidence(
            forSession: scene.sessionID,
            segmentID: scene.segmentID,
            audioRoles: ["mixed"],
            includeVideo: false,
            probe: probe
        )
        try FileManager.default.removeItem(at: scene.outputRoot.appendingPathComponent("segment-0/mixed-0001.caf"))

        await #expect(throws: EvidenceLeaseError.materialUnavailable) {
            _ = try await scene.ledger.revalidateEvidenceLease(lease.id, at: clock.addingTimeInterval(1))
        }
    }

    @Test func releaseAllEvidenceLeasesLeavesNothingHeld() async throws {
        let scene = try await EvidenceLeaseFixture.publishDirectoryProduct(
            "release",
            roles: [
                .init(role: "mixed", fileName: "mixed-0001.caf", bytes: Data([0x43, 0x41, 0x46, 0x15]), trackIndex: 0)
            ]
        )
        defer { try? FileManager.default.removeItem(at: scene.root) }
        let clock = EvidenceLeaseFixture.clock
        let probe = EvidenceLeaseFixture.probe(
            tracks: [
                (fileName: "mixed-0001.caf", tracks: [EvidenceLeaseFixture.audio(index: 0, trackID: 201)])
            ]
        )
        let first = try await scene.ledger.leaseEvidence(
            forSession: scene.sessionID,
            segmentID: scene.segmentID,
            audioRoles: ["mixed"],
            includeVideo: false,
            probe: probe
        )
        let second = try await scene.ledger.leaseEvidence(
            forSession: scene.sessionID,
            segmentID: scene.segmentID,
            audioRoles: ["mixed"],
            includeVideo: false,
            probe: probe
        )
        #expect(await scene.ledger.activeEvidenceLeaseCount(at: clock) == 2)

        await scene.ledger.releaseAllEvidenceLeases()

        #expect(await scene.ledger.activeEvidenceLeaseCount(at: clock) == 0)
        #expect(await scene.ledger.evidenceLease(first.id) == nil)
        #expect(await scene.ledger.evidenceLease(second.id) == nil)
        await #expect(throws: EvidenceLeaseError.leaseReleased) {
            _ = try await scene.ledger.revalidateEvidenceLease(first.id, at: clock)
        }
        await #expect(throws: EvidenceLeaseError.leaseReleased) {
            _ = try await scene.ledger.revalidateEvidenceLease(second.id, at: clock)
        }
    }

    @Test func releaseEvidenceLeaseOnlyReleasesTheNamedLease() async throws {
        let scene = try await EvidenceLeaseFixture.publishDirectoryProduct(
            "release-one",
            roles: [
                .init(role: "mixed", fileName: "mixed-0001.caf", bytes: Data([0x43, 0x41, 0x46, 0x16]), trackIndex: 0)
            ]
        )
        defer { try? FileManager.default.removeItem(at: scene.root) }
        let clock = EvidenceLeaseFixture.clock
        let probe = EvidenceLeaseFixture.probe(
            tracks: [
                (fileName: "mixed-0001.caf", tracks: [EvidenceLeaseFixture.audio(index: 0, trackID: 211)])
            ]
        )
        let released = try await scene.ledger.leaseEvidence(
            forSession: scene.sessionID,
            segmentID: scene.segmentID,
            audioRoles: ["mixed"],
            includeVideo: false,
            probe: probe
        )
        let kept = try await scene.ledger.leaseEvidence(
            forSession: scene.sessionID,
            segmentID: scene.segmentID,
            audioRoles: ["mixed"],
            includeVideo: false,
            probe: probe
        )

        await scene.ledger.releaseEvidenceLease(released.id)

        #expect(await scene.ledger.evidenceLease(released.id) == nil)
        #expect(await scene.ledger.evidenceLease(kept.id) == kept)
        #expect(await scene.ledger.activeEvidenceLeaseCount(at: clock) == 1)
        let revalidated = try await scene.ledger.revalidateEvidenceLease(kept.id, at: clock)
        #expect(revalidated == kept)
    }

    @Test func releasingAnUnknownLeaseIsANoOp() async throws {
        let scene = try await EvidenceLeaseFixture.publishDirectoryProduct(
            "release-unknown",
            roles: [
                .init(role: "mixed", fileName: "mixed-0001.caf", bytes: Data([0x43, 0x41, 0x46, 0x17]), trackIndex: 0)
            ]
        )
        defer { try? FileManager.default.removeItem(at: scene.root) }
        let clock = EvidenceLeaseFixture.clock
        let probe = EvidenceLeaseFixture.probe(
            tracks: [
                (fileName: "mixed-0001.caf", tracks: [EvidenceLeaseFixture.audio(index: 0, trackID: 221)])
            ]
        )
        let lease = try await scene.ledger.leaseEvidence(
            forSession: scene.sessionID,
            segmentID: scene.segmentID,
            audioRoles: ["mixed"],
            includeVideo: false,
            probe: probe
        )

        // A cancellation path releases before it knows whether acquisition finished.
        await scene.ledger.releaseEvidenceLease(UUID())

        #expect(await scene.ledger.activeEvidenceLeaseCount(at: clock) == 1)
        #expect(await scene.ledger.evidenceLease(lease.id) == lease)
    }
}

// MARK: - Fixtures

/// Builds published products through the real ledger so the lease always reads a
/// journal the production publishing path wrote.
enum EvidenceLeaseFixture {
    /// Wall clock the fixture ledger reports; lease expiry is decided by the test.
    static let clock = Date(timeIntervalSince1970: 1_900_000_000)
    /// Samples covered by every fixture segment.
    static let sampleCount: Int64 = 96_000

    struct Base {
        let root: URL
        let sessionRoot: URL
        let indexURL: URL
        let outputRoot: URL
        let ledger: RecordingSessionLedger
    }

    struct Scene {
        let root: URL
        let indexURL: URL
        let outputRoot: URL
        let sessionID: UUID
        let segmentID: UUID
        let productURL: URL
        let contentHashes: [String: String]
        let ledger: RecordingSessionLedger
    }

    struct AudioFile {
        let role: String
        let fileName: String
        let bytes: Data
        let trackIndex: Int
    }

    /// Creates an isolated root with a registered session and a writable ledger.
    static func makeBase(_ name: String) async throws -> Base {
        let root = TestTemporaryDirectory.root("EvidenceLease-\(name)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let sessionsDirectory = root.appendingPathComponent(".SnapGlassSessions", isDirectory: true)
        try FileManager.default.createDirectory(at: sessionsDirectory, withIntermediateDirectories: true)
        let sessionID = UUID()
        let sessionRoot = sessionsDirectory.appendingPathComponent(
            sessionID.uuidString.lowercased(), isDirectory: true
        )
        try FileManager.default.createDirectory(at: sessionRoot, withIntermediateDirectories: true)
        let indexURL = sessionsDirectory.appendingPathComponent("recording-index.json")
        let ledger = try RecordingSessionLedger(
            sessionRoot: sessionRoot,
            indexURL: indexURL,
            sessionID: sessionID,
            now: { clock }
        )
        try await ledger.register(
            RecordingSessionRecord(
                id: sessionID, kind: .audio, layout: .mixed, startedAt: clock, segments: []
            ))
        let outputRoot = root.appendingPathComponent("output", isDirectory: true)
        try FileManager.default.createDirectory(at: outputRoot, withIntermediateDirectories: true)
        return Base(root: root, sessionRoot: sessionRoot, indexURL: indexURL, outputRoot: outputRoot, ledger: ledger)
    }

    /// Publishes a directory product holding one file per requested role.
    static func publishDirectoryProduct(
        _ name: String,
        roles: [AudioFile],
        startSample: Int64 = 0,
        missingRanges: [RecordingSampleRange] = []
    ) async throws -> Scene {
        let base = try await makeBase(name)
        let segmentID = UUID()
        let range = RecordingSampleRange(startSample: startSample, sampleCount: sampleCount)
        let staging = base.outputRoot.appendingPathComponent(".pending-segment-0", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        var hashes: [String: String] = [:]
        var files: [String: String] = [:]
        var trackMap: [String: Int] = [:]
        for role in roles {
            let file = staging.appendingPathComponent(role.fileName)
            try role.bytes.write(to: file, options: .withoutOverwriting)
            hashes[role.fileName] = try RecordingLedgerFileSystem.sha256(of: file)
            files[role.role] = "segment-0/\(role.fileName)"
            trackMap[role.role] = role.trackIndex
        }
        let final = base.outputRoot.appendingPathComponent("segment-0", isDirectory: true)
        try await base.ledger.recordPublishIntent(
            RecordingPublishIntent(
                segmentID: segmentID,
                segmentIndex: 0,
                reservedFinalURL: final,
                stagingURL: staging,
                isDirectory: true,
                contentHashes: hashes,
                effectiveRange: range,
                coverage: coverage(for: range)
            ))
        try FileManager.default.moveItem(at: staging, to: final)
        try await base.ledger.markPublished(
            PublishedSegment(
                id: segmentID,
                index: 0,
                files: files,
                startSample: range.startSample,
                sampleCount: range.sampleCount,
                trackMap: trackMap,
                missingRanges: missingRanges,
                state: .published
            ))
        return Scene(
            root: base.root,
            indexURL: base.indexURL,
            outputRoot: base.outputRoot,
            sessionID: base.ledger.sessionID,
            segmentID: segmentID,
            productURL: final,
            contentHashes: hashes,
            ledger: base.ledger
        )
    }

    /// Publishes a single-file product, which is how a screen product is laid out.
    static func publishSingleFileProduct(
        _ name: String,
        fileName: String,
        bytes: Data,
        trackMap: [String: Int],
        videoTrackIndex: Int?
    ) async throws -> Scene {
        let base = try await makeBase(name)
        let segmentID = UUID()
        let range = RecordingSampleRange(startSample: 0, sampleCount: sampleCount)
        let staging = base.outputRoot.appendingPathComponent(".pending-\(fileName)")
        try bytes.write(to: staging, options: .withoutOverwriting)
        let hash = try RecordingLedgerFileSystem.sha256(of: staging)
        let final = base.outputRoot.appendingPathComponent(fileName)
        try await base.ledger.recordPublishIntent(
            RecordingPublishIntent(
                segmentID: segmentID,
                segmentIndex: 0,
                reservedFinalURL: final,
                stagingURL: staging,
                isDirectory: false,
                contentHashes: [fileName: hash],
                effectiveRange: range,
                coverage: coverage(for: range)
            ))
        try FileManager.default.moveItem(at: staging, to: final)
        try await base.ledger.markPublished(
            PublishedSegment(
                id: segmentID,
                index: 0,
                files: trackMap.mapValues { _ in fileName },
                startSample: range.startSample,
                sampleCount: range.sampleCount,
                trackMap: trackMap,
                missingRanges: [],
                state: .published,
                videoURL: videoTrackIndex == nil ? nil : final,
                videoTrackIndex: videoTrackIndex
            ))
        return Scene(
            root: base.root,
            indexURL: base.indexURL,
            outputRoot: base.outputRoot,
            sessionID: base.ledger.sessionID,
            segmentID: segmentID,
            productURL: final,
            contentHashes: [fileName: hash],
            ledger: base.ledger
        )
    }

    static func coverage(for range: RecordingSampleRange) -> RecordingSegmentCoverage {
        RecordingSegmentCoverage(
            segmentIndex: 0,
            segmentStartSample: range.startSample,
            segmentEndSample: range.endSample,
            tracks: []
        )
    }

    // MARK: Container doubles

    static func audio(
        index: Int,
        trackID: Int32,
        timescale: Int32 = 48_000,
        startSeconds: Double = 0,
        durationSeconds: Double = 2
    ) -> EvidenceContainerTrack {
        EvidenceContainerTrack(
            index: index,
            trackID: trackID,
            kind: .audio,
            timescale: timescale,
            startSeconds: startSeconds,
            durationSeconds: durationSeconds
        )
    }

    static func video(
        index: Int,
        trackID: Int32,
        timescale: Int32 = 600,
        startSeconds: Double = 0,
        durationSeconds: Double = 2
    ) -> EvidenceContainerTrack {
        EvidenceContainerTrack(
            index: index,
            trackID: trackID,
            kind: .video,
            timescale: timescale,
            startSeconds: startSeconds,
            durationSeconds: durationSeconds
        )
    }

    /// Records which files the lease actually asked the container reader about.
    actor ProbeCallLog {
        private(set) var probedURLs: [URL] = []

        func record(_ url: URL) {
            probedURLs.append(url)
        }
    }

    /// A container reader with a known track layout, keyed by file name.
    struct FakeProbe: EvidenceContainerProbing {
        let layout: [String: [EvidenceContainerTrack]]
        var failure: EvidenceLeaseError?
        var log: ProbeCallLog?

        func tracks(of url: URL) async throws -> [EvidenceContainerTrack] {
            await log?.record(url)
            if let failure { throw failure }
            guard let tracks = layout[url.lastPathComponent] else {
                throw EvidenceLeaseError.containerUnreadable
            }
            return tracks
        }
    }

    static func probe(
        tracks: [(fileName: String, tracks: [EvidenceContainerTrack])],
        log: ProbeCallLog? = nil
    ) -> FakeProbe {
        FakeProbe(
            layout: Dictionary(uniqueKeysWithValues: tracks.map { ($0.fileName, $0.tracks) }),
            log: log
        )
    }
}

extension EvidenceLease {
    /// The published hash of the leased `mixed` track, if any.
    func contentHashForMixed() -> String? {
        audioTrack(role: "mixed")?.contentHash
    }
}
