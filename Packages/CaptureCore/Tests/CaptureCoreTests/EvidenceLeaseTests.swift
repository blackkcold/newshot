import Foundation
import Testing

@testable import CaptureCore

/// Contract tests for `EvidenceLease`: the journal, the container and the file
/// identity must all agree before a single URL leaves the ledger.
///
/// Every test builds a real published product through the real publishing API, so
/// the fixture can never claim a publication the ledger would not journal.
struct EvidenceLeaseTests {
    // MARK: Happy paths

    @Test func leasesPublishedDirectoryProductInRequestedRoleOrder() async throws {
        let scene = try await EvidenceLeaseFixture.publishDirectoryProduct(
            "happy",
            roles: [
                .init(role: "mixed", fileName: "mixed-0001.caf", bytes: Data([0x43, 0x41, 0x46, 0x01]), trackIndex: 0),
                .init(
                    role: "microphone", fileName: "mic-0001.caf", bytes: Data([0x43, 0x41, 0x46, 0x02]), trackIndex: 1),
            ],
            startSample: 144_000,
            missingRanges: [RecordingSampleRange(startSample: 150_000, sampleCount: 500)]
        )
        defer { try? FileManager.default.removeItem(at: scene.root) }
        let clock = EvidenceLeaseFixture.clock
        let probe = EvidenceLeaseFixture.probe(
            tracks: [
                (fileName: "mixed-0001.caf", tracks: [EvidenceLeaseFixture.audio(index: 0, trackID: 11)]),
                (fileName: "mic-0001.caf", tracks: [EvidenceLeaseFixture.audio(index: 0, trackID: 12)]),
            ]
        )

        let lease = try await scene.ledger.leaseEvidence(
            forSession: scene.sessionID,
            segmentID: scene.segmentID,
            audioRoles: ["microphone", "mixed"],
            includeVideo: false,
            duration: 120,
            probe: probe
        )

        #expect(lease.sessionID == scene.sessionID)
        #expect(lease.segmentID == scene.segmentID)
        #expect(lease.segmentIndex == 0)
        #expect(lease.startSample == 144_000)
        #expect(lease.sampleCount == EvidenceLeaseFixture.sampleCount)
        #expect(lease.missingRanges == [RecordingSampleRange(startSample: 150_000, sampleCount: 500)])
        #expect(lease.outputRoot == scene.outputRoot)
        #expect(lease.expiresAt == clock.addingTimeInterval(120))
        // The requested order is the lease order, not journal or container order.
        #expect(lease.audioTracks.map(\.role) == ["microphone", "mixed"])
        #expect(lease.videoTrack == nil)

        // Both roles live in one-track files, so the journal's global numbering
        // (0/1) must collapse onto the only possible index.
        let mixed = try #require(lease.audioTrack(role: "mixed"))
        let microphone = try #require(lease.audioTrack(role: "microphone"))
        #expect(mixed.containerTrackIndex == 0)
        #expect(microphone.containerTrackIndex == 0)
        #expect(mixed.trackID == 11)
        #expect(microphone.trackID == 12)
        #expect(mixed.kind == .audio)
        #expect(mixed.timescale == 48_000)
        #expect(mixed.mediaOriginSeconds == 0)
        #expect(mixed.mediaDurationSeconds == 2)
        #expect(mixed.relativePath == "segment-0/mixed-0001.caf")
        #expect(mixed.url == scene.outputRoot.appendingPathComponent("segment-0/mixed-0001.caf"))
        #expect(mixed.contentHash == scene.contentHashes["mixed-0001.caf"])
        #expect(mixed.isContentVerified)
        #expect(mixed.signature.byteCount == 4)

        #expect(await scene.ledger.evidenceLease(lease.id) == lease)
        #expect(await scene.ledger.activeEvidenceLeaseCount(at: clock.addingTimeInterval(119)) == 1)
    }

    @Test func leasesScreenProductVideoTrackBesideAudioTrack() async throws {
        let scene = try await EvidenceLeaseFixture.publishSingleFileProduct(
            "screen",
            fileName: "segment-0.mp4",
            bytes: Data([0x4d, 0x50, 0x34, 0x01, 0x02]),
            trackMap: ["mixed": 1],
            videoTrackIndex: 0
        )
        defer { try? FileManager.default.removeItem(at: scene.root) }
        let probe = EvidenceLeaseFixture.probe(
            tracks: [
                (
                    fileName: "segment-0.mp4",
                    tracks: [
                        EvidenceLeaseFixture.video(index: 0, trackID: 21),
                        EvidenceLeaseFixture.audio(index: 1, trackID: 22),
                    ]
                )
            ]
        )

        let lease = try await scene.ledger.leaseEvidence(
            forSession: scene.sessionID,
            segmentID: scene.segmentID,
            audioRoles: ["mixed"],
            includeVideo: true,
            duration: 120,
            probe: probe
        )

        let video = try #require(lease.videoTrack)
        #expect(video.role == "video")
        #expect(video.kind == .video)
        #expect(video.containerTrackIndex == 0)
        #expect(video.trackID == 21)
        #expect(video.isContentVerified)
        // The declared audio index really is used when the file holds more than
        // one track; guessing index 0 would hand out the video samples.
        let mixed = try #require(lease.audioTrack(role: "mixed"))
        #expect(mixed.containerTrackIndex == 1)
        #expect(mixed.trackID == 22)
        #expect(await scene.ledger.activeEvidenceLeaseCount(at: EvidenceLeaseFixture.clock) == 1)
    }

    @Test func leasesVideoOnlyScreenProductWithoutAnyAudioRoles() async throws {
        // A screen read that only needs frames asks for video and no audio role.
        let scene = try await EvidenceLeaseFixture.publishSingleFileProduct(
            "video-only",
            fileName: "segment-0.mp4",
            bytes: Data([0x4d, 0x50, 0x34, 0x03]),
            trackMap: [:],
            videoTrackIndex: 0
        )
        defer { try? FileManager.default.removeItem(at: scene.root) }
        let probe = EvidenceLeaseFixture.probe(
            tracks: [
                (
                    fileName: "segment-0.mp4",
                    tracks: [EvidenceLeaseFixture.video(index: 0, trackID: 23)]
                )
            ]
        )

        let lease = try await scene.ledger.leaseEvidence(
            forSession: scene.sessionID,
            segmentID: scene.segmentID,
            audioRoles: [],
            includeVideo: true,
            probe: probe
        )

        #expect(lease.audioTracks.isEmpty)
        let video = try #require(lease.videoTrack)
        #expect(video.containerTrackIndex == 0)
        #expect(video.isContentVerified)
        #expect(video.relativePath == "segment-0.mp4")
        #expect(await scene.ledger.activeEvidenceLeaseCount() == 1)
    }

    @Test func reopenedReadOnlyLedgerReplaysThePublicationBeforeLeasing() async throws {
        let scene = try await EvidenceLeaseFixture.publishDirectoryProduct(
            "reopen",
            roles: [
                .init(role: "mixed", fileName: "mixed-0001.caf", bytes: Data([0x43, 0x41, 0x46, 0x03]), trackIndex: 0)
            ]
        )
        defer { try? FileManager.default.removeItem(at: scene.root) }
        let reopened = try await RecordingSessionLedger.openExisting(
            sessionID: scene.sessionID,
            recordingRoot: scene.root,
            indexURL: scene.indexURL
        )
        let probe = EvidenceLeaseFixture.probe(
            tracks: [
                (fileName: "mixed-0001.caf", tracks: [EvidenceLeaseFixture.audio(index: 0, trackID: 31)])
            ]
        )

        let lease = try await reopened.leaseEvidence(
            forSession: scene.sessionID,
            segmentID: scene.segmentID,
            audioRoles: ["mixed"],
            includeVideo: false,
            duration: 120,
            probe: probe
        )
        let revalidated = try await reopened.revalidateEvidenceLease(lease.id)

        #expect(revalidated == lease)
        #expect(lease.audioTracks.map(\.role) == ["mixed"])
        #expect(lease.contentHashForMixed() == scene.contentHashes["mixed-0001.caf"])
        #expect(await reopened.activeEvidenceLeaseCount() == 1)
    }

    // MARK: Request validation

    @Test func rejectsForeignSessionBeforeProbingAnyMedia() async throws {
        let scene = try await EvidenceLeaseFixture.publishDirectoryProduct(
            "session",
            roles: [
                .init(role: "mixed", fileName: "mixed-0001.caf", bytes: Data([0x43, 0x41, 0x46, 0x04]), trackIndex: 0)
            ]
        )
        defer { try? FileManager.default.removeItem(at: scene.root) }
        let log = EvidenceLeaseFixture.ProbeCallLog()
        let probe = EvidenceLeaseFixture.probe(
            tracks: [
                (fileName: "mixed-0001.caf", tracks: [EvidenceLeaseFixture.audio(index: 0, trackID: 41)])
            ],
            log: log
        )

        await #expect(throws: EvidenceLeaseError.sessionMismatch) {
            _ = try await scene.ledger.leaseEvidence(
                forSession: UUID(),
                segmentID: scene.segmentID,
                audioRoles: ["mixed"],
                includeVideo: false,
                probe: probe
            )
        }
        #expect(await log.probedURLs.isEmpty)
        #expect(await scene.ledger.activeEvidenceLeaseCount() == 0)
    }

    @Test func rejectsNonPositiveOrNonFiniteDuration() async throws {
        let scene = try await EvidenceLeaseFixture.publishDirectoryProduct(
            "duration",
            roles: [
                .init(role: "mixed", fileName: "mixed-0001.caf", bytes: Data([0x43, 0x41, 0x46, 0x05]), trackIndex: 0)
            ]
        )
        defer { try? FileManager.default.removeItem(at: scene.root) }
        let probe = EvidenceLeaseFixture.probe(
            tracks: [
                (fileName: "mixed-0001.caf", tracks: [EvidenceLeaseFixture.audio(index: 0, trackID: 51)])
            ]
        )

        for duration in [0, -1, Double.infinity, Double.nan] {
            await #expect(throws: EvidenceLeaseError.invalidDuration) {
                _ = try await scene.ledger.leaseEvidence(
                    forSession: scene.sessionID,
                    segmentID: scene.segmentID,
                    audioRoles: ["mixed"],
                    includeVideo: false,
                    duration: duration,
                    probe: probe
                )
            }
        }
        #expect(await scene.ledger.activeEvidenceLeaseCount() == 0)
    }

    @Test func capsLeaseLengthAtTwentyFourHours() async throws {
        let scene = try await EvidenceLeaseFixture.publishDirectoryProduct(
            "cap",
            roles: [
                .init(role: "mixed", fileName: "mixed-0001.caf", bytes: Data([0x43, 0x41, 0x46, 0x06]), trackIndex: 0)
            ]
        )
        defer { try? FileManager.default.removeItem(at: scene.root) }
        let probe = EvidenceLeaseFixture.probe(
            tracks: [
                (fileName: "mixed-0001.caf", tracks: [EvidenceLeaseFixture.audio(index: 0, trackID: 61)])
            ]
        )

        let lease = try await scene.ledger.leaseEvidence(
            forSession: scene.sessionID,
            segmentID: scene.segmentID,
            audioRoles: ["mixed"],
            includeVideo: false,
            duration: 1_000_000,
            probe: probe
        )

        #expect(lease.expiresAt == EvidenceLeaseFixture.clock.addingTimeInterval(86_400))
    }

    @Test func rejectsRequestThatNamesNoMedia() async throws {
        let scene = try await EvidenceLeaseFixture.publishDirectoryProduct(
            "empty",
            roles: [
                .init(role: "mixed", fileName: "mixed-0001.caf", bytes: Data([0x43, 0x41, 0x46, 0x07]), trackIndex: 0)
            ]
        )
        defer { try? FileManager.default.removeItem(at: scene.root) }
        let probe = EvidenceLeaseFixture.probe(tracks: [])

        await #expect(throws: EvidenceLeaseError.invalidRequest) {
            _ = try await scene.ledger.leaseEvidence(
                forSession: scene.sessionID,
                segmentID: scene.segmentID,
                audioRoles: [],
                includeVideo: false,
                probe: probe
            )
        }
        #expect(await scene.ledger.activeEvidenceLeaseCount() == 0)
    }

    @Test func rejectsUnknownAndUnpublishedRoles() async throws {
        let scene = try await EvidenceLeaseFixture.publishDirectoryProduct(
            "roles",
            roles: [
                .init(role: "mixed", fileName: "mixed-0001.caf", bytes: Data([0x43, 0x41, 0x46, 0x08]), trackIndex: 0)
            ]
        )
        defer { try? FileManager.default.removeItem(at: scene.root) }
        let probe = EvidenceLeaseFixture.probe(
            tracks: [
                (fileName: "mixed-0001.caf", tracks: [EvidenceLeaseFixture.audio(index: 0, trackID: 81)])
            ]
        )

        await #expect(throws: EvidenceLeaseError.roleUnavailable("keyboard")) {
            _ = try await scene.ledger.leaseEvidence(
                forSession: scene.sessionID,
                segmentID: scene.segmentID,
                audioRoles: ["keyboard"],
                includeVideo: false,
                probe: probe
            )
        }
        await #expect(throws: EvidenceLeaseError.roleUnavailable("system")) {
            _ = try await scene.ledger.leaseEvidence(
                forSession: scene.sessionID,
                segmentID: scene.segmentID,
                audioRoles: ["mixed", "system"],
                includeVideo: false,
                probe: probe
            )
        }
        #expect(await scene.ledger.activeEvidenceLeaseCount() == 0)
    }

    @Test func rejectsSegmentThatIsNotPublished() async throws {
        let scene = try await EvidenceLeaseFixture.publishDirectoryProduct(
            "unpublished",
            roles: [
                .init(role: "mixed", fileName: "mixed-0001.caf", bytes: Data([0x43, 0x41, 0x46, 0x09]), trackIndex: 0)
            ]
        )
        defer { try? FileManager.default.removeItem(at: scene.root) }
        let probe = EvidenceLeaseFixture.probe(tracks: [])

        await #expect(throws: EvidenceLeaseError.notPublished) {
            _ = try await scene.ledger.leaseEvidence(
                forSession: scene.sessionID,
                segmentID: UUID(),
                audioRoles: ["mixed"],
                includeVideo: false,
                probe: probe
            )
        }
    }

    @Test func rejectsAdoptedSegmentBecauseItsRoleMapIsNotAuthoritative() async throws {
        let base = try await EvidenceLeaseFixture.makeBase("adopted")
        defer { try? FileManager.default.removeItem(at: base.root) }
        let segmentDirectory = base.sessionRoot.appendingPathComponent("segment-000000", isDirectory: true)
        try FileManager.default.createDirectory(at: segmentDirectory, withIntermediateDirectories: true)
        let caf = segmentDirectory.appendingPathComponent("mixed-0001.caf")
        try Data([0x43, 0x41, 0x46, 0x0a]).write(to: caf)
        let adopted = try await base.ledger.adoptPublishedSegment(
            PublishedSegment(
                id: UUID(),
                index: 0,
                files: ["mixed": "segment-000000/mixed-0001.caf"],
                startSample: 0,
                sampleCount: EvidenceLeaseFixture.sampleCount,
                trackMap: ["mixed": 0],
                missingRanges: [],
                state: .published,
                materialURL: caf
            )
        )
        let probe = EvidenceLeaseFixture.probe(
            tracks: [
                (fileName: "mixed-0001.caf", tracks: [EvidenceLeaseFixture.audio(index: 0, trackID: 91)])
            ]
        )

        await #expect(throws: EvidenceLeaseError.adoptedSegment) {
            _ = try await base.ledger.leaseEvidence(
                forSession: base.ledger.sessionID,
                segmentID: adopted.id,
                audioRoles: ["mixed"],
                includeVideo: false,
                probe: probe
            )
        }
    }

}

extension EvidenceLeaseTests {
    // MARK: Material and track verification

    @Test func rejectsPublishedFileThatIsGone() async throws {
        let scene = try await EvidenceLeaseFixture.publishDirectoryProduct(
            "gone",
            roles: [
                .init(role: "mixed", fileName: "mixed-0001.caf", bytes: Data([0x43, 0x41, 0x46, 0x0b]), trackIndex: 0)
            ]
        )
        defer { try? FileManager.default.removeItem(at: scene.root) }
        let probe = EvidenceLeaseFixture.probe(tracks: [])
        try FileManager.default.removeItem(at: scene.productURL)

        await #expect(throws: EvidenceLeaseError.materialUnavailable) {
            _ = try await scene.ledger.leaseEvidence(
                forSession: scene.sessionID,
                segmentID: scene.segmentID,
                audioRoles: ["mixed"],
                includeVideo: false,
                probe: probe
            )
        }
    }

    @Test func rejectsPublishedFileWhoseContentNoLongerMatchesTheJournal() async throws {
        let scene = try await EvidenceLeaseFixture.publishDirectoryProduct(
            "rewritten",
            roles: [
                .init(role: "mixed", fileName: "mixed-0001.caf", bytes: Data([0x43, 0x41, 0x46, 0x0c]), trackIndex: 0)
            ]
        )
        defer { try? FileManager.default.removeItem(at: scene.root) }
        let probe = EvidenceLeaseFixture.probe(
            tracks: [
                (fileName: "mixed-0001.caf", tracks: [EvidenceLeaseFixture.audio(index: 0, trackID: 121)])
            ]
        )
        let file = scene.outputRoot.appendingPathComponent("segment-0/mixed-0001.caf")
        // Same length and same file: only the bytes differ, so a size or path
        // check alone would still hand out the replaced audio.
        try Data([0x43, 0x41, 0x46, 0xff]).write(to: file)

        await #expect(throws: EvidenceLeaseError.sourceChanged) {
            _ = try await scene.ledger.leaseEvidence(
                forSession: scene.sessionID,
                segmentID: scene.segmentID,
                audioRoles: ["mixed"],
                includeVideo: false,
                probe: probe
            )
        }
    }

    @Test func rejectsPublishedFileReplacedBySymbolicLink() async throws {
        let scene = try await EvidenceLeaseFixture.publishDirectoryProduct(
            "symlink",
            roles: [
                .init(role: "mixed", fileName: "mixed-0001.caf", bytes: Data([0x43, 0x41, 0x46, 0x0d]), trackIndex: 0)
            ]
        )
        defer { try? FileManager.default.removeItem(at: scene.root) }
        let probe = EvidenceLeaseFixture.probe(
            tracks: [
                (fileName: "mixed-0001.caf", tracks: [EvidenceLeaseFixture.audio(index: 0, trackID: 131)])
            ]
        )
        let file = scene.outputRoot.appendingPathComponent("segment-0/mixed-0001.caf")
        let outside = scene.root.appendingPathComponent("outside.caf")
        try FileManager.default.moveItem(at: file, to: outside)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: outside)

        await #expect(throws: EvidenceLeaseError.symbolicLink) {
            _ = try await scene.ledger.leaseEvidence(
                forSession: scene.sessionID,
                segmentID: scene.segmentID,
                audioRoles: ["mixed"],
                includeVideo: false,
                probe: probe
            )
        }
    }

    @Test func rejectsTrackWhoseContainerKindIsNotAudio() async throws {
        let scene = try await EvidenceLeaseFixture.publishSingleFileProduct(
            "mismatch",
            fileName: "segment-0.mp4",
            bytes: Data([0x4d, 0x50, 0x34, 0x0e]),
            trackMap: ["mixed": 0],
            videoTrackIndex: nil
        )
        defer { try? FileManager.default.removeItem(at: scene.root) }
        let probe = EvidenceLeaseFixture.probe(
            tracks: [
                (
                    fileName: "segment-0.mp4",
                    tracks: [
                        EvidenceLeaseFixture.video(index: 0, trackID: 141),
                        EvidenceLeaseFixture.audio(index: 1, trackID: 142),
                    ]
                )
            ]
        )

        await #expect(throws: EvidenceLeaseError.trackTypeMismatch) {
            _ = try await scene.ledger.leaseEvidence(
                forSession: scene.sessionID,
                segmentID: scene.segmentID,
                audioRoles: ["mixed"],
                includeVideo: false,
                probe: probe
            )
        }
    }

    @Test func rejectsJournaledTrackIndexThatTheContainerCannotProve() async throws {
        let outOfRange = try await EvidenceLeaseFixture.publishSingleFileProduct(
            "index-out-of-range",
            fileName: "segment-0.mp4",
            bytes: Data([0x4d, 0x50, 0x34, 0x0f]),
            trackMap: ["mixed": 5],
            videoTrackIndex: nil
        )
        defer { try? FileManager.default.removeItem(at: outOfRange.root) }
        let probe = EvidenceLeaseFixture.probe(
            tracks: [
                (
                    fileName: "segment-0.mp4",
                    tracks: [
                        EvidenceLeaseFixture.audio(index: 0, trackID: 151),
                        EvidenceLeaseFixture.audio(index: 1, trackID: 152),
                    ]
                )
            ]
        )

        await #expect(throws: EvidenceLeaseError.trackMappingUnprovable) {
            _ = try await outOfRange.ledger.leaseEvidence(
                forSession: outOfRange.sessionID,
                segmentID: outOfRange.segmentID,
                audioRoles: ["mixed"],
                includeVideo: false,
                probe: probe
            )
        }
        #expect(await outOfRange.ledger.activeEvidenceLeaseCount() == 0)
    }

    @Test func rejectsContainerThatReportsNoTracks() async throws {
        let scene = try await EvidenceLeaseFixture.publishDirectoryProduct(
            "empty-container",
            roles: [
                .init(role: "mixed", fileName: "mixed-0001.caf", bytes: Data([0x43, 0x41, 0x46, 0x10]), trackIndex: 0)
            ]
        )
        defer { try? FileManager.default.removeItem(at: scene.root) }
        let probe = EvidenceLeaseFixture.probe(
            tracks: [(fileName: "mixed-0001.caf", tracks: [])]
        )

        await #expect(throws: EvidenceLeaseError.containerUnreadable) {
            _ = try await scene.ledger.leaseEvidence(
                forSession: scene.sessionID,
                segmentID: scene.segmentID,
                audioRoles: ["mixed"],
                includeVideo: false,
                probe: probe
            )
        }
    }

    @Test func rejectsRoleWithoutJournaledContentHashBeforeReadingTheFile() async throws {
        // A publication whose intent does not hash the role's file cannot prove the
        // version the caller is about to read, so it must be refused, not trusted.
        let scene = try await EvidenceLeaseFixture.publishDirectoryProduct(
            "unprovable",
            roles: [
                .init(role: "mixed", fileName: "mixed-0001.caf", bytes: Data([0x43, 0x41, 0x46, 0x1a]), trackIndex: 0)
            ]
        )
        defer { try? FileManager.default.removeItem(at: scene.root) }
        let range = RecordingSampleRange(startSample: 0, sampleCount: EvidenceLeaseFixture.sampleCount)
        let segment = PublishedSegment(
            id: scene.segmentID,
            index: 0,
            files: ["mixed": "segment-0/mixed-0001.caf"],
            startSample: range.startSample,
            sampleCount: range.sampleCount,
            trackMap: ["mixed": 0],
            missingRanges: [],
            state: .published
        )
        let intent = RecordingPublishIntent(
            segmentID: scene.segmentID,
            segmentIndex: 0,
            reservedFinalURL: scene.outputRoot.appendingPathComponent("segment-0", isDirectory: true),
            stagingURL: scene.outputRoot.appendingPathComponent(".pending-segment-0", isDirectory: true),
            isDirectory: true,
            contentHashes: ["other-0001.caf": String(repeating: "a", count: 64)],
            effectiveRange: range,
            coverage: EvidenceLeaseFixture.coverage(for: range)
        )

        #expect(throws: EvidenceLeaseError.identityUnprovable) {
            _ = try RecordingSessionLedger.evidenceAudioTargets(
                roles: ["mixed"],
                segment: segment,
                intent: intent
            )
        }
    }

}
