import Foundation
import SharedKit

/// Reads the cheapest proof that this Mac has been used before.
///
/// The probe never decrypts a history entry and never asks `HistoryActor` to load
/// its index: onboarding runs on the launch path, and a guide decision must not
/// pay for reading every screenshot. Listing a handful of folders answers the only
/// question the policy asks — "is there saved work here?".
enum OnboardingUsageEvidenceProbe {
    /// Media extensions a recording root can hold.
    private static let mediaExtensions: Set<String> = [
        "mp4", "mov", "m4v", "caf", "m4a", "wav", "aiff", "flac",
    ]

    /// Resolves the current evidence.
    ///
    /// - Parameters:
    ///   - fileManager: File manager used for the listings; injectable for tests.
    ///   - defaults: Defaults domain that stores recording destinations.
    /// - Returns: `.found` when saved work exists, `.unknown` when a folder could
    ///   not be read, `.none` otherwise.
    static func current(
        fileManager: FileManager = .default,
        defaults: UserDefaults = .standard
    ) -> OnboardingUsageEvidence {
        var sawUnreadableFolder = false

        func merge(_ result: FolderEvidence) -> Bool {
            switch result {
            case .empty:
                return false
            case .content:
                return true
            case .unreadable:
                sawUnreadableFolder = true
                return false
            }
        }

        var found = false

        if let support = applicationSupportDirectory(fileManager: fileManager) {
            let history = support.appendingPathComponent("History", isDirectory: true)
            for relative in ["v2/entries", "v2/images", "v2/thumbs", "entries", "images", "thumbs"] {
                let folder = history.appendingPathComponent(relative)
                found = merge(folderEvidence(folder, fileManager: fileManager)) || found
            }

            let library = support.appendingPathComponent("Library", isDirectory: true)
            let metadata = library.appendingPathComponent("recording-library.json")
            let thumbnails = library.appendingPathComponent("Thumbnails")
            found = merge(metadataEvidence(metadata, fileManager: fileManager)) || found
            found = merge(folderEvidence(thumbnails, fileManager: fileManager)) || found
        }

        for root in RecordingExportRoots.current(in: defaults, fileManager: fileManager) {
            found = merge(recordingRootEvidence(root.root, fileManager: fileManager)) || found
        }

        if found { return .found }
        return sawUnreadableFolder ? .unknown : .none
    }

    // MARK: - Folder checks

    private enum FolderEvidence {
        case empty
        case content
        case unreadable
    }

    private static func folderEvidence(_ url: URL, fileManager: FileManager) -> FolderEvidence {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            return .empty
        }
        guard isDirectory.boolValue else { return .empty }
        do {
            let names = try fileManager.contentsOfDirectory(atPath: url.path)
            return names.contains { !$0.hasPrefix(".") } ? .content : .empty
        } catch {
            return .unreadable
        }
    }

    private static func metadataEvidence(_ url: URL, fileManager: FileManager) -> FolderEvidence {
        guard let attributes = try? fileManager.attributesOfItem(atPath: url.path),
            let size = attributes[.size] as? NSNumber
        else {
            // A missing file is normal; a path that exists but cannot be read is not.
            return fileManager.fileExists(atPath: url.path) ? .unreadable : .empty
        }
        return size.intValue > 2 ? .content : .empty
    }

    /// A recording folder counts as used when it holds media or a finished session,
    /// not merely because the app created the folder on first launch.
    private static func recordingRootEvidence(_ root: URL, fileManager: FileManager) -> FolderEvidence {
        var sawUnreadable = false

        if case .unreadable = folderEvidence(root, fileManager: fileManager) {
            sawUnreadable = true
        }

        do {
            let names = try fileManager.contentsOfDirectory(atPath: root.path)
            let hasMedia = names.contains { name in
                guard !name.hasPrefix(".") else { return false }
                return mediaExtensions.contains((name as NSString).pathExtension.lowercased())
            }
            if hasMedia { return .content }
        } catch {
            sawUnreadable = true
        }

        let sessions = root.appendingPathComponent(ProductPaths.sessionsDirectoryName, isDirectory: true)
        switch folderEvidence(sessions, fileManager: fileManager) {
        case .content:
            return .content
        case .unreadable:
            sawUnreadable = true
        case .empty:
            break
        }

        return sawUnreadable ? .unreadable : .empty
    }

    private static func applicationSupportDirectory(fileManager: FileManager) -> URL? {
        // Agent mode replaces HOME, so the standard lookup already lands in the
        // isolated data root; resolving it here keeps the probe read-only.
        fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent(ProductPaths.applicationSupportDirectoryName, isDirectory: true)
    }
}
