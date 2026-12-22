import Foundation
import Testing
import os

@testable import HistoryCore

struct HistorySaveSafetyTests {
    private func makeRoot(_ label: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "snapglass-history-\(label)-\(UUID().uuidString)",
                isDirectory: true
            )
    }

    private func makeHistory(root: URL, maxEntries: Int) throws -> HistoryActor {
        let policy = CleanupPolicy(
            maxEntries: maxEntries,
            retentionDays: [.image: 30, .text: 30, .thumbnail: 30],
            maxCount: [.image: 100, .text: 100, .thumbnail: 100]
        )
        return try HistoryActor(cleanupPolicy: policy, baseURL: root)
    }

    private func blockTemporaryDirectory(root: URL) throws {
        let tempDir = root.appendingPathComponent("History/v2/tmp", isDirectory: true)
        try FileManager.default.removeItem(at: tempDir)
        try Data("blocked".utf8).write(to: tempDir)
    }

    private func restoreTemporaryDirectory(root: URL) throws {
        let tempDir = root.appendingPathComponent("History/v2/tmp", isDirectory: true)
        try FileManager.default.removeItem(at: tempDir)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    @Test func failedSaveAtCapacityKeepsExistingEntryAndMedia() async throws {
        let root = makeRoot("save-failure")
        defer { try? FileManager.default.removeItem(at: root) }
        let sources = root.appendingPathComponent("sources", isDirectory: true)
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        let history = try makeHistory(root: root, maxEntries: 1)

        let oldImage = Data("old-image".utf8)
        let oldThumbnail = Data("old-thumbnail".utf8)
        let oldImageSource = sources.appendingPathComponent("old-image.bin")
        let oldThumbnailSource = sources.appendingPathComponent("old-thumbnail.bin")
        try oldImage.write(to: oldImageSource)
        try oldThumbnail.write(to: oldThumbnailSource)
        let oldEntry = HistoryEntry(
            timestamp: Date().addingTimeInterval(-120),
            textContent: "old",
            ocrConfidence: 1,
            captureMode: "area",
            imagePath: oldImageSource,
            thumbnailPath: oldThumbnailSource
        )
        try await history.save(oldEntry)
        #expect(try await history.imageData(for: oldEntry.id) == oldImage)
        #expect(try await history.thumbnailData(for: oldEntry.id) == oldThumbnail)

        let newImageSource = sources.appendingPathComponent("new-image.bin")
        try Data("new-image".utf8).write(to: newImageSource)
        let newEntry = HistoryEntry(
            timestamp: Date(),
            textContent: "new",
            ocrConfidence: 1,
            captureMode: "area",
            imagePath: newImageSource,
            thumbnailPath: sources.appendingPathComponent("missing-thumbnail.png")
        )

        await #expect(throws: HistoryError.self) {
            try await history.save(newEntry)
        }

        let kept = try await history.load(id: oldEntry.id)
        #expect(kept?.textContent == "old")
        #expect(try await history.imageData(for: oldEntry.id) == oldImage)
        #expect(try await history.thumbnailData(for: oldEntry.id) == oldThumbnail)
        #expect(try await history.load(id: newEntry.id) == nil)
        #expect(await history.count() == 1)

        let storageRoot = root.appendingPathComponent("History/v2", isDirectory: true)
        #expect(
            !FileManager.default.fileExists(
                atPath: storageRoot.appendingPathComponent(
                    "entries/\(newEntry.id.uuidString).enc"
                ).path
            )
        )
        #expect(
            !FileManager.default.fileExists(
                atPath: storageRoot.appendingPathComponent(
                    "images/\(newEntry.id.uuidString).enc"
                ).path
            )
        )

        let reloaded = try makeHistory(root: root, maxEntries: 1)
        let reloadedOld = try await reloaded.load(id: oldEntry.id)
        #expect(reloadedOld?.textContent == "old")
        #expect(try await reloaded.imageData(for: oldEntry.id) == oldImage)
        #expect(try await reloaded.thumbnailData(for: oldEntry.id) == oldThumbnail)
        #expect(await reloaded.count() == 1)
    }

    @Test func allProtectedStoreRejectsNewEntryWithoutDeletingExisting() async throws {
        let root = makeRoot("all-protected")
        defer { try? FileManager.default.removeItem(at: root) }
        let history = try makeHistory(root: root, maxEntries: 2)
        let favourite = HistoryEntry(
            timestamp: Date().addingTimeInterval(-200),
            textContent: "favourite",
            ocrConfidence: 1,
            captureMode: "area",
            isFavourite: true
        )
        let pinned = HistoryEntry(
            timestamp: Date().addingTimeInterval(-100),
            textContent: "pinned",
            ocrConfidence: 1,
            captureMode: "area",
            isProtected: true
        )
        try await history.save(favourite)
        try await history.save(pinned)

        let incoming = HistoryEntry(
            timestamp: Date(),
            textContent: "incoming",
            ocrConfidence: 1,
            captureMode: "area"
        )
        do {
            try await history.save(incoming)
            Issue.record("Expected storageFull when every existing entry is protected")
        } catch let error as HistoryError {
            switch error {
            case .storageFull(let current, let max):
                #expect(current == 2)
                #expect(max == 2)
            default:
                Issue.record("Unexpected error: \(error)")
            }
        } catch {
            Issue.record("Unexpected error: \(error)")
        }

        #expect(try await history.load(id: favourite.id)?.isFavourite == true)
        #expect(try await history.load(id: pinned.id)?.isProtected == true)
        #expect(try await history.load(id: incoming.id) == nil)
        #expect(await history.count() == 2)
    }

    @Test func successfulSaveAtCapacityEvictsOnlyOldestUnprotected() async throws {
        let root = makeRoot("successful-quota")
        defer { try? FileManager.default.removeItem(at: root) }
        let history = try makeHistory(root: root, maxEntries: 3)
        let oldest = HistoryEntry(
            timestamp: Date().addingTimeInterval(-300),
            textContent: "oldest",
            ocrConfidence: 1,
            captureMode: "area"
        )
        let middle = HistoryEntry(
            timestamp: Date().addingTimeInterval(-200),
            textContent: "middle",
            ocrConfidence: 1,
            captureMode: "area"
        )
        let protectedNewest = HistoryEntry(
            timestamp: Date().addingTimeInterval(-100),
            textContent: "protected",
            ocrConfidence: 1,
            captureMode: "area",
            isProtected: true
        )
        try await history.save(oldest)
        try await history.save(middle)
        try await history.save(protectedNewest)

        let incoming = HistoryEntry(
            timestamp: Date(),
            textContent: "incoming",
            ocrConfidence: 1,
            captureMode: "area"
        )
        try await history.save(incoming)

        #expect(try await history.load(id: oldest.id) == nil)
        #expect(try await history.load(id: middle.id)?.textContent == "middle")
        #expect(try await history.load(id: protectedNewest.id)?.isProtected == true)
        #expect(try await history.load(id: incoming.id)?.textContent == "incoming")
        #expect(await history.count() == 3)
    }

    @Test func evictionNeverSelectsIncomingEntry() async throws {
        let root = makeRoot("incoming-preserved")
        defer { try? FileManager.default.removeItem(at: root) }
        let history = try makeHistory(root: root, maxEntries: 1)
        let existing = HistoryEntry(
            timestamp: Date(),
            textContent: "existing",
            ocrConfidence: 1,
            captureMode: "area"
        )
        try await history.save(existing)

        let incoming = HistoryEntry(
            timestamp: Date().addingTimeInterval(-3_600),
            textContent: "incoming",
            ocrConfidence: 1,
            captureMode: "area"
        )
        try await history.save(incoming)

        #expect(try await history.load(id: existing.id) == nil)
        #expect(try await history.load(id: incoming.id)?.textContent == "incoming")
        #expect(await history.count() == 1)
    }

    @Test func replacingExistingEntryAtCapacityDoesNotEvictOthers() async throws {
        let root = makeRoot("replacement")
        defer { try? FileManager.default.removeItem(at: root) }
        let history = try makeHistory(root: root, maxEntries: 2)
        let first = HistoryEntry(
            timestamp: Date().addingTimeInterval(-200),
            textContent: "first",
            ocrConfidence: 1,
            captureMode: "area"
        )
        let second = HistoryEntry(
            timestamp: Date().addingTimeInterval(-100),
            textContent: "second",
            ocrConfidence: 1,
            captureMode: "area"
        )
        try await history.save(first)
        try await history.save(second)

        let replacement = HistoryEntry(
            id: first.id,
            timestamp: Date(),
            textContent: "replacement",
            ocrConfidence: 1,
            captureMode: "area"
        )
        try await history.save(replacement)

        #expect(try await history.load(id: first.id)?.textContent == "replacement")
        #expect(try await history.load(id: second.id)?.textContent == "second")
        #expect(await history.count() == 2)
    }

    @Test func evictionFailureAfterCommitPreservesBothEntriesAndPostsNotification() async throws {
        let root = makeRoot("eviction-failure")
        defer { try? FileManager.default.removeItem(at: root) }
        let history = try makeHistory(root: root, maxEntries: 1)
        let old = HistoryEntry(
            timestamp: Date().addingTimeInterval(-120),
            textContent: "old",
            ocrConfidence: 1,
            captureMode: "area"
        )
        try await history.save(old)

        let notifications = OSAllocatedUnfairLock(initialState: 0)
        let observer = NotificationCenter.default.addObserver(
            forName: HistoryActor.imagesDidChange,
            object: history,
            queue: nil
        ) { _ in
            notifications.withLock { $0 += 1 }
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        try blockTemporaryDirectory(root: root)
        let incoming = HistoryEntry(
            timestamp: Date(),
            textContent: "incoming",
            ocrConfidence: 1,
            captureMode: "area"
        )
        try await history.save(incoming)

        #expect(notifications.withLock { $0 } == 1)
        #expect(try await history.load(id: old.id)?.textContent == "old")
        #expect(try await history.load(id: incoming.id)?.textContent == "incoming")
        #expect(await history.count() == 2)
    }

    @Test func cleanupFailureAfterCommitIsDeferredAndRetriedByNextSave() async throws {
        let root = makeRoot("cleanup-failure")
        defer { try? FileManager.default.removeItem(at: root) }
        let foreverPolicy = CleanupPolicy(
            maxEntries: 10,
            retentionDays: [.image: Int.max, .text: Int.max, .thumbnail: Int.max],
            maxCount: [.image: 100, .text: 100, .thumbnail: 100]
        )
        let writer = try HistoryActor(cleanupPolicy: foreverPolicy, baseURL: root)
        let expired = HistoryEntry(
            timestamp: Date().addingTimeInterval(-40 * 86_400),
            textContent: "expired",
            ocrConfidence: 1,
            captureMode: "area"
        )
        try await writer.save(expired)

        let history = try makeHistory(root: root, maxEntries: 10)
        let notifications = OSAllocatedUnfairLock(initialState: 0)
        let observer = NotificationCenter.default.addObserver(
            forName: HistoryActor.imagesDidChange,
            object: history,
            queue: nil
        ) { _ in
            notifications.withLock { $0 += 1 }
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        try blockTemporaryDirectory(root: root)
        let firstIncoming = HistoryEntry(
            timestamp: Date(),
            textContent: "first-incoming",
            ocrConfidence: 1,
            captureMode: "area"
        )
        try await history.save(firstIncoming)

        #expect(notifications.withLock { $0 } == 1)
        #expect(try await history.load(id: expired.id)?.textContent == "expired")
        #expect(try await history.load(id: firstIncoming.id)?.textContent == "first-incoming")
        #expect(await history.count() == 2)

        try restoreTemporaryDirectory(root: root)
        let secondIncoming = HistoryEntry(
            timestamp: Date().addingTimeInterval(1),
            textContent: "second-incoming",
            ocrConfidence: 1,
            captureMode: "area"
        )
        try await history.save(secondIncoming)

        #expect(notifications.withLock { $0 } >= 2)
        #expect(try await history.load(id: expired.id) == nil)
        #expect(try await history.load(id: firstIncoming.id)?.textContent == "first-incoming")
        #expect(try await history.load(id: secondIncoming.id)?.textContent == "second-incoming")
        #expect(await history.count() == 2)
    }

    @Test func automaticSaveDecisionHonoursSwitchAndCopyPrecondition() {
        #expect(
            !HistoryAutomaticSaveDecision.shouldPersist(
                autoSaveEnabled: false,
                requiresCopySuccess: false,
                copySucceeded: true
            )
        )
        #expect(
            !HistoryAutomaticSaveDecision.shouldPersist(
                autoSaveEnabled: false,
                requiresCopySuccess: true,
                copySucceeded: true
            )
        )
        #expect(
            !HistoryAutomaticSaveDecision.shouldPersist(
                autoSaveEnabled: true,
                requiresCopySuccess: true,
                copySucceeded: false
            )
        )
        #expect(
            HistoryAutomaticSaveDecision.shouldPersist(
                autoSaveEnabled: true,
                requiresCopySuccess: false,
                copySucceeded: false
            )
        )
        #expect(
            HistoryAutomaticSaveDecision.shouldPersist(
                autoSaveEnabled: true,
                requiresCopySuccess: true,
                copySucceeded: true
            )
        )
        #expect(
            HistoryAutomaticSaveDecision.shouldPersist(
                autoSaveEnabled: true,
                requiresCopySuccess: false,
                copySucceeded: true
            )
        )
    }
}
