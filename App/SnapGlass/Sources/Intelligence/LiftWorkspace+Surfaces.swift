import AppKit
import SharedKit
import SwiftUI

/// Panel wiring for the lift card, group strip and the two sibling surfaces.
///
/// The workspace owns placement and lifetime; the views only read models and call closures.
@MainActor
extension LiftWorkspace {
    var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    // MARK: - Card

    func presentCardSurface() {
        guard let card, !card.isClosed else {
            cardPresenter.close()
            return
        }
        let anchor = LiftGeometry.anchor(for: card.seed)
        let screen = LiftGeometry.visibleFrame(containing: anchor)
        let avoided = avoidedRects(for: card)

        if card.isFolded {
            let frame =
                LiftPlacement.place(
                    anchor: anchor,
                    size: LiftPlacement.foldedCardSize,
                    avoiding: avoided,
                    in: screen
                )
                ?? LiftPlacement.clamp(
                    CGRect(
                        x: anchor.x - LiftPlacement.foldedCardSize.width / 2,
                        y: anchor.y - LiftPlacement.foldedCardSize.height,
                        width: LiftPlacement.foldedCardSize.width,
                        height: LiftPlacement.foldedCardSize.height
                    ),
                    inside: screen
                )
            cardPresenter.present(
                root: cardRoot(for: card, tier: .preferred),
                frame: frame,
                acceptsKeyboard: false,
                reduceMotion: reduceMotion
            )
            return
        }

        var resolution: LiftPlacement.Resolution?
        if forcePreferredCardID == card.id,
            let frame = LiftPlacement.place(
                anchor: anchor,
                size: LiftPlacement.preferredCardSize,
                avoiding: avoided,
                in: screen
            )
        {
            resolution = LiftPlacement.Resolution(frame: frame, tier: .preferred)
        }
        if resolution == nil {
            resolution = LiftPlacement.resolve(
                .init(
                    anchor: anchor,
                    size: LiftPlacement.preferredCardSize,
                    compactSize: LiftPlacement.compactCardSize,
                    avoided: avoided,
                    screen: screen
                )
            )
        }
        guard let resolution else {
            // No safe surface at all: report at the entry point instead of stacking on the content.
            card.markFeedback("No room on this screen · close and try another area", tone: .error)
            cardPresenter.close()
            return
        }
        cardPresenter.present(
            root: cardRoot(for: card, tier: resolution.tier),
            frame: resolution.frame,
            acceptsKeyboard: keyboardCardID == card.id,
            reduceMotion: reduceMotion
        )
    }

    /// The captured area and the group strip are the two things a card must not cover.
    private func avoidedRects(for card: LiftCardModel) -> [CGRect] {
        var rects: [CGRect] = []
        if let seed = card.seed, let rect = LiftGeometry.appKitRect(for: seed) {
            rects.append(rect)
        }
        if stripPresenter.isVisible, let frame = stripPresenter.frame {
            rects.append(frame)
        }
        if pickerPresenter.isVisible, let frame = pickerPresenter.frame {
            rects.append(frame)
        }
        return rects
    }

    func unfoldCard(_ card: LiftCardModel) {
        setPreferredCardPresentation(cardID: card.id)
        card.unfold(now: Date())
        refreshSurfaces()
    }

    func cardPointerChanged(_ inside: Bool, card: LiftCardModel) {
        guard card.id == self.card?.id else { return }
        let wasFolded = card.isFolded
        card.setPointerInside(inside, now: Date())
        if inside && wasFolded {
            unfoldCard(card)
        }
    }

    // MARK: - Strip

    func presentStripSurface() {
        guard let collection, !collection.isStripHidden else {
            stripPresenter.close()
            return
        }
        let seedRect = collection.seed.flatMap { LiftGeometry.appKitRect(for: $0) }
        var anchor = seedRect.map { CGPoint(x: $0.midX, y: $0.maxY) } ?? LiftGeometry.anchor(for: nil)
        let screen = LiftGeometry.visibleFrame(containing: anchor)

        // Follow the edge the screenshot shelf is configured for, even when the shelf itself is
        // hidden. The strip is an independent session; it only borrows the side.
        if ScreenshotShelfPreferences.isEnabled() {
            switch ScreenshotShelfPreferences.anchor().edge {
            case .top:
                anchor = CGPoint(x: anchor.x, y: screen.maxY - 24)
            case .leading:
                anchor = CGPoint(x: screen.minX + 24, y: anchor.y)
            case .trailing:
                anchor = CGPoint(x: screen.maxX - 24, y: anchor.y)
            }
        }

        var avoided: [CGRect] = []
        if let seedRect { avoided.append(seedRect) }
        if cardPresenter.isVisible, let frame = cardPresenter.frame {
            avoided.append(frame)
        }

        guard
            let resolution = LiftPlacement.resolveStrip(
                anchor: anchor,
                avoided: avoided,
                screen: screen
            ),
            resolution.tier != .edge
        else {
            // No row fits: hide the bar; 当前收集 in the menu brings it back after the user moves windows.
            stripPresenter.hide(reduceMotion: reduceMotion)
            return
        }
        let collapsed = resolution.tier == .compact
        stripPresenter.present(
            root: stripRoot(for: collection, collapsed: collapsed),
            frame: resolution.frame,
            reduceMotion: reduceMotion
        )
    }

    func hideStrip() {
        collection?.setStripHidden(true)
        stripPresenter.close()
        refreshSurfaces()
    }

    func stripPointerChanged(_ inside: Bool) {
        collection?.setPointerInside(inside, now: Date())
    }

    func showBoard() {
        guard TableAutomationGate().isAuthorized else {
            // Refuse to open a new board, but keep any existing read-only board alive.
            return
        }
        guard let collection, !collection.memberImages.isEmpty else { return }
        collection.setReviewing(true)
        refreshSurfaces()
    }

    func closeBoard() {
        collection?.setReviewing(false)
        boardPresenter.close()
    }

    // MARK: - Sibling surfaces

    func presentPickerSurface() {
        guard let card, let kind = card.pickerKind, FlowPreferences.shared.parts else {
            pickerPresenter.close()
            return
        }
        let anchor =
            cardPresenter.frame.map { CGPoint(x: $0.midX, y: $0.midY) }
            ?? LiftGeometry.anchor(for: card.seed)
        let screen = LiftGeometry.visibleFrame(containing: anchor)
        pickerPresenter.present(
            root: LiftPickerRootView(
                image: card.original,
                kind: kind,
                onOutput: { [weak self] image in
                    self?.commitPickerImage(image)
                },
                onCancel: { [weak self] in
                    self?.cancelPicker()
                }
            ),
            frame: centeredFrame(size: LiftPlacement.pickerSize, in: screen),
            reduceMotion: reduceMotion
        )
    }

    func presentBoardSurface() {
        guard let collection, collection.isReviewing else {
            boardPresenter.close()
            return
        }
        let images = collection.memberImages
        guard !images.isEmpty else {
            collection.setReviewing(false)
            boardPresenter.close()
            return
        }
        let screen = LiftGeometry.visibleFrame(
            containing: cardPresenter.frame.map { CGPoint(x: $0.midX, y: $0.midY) }
                ?? NSEvent.mouseLocation
        )
        boardPresenter.present(
            root: LiftBoardRootView(
                images: images,
                onClose: { [weak self] in
                    self?.closeBoard()
                },
                onEnd: { [weak self] in
                    self?.endCollectionFromBoard()
                }
            ),
            frame: centeredFrame(size: LiftPlacement.modalSize, in: screen),
            reduceMotion: reduceMotion
        )
    }

    func commitPickerImage(_ image: CGImage) {
        guard let card else { return }
        card.commitPickerImage(image)
        pickerPresenter.close()
        refreshSurfaces()
    }

    func cancelPicker() {
        card?.cancelPicker()
        pickerPresenter.close()
        refreshSurfaces()
    }

    // MARK: - View factories

    private func cardRoot(for card: LiftCardModel, tier: LiftPlacement.Tier) -> LiftCardRootView {
        LiftCardRootView(
            card: card,
            tier: tier,
            actions: LiftCardActions(
                hasCollection: collection != nil,
                select: { [weak self] kind in self?.selectContent(kind, on: card) },
                collect: { [weak self] in self?.collectCard(card) },
                copy: { [weak self] in self?.copyVisibleContent(from: card) },
                exportFile: { [weak self] in self?.exportVisibleContent(from: card) },
                requestKeyboard: { [weak self] in self?.requestKeyboard(for: card) },
                keepAlive: { [weak self] in self?.keepAlive(card) },
                close: { [weak self] in self?.closeCard() },
                unfold: { [weak self] in self?.unfoldCard(card) },
                resolveReplacement: { [weak self] choice in self?.resolveReplacement(choice) },
                dragPayload: { [weak self] gesture in
                    self?.beginDrag(gesture: gesture, card: card)
                },
                dragEnded: { [weak self] gesture, outcome in
                    self?.endDrag(gesture: gesture, outcome: outcome, card: card)
                },
                dragUnavailable: { [weak self] in self?.dragUnavailable(on: card) }
            )
        )
    }

    private func stripRoot(for collection: LiftCollectionModel, collapsed: Bool) -> LiftStripView {
        LiftStripView(
            collection: collection,
            collapsed: collapsed,
            actions: LiftStripActions(
                reuse: { [weak self] in self?.reuseArea() },
                view: { [weak self] in self?.showBoard() },
                endGroup: { [weak self] in self?.endCollectionWithConfirmation() },
                hideStrip: { [weak self] in self?.hideStrip() },
                removeNewest: { [weak self] in self?.removeNewestMember() },
                exportFile: { [weak self] in self?.exportNewestMember() },
                keepAlive: { [weak self] in self?.keepCollectionAlive() },
                undoJoin: { [weak self] in self?.undoLastJoin() }
            )
        )
    }

    private func centeredFrame(size: CGSize, in screen: CGRect) -> CGRect {
        let width = min(size.width, max(240, screen.width - 2 * LiftPlacement.screenMargin))
        let height = min(size.height, max(180, screen.height - 2 * LiftPlacement.screenMargin))
        return LiftPlacement.clamp(
            CGRect(
                x: screen.midX - width / 2,
                y: screen.midY - height / 2,
                width: width,
                height: height
            ),
            inside: screen
        )
    }
}
