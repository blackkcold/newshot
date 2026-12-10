import Foundation
import Testing

@testable import HistoryCore

struct HistoryStorageUsageTests {
    /// A throwaway folder that is removed when the test ends.
    private func temporaryFolder() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("history-storage-\(UUID().uuidString)", isDirectory: true)
    }

    private func write(_ bytes: Int, to url: URL, fileManager: FileManager) throws {
        try fileManager.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(repeating: 0x2A, count: bytes).write(to: url)
    }

    @Test func missingFolderIsEmptyAndComplete() {
        let root = temporaryFolder()
        let measurement = HistoryActor.measure(root)
        #expect(measurement.bytes == 0)
        #expect(measurement.fileCount == 0)
        #expect(!measurement.isPartial)
    }

    @Test func measureCountsNestedFiles() throws {
        let root = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = FileManager.default
        try write(12, to: root.appendingPathComponent("a.enc"), fileManager: manager)
        try write(30, to: root.appendingPathComponent("nested/b.enc"), fileManager: manager)

        let measurement = HistoryActor.measure(root)
        #expect(measurement.bytes == 42)
        #expect(measurement.fileCount == 2)
        #expect(!measurement.isPartial)
    }

    @Test func trashCountCountsEntriesNotFiles() throws {
        let root = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = FileManager.default
        // One deleted screenshot stores three files in one folder.
        try write(4, to: root.appendingPathComponent("A/entry.enc"), fileManager: manager)
        try write(4, to: root.appendingPathComponent("A/image.enc"), fileManager: manager)
        try write(4, to: root.appendingPathComponent("A/deletedAt"), fileManager: manager)
        try write(4, to: root.appendingPathComponent("B/entry.enc"), fileManager: manager)

        #expect(HistoryActor.countSubdirectories(root) == 2)
        #expect(HistoryActor.measure(root).fileCount == 4)
    }
}
