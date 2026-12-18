import AVFoundation
import Foundation
import Testing

@testable import CaptureCore
@testable import LibraryCore

/// Contract tests for the only supported read path of published media.
///
/// Every fixture publishes real media through the real ledger, so the access layer
/// resolves a real journal and a real AVFoundation container. The lease count after
/// each path is the acceptance observable: a read that hands out media must leave
/// nothing held. The count is process-wide, so this suite runs serialized.
@Suite(.serialized)
struct PublishedSegmentAccessTests {
    @Test func readsPublishedSegmentInsideALeaseAndReleasesItAfterwards() async throws {
        await PublishedSegmentAccess.releaseAllLeases()
        let fixture = try await PublishedSegmentFixture.publishAudioProduct(
            "happy",
            roles: ["mixed", "microphone"]
        )
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let request = VerifiedSegmentRequest(
            sessionID: fixture.sessionID,
            segmentID: fixture.segmentID,
            audioRoles: ["mixed", "microphone"],
            includesVideo: false
        )

        let roles = try await PublishedSegmentAccess.withVerifiedSegment(
            request,
            roots: [LibraryRoot(kind: .audio, root: fixture.root)]
        ) { media in
            #expect(media.sessionID == fixture.sessionID)
            #expect(media.segmentID == fixture.segmentID)
            #expect(media.segmentIndex == 0)
            #expect(media.startSample == 0)
            #expect(media.sampleCount == fixture.sampleCount)
            #expect(media.missingRanges.isEmpty)
            #expect(media.audioTracks.map(\.role) == ["mixed", "microphone"])
            #expect(media.video == nil)
            #expect(media.expiresAt > Date())

            let mixed = try #require(media.audioTrack(role: "mixed"))
            #expect(mixed.url.lastPathComponent == "mixed-0001.caf")
            #expect(mixed.url.deletingLastPathComponent() == fixture.productURL)
            #expect(mixed.containerTrackIndex == 0)
            #expect(mixed.trackID > 0)
            #expect(mixed.timescale == 48_000)
            #expect(mixed.mediaOriginSeconds == 0)
            #expect(abs(mixed.mediaDurationSeconds - 0.5) < 0.1)
            #expect(mixed.isContentVerified)

            // The lease is held for exactly the duration of this closure.
            #expect(await PublishedSegmentAccess.activeLeaseCount() == 1)
            return media.audioTracks.map(\.role)
        }

        #expect(roles == ["mixed", "microphone"])
        #expect(await PublishedSegmentAccess.activeLeaseCount() == 0)
    }

    @Test func offlineWhenNoRootHoldsTheSession() async throws {
        await PublishedSegmentAccess.releaseAllLeases()
        let fixture = try await PublishedSegmentFixture.publishAudioProduct("offline", roles: ["mixed"])
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let request = VerifiedSegmentRequest(
            sessionID: UUID(),
            segmentID: fixture.segmentID,
            audioRoles: ["mixed"],
            includesVideo: false
        )

        await #expect(throws: PublishedSegmentAccessError.offline) {
            _ = try await PublishedSegmentAccess.withVerifiedSegment(
                request,
                roots: [LibraryRoot(kind: .audio, root: fixture.root)]
            ) { media in
                media.audioTracks.count
            }
        }
        await #expect(throws: PublishedSegmentAccessError.offline) {
            _ = try await PublishedSegmentAccess.withVerifiedSegment(request, roots: []) { media in
                media.audioTracks.count
            }
        }
        #expect(await PublishedSegmentAccess.activeLeaseCount() == 0)
    }

    @Test func ambiguousRootWhenTwoRootsHoldTheSameSession() async throws {
        await PublishedSegmentAccess.releaseAllLeases()
        let fixture = try await PublishedSegmentFixture.publishAudioProduct("ambiguous", roles: ["mixed"])
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        // A second, unrelated root that still contains this session's directory is
        // exactly the state a moved or copied library leaves behind.
        let secondRoot = try PublishedSegmentFixture.makeRoot("ambiguous-second")
        defer { try? FileManager.default.removeItem(at: secondRoot) }
        try FileManager.default.createDirectory(
            at:
                secondRoot
                .appendingPathComponent(".SnapGlassSessions", isDirectory: true)
                .appendingPathComponent(fixture.sessionID.uuidString.lowercased(), isDirectory: true),
            withIntermediateDirectories: true
        )
        let request = VerifiedSegmentRequest(
            sessionID: fixture.sessionID,
            segmentID: fixture.segmentID,
            audioRoles: ["mixed"],
            includesVideo: false
        )

        await #expect(throws: PublishedSegmentAccessError.ambiguousRoot) {
            _ = try await PublishedSegmentAccess.withVerifiedSegment(
                request,
                roots: [
                    LibraryRoot(kind: .audio, root: fixture.root),
                    LibraryRoot(kind: .audio, root: secondRoot),
                ]
            ) { media in
                media.audioTracks.count
            }
        }
        #expect(await PublishedSegmentAccess.activeLeaseCount() == 0)
    }

    @Test func rejectsSegmentThatIsNotPublished() async throws {
        await PublishedSegmentAccess.releaseAllLeases()
        let fixture = try await PublishedSegmentFixture.publishAudioProduct("not-published", roles: ["mixed"])
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let request = VerifiedSegmentRequest(
            sessionID: fixture.sessionID,
            segmentID: UUID(),
            audioRoles: ["mixed"],
            includesVideo: false
        )

        await #expect(throws: PublishedSegmentAccessError.evidence(.notPublished)) {
            _ = try await PublishedSegmentAccess.withVerifiedSegment(
                request,
                roots: [LibraryRoot(kind: .audio, root: fixture.root)]
            ) { media in
                media.audioTracks.count
            }
        }
        #expect(await PublishedSegmentAccess.activeLeaseCount() == 0)
    }

    @Test func rejectsPartialMediaSetInsteadOfHandingOutWhatItHas() async throws {
        await PublishedSegmentAccess.releaseAllLeases()
        let fixture = try await PublishedSegmentFixture.publishAudioProduct(
            "partial",
            roles: ["mixed", "microphone"]
        )
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let request = VerifiedSegmentRequest(
            sessionID: fixture.sessionID,
            segmentID: fixture.segmentID,
            audioRoles: ["mixed", "system"],
            includesVideo: false
        )

        await #expect(throws: PublishedSegmentAccessError.evidence(.roleUnavailable("system"))) {
            _ = try await PublishedSegmentAccess.withVerifiedSegment(
                request,
                roots: [LibraryRoot(kind: .audio, root: fixture.root)]
            ) { media in
                media.audioTracks.count
            }
        }
        #expect(await PublishedSegmentAccess.activeLeaseCount() == 0)
    }

    @Test func errorThrownByTheBodyIsRethrownAfterReleasingTheLease() async throws {
        await PublishedSegmentAccess.releaseAllLeases()
        let fixture = try await PublishedSegmentFixture.publishAudioProduct("body-throws", roles: ["mixed"])
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let request = VerifiedSegmentRequest(
            sessionID: fixture.sessionID,
            segmentID: fixture.segmentID,
            audioRoles: ["mixed"],
            includesVideo: false
        )

        await #expect(throws: SegmentReadFailure.self) {
            _ = try await PublishedSegmentAccess.withVerifiedSegment(
                request,
                roots: [LibraryRoot(kind: .audio, root: fixture.root)]
            ) { media in
                #expect(media.audioTracks.count == 1)
                #expect(await PublishedSegmentAccess.activeLeaseCount() == 1)
                throw SegmentReadFailure()
            }
        }
        #expect(await PublishedSegmentAccess.activeLeaseCount() == 0)
    }

    @Test func cancelledBodyReleasesTheLease() async throws {
        await PublishedSegmentAccess.releaseAllLeases()
        let fixture = try await PublishedSegmentFixture.publishAudioProduct("body-cancels", roles: ["mixed"])
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let request = VerifiedSegmentRequest(
            sessionID: fixture.sessionID,
            segmentID: fixture.segmentID,
            audioRoles: ["mixed"],
            includesVideo: false
        )
        let gate = LeaseGate()
        let roots = [LibraryRoot(kind: .audio, root: fixture.root)]

        let task = Task {
            try await PublishedSegmentAccess.withVerifiedSegment(request, roots: roots) { media in
                // Park until the test has cancelled this task, so the lease is
                // certainly held when the cancellation arrives.
                await gate.signalEnteredAndWaitForGo()
                try Task.checkCancellation()
                return media.audioTracks.count
            }
        }
        await gate.waitUntilEntered()
        #expect(await PublishedSegmentAccess.activeLeaseCount() == 1)
        task.cancel()
        await gate.open()

        await #expect(throws: CancellationError.self) {
            _ = try await task.value
        }
        #expect(await PublishedSegmentAccess.activeLeaseCount() == 0)
    }

    @Test func verifiedMediaDetectsARequestItDoesNotSatisfy() throws {
        // The access layer refuses to hand out a media value whose roles or video
        // presence differ from the request; this checks that comparison directly.
        let sessionID = UUID()
        let segmentID = UUID()
        let leaseID = UUID()
        let trackURL = URL(fileURLWithPath: "/Users/example/output/segment-0/mixed-0001.caf")
        let lease = EvidenceLease(
            id: leaseID, sessionID: sessionID, segmentID: segmentID,
            segmentIndex: 3,
            startSample: 144_000,
            sampleCount: 48_000,
            missingRanges: [RecordingSampleRange(startSample: 10, sampleCount: 5)],
            audioTracks: [
                EvidenceTrack(
                    role: "mixed",
                    url: trackURL,
                    relativePath: "segment-0/mixed-0001.caf",
                    containerTrackIndex: 0,
                    trackID: 7,
                    kind: .audio, timescale: 48_000,
                    mediaOriginSeconds: 0, mediaDurationSeconds: 1,
                    contentHash: String(repeating: "a", count: 64),
                    isContentVerified: true,
                    signature: EvidenceFileSignature(
                        byteCount: 4, modificationSeconds: 0, inode: 1, device: 1
                    )
                )
            ],
            videoTrack: nil,
            outputRoot: URL(fileURLWithPath: "/Users/example/output"),
            expiresAt: Date(timeIntervalSince1970: 1_900_000_120)
        )

        let media = VerifiedSegmentMedia(lease: lease)

        #expect(media.leaseID == leaseID)
        #expect(media.sessionID == sessionID)
        #expect(media.segmentIndex == 3)
        #expect(media.startSample == 144_000)
        #expect(media.sampleCount == 48_000)
        #expect(media.missingRanges == [RecordingSampleRange(startSample: 10, sampleCount: 5)])
        let track = try #require(media.audioTrack(role: "mixed"))
        #expect(track.url == trackURL)
        #expect(track.containerTrackIndex == 0)
        #expect(track.trackID == 7)
        #expect(track.timescale == 48_000)
        #expect(track.isContentVerified)
        #expect(media.video == nil)

        #expect(
            media.matches(
                VerifiedSegmentRequest(
                    sessionID: sessionID, segmentID: segmentID,
                    audioRoles: ["mixed"], includesVideo: false
                )))
        #expect(
            !media.matches(
                VerifiedSegmentRequest(
                    sessionID: sessionID, segmentID: segmentID,
                    audioRoles: ["mixed", "microphone"], includesVideo: false
                )))
        #expect(
            !media.matches(
                VerifiedSegmentRequest(
                    sessionID: sessionID, segmentID: segmentID,
                    audioRoles: ["mixed"], includesVideo: true
                )))
        #expect(
            !media.matches(
                VerifiedSegmentRequest(
                    sessionID: UUID(), segmentID: segmentID,
                    audioRoles: ["mixed"], includesVideo: false
                )))
        #expect(
            !media.matches(
                VerifiedSegmentRequest(
                    sessionID: sessionID, segmentID: UUID(),
                    audioRoles: ["mixed"], includesVideo: false
                )))
    }

    // MARK: Failure mapping

    @Test func mapsCancellationWithoutRelabellingIt() {
        let mapped = PublishedSegmentAccess.mapLeaseFailure(CancellationError())

        #expect(mapped is CancellationError)
        #expect(!(mapped is PublishedSegmentAccessError))
    }

    @Test func mapsEvidenceLeaseFailuresIntoTheEvidenceCase() {
        let mapped = PublishedSegmentAccess.mapLeaseFailure(EvidenceLeaseError.notPublished)

        #expect(mapped as? PublishedSegmentAccessError == .evidence(.notPublished))
        #expect(!(mapped is CancellationError))
    }

    @Test func mapsUnknownLeaseFailuresToLedgerUnavailable() {
        let failure = NSError(domain: "SnapGlassTests", code: 7)

        let mapped = PublishedSegmentAccess.mapLeaseFailure(failure)

        #expect(mapped as? PublishedSegmentAccessError == .ledgerUnavailable)
        #expect(!(mapped is CancellationError))
    }

    // MARK: Re-check between issuance and use

    @Test func refusesMediaReplacedBetweenIssuanceAndUseAndReleasesTheLease() async throws {
        await PublishedSegmentAccess.releaseAllLeases()
        let fixture = try await PublishedSegmentFixture.publishAudioProduct("stale-media", roles: ["mixed"])
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let request = VerifiedSegmentRequest(
            sessionID: fixture.sessionID,
            segmentID: fixture.segmentID,
            audioRoles: ["mixed"],
            includesVideo: false
        )
        let lease = try await fixture.ledger.leaseEvidence(
            forSession: fixture.sessionID,
            segmentID: fixture.segmentID,
            audioRoles: ["mixed"],
            includeVideo: false
        )
        #expect(await fixture.ledger.activeEvidenceLeaseCount() == 1)
        let file = try #require(fixture.files["mixed"])
        // The product is replaced after the lease was issued and before any body
        // could read it; the re-check must refuse it rather than hand it out.
        try Data([0x00, 0x01, 0x02]).write(to: file)

        await #expect(throws: PublishedSegmentAccessError.evidence(.sourceChanged)) {
            _ = try await PublishedSegmentAccess.verifiedMedia(
                for: request,
                lease: lease,
                ledger: fixture.ledger
            )
        }

        #expect(await fixture.ledger.evidenceLease(lease.id) == nil)
        #expect(await fixture.ledger.activeEvidenceLeaseCount() == 0)
        await #expect(throws: EvidenceLeaseError.leaseReleased) {
            _ = try await fixture.ledger.revalidateEvidenceLease(lease.id)
        }
    }

    @Test func verifiedMediaKeepsTheLeaseWhenTheProductIsUnchanged() async throws {
        await PublishedSegmentAccess.releaseAllLeases()
        let fixture = try await PublishedSegmentFixture.publishAudioProduct("fresh-media", roles: ["mixed"])
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let request = VerifiedSegmentRequest(
            sessionID: fixture.sessionID,
            segmentID: fixture.segmentID,
            audioRoles: ["mixed"],
            includesVideo: false
        )
        let lease = try await fixture.ledger.leaseEvidence(
            forSession: fixture.sessionID,
            segmentID: fixture.segmentID,
            audioRoles: ["mixed"],
            includeVideo: false
        )

        let media = try await PublishedSegmentAccess.verifiedMedia(
            for: request,
            lease: lease,
            ledger: fixture.ledger
        )

        #expect(media.leaseID == lease.id)
        #expect(media.audioTracks.map(\.role) == ["mixed"])
        // The lease survives the re-check; the caller that receives media owns it.
        #expect(await fixture.ledger.activeEvidenceLeaseCount() == 1)
    }

    @Test func preCancelledCallStopsBeforeLeasingAndHoldsNothing() async throws {
        await PublishedSegmentAccess.releaseAllLeases()
        let fixture = try await PublishedSegmentFixture.publishAudioProduct("pre-cancelled", roles: ["mixed"])
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let request = VerifiedSegmentRequest(
            sessionID: fixture.sessionID,
            segmentID: fixture.segmentID,
            audioRoles: ["mixed"],
            includesVideo: false
        )
        let roots = [LibraryRoot(kind: .audio, root: fixture.root)]
        let gate = LeaseGate()
        let task = Task {
            // Park before entering the access layer, so cancellation is certainly
            // already set when the layer starts.
            await gate.signalEnteredAndWaitForGo()
            return try await PublishedSegmentAccess.withVerifiedSegment(request, roots: roots) { media in
                media.audioTracks.count
            }
        }
        await gate.waitUntilEntered()
        task.cancel()
        await gate.open()

        await #expect(throws: CancellationError.self) {
            _ = try await task.value
        }
        #expect(await PublishedSegmentAccess.activeLeaseCount() == 0)
    }
}

/// The body failed on purpose; the access layer must rethrow this exact value.
private struct SegmentReadFailure: Error {}

/// Parks a task at a point the test chooses, until the test lets it continue.
private actor LeaseGate {
    private var entered = false
    private var enteredWaiter: CheckedContinuation<Void, Never>?
    private var opened = false
    private var openWaiter: CheckedContinuation<Void, Never>?

    func signalEnteredAndWaitForGo() async {
        entered = true
        enteredWaiter?.resume()
        enteredWaiter = nil
        guard !opened else { return }
        await withCheckedContinuation { openWaiter = $0 }
    }

    func waitUntilEntered() async {
        guard !entered else { return }
        await withCheckedContinuation { enteredWaiter = $0 }
    }

    func open() {
        opened = true
        openWaiter?.resume()
        openWaiter = nil
    }
}

// MARK: - Fixtures

/// Publishes a real audio product and leaves a journal the access layer can read.
enum PublishedSegmentFixture {
    static let sampleCount: Int64 = 24_000

    struct Fixture {
        let root: URL
        let sessionID: UUID
        let segmentID: UUID
        let productURL: URL
        let sampleCount: Int64
        /// Writable ledger that published the product, for tests that drive the
        /// access layer's internal steps directly.
        let ledger: RecordingSessionLedger
        /// Published file per journaled role.
        let files: [String: URL]
    }

    /// Creates an isolated library root under the caches directory.
    ///
    /// `/var` is a symbolic link on macOS and the ledger's path guards reject a
    /// symlinked component, so test roots must not live in the temporary directory.
    static func makeRoot(_ name: String) throws -> URL {
        let base =
            FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        let root =
            base
            .appendingPathComponent("SnapGlassTests", isDirectory: true)
            .appendingPathComponent("PublishedSegmentAccess-\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent(".SnapGlassSessions", isDirectory: true),
            withIntermediateDirectories: true
        )
        return root
    }

    /// Publishes a directory product with one real CAF per requested role.
    static func publishAudioProduct(
        _ name: String,
        roles: [String]
    ) async throws -> Fixture {
        let root = try makeRoot(name)
        let sessionID = UUID()
        let sessions = root.appendingPathComponent(".SnapGlassSessions", isDirectory: true)
        let sessionRoot = sessions.appendingPathComponent(sessionID.uuidString.lowercased(), isDirectory: true)
        try FileManager.default.createDirectory(at: sessionRoot, withIntermediateDirectories: true)
        let indexURL = sessions.appendingPathComponent("recording-index.json")
        let ledger = try RecordingSessionLedger(sessionRoot: sessionRoot, indexURL: indexURL, sessionID: sessionID)
        try await ledger.register(
            RecordingSessionRecord(
                id: sessionID, kind: .audio, layout: .mixed,
                startedAt: Date(timeIntervalSince1970: 1_900_000_000), segments: []
            ))

        let outputRoot = root.appendingPathComponent("output", isDirectory: true)
        try FileManager.default.createDirectory(at: outputRoot, withIntermediateDirectories: true)
        let staging = outputRoot.appendingPathComponent(".pending-segment-0", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        var hashes: [String: String] = [:]
        var files: [String: String] = [:]
        var fileNames: [String: String] = [:]
        var trackMap: [String: Int] = [:]
        for (offset, role) in roles.enumerated() {
            let fileName = "\(role.replacingOccurrences(of: "microphone", with: "mic"))-0001.caf"
            try writeCAF(at: staging.appendingPathComponent(fileName), seconds: 0.5)
            hashes[fileName] = try RecordingLedgerFileSystem.sha256(
                of: staging.appendingPathComponent(fileName)
            )
            files[role] = "segment-0/\(fileName)"
            fileNames[role] = fileName
            trackMap[role] = offset
        }
        let final = outputRoot.appendingPathComponent("segment-0", isDirectory: true)
        let range = RecordingSampleRange(startSample: 0, sampleCount: sampleCount)
        let segmentID = UUID()
        try await ledger.recordPublishIntent(
            RecordingPublishIntent(
                segmentID: segmentID,
                segmentIndex: 0,
                reservedFinalURL: final,
                stagingURL: staging,
                isDirectory: true,
                contentHashes: hashes,
                effectiveRange: range,
                coverage: RecordingSegmentCoverage(
                    segmentIndex: 0,
                    segmentStartSample: range.startSample,
                    segmentEndSample: range.endSample,
                    tracks: []
                )
            )
        )
        try FileManager.default.moveItem(at: staging, to: final)
        try await ledger.markPublished(
            PublishedSegment(
                id: segmentID,
                index: 0,
                files: files,
                startSample: range.startSample,
                sampleCount: range.sampleCount,
                trackMap: trackMap,
                missingRanges: [],
                state: .published
            ))
        return Fixture(
            root: root,
            sessionID: sessionID,
            segmentID: segmentID,
            productURL: final,
            sampleCount: sampleCount,
            ledger: ledger,
            files: fileNames.mapValues { final.appendingPathComponent($0) }
        )
    }

    /// Writes a real 48 kHz / 2-channel CAF the AVFoundation probe can read.
    @discardableResult
    static func writeCAF(at url: URL, seconds: Double) throws -> URL {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2) else {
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

    enum FixtureError: Error {
        case audioFormatUnavailable
        case audioBufferUnavailable
    }
}
