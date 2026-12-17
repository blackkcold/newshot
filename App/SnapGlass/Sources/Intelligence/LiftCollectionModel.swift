import AppKit
import CoreGraphics
import Foundation

/// What the lifecycle tick wants the workspace to do with the group.
enum LiftCollectionEvent: Equatable {
    case none
    case expire
}

/// The one temporary group that lives beside the screenshot shelf.
///
/// It is deliberately separate from `ScreenshotShelfManager`: plain captures never enter it, its
/// items never share the shelf's plaintext export directory, and clearing the shelf does not
/// delete it. Members keep only an independent, already-masked copy.
@MainActor
final class LiftCollectionModel: ObservableObject {
    let id: UUID
    let createdAt: Date
    @Published private(set) var members: [LiftMember] = []
    @Published private(set) var phase: LiftExpiryPhase = .active
    @Published private(set) var failure: LiftCollectionState.InsertionFailure?
    @Published private(set) var undoMemberID: UUID?
    @Published private(set) var remainingSeconds = 0
    @Published private(set) var isStripHidden = false
    @Published private(set) var isReviewing = false
    @Published private(set) var feedbackKey: String?
    private(set) var isPointerInside = false

    /// Geometry reused by 再摘同处. It always comes from the last explicit member, never from a
    /// previous frame or a remembered window title.
    private(set) var seed: LiftSeed?
    private(set) var onReuse: (@MainActor (LiftSeed) -> Void)?

    private var state: LiftCollectionState
    private var undoDeadline: Date?
    /// Set while the system reports critical memory pressure; new members are refused until normal.
    private(set) var isMemoryConstrained = false

    init(id: UUID = UUID(), now: Date, seed: LiftSeed?, onReuse: @escaping @MainActor (LiftSeed) -> Void) {
        self.id = id
        createdAt = now
        self.seed = seed
        self.onReuse = onReuse
        state = LiftCollectionState(id: id, createdAt: now, lastActivity: now)
        remainingSeconds = Int(LiftLifecyclePolicy.idleInterval)
    }

    var isEmpty: Bool { members.isEmpty }
    var count: Int { members.count }
    var hasMissingMember: Bool { members.contains { !$0.isValid } }
    var canReuse: Bool {
        seed != nil && onReuse != nil && FlowPreferences.shared.reuse
    }
    var memberImages: [CGImage] {
        members.compactMap(\.image)
    }

    var failureMessageKey: String? {
        switch failure {
        case .full: "This group is full · existing items are kept"
        case .encodedBytes, .thumbnailBytes, .workingSet:
            "Group memory is full · existing items are kept"
        case .pixels: "This image is too large for a group item"
        case .duplicate: "This item is already in the group"
        case nil: nil
        }
    }

    /// Adds one confirmed capture. Returns the failure so the caller can keep the old group and
    /// show a card instead of pretending the item arrived.
    @discardableResult
    func insert(
        image: CGImage,
        seed: LiftSeed?,
        source: LiftSourceIdentity,
        now: Date
    ) -> LiftCollectionState.InsertionFailure? {
        guard !isMemoryConstrained else {
            failure = .workingSet
            return .workingSet
        }
        guard let pngData = LiftImageCodec.pngData(image) else {
            failure = .pixels
            return .pixels
        }
        let thumbnail = LiftImageCodec.thumbnail(image)
        let thumbnailBytes = thumbnail.flatMap { LiftImageCodec.pngData($0) }?.count ?? 0
        let reservation = LiftBudget.Reservation(
            encodedBytes: pngData.count,
            thumbnailBytes: thumbnailBytes,
            pixelCount: LiftBudget.pixelCount(of: image)
        )
        let memberID = UUID()
        if let failure = state.reserve(reservation, for: memberID) {
            self.failure = failure
            return failure
        }
        let member = LiftMember(
            id: memberID,
            source: source,
            seed: seed,
            image: image,
            thumbnail: thumbnail,
            encodedBytes: reservation.encodedBytes,
            thumbnailBytes: reservation.thumbnailBytes,
            addedAt: now
        )
        if let failure = state.commit(member) {
            state.release(memberID: memberID)
            self.failure = failure
            return failure
        }
        members = state.members
        failure = nil
        feedbackKey = nil
        state.lastActivity = now
        self.seed = seed
        undoMemberID = memberID
        undoDeadline = now.addingTimeInterval(LiftLifecyclePolicy.undoWindow)
        return nil
    }

    /// Undo only removes the item the strip is still offering. Anything older stays.
    func undoLastJoin(now: Date) {
        guard let undoMemberID, let deadline = undoDeadline, now < deadline else {
            clearUndo()
            return
        }
        state.release(memberID: undoMemberID)
        members = state.members
        clearUndo()
        state.lastActivity = now
        seed = members.last(where: \.isValid)?.seed
        if members.isEmpty, let onReuse {
            // The workspace decides whether an empty group closes; keep the closure reachable here
            // so it can still start a fresh group from the strip's last frame.
            self.onReuse = onReuse
        }
    }

    func remove(memberID: UUID, now: Date) {
        state.release(memberID: memberID)
        members = state.members
        state.lastActivity = now
        seed = members.last(where: \.isValid)?.seed
        if undoMemberID == memberID {
            clearUndo()
        }
    }

    /// Removes the newest member; the workspace uses this from the strip's overflow menu.
    @discardableResult
    func removeNewest(now: Date) -> Bool {
        guard let newest = members.last else { return false }
        remove(memberID: newest.id, now: now)
        return true
    }

    func clearUndoIfExpired(now: Date) {
        guard let deadline = undoDeadline else { return }
        if now >= deadline { clearUndo() }
    }

    func clearUndo() {
        undoMemberID = nil
        undoDeadline = nil
    }

    func setSeed(_ seed: LiftSeed?, onReuse: @escaping @MainActor (LiftSeed) -> Void) {
        self.seed = seed
        self.onReuse = onReuse
    }

    func setReviewing(_ reviewing: Bool) {
        isReviewing = reviewing
    }

    func setStripHidden(_ hidden: Bool) {
        isStripHidden = hidden
    }

    func setPointerInside(_ inside: Bool, now: Date) {
        isPointerInside = inside
        if inside { touch(now: now) }
    }

    func setFeedback(_ key: String?) {
        feedbackKey = key
    }

    func setMemoryConstrained(_ constrained: Bool) {
        isMemoryConstrained = constrained
    }

    func touch(now: Date) {
        state.lastActivity = now
    }

    /// Drops pixels for one revoked source. Rows stay so the group reports a missing item instead
    /// of substituting a neighbour.
    func invalidate(source: LiftSourceIdentity, now: Date) {
        state.invalidate(source: source)
        members = state.members
        seed = members.last(where: \.isValid)?.seed
        state.lastActivity = now
    }

    func invalidateAll(now: Date) {
        state.invalidateAll()
        members = state.members
        seed = nil
        state.lastActivity = now
    }

    /// First response to system memory pressure: release every preview bitmap. Pixels stay until
    /// the group itself is cleared or a source is revoked.
    func trimThumbnails() {
        state.trimThumbnails()
        members = state.members
    }

    func evaluate(now: Date) -> LiftCollectionEvent {
        let nextPhase = state.phase(now: now)
        if phase != nextPhase {
            phase = nextPhase
        }
        let nextRemaining = state.secondsUntilExpiry(now: now)
        if remainingSeconds != nextRemaining {
            remainingSeconds = nextRemaining
        }
        clearUndoIfExpired(now: now)
        if phase == .expired { return .expire }
        return .none
    }
}
