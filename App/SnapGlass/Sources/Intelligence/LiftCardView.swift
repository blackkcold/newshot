import AppKit
import SwiftUI

/// How an incoming lift resolves while the previous card is still uncollected.
enum LiftReplacementChoice {
    case join
    case replace
    case cancel
}

/// Closures owned by the workspace; the card view never reaches into the shelf or the panels.
struct LiftCardActions {
    let hasCollection: Bool
    let select: (LiftContentKind) -> Void
    let collect: () -> Void
    let copy: () -> Void
    let exportFile: () -> Void
    let requestKeyboard: () -> Void
    let keepAlive: () -> Void
    let close: () -> Void
    let unfold: () -> Void
    let resolveReplacement: (LiftReplacementChoice) -> Void
    let dragPayload: @MainActor (UUID) -> LiftPayload?
    let dragEnded: @MainActor (UUID, LiftDragOutcome) -> Void
    let dragUnavailable: @MainActor () -> Void
}

/// One lifted capture, shown beside the area it came from.
///
/// The card is an accessory, not a window: it appears without taking focus, a drag starts only
/// from the preview, and every control works without making the app active.
struct LiftCardRootView: View {
    @ObservedObject var card: LiftCardModel
    let tier: LiftPlacement.Tier
    let actions: LiftCardActions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private let cardSize = LiftPlacement.preferredCardSize
    private let compactSize = LiftPlacement.compactCardSize
    private let foldedSize = LiftPlacement.foldedCardSize
    private let edgeSize = LiftPlacement.edgeButtonSize

}

@MainActor
extension LiftCardRootView {
    var body: some View {
        Group {
            if card.isFolded {
                foldedBadge
                    .frame(width: foldedSize.width, height: foldedSize.height)
            } else if tier == .edge {
                edgeButton
                    .frame(width: edgeSize.width, height: edgeSize.height)
            } else if tier == .compact {
                compactCard
                    .frame(width: compactSize.width, height: compactSize.height)
            } else {
                expandedCard
                    .frame(width: cardSize.width, height: cardSize.height)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Lift"))
        .accessibilityValue(Text("Temporary · cleared when closed"))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: card.isFolded)
    }

    /// A screen with no room for the card gets a small button; clicking it retries the full card.
    private var edgeButton: some View {
        Button(action: actions.unfold) {
            HStack(spacing: DS.Space.s4) {
                Image(systemName: "rectangle.portrait.and.arrow.right")
                    .font(.system(size: 10, weight: .semibold))
                Text("Lift")
                    .font(DS.Typography.captionStrong)
            }
            .padding(.horizontal, DS.Space.s8)
            .frame(height: 32)
            .background(Color(nsColor: .windowBackgroundColor), in: Capsule())
            .overlay {
                Capsule().strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Lift · show"))
    }

    /// Small summary used when the full 272 × 168 card does not fit but 192 × 72 does.
    private var compactCard: some View {
        HStack(spacing: DS.Space.s8) {
            Group {
                if let thumbnail = card.thumbnail {
                    Image(decorative: thumbnail, scale: 1)
                        .resizable()
                        .scaledToFill()
                } else {
                    Color(nsColor: .underPageBackgroundColor)
                }
            }
            .frame(width: 44, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: DS.Corner.c6, style: .continuous))

            VStack(alignment: .leading, spacing: 1) {
                Text("Lift")
                    .font(DS.Typography.bodyStrong)
                Text("Temporary · cleared when closed")
                    .font(DS.Typography.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            Button(action: actions.copy) {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 11, weight: .medium))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!card.canCopy)
            .accessibilityLabel(Text("Copy"))

            Button(action: actions.close) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Close Lift"))
        }
        .padding(.horizontal, DS.Space.s8)
        .background {
            RoundedRectangle(cornerRadius: DS.Corner.c10, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor))
                .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        }
        .overlay {
            RoundedRectangle(cornerRadius: DS.Corner.c10, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)
        }
    }

    // MARK: - Folded badge

    private var foldedBadge: some View {
        Button(action: actions.unfold) {
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(nsColor: .windowBackgroundColor))
                if let thumbnail = card.thumbnail {
                    Image(decorative: thumbnail, scale: 1)
                        .resizable()
                        .scaledToFill()
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(4)
                    .background(.black.opacity(0.55), in: Circle())
                    .padding(3)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)
            }
            .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
        }
        .buttonStyle(.plain)
        .help(Text("Show Lift"))
        .accessibilityLabel(Text("Lift · folded"))
        .accessibilityAction { actions.unfold() }
    }

    // MARK: - Expanded card

    private var expandedCard: some View {
        VStack(spacing: DS.Space.s4) {
            topBar
                .frame(height: 32)
            preview
                .frame(height: 80)
            bottomBar
                .frame(height: 32)
        }
        .padding(.horizontal, DS.Space.s12)
        .padding(.vertical, DS.Space.s8)
        .background {
            RoundedRectangle(cornerRadius: DS.Corner.c14, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor))
                .shadow(
                    color: .black.opacity(colorScheme == .dark ? 0.42 : 0.18),
                    radius: 14,
                    y: 6
                )
        }
        .overlay {
            RoundedRectangle(cornerRadius: DS.Corner.c14, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)
        }
        .overlay(alignment: .bottom) {
            feedbackOverlay
        }
    }

    private var topBar: some View {
        HStack(spacing: DS.Space.s6) {
            Circle()
                .fill(statusColor)
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 0) {
                Text("Lift")
                    .font(DS.Typography.bodyStrong)
                Text("Temporary · cleared when closed")
                    .font(DS.Typography.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: DS.Space.s4)

            contentMenu

            Button(action: actions.close) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(Text("Close Lift"))
            .accessibilityLabel(Text("Close Lift"))
        }
    }

    private var contentMenu: some View {
        Menu {
            ForEach(LiftContentKind.allCases) { kind in
                Button {
                    actions.select(kind)
                } label: {
                    Label {
                        Text(LocalizedStringKey(kind.localizationKey))
                    } icon: {
                        Image(systemName: kind.systemImage)
                    }
                }
                .disabled(kind.needsPartPicker && !FlowPreferences.shared.parts)
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: card.content.systemImage)
                    .font(.system(size: 10, weight: .medium))
                Text(LocalizedStringKey(card.content.localizationKey))
                    .font(DS.Typography.caption)
                Image(systemName: "chevron.down")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, DS.Space.s6)
            .frame(height: 22)
            .background(
                RoundedRectangle(cornerRadius: DS.Corner.c6, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
            )
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(Text("Choose what a drag publishes"))
        .accessibilityLabel(Text("Lift content"))
        .accessibilityValue(Text(LocalizedStringKey(card.content.localizationKey)))
    }

    private var preview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: DS.Corner.c8, style: .continuous)
                .fill(Color(nsColor: .underPageBackgroundColor))

            if showsCheckerboard {
                LiftCheckerboard()
                    .clipShape(RoundedRectangle(cornerRadius: DS.Corner.c8, style: .continuous))
            }

            previewContent
                .padding(4)

            if card.isBusy {
                busyOverlay
            }

            if card.hasReplacementOffer {
                replacementOffer
            }

            if let failure = card.contentFailure, !card.isBusy {
                contentFailureBanner(failure)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }

            if card.content != .original, card.visiblePayload != nil {
                VStack {
                    Spacer()
                    HStack {
                        derivedBadge
                        Spacer()
                    }
                }
                .padding(6)
                .allowsHitTesting(false)
            }

            if card.canDrag, card.pickerKind == nil {
                LiftDragView(
                    provider: actions.dragPayload,
                    onEnded: actions.dragEnded,
                    onUnavailable: actions.dragUnavailable
                )
                .contentShape(Rectangle())
            }

            if card.isExpiringSoon {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        expiryNotice
                    }
                }
                .padding(6)
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: DS.Corner.c8, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Lift preview"))
        .accessibilityValue(Text(LocalizedStringKey(card.content.localizationKey)))
        .accessibilityAddTraits(card.canDrag ? .isButton : [])
    }

    @ViewBuilder
    private var previewContent: some View {
        if card.content == .text, let text = card.visiblePayload?.text {
            ScrollView {
                Text(verbatim: text)
                    .font(.system(size: DS.Typography.t11))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .accessibilityLabel(Text("Text preview"))
        } else {
            Image(decorative: card.visibleImage, scale: 1)
                .resizable()
                .scaledToFit()
        }
    }

    private var busyOverlay: some View {
        HStack(spacing: DS.Space.s6) {
            ProgressView()
                .controlSize(.small)
            Text(busyMessage)
                .font(DS.Typography.caption)
                .lineLimit(1)
        }
        .padding(.horizontal, DS.Space.s8)
        .padding(.vertical, DS.Space.s4)
        .background(Color(nsColor: .windowBackgroundColor), in: Capsule())
        .overlay {
            Capsule().strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)
        }
    }

    private var busyMessage: LocalizedStringKey {
        switch card.busyKind {
        case .text: "Reading text…"
        case .subject: "Preparing subject…"
        case .region: "Preparing part…"
        case .original, nil: "Preparing…"
        }
    }

    private var derivedBadge: some View {
        Text(LocalizedStringKey(card.content.localizationKey))
            .font(.system(size: 9, weight: .medium))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(.black.opacity(0.55), in: Capsule())
            .foregroundStyle(.white)
    }

    private var replacementOffer: some View {
        HStack(spacing: DS.Space.s4) {
            Text("Another lift is waiting")
                .font(DS.Typography.caption)
                .lineLimit(1)
            Spacer(minLength: 0)
            offerButton("Join", choice: .join)
            offerButton("Replace", choice: .replace)
            offerButton("Cancel", choice: .cancel)
        }
        .padding(.horizontal, DS.Space.s6)
        .frame(height: 26)
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.96))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color(nsColor: .separatorColor))
                .frame(height: 0.5)
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
    }

    /// A failed derivation never masquerades as the original: the message and the way back are
    /// both visible, and the original stays selectable.
    private func contentFailureBanner(_ failure: LiftContentFailure) -> some View {
        HStack(spacing: DS.Space.s4) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 8, weight: .semibold))
            Text(LocalizedStringKey(failure.messageKey))
                .font(.system(size: 10))
                .lineLimit(1)
            Spacer(minLength: 0)
            Button {
                actions.select(.original)
            } label: {
                Text("Original")
                    .font(.system(size: 10, weight: .medium))
                    .padding(.horizontal, 5)
                    .frame(height: 16)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Color.primary.opacity(0.08))
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, DS.Space.s6)
        .frame(height: 22)
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.96))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color(nsColor: .separatorColor))
                .frame(height: 0.5)
        }
    }

    private func offerButton(_ title: LocalizedStringKey, choice: LiftReplacementChoice) -> some View {
        Button {
            actions.resolveReplacement(choice)
        } label: {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .padding(.horizontal, 6)
                .frame(height: 18)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color.primary.opacity(0.08))
                )
        }
        .buttonStyle(.plain)
    }

    private var bottomBar: some View {
        HStack(spacing: DS.Space.s6) {
            Button(action: actions.collect) {
                Label(
                    actions.hasCollection ? "Add to Group" : "Collect",
                    systemImage: actions.hasCollection ? "plus.rectangle.on.rectangle" : "square.stack"
                )
                .font(DS.Typography.label)
                .lineLimit(1)
            }
            .buttonStyle(.borderedProminent)
            .tint(DS.Semantic.orbitAccent)
            .controlSize(.small)
            .help(Text("Collect the visible source into the temporary group"))

            Spacer(minLength: 0)

            Button(action: actions.copy) {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 11, weight: .medium))
                    .frame(width: 24, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!card.canCopy)
            .help(Text("Copy the visible content"))
            .accessibilityLabel(Text("Copy"))

            Menu {
                Button(action: actions.exportFile) {
                    Label("Export File…", systemImage: "square.and.arrow.down")
                }
                Button(action: actions.requestKeyboard) {
                    Label("Keyboard Controls", systemImage: "keyboard")
                }
                Divider()
                Button(action: actions.close) {
                    Label("Close Lift", systemImage: "xmark")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(Text("More"))
            .accessibilityLabel(Text("More"))
        }
    }

    @ViewBuilder
    private var feedbackOverlay: some View {
        if let feedback = card.feedback {
            HStack(spacing: DS.Space.s6) {
                Text(LocalizedStringKey(feedback.key))
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
                if feedback.showsRecoveryActions {
                    Button(action: actions.copy) {
                        Text("Copy")
                            .font(.system(size: 10, weight: .medium))
                    }
                    .buttonStyle(.plain)
                    Button(action: actions.exportFile) {
                        Text("Save PNG")
                            .font(.system(size: 10, weight: .medium))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, DS.Space.s8)
            .padding(.vertical, DS.Space.s4)
            .foregroundStyle(feedback.tone == .error ? Color.white : Color.primary)
            .background(feedbackBackground(feedback.tone), in: Capsule())
            .padding(.bottom, 40)
            .allowsHitTesting(feedback.showsRecoveryActions)
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
        }
    }

    private var expiryNotice: some View {
        Button(action: actions.keepAlive) {
            Text("Clears soon · Keep")
                .font(.system(size: 10, weight: .medium))
                .padding(.horizontal, DS.Space.s8)
                .frame(height: 20)
                .background(Color(nsColor: .windowBackgroundColor), in: Capsule())
                .overlay {
                    Capsule().strokeBorder(DS.Semantic.orbitAccent.opacity(0.5), lineWidth: 0.5)
                }
        }
        .buttonStyle(.plain)
        .help(Text("Restart the idle timer"))
    }

    private func feedbackBackground(_ tone: LiftCardFeedback.Tone) -> Color {
        switch tone {
        case .info: Color(nsColor: .windowBackgroundColor)
        case .success: DS.Semantic.orbitAccent.opacity(0.92)
        case .error: Color(nsColor: .systemRed).opacity(0.92)
        }
    }

    private var statusColor: Color {
        switch card.expiry {
        case .active: DS.Semantic.orbitAccent
        case .expiringSoon: Color(nsColor: .systemOrange)
        case .expired: Color(nsColor: .systemRed)
        }
    }

    private var showsCheckerboard: Bool {
        card.content == .subject || card.content == .region
    }
}

/// Neutral checkerboard so transparency reads as transparency, not as a white subject.
struct LiftCheckerboard: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Canvas { context, size in
            let tile: CGFloat = 6
            let light = colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05)
            let dark = colorScheme == .dark ? Color.black.opacity(0.18) : Color.white.opacity(0.35)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(light))
            var row = 0
            var tileY: CGFloat = 0
            while tileY < size.height {
                var column = row % 2
                var tileX: CGFloat = 0
                while tileX < size.width {
                    if column % 2 == 0 {
                        context.fill(
                            Path(CGRect(x: tileX, y: tileY, width: tile, height: tile)),
                            with: .color(dark)
                        )
                    }
                    tileX += tile
                    column += 1
                }
                tileY += tile
                row += 1
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
