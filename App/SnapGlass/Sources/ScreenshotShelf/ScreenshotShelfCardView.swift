import AppKit
import CaptureCore
import SwiftUI

/// A single screenshot on the shelf.
struct ScreenshotShelfCardView: View {
    let card: ScreenshotShelfCard
    let cardWidth: CGFloat
    let cardHeight: CGFloat
    let imageOpacity: Double
    let isHovered: Bool
    let isDragging: Bool
    let canMoveLeft: Bool
    let canMoveRight: Bool
    let onOpen: () -> Void
    let onCopy: () -> Void
    let onPin: () -> Void
    let onShareAppearance: () -> Void
    let onRemove: () -> Void
    let onMoveLeft: () -> Void
    let onMoveRight: () -> Void
    /// The hanging rail and ring belong to the rail appearance only.
    var showsHanger: Bool = true
    /// Brightens the ring and thread while the pointer is on the shelf.
    var railEmphasis: Bool = false
    /// Source-ghost cards keep the outer drag gesture but must not expose tap,
    /// context menu, or accessibility actions.
    var isInteractive: Bool = true
    /// Sends the card to the temporary lift surface. Empty by default so ghosts and
    /// showcase copies keep their old behavior.
    var onLift: () -> Void = {}

    private var isLifted: Bool { isHovered && !isDragging }

    /// The lift control only appears on a card that can hold a 28 pt action row without
    /// covering the remove button. Narrow cards keep the context menu and accessibility action.
    private var showsLiftButton: Bool {
        FlowPreferences.shared.lift && isInteractive && isLifted && cardWidth >= 112
            && cardHeight >= 88
    }

    @ViewBuilder
    var body: some View {
        if isInteractive {
            interactiveCard
        } else {
            cardSurface
        }
    }

    private var interactiveCard: some View {
        cardSurface
            .onTapGesture { onOpen() }
            .contextMenu { contextMenu }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Screenshot"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: Text("Open Screenshot")) { onOpen() }
            .accessibilityAction(named: Text("Copy Screenshot")) { onCopy() }
            .accessibilityAction(named: Text("Pin Screenshot")) { onPin() }
            .accessibilityAction(named: Text("Beautify…")) { onShareAppearance() }
            .accessibilityAction(named: Text("Move Left")) {
                if canMoveLeft { onMoveLeft() }
            }
            .accessibilityAction(named: Text("Move Right")) {
                if canMoveRight { onMoveRight() }
            }
            .accessibilityAction(named: Text("Lift")) { onLift() }
            .accessibilityAction(named: Text("Remove from Shelf")) { onRemove() }
    }

    private var cardSurface: some View {
        ZStack(alignment: .top) {
            cardContent

            if showsHanger {
                ThreadHangerView(railEmphasis: railEmphasis)
                    .offset(y: -ScreenshotShelfMetrics.hangerHeight)
            }
        }
        .frame(width: cardWidth, height: cardHeight)
        // Hover lifts the card straight up: no rotation, so the image never skews and the ring
        // stays seated on the rail.
        .offset(y: isLifted ? -ScreenshotShelfMetrics.hoverLiftOffset : 0)
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.white.opacity(isLifted ? 0.10 : 0.06))
                .allowsHitTesting(false)
        }
        // A card is a thin pane resting on the glass, not a sticker dropped on it: one soft shadow
        // for both expanded and hover. Hover only lifts the card and brightens its veil.
        .shadow(
            color: .black.opacity(isDragging ? 0.22 : 0.10),
            radius: isDragging ? 14 : 6,
            x: 0,
            y: isDragging ? 7 : 2
        )
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .animation(
            .spring(response: 0.26, dampingFraction: 0.82),
            value: isLifted
        )
    }

    private var cardContent: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(.ultraThinMaterial)

            thumbnail

            if card.decodedThumbnail == nil && card.thumbnailData == nil {
                placeholder
            }
        }
        .frame(width: cardWidth, height: cardHeight)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)
        }
        .overlay(alignment: .topTrailing) {
            if isLifted {
                removeButton
            }
        }
        .overlay(alignment: .topLeading) {
            if card.isMockup {
                Image(systemName: "sparkles")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 16, height: 16)
                    .background(.black.opacity(0.45), in: Circle())
                    .padding(5)
                    .accessibilityLabel(Text("Beautified"))
            }
        }
        .overlay(alignment: .bottomLeading) {
            feedback
        }
        .overlay(alignment: .bottom) {
            if showsLiftButton {
                liftButton
            }
        }
    }

    /// One explicit, hit-tested action row. It is a real button, not a gesture on the image:
    /// pressing it never starts the card's drag, and pressing the card keeps its old drag.
    private var liftButton: some View {
        Button(action: onLift) {
            HStack(spacing: 4) {
                Image(systemName: "rectangle.portrait.and.arrow.right")
                    .font(.system(size: 9, weight: .semibold))
                Text("Lift")
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.94), in: Capsule())
            .overlay {
                Capsule()
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
            }
            .shadow(color: .black.opacity(0.16), radius: 3, y: 1)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .padding(.bottom, 6)
        .padding(.horizontal, 6)
        .fixedSize()
        .help(Text("Lift this screenshot for temporary use"))
        .accessibilityLabel(Text("Lift"))
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let image = card.decodedThumbnail {
            if card.isMockup {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .opacity(imageOpacity)
                    .frame(width: cardWidth, height: cardHeight)
                    .background(.quaternary)
            } else {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFill()
                    .opacity(imageOpacity)
                    .frame(width: cardWidth, height: cardHeight)
                    .clipped()
            }
        }
    }

    private var placeholder: some View {
        VStack(spacing: 5) {
            Image(systemName: card.errorMessage == nil ? "photo" : "exclamationmark.triangle")
                .font(.title3)
                .accessibilityHidden(true)

            Group {
                if let errorMessage = card.errorMessage {
                    Text(errorMessage.resolved(using: { AppLocalization.string($0) }))
                } else {
                    Text("Preparing Screenshot Preview…")
                }
            }
            .font(.caption)
            .multilineTextAlignment(.center)
            .lineLimit(2)
        }
        .foregroundStyle(.secondary)
        .padding(8)
    }

    private var removeButton: some View {
        Button(action: onRemove) {
            Image(systemName: "xmark")
                .font(.system(size: 7, weight: .bold))
                .foregroundStyle(.primary)
                .frame(width: 16, height: 16)
                .background(.ultraThinMaterial, in: Circle())
                .overlay {
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
                }
        }
        .buttonStyle(.plain)
        .padding(5)
        .transition(.opacity.combined(with: .scale(scale: 0.9)))
        .accessibilityLabel(Text("Remove from Shelf"))
    }

    @ViewBuilder
    private var feedback: some View {
        if let feedbackMessage = card.feedbackMessage {
            Text(feedbackMessage.resolved(using: { AppLocalization.string($0) }))
                .font(.caption2)
                .lineLimit(2)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(.thinMaterial, in: Capsule())
                .padding(5)
        }
    }

    @ViewBuilder
    private var contextMenu: some View {
        Button(action: onOpen) {
            Label("Edit Screenshot", systemImage: "pencil")
        }
        Button(action: onCopy) {
            Label("Copy Screenshot", systemImage: "doc.on.doc")
        }
        Button(action: onPin) {
            Label("Pin Screenshot", systemImage: "pin")
        }
        Button(action: onShareAppearance) {
            Label("Beautify…", systemImage: "sparkles")
        }

        Button(action: onLift) {
            Label("Lift", systemImage: "rectangle.portrait.and.arrow.right")
        }
        .disabled(!FlowPreferences.shared.lift)

        Divider()

        Button(action: onMoveLeft) {
            Label("Move Left", systemImage: "arrow.left")
        }
        .disabled(!canMoveLeft)

        Button(action: onMoveRight) {
            Label("Move Right", systemImage: "arrow.right")
        }
        .disabled(!canMoveRight)

        Divider()

        Button(role: .destructive, action: onRemove) {
            Label("Remove from Shelf", systemImage: "trash")
        }
    }
}

/// The ring, the 1 pt thread, and the 2 pt attachment dot form one hanging piece. The card view
/// swings the whole piece around the ring centre, so the ring stays visually seated on the rail.
private struct ThreadHangerView: View {
    let railEmphasis: Bool

    var body: some View {
        VStack(spacing: 0) {
            Circle()
                .strokeBorder(
                    Color.primary.opacity(railEmphasis ? 0.7 : 0.5),
                    lineWidth: 1
                )
                .frame(width: ScreenshotShelfMetrics.ringDiameter, height: ScreenshotShelfMetrics.ringDiameter)

            Rectangle()
                .fill(Color.primary.opacity(0.55))
                .frame(width: 1, height: ScreenshotShelfMetrics.threadLength)

            Circle()
                .fill(Color.primary.opacity(0.7))
                .frame(
                    width: ScreenshotShelfMetrics.attachmentDotDiameter,
                    height: ScreenshotShelfMetrics.attachmentDotDiameter
                )
        }
        .frame(width: ScreenshotShelfMetrics.ringDiameter, height: ScreenshotShelfMetrics.hangerHeight, alignment: .top)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .animation(.easeOut(duration: 0.15), value: railEmphasis)
    }
}
