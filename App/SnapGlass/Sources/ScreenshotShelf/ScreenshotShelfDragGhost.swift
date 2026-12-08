import AppKit
import CaptureCore
import SwiftUI
import os

private let dragGhostLog = Logger(
    subsystem: "com.snapglass.app",
    category: "screenshot-shelf"
)

/// Everything the drag ghost needs to render one card without clipping it to the shelf panel's
/// content-sized window.
///
/// The ghost is baked once per drag and then moved as an image. Translation is not part of this
/// value: the window follows the pointer, while the card content stays a single immutable bitmap.
struct ScreenshotShelfDragOverlayContent: Equatable {
    var card: ScreenshotShelfCard
    var cardWidth: CGFloat
    var cardHeight: CGFloat
    var imageOpacity: Double
    var locale: Locale
    /// The rail's ring/thread belong to the rail appearance only.
    var showsHanger: Bool
    /// Extra window room above the card for the hanger. Zero for the tongue.
    var hangerHeight: CGFloat
}

/// The appearance contract for the drag preview, kept pure so it can be asserted without a window.
enum ScreenshotShelfDragOverlayChrome {
    static func showsHanger(usesTongueSurface: Bool) -> Bool {
        !usesTongueSurface
    }

    static func hangerHeight(usesTongueSurface: Bool) -> CGFloat {
        usesTongueSurface ? 0 : ScreenshotShelfMetrics.hangerHeight
    }
}

/// A card snapshot plus the geometry that places the card inside it.
///
/// `image` is used for both the local ghost window and the native `NSDraggingItem`, so the
/// hand-off cannot change the card's appearance or size. `cardOrigin` is measured from the
/// image's top-left; the transparent margin around the card holds the shadow and, for the rail,
/// the hanger.
struct ScreenshotShelfDragGhost {
    let image: NSImage
    let size: CGSize
    let cardOrigin: CGPoint
    let cardSize: CGSize
    let padding: CGFloat
    let hangerHeight: CGFloat
}

/// Renders the drag ghost once per drag.
///
/// The card itself is drawn by the same `ScreenshotShelfCardView` the shelf uses, at the shelf's
/// backing scale and appearance. The result is a static bitmap; per move the window only changes
/// position, so moving the ghost costs no SwiftUI diffing, no material re-compositing, and no
/// per-event allocation. If `ImageRenderer` cannot produce an image, the existing native drag
/// image renderer is the fallback, so a drag always has a visual.
enum ScreenshotShelfDragGhostRenderer {
    /// Transparent margin on every side of the card. It must cover the drag shadow's blur and
    /// offset (14 pt radius, 7 pt down) with room to spare.
    static let padding: CGFloat = 24

    @MainActor
    static func makeGhost(
        content: ScreenshotShelfDragOverlayContent,
        scale: CGFloat,
        colorScheme: ColorScheme
    ) -> ScreenshotShelfDragGhost? {
        guard content.cardWidth > 0, content.cardHeight > 0 else { return nil }
        let resolvedScale = resolvedScale(scale)
        let view = ScreenshotShelfDragGhostView(
            content: content,
            scale: resolvedScale,
            colorScheme: colorScheme
        )
        let renderer = ImageRenderer(content: view)
        renderer.scale = resolvedScale
        renderer.isOpaque = false
        guard let image = renderer.nsImage,
            image.size.width > 0,
            image.size.height > 0
        else {
            dragGhostLog.error("Drag ghost snapshot failed; using the native image renderer")
            return fallback(content: content, scale: resolvedScale)
        }
        return ScreenshotShelfDragGhost(
            image: image,
            size: image.size,
            cardOrigin: CGPoint(x: padding, y: padding + content.hangerHeight),
            cardSize: CGSize(width: content.cardWidth, height: content.cardHeight),
            padding: padding,
            hangerHeight: content.hangerHeight
        )
    }

    /// The native-image fallback. It has no live material, but keeps the card, the border, the
    /// shadow, and the correct rail/tongue chrome.
    @MainActor
    static func fallback(
        content: ScreenshotShelfDragOverlayContent,
        scale: CGFloat
    ) -> ScreenshotShelfDragGhost? {
        let nativePadding = ScreenshotShelfDragImageRenderer.padding
        let hanger = content.showsHanger ? content.hangerHeight : 0
        guard
            let image = ScreenshotShelfDragImageRenderer.image(
                thumbnail: content.card.decodedThumbnail,
                cardSize: CGSize(width: content.cardWidth, height: content.cardHeight),
                scale: resolvedScale(scale),
                showsHanger: content.showsHanger,
                hangerHeight: hanger
            )
        else { return nil }
        return ScreenshotShelfDragGhost(
            image: image,
            size: image.size,
            cardOrigin: CGPoint(x: nativePadding, y: nativePadding + hanger),
            cardSize: CGSize(width: content.cardWidth, height: content.cardHeight),
            padding: nativePadding,
            hangerHeight: hanger
        )
    }

    private static func resolvedScale(_ scale: CGFloat) -> CGFloat {
        guard scale.isFinite, scale > 0 else { return 1 }
        return min(max(scale, 1), 3)
    }
}

/// The view that `ImageRenderer` bakes. It is intentionally the shelf card plus transparent
/// margins, with no rotation, scaling, or animation: the native drag image cannot carry those,
/// so adding them locally would make the hand-off visibly jump.
struct ScreenshotShelfDragGhostView: View {
    let content: ScreenshotShelfDragOverlayContent
    let scale: CGFloat
    let colorScheme: ColorScheme

    var body: some View {
        ZStack(alignment: .topLeading) {
            ScreenshotShelfCardView(
                card: content.card,
                cardWidth: content.cardWidth,
                cardHeight: content.cardHeight,
                imageOpacity: content.imageOpacity,
                isHovered: false,
                isDragging: true,
                canMoveLeft: false,
                canMoveRight: false,
                onOpen: {},
                onCopy: {},
                onPin: {},
                onShareAppearance: {},
                onRemove: {},
                onMoveLeft: {},
                onMoveRight: {},
                showsHanger: content.showsHanger,
                isInteractive: false
            )
            .offset(
                x: ScreenshotShelfDragGhostRenderer.padding,
                y: ScreenshotShelfDragGhostRenderer.padding + content.hangerHeight
            )
        }
        .frame(
            width: content.cardWidth + ScreenshotShelfDragGhostRenderer.padding * 2,
            height: content.cardHeight + content.hangerHeight
                + ScreenshotShelfDragGhostRenderer.padding * 2,
            alignment: .topLeading
        )
        .environment(\.colorScheme, colorScheme)
        .environment(\.displayScale, scale)
        .environment(\.locale, content.locale)
        .background(Color.clear)
    }
}
