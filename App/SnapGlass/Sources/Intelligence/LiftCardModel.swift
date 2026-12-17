import AppKit
import CoreGraphics
import Foundation

/// Short inline message on the lift card.
struct LiftCardFeedback: Equatable {
    enum Tone {
        case info
        case success
        case error
    }

    let key: String
    let tone: Tone
    /// A rejected drop offers copy/save instead of leaving the user with only a message.
    var showsRecoveryActions = false
}

/// New pixels waiting behind an uncollected card.
///
/// The old card stays authoritative until the user picks 加入 / 替换 / 取消. A failed replacement
/// keeps the old card exactly as it was.
struct LiftIncoming {
    let image: CGImage
    let source: LiftSourceIdentity
    let seed: LiftSeed?
    let onReuse: @MainActor (LiftSeed) -> Void
    let receivedAt: Date
    /// The capture asked to collect directly; resolution still gives the old card its choice.
    var collects = false
}

/// State and derivations for one lift card.
///
/// The original image is never replaced by a derivation. Content switches only change what the
/// card shows and what a drag would publish; closing or expiring drops both together.
@MainActor
final class LiftCardModel: ObservableObject {
    let id = UUID()
    let source: LiftSourceIdentity
    let original: CGImage
    let thumbnail: CGImage?
    let seed: LiftSeed?
    let createdAt: Date
    private(set) var lastActivity: Date

    @Published private(set) var content: LiftContentKind = .original
    @Published private(set) var payloads: [LiftContentKind: LiftPayload] = [:]
    @Published private(set) var contentFailure: LiftContentFailure?
    @Published private(set) var busyKind: LiftContentKind?
    @Published private(set) var feedback: LiftCardFeedback?
    @Published private(set) var isFolded = false
    @Published private(set) var expiry: LiftExpiryPhase = .active
    @Published private(set) var pickerKind: LiftContentKind?
    @Published private(set) var hasReplacementOffer = false
    @Published private(set) var version: UInt64 = 1

    private(set) var isClosed = false
    private(set) var isPointerInside = false
    private(set) var isDragging = false
    private var pointerExitedAt: Date?
    private var derivationGeneration: UInt64 = 0

    init(
        source: LiftSourceIdentity,
        image: CGImage,
        seed: LiftSeed?,
        now: Date
    ) {
        self.source = source
        original = image
        thumbnail = LiftImageCodec.thumbnail(image)
        self.seed = seed
        self.createdAt = now
        lastActivity = now
        pointerExitedAt = now
        buildOriginalPayload()
    }

    var isExpiringSoon: Bool { expiry == .expiringSoon }
    var isBusy: Bool { busyKind != nil }

    /// Whether a drag may start right now.
    var canDrag: Bool {
        guard !isClosed, !isFolded, !isDragging, content != .text else { return false }
        return visiblePayload?.isEmpty == false
    }

    /// The payload the card is showing. A derivation that is not ready is never faked with the
    /// original, so a drag cannot silently publish the wrong bytes.
    var visiblePayload: LiftPayload? {
        switch content {
        case .original: payloads[.original]
        case .text: payloads[.text]
        case .subject, .region: payloads[content]
        }
    }

    var visibleImage: CGImage {
        visiblePayload?.image ?? (content == .original ? original : thumbnail ?? original)
    }

    var canCopy: Bool {
        visiblePayload?.isEmpty == false
    }

    var isShowingDerivedContent: Bool {
        content != .original && visiblePayload != nil
    }

    // MARK: - Interaction

    func touch(now: Date) {
        guard !isClosed else { return }
        lastActivity = now
        pointerExitedAt = nil
    }

    func setPointerInside(_ inside: Bool, now: Date) {
        isPointerInside = inside
        if inside {
            touch(now: now)
        } else if pointerExitedAt == nil {
            pointerExitedAt = now
        }
    }

    func setDragging(_ dragging: Bool, now: Date) {
        isDragging = dragging
        if dragging {
            touch(now: now)
        } else if pointerExitedAt == nil {
            pointerExitedAt = now
        }
    }

    func unfold(now: Date) {
        isFolded = false
        touch(now: now)
    }

    func fold(now: Date) {
        guard !isClosed, !isDragging, pickerKind == nil else { return }
        isFolded = true
        lastActivity = now
    }

    /// Folds after the pointer has been away long enough, or reports that everything must go.
    func evaluate(now: Date) -> LiftCardEvent {
        guard !isClosed else { return .none }
        let nextPhase = LiftLifecyclePolicy.phase(
            createdAt: createdAt,
            lastActivity: lastActivity,
            now: now
        )
        if expiry != nextPhase {
            expiry = nextPhase
        }
        if expiry == .expired { return .expire }
        if !isFolded, !isPointerInside, !isDragging, pickerKind == nil,
            let pointerExitedAt,
            now.timeIntervalSince(pointerExitedAt) >= LiftLifecyclePolicy.foldDelay
        {
            fold(now: now)
            return .fold
        }
        return .none
    }

    func markFeedback(_ key: String, tone: LiftCardFeedback.Tone) {
        feedback = LiftCardFeedback(key: key, tone: tone)
    }

    func markFeedback(
        _ key: String,
        tone: LiftCardFeedback.Tone,
        showsRecoveryActions: Bool
    ) {
        feedback = LiftCardFeedback(
            key: key,
            tone: tone,
            showsRecoveryActions: showsRecoveryActions
        )
    }

    func clearFeedback() {
        feedback = nil
    }

    // MARK: - Content selection

    /// Selects one deliverable kind. Subject and part defer to the sibling picker.
    func select(_ kind: LiftContentKind) {
        guard !isClosed else { return }
        failureGuard(kind)
        switch kind {
        case .original:
            content = .original
            busyKind = nil
            contentFailure = nil
            if payloads[.original] == nil {
                buildOriginalPayload()
            }
            touch(now: Date())
        case .text:
            guard payloads[.text] != nil else {
                requestText()
                return
            }
            content = .text
            touch(now: Date())
        case .subject, .region:
            guard FlowPreferences.shared.parts else {
                contentFailure = LiftContentFailure(
                    kind: kind,
                    messageKey: "Part selection is off in Settings"
                )
                return
            }
            pickerKind = kind
            touch(now: Date())
        }
    }

    /// The sibling picker returned an image the user explicitly confirmed.
    func commitPickerImage(_ image: CGImage) {
        guard let kind = pickerKind else { return }
        pickerKind = nil
        busyKind = kind
        let generation = nextDerivationGeneration()
        Task { [weak self] in
            let payload = await Task.detached(priority: .userInitiated) {
                LiftImageCodec.imagePayload(image, kind: kind)
            }.value
            guard let self, self.derivationGeneration == generation, !self.isClosed else { return }
            self.busyKind = nil
            guard let payload else {
                self.contentFailure = LiftContentFailure(
                    kind: kind,
                    messageKey: "This part could not be prepared"
                )
                return
            }
            self.payloads[kind] = payload
            self.content = kind
            self.version &+= 1
            self.touch(now: Date())
        }
    }

    func cancelPicker() {
        pickerKind = nil
        touch(now: Date())
    }

    func close() {
        guard !isClosed else { return }
        isClosed = true
        derivationGeneration &+= 1
        payloads.removeAll()
        pickerKind = nil
    }

    /// Under system memory pressure the card keeps only what it is showing.
    func trimDerivedCache() {
        let stale = payloads.keys.filter { $0 != content }
        for kind in stale {
            payloads.removeValue(forKey: kind)
        }
    }

    // MARK: - Replacement

    func offerReplacement() {
        hasReplacementOffer = true
    }

    func clearReplacementOffer() {
        hasReplacementOffer = false
    }

    private func failureGuard(_ kind: LiftContentKind) {
        if contentFailure?.kind == kind {
            contentFailure = nil
        }
    }

    private func nextDerivationGeneration() -> UInt64 {
        derivationGeneration &+= 1
        return derivationGeneration
    }

    private func buildOriginalPayload() {
        let image = original
        let generation = nextDerivationGeneration()
        Task { [weak self] in
            let payload = await Task.detached(priority: .userInitiated) {
                LiftImageCodec.imagePayload(image, kind: .original)
            }.value
            guard let self, self.derivationGeneration == generation, !self.isClosed else { return }
            guard let payload else {
                self.contentFailure = LiftContentFailure(
                    kind: .original,
                    messageKey: "This image could not be prepared"
                )
                return
            }
            self.payloads[.original] = payload
        }
    }

    private func requestText() {
        guard busyKind == nil else { return }
        busyKind = .text
        contentFailure = nil
        let image = original
        let generation = nextDerivationGeneration()
        Task { [weak self] in
            let payload = await Task.detached(priority: .userInitiated) {
                LiftImageCodec.textPayload(image)
            }.value
            guard let self, self.derivationGeneration == generation, !self.isClosed else { return }
            self.busyKind = nil
            guard let payload else {
                self.contentFailure = LiftContentFailure(
                    kind: .text,
                    messageKey: "No text found · the original is still available"
                )
                return
            }
            self.payloads[.text] = payload
            self.content = .text
            self.version &+= 1
            self.touch(now: Date())
        }
    }
}

/// What the lifecycle tick wants the workspace to do with the card.
enum LiftCardEvent: Equatable {
    case none
    case fold
    case expire
}
