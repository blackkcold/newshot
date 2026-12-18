import AppKit
import UniformTypeIdentifiers

/// One explicit export target: exactly the bytes the user chose to write, and its truthful type.
private struct LiftExportFile {
    let data: Data
    let name: String
    let type: UTType
}

/// Copy, explicit file export, native drag hand-off and key routing for the lift surfaces.
///
/// Nothing here writes the general pasteboard on its own, writes a temporary plaintext file, or
/// starts a drag from a payload that is not ready.
@MainActor
extension LiftWorkspace {
    // MARK: - Copy

    func copyVisibleContent(from card: LiftCardModel) {
        guard let payload = card.visiblePayload, !payload.isEmpty else {
            card.markFeedback("Nothing is ready to copy yet", tone: .info)
            return
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        switch payload.content {
        case let .text(text):
            pasteboard.setString(text, forType: .string)
            card.markFeedback("Text copied", tone: .success)
        case let .image(pngData, _, _):
            pasteboard.setData(pngData, forType: .png)
            card.markFeedback("Image copied", tone: .success)
        }
    }

    // MARK: - Explicit export

    func exportVisibleContent(from card: LiftCardModel) {
        guard let payload = card.visiblePayload, !payload.isEmpty else {
            card.markFeedback("Nothing is ready to export yet", tone: .info)
            return
        }
        let descriptor: LiftExportFile
        switch payload.content {
        case let .text(text):
            descriptor = LiftExportFile(data: Data(text.utf8), name: "Lift.txt", type: .plainText)
        case let .image(pngData, _, _):
            descriptor = LiftExportFile(data: pngData, name: "Lift.png", type: .png)
        }
        guard save(descriptor.data, suggestedName: descriptor.name, type: descriptor.type) else {
            return
        }
        card.markFeedback("Saved a copy", tone: .success)
    }

    func exportNewestMember() {
        guard let collection,
            let member = collection.members.last(where: { $0.isValid }),
            let image = member.image,
            let pngData = LiftImageCodec.pngData(image)
        else {
            collection?.setFeedback("Nothing is ready to export yet")
            return
        }
        guard save(pngData, suggestedName: "Lift.png", type: .png) else { return }
        collection.setFeedback("Saved the last item")
    }

    private func save(_ data: Data, suggestedName: String, type: UTType) -> Bool {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        panel.nameFieldStringValue = suggestedName
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.title = AppLocalization.string("Export Lift Content")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        do {
            try data.write(to: url, options: [.withoutOverwriting])
            return true
        } catch {
            return false
        }
    }

    // MARK: - Native drag

    /// Binds one fresh gesture to the exact visible payload and locks the card while dragging.
    ///
    /// Returns `nil` when the content changed, is still being prepared, or the workspace is hidden;
    /// the caller then shows a message instead of starting a session with the wrong bytes.
    func beginDrag(gesture: UUID, card: LiftCardModel) -> LiftPayload? {
        guard !isSurfaceHidden,
            card.id == self.card?.id,
            !card.isClosed,
            !card.isFolded,
            !card.isDragging
        else { return nil }
        guard let payload = card.visiblePayload, !payload.isEmpty else {
            dragUnavailable(on: card)
            return nil
        }
        let ticket = LiftDragTicket(
            cardID: card.id,
            version: card.version,
            gestureID: gesture,
            kind: payload.kind,
            payloadDigest: payload.digest
        )
        recordActiveDrag(ticket)
        card.setDragging(true, now: Date())
        card.clearFeedback()
        return payload
    }

    /// Accepts exactly the session it started. A late callback from an earlier drag is ignored.
    func endDrag(gesture: UUID, outcome: LiftDragOutcome, card: LiftCardModel) {
        guard let ticket = activeDrag, ticket.gestureID == gesture else { return }
        clearActiveDrag(ticket)
        guard card.id == self.card?.id, !card.isClosed else { return }
        card.setDragging(false, now: Date())
        switch outcome {
        case .copied:
            card.markFeedback(
                "Handed to the target · copy or save stays available",
                tone: .success
            )
            foldAfterAcceptedDrag(card)
        case .notAccepted:
            card.markFeedback(
                "Not placed · copy or save instead",
                tone: .error,
                showsRecoveryActions: true
            )
        case .cancelled:
            card.markFeedback("Drag cancelled · the source is unchanged", tone: .info)
        case .failed:
            card.markFeedback(
                "Could not start the drag · copy or save instead",
                tone: .error,
                showsRecoveryActions: true
            )
        }
        refreshSurfaces()
    }

    func dragUnavailable(on card: LiftCardModel) {
        card.markFeedback(
            "Content is still being prepared · drag again once it is ready",
            tone: .info
        )
    }

    /// An accepted drop folds the card into the small findable badge; it never joins the group.
    private func foldAfterAcceptedDrag(_ card: LiftCardModel) {
        Task { @MainActor [weak self, weak card] in
            try? await Task.sleep(for: .milliseconds(1_200))
            guard let self, let card, card.id == self.card?.id, self.activeDrag == nil else {
                return
            }
            guard !card.isClosed else { return }
            card.fold(now: Date())
            self.refreshSurfaces()
        }
    }

    // MARK: - Group actions

    func reuseArea() {
        guard let collection, collection.canReuse, let seed = collection.seed,
            let onReuse = collection.onReuse
        else {
            collection?.setFeedback("Reuse is off in Settings")
            return
        }
        guard !isSurfaceHidden else { return }
        collection.touch(now: Date())
        collection.setFeedback(nil)
        onReuse(seed)
    }

    func keepCollectionAlive() {
        collection?.touch(now: Date())
        collection?.setFeedback(nil)
    }

    func undoLastJoin() {
        guard let collection else { return }
        collection.undoLastJoin(now: Date())
        if collection.isEmpty {
            discardCollection()
        }
        refreshSurfaces()
    }

    func removeNewestMember() {
        guard let collection else { return }
        collection.removeNewest(now: Date())
        if collection.isEmpty {
            discardCollection()
        }
        refreshSurfaces()
    }

    // MARK: - Keys

    /// Only a card that the user explicitly focused routes keys here. Esc steps out one layer.
    func handleCardKey(_ event: NSEvent) -> Bool {
        guard event.keyCode == 53 else { return false }
        if pickerPresenter.isVisible || card?.pickerKind != nil {
            cancelPicker()
        } else {
            closeCard()
        }
        return true
    }

    func handleStripKey(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 53:
            hideStrip()
            return true
        case 36:
            showBoard()
            return true
        default:
            return false
        }
    }

    func handlePickerKey(_ event: NSEvent) -> Bool {
        guard event.keyCode == 53 else { return false }
        cancelPicker()
        return true
    }

    func handleBoardKey(_ event: NSEvent) -> Bool {
        guard event.keyCode == 53 else { return false }
        closeBoard()
        return true
    }
}
