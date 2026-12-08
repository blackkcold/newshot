import AppKit
import CaptureCore
import HistoryCore
import SharedKit

/// Presented-image and feedback access for the screenshot shelf.
///
/// Kept out of the manager class body so the core class stays within the project's type-body
/// limit. These methods only read the manager's internal session state and the drag export
/// cache; moving them changes no behavior.
@MainActor
extension ScreenshotShelfManager {
    /// Bytes the user sees and drags: the presented image when a mockup is
    /// applied, otherwise the raw capture. The session store keeps the raw
    /// original for history/re-edit.
    func presentedData(for captureID: UUID) async throws -> Data? {
        if let artifact = await dragExportStore.awaitArtifact(for: captureID) {
            // Read the cached file off the main actor; a full-resolution PNG is large enough to
            // hitch the drag if the bytes are pulled while the pointer is moving.
            let url = artifact.url
            return try await Task.detached(priority: .userInitiated) {
                try Data(contentsOf: url)
            }.value
        }
        if let style = cardsByID[captureID]?.mockupStyle,
            let rawData = try await originalData(for: captureID),
            let raw = NSImage(data: rawData)?.cgImage(
                forProposedRect: nil,
                context: nil,
                hints: nil
            ),
            let rendered = await Task.detached(
                priority: .userInitiated,
                operation: {
                    MockupRenderer.render(raw, style: style)
                }
            ).value,
            let assets = await Task.detached(
                priority: .utility,
                operation: {
                    ScreenshotShelfAssetEncoder.encode(rendered)
                }
            ).value
        {
            return assets.originalData
        }
        return try await originalData(for: captureID)
    }

    func originalData(for captureID: UUID) async throws -> Data? {
        guard let entry = state.entries.first(where: { $0.captureID == captureID }) else { return nil }
        if let historyID = entry.historyID {
            guard let history = HistoryActor.shared else {
                throw ScreenshotShelfAssetError.historyUnavailable
            }
            return try await history.imageData(for: historyID)
        }
        guard let sessionStore else {
            throw ScreenshotShelfAssetError.sessionStorageUnavailable
        }
        return try await sessionStore.originalData(for: captureID)
    }

    func reportFeedback(captureID: UUID, message: ScreenshotShelfMessage, isError: Bool = false) {
        guard var card = cardsByID[captureID] else { return }
        card.feedbackMessage = message
        if isError { card.errorMessage = message }
        cardsByID[captureID] = card
        synchronizeCards()
        schedulePresentationUpdate()
    }
}
