import AppKit
import CoreGraphics
import Foundation

/// What a lifted capture may hand to another app.
///
/// The lift card always keeps the untouched original. A derived kind is only selectable after the
/// user asked for it, and dragging publishes that visible derivation alone.
enum LiftContentKind: String, CaseIterable, Identifiable {
    case original
    case text
    case subject
    case region

    var id: String { rawValue }

    /// Key for the in-app localized label. Keys are filled centrally in all four languages.
    var localizationKey: String {
        switch self {
        case .original: "Original"
        case .text: "Text"
        case .subject: "Subject"
        case .region: "Part"
        }
    }

    var systemImage: String {
        switch self {
        case .original: "photo"
        case .text: "text.alignleft"
        case .subject: "person.crop.rectangle"
        case .region: "square.on.square.dashed"
        }
    }

    /// Whether choosing this kind opens the sibling part picker instead of producing content here.
    var needsPartPicker: Bool {
        self == .subject || self == .region
    }
}

/// Where the lifted pixels came from, so a deleted or edited source can revoke delivery.
enum LiftSourceIdentity: Hashable {
    /// Pixels taken straight from a transient capture session.
    case transient(UUID)
    /// Pixels taken from a card on the screenshot shelf.
    case shelf(UUID)
}

/// The encoded bytes and preview of one deliverable kind.
struct LiftPayload {
    enum Content {
        case image(pngData: Data, image: CGImage, pixelSize: CGSize)
        case text(String)
    }

    let kind: LiftContentKind
    let content: Content
    /// Stable digest of exactly the bytes this payload publishes.
    let digest: String

    var pngData: Data? {
        if case let .image(pngData, _, _) = content { return pngData }
        return nil
    }

    var image: CGImage? {
        if case let .image(_, image, _) = content { return image }
        return nil
    }

    var text: String? {
        if case let .text(text) = content { return text }
        return nil
    }

    var pixelSize: CGSize {
        if case let .image(_, image, _) = content {
            return CGSize(width: image.width, height: image.height)
        }
        return .zero
    }

    var isEmpty: Bool {
        switch content {
        case let .image(pngData, _, _): pngData.isEmpty
        case let .text(text): text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
}

/// A failed derivation that must not replace whatever the user already has.
struct LiftContentFailure: Equatable {
    let kind: LiftContentKind
    let messageKey: String
}

/// One item inside the temporary group.
///
/// Members never share storage with the screenshot shelf or history. Losing the source identity
/// clears the pixels in place, which revokes delivery without silently substituting a neighbour.
struct LiftMember: Identifiable {
    let id: UUID
    let source: LiftSourceIdentity
    let seed: LiftSeed?
    let pixelCount: Int
    let encodedBytes: Int
    private(set) var thumbnailBytes: Int
    let addedAt: Date
    private(set) var image: CGImage?
    private(set) var thumbnail: CGImage?

    var isValid: Bool { image != nil }

    init(
        id: UUID = UUID(),
        source: LiftSourceIdentity,
        seed: LiftSeed?,
        image: CGImage,
        thumbnail: CGImage?,
        encodedBytes: Int,
        thumbnailBytes: Int,
        addedAt: Date
    ) {
        self.id = id
        self.source = source
        self.seed = seed
        self.image = image
        self.thumbnail = thumbnail
        self.encodedBytes = encodedBytes
        self.thumbnailBytes = thumbnailBytes
        self.pixelCount = LiftBudget.pixelCount(of: image)
        self.addedAt = addedAt
    }

    /// Drops the preview copy while keeping the pixels and the row.
    mutating func dropThumbnail() {
        thumbnail = nil
        thumbnailBytes = 0
    }

    /// Drops the pixels but keeps the row, so the group can report a missing item honestly.
    mutating func invalidate() {
        image = nil
        thumbnail = nil
    }
}

/// Memory and count limits for the temporary group.
///
/// All arithmetic is overflow-checked: a decoded capture can legally be huge, and a wrapped
/// integer must never read as "there is room".
enum LiftBudget {
    static let maximumMembers = 8
    /// Compressed contents of the whole group.
    static let maximumEncodedBytes = 64 * 1_024 * 1_024
    /// Resident thumbnails of the whole group.
    static let maximumThumbnailBytes = 8 * 1_024 * 1_024
    /// One decoded member, including the working copy used while masking.
    static let maximumMemberPixels = 16_000_000
    /// Extra transient working set on top of the retained members.
    static let maximumWorkingBytes = 128 * 1_024 * 1_024
    /// Decoded pixels the group may keep at once, derived from the working-set limit.
    static let maximumGroupPixels = maximumWorkingBytes / 4

    struct Reservation: Equatable {
        let encodedBytes: Int
        let thumbnailBytes: Int
        let pixelCount: Int
    }

    static func pixelCount(of image: CGImage) -> Int {
        let (count, overflow) = image.width.multipliedReportingOverflow(by: image.height)
        return overflow ? Int.max : count
    }
}

/// Serializable state of the one temporary group.
///
/// Reservation, commit and release are serial on the main actor, so two inserts cannot both take
/// the last slot or the last byte.
struct LiftCollectionState {
    enum InsertionFailure: Error, Equatable {
        case full
        case encodedBytes
        case thumbnailBytes
        case pixels
        case workingSet
        case duplicate
    }

    let id: UUID
    let createdAt: Date
    var lastActivity: Date
    private(set) var members: [LiftMember] = []
    private(set) var encodedBytes = 0
    private(set) var thumbnailBytes = 0
    private(set) var pixelCount = 0
    private var reservations: [UUID: LiftBudget.Reservation] = [:]

    init(id: UUID = UUID(), createdAt: Date, lastActivity: Date) {
        self.id = id
        self.createdAt = createdAt
        self.lastActivity = lastActivity
    }

    var memberCount: Int { members.count }
    var reservedCount: Int { reservations.count }
    var isEmpty: Bool { members.isEmpty && reservations.isEmpty }

    /// Reserves one slot and its bytes. The caller must commit or release the same identifier.
    mutating func reserve(
        _ reservation: LiftBudget.Reservation,
        for memberID: UUID
    ) -> InsertionFailure? {
        guard !members.contains(where: { $0.id == memberID }), reservations[memberID] == nil else {
            return .duplicate
        }
        guard members.count + reservations.count < LiftBudget.maximumMembers else { return .full }
        guard reservation.pixelCount <= LiftBudget.maximumMemberPixels else { return .pixels }

        let (nextEncoded, encodedOverflow) = encodedBytes.addingReportingOverflow(
            reservation.encodedBytes
        )
        guard !encodedOverflow, nextEncoded <= LiftBudget.maximumEncodedBytes else {
            return .encodedBytes
        }
        let (nextThumbnails, thumbnailOverflow) = thumbnailBytes.addingReportingOverflow(
            reservation.thumbnailBytes
        )
        guard !thumbnailOverflow, nextThumbnails <= LiftBudget.maximumThumbnailBytes else {
            return .thumbnailBytes
        }
        let (nextPixels, pixelOverflow) = pixelCount.addingReportingOverflow(
            reservation.pixelCount
        )
        guard !pixelOverflow, nextPixels <= LiftBudget.maximumGroupPixels else {
            return .workingSet
        }

        encodedBytes = nextEncoded
        thumbnailBytes = nextThumbnails
        pixelCount = nextPixels
        reservations[memberID] = reservation
        return nil
    }

    /// Turns a reservation into a member without changing the counted totals.
    ///
    /// The reservation stays in place until every count matches, so a caller that
    /// gets `.duplicate` can still call ``release(memberID:)`` and get the reserved
    /// budget back. Removing it first would charge the group for a member that was
    /// never added.
    mutating func commit(_ member: LiftMember) -> InsertionFailure? {
        guard let reservation = reservations[member.id] else {
            return .duplicate
        }
        guard
            reservation.encodedBytes == member.encodedBytes,
            reservation.thumbnailBytes == member.thumbnailBytes,
            reservation.pixelCount == member.pixelCount
        else {
            return .duplicate
        }
        reservations.removeValue(forKey: member.id)
        members.append(member)
        return nil
    }

    /// Frees a reservation or a member after a later step failed.
    mutating func release(memberID: UUID) {
        if let reservation = reservations.removeValue(forKey: memberID) {
            encodedBytes = max(0, encodedBytes - reservation.encodedBytes)
            thumbnailBytes = max(0, thumbnailBytes - reservation.thumbnailBytes)
            pixelCount = max(0, pixelCount - reservation.pixelCount)
            return
        }
        guard let index = members.firstIndex(where: { $0.id == memberID }) else { return }
        let member = members.remove(at: index)
        encodedBytes = max(0, encodedBytes - member.encodedBytes)
        thumbnailBytes = max(0, thumbnailBytes - member.thumbnailBytes)
        pixelCount = max(0, pixelCount - member.pixelCount)
    }

    mutating func trimThumbnails() {
        for index in members.indices {
            thumbnailBytes -= members[index].thumbnailBytes
            members[index].dropThumbnail()
        }
    }

    mutating func invalidate(source: LiftSourceIdentity) {
        for index in members.indices where members[index].source == source {
            members[index].invalidate()
        }
    }

    /// Revokes every delivery when the group as a whole can no longer be trusted.
    mutating func invalidateAll() {
        for index in members.indices {
            members[index].invalidate()
        }
    }

    func phase(now: Date) -> LiftExpiryPhase {
        LiftLifecyclePolicy.phase(createdAt: createdAt, lastActivity: lastActivity, now: now)
    }

    func secondsUntilExpiry(now: Date) -> Int {
        LiftLifecyclePolicy.secondsRemaining(
            createdAt: createdAt,
            lastActivity: lastActivity,
            now: now
        )
    }
}

/// How close the temporary content is to its idle or hard deadline.
enum LiftExpiryPhase: Equatable {
    case active
    case expiringSoon
    /// Content is cleared and the surface must be closed.
    case expired
}

/// Deadlines shared by the single card and the group.
enum LiftLifecyclePolicy {
    /// Idle time before temporary content is cleared. Interaction pauses this countdown.
    static let idleInterval: TimeInterval = 15 * 60
    /// How long before the idle deadline the surface starts saying so.
    static let warningLead: TimeInterval = 60
    /// Hard limit from creation, regardless of interaction.
    static let hardLimit: TimeInterval = 60 * 60
    /// How long before the hard limit the user is told to export or start over.
    static let hardWarningLead: TimeInterval = 5 * 60
    /// Pointer must be gone this long before an uncollected card may fold into a badge.
    static let foldDelay: TimeInterval = 10
    /// Window in which "撤销加入" is offered.
    static let undoWindow: TimeInterval = 10
    /// Lifecycle evaluation cadence.
    static let tickInterval: TimeInterval = 5

    static func phase(createdAt: Date, lastActivity: Date, now: Date) -> LiftExpiryPhase {
        let hardElapsed = now.timeIntervalSince(createdAt)
        if hardElapsed >= hardLimit { return .expired }
        let idleElapsed = now.timeIntervalSince(lastActivity)
        if idleElapsed >= idleInterval { return .expired }
        if idleElapsed >= idleInterval - warningLead { return .expiringSoon }
        if hardElapsed >= hardLimit - hardWarningLead { return .expiringSoon }
        return .active
    }

    static func secondsRemaining(createdAt: Date, lastActivity: Date, now: Date) -> Int {
        let idleRemaining = idleInterval - now.timeIntervalSince(lastActivity)
        let hardRemaining = hardLimit - now.timeIntervalSince(createdAt)
        return max(0, Int(min(idleRemaining, hardRemaining).rounded(.down)))
    }
}
