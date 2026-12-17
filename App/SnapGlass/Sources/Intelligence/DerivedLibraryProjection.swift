import CoreGraphics
import Foundation
import HistoryCore
import LibraryCore

// MARK: - Hit

/// One result the library shows for a content query.
struct DerivedHit: Identifiable {
    /// Stable identifier: item, passage and position inside the passage.
    let id: String
    /// Library row the hit belongs to.
    let item: LibraryCore.LibraryItem
    /// Text around the match, cut from the authorised words.
    let excerpt: String
    /// Recording passage to jump to, or `nil` for a title or screenshot match.
    let passage: MediaPassage?
    /// Normalized top-left rectangle for a screenshot line, when one was verified.
    let rect: CGRect?
}

// MARK: - Search scope

/// Only rows admitted to this query can become hits after the index returns.
@MainActor
struct DerivedSearchScope {
    private(set) var entries: [DerivedSearchEntry] = []
    private var byID: [String: LibraryCore.LibraryItem] = [:]

    init(
        items: [LibraryCore.LibraryItem],
        consent: DerivedConsentSnapshot,
        scopeByItem: [String: String],
        title: (LibraryCore.LibraryItem) -> String?
    ) {
        for item in items {
            guard Self.isSearchable(item), !DerivedTombstones.shared.isSealed(item.id) else { continue }
            byID[item.id] = item
            let scopeID: String?
            switch item {
            case .screenshot:
                scopeID = nil
            case .recording:
                // Passages exist only when the user allowed persisted text.
                scopeID =
                    consent.allowsPassageText
                    ? (scopeByItem[item.id] ?? DerivedScope.identifier(for: item))
                    : nil
            }
            entries.append(
                DerivedSearchEntry(
                    itemID: item.id,
                    scopeID: scopeID,
                    title: title(item),
                    plainText: item.screenshot?.textContent,
                    date: item.date
                )
            )
        }
    }

    func hits(for matches: [DerivedMatch]) -> [DerivedHit] {
        var hits: [DerivedHit] = []
        for match in matches {
            guard !DerivedTombstones.shared.isSealed(match.itemID),
                let item = byID[match.itemID]
            else { continue }
            hits.append(
                DerivedHit(
                    id: Self.hitIdentifier(match),
                    item: item,
                    excerpt: match.excerpt,
                    passage: match.passage.map(Self.mediaPassage),
                    rect: match.passage?.rect?.cgRect
                )
            )
        }
        return hits
    }

    private static func isSearchable(_ item: LibraryCore.LibraryItem) -> Bool {
        switch item {
        case .screenshot(let entry):
            return !entry.isProtected
        case .recording(let group):
            return group.state == .complete
        }
    }

    private static func hitIdentifier(_ match: DerivedMatch) -> String {
        let segment = match.passage?.segmentID.uuidString ?? "text"
        let bucket = Int(((match.passage?.seconds ?? 0) * 10).rounded())
        return "\(match.itemID)#\(segment)#\(bucket)"
    }

    private static func mediaPassage(_ passage: DerivedStoredPassage) -> MediaPassage {
        MediaPassage(
            segmentID: passage.segmentID,
            role: passage.role,
            seconds: passage.seconds,
            text: passage.text
        )
    }
}

// MARK: - Title origin

/// Where the name a library row shows came from.
///
/// The raw values are stable identifiers for a menu or a badge, so a case must
/// keep its raw value when it is renamed.
enum DerivedTitleOrigin: String, Sendable, Equatable {
    /// Generated on this Mac and not yet confirmed by the user.
    case auto
    /// A name the user confirmed or edited from a local suggestion.
    ///
    /// The words are the user's choice, so they outrank a later automatic result
    /// and survive a rebuild that keeps the lock.
    case kept
    /// The user's own name from the ordinary metadata.
    ///
    /// Only ``DerivedLibrary/titleOrigin(for:)`` produces this case: a stored
    /// record cannot see the row's display name, so it answers ``none`` for a
    /// locked or cleared row.
    case manual
    /// Nothing is shown: no suggestion, a suppressed row, or a locked row whose
    /// ordinary name is empty (the library falls back to type and date).
    case none
}

extension DerivedStoredTitle {
    /// What this stored value represents on its own.
    ///
    /// A record cannot see the row's ordinary name, so this is the record-local
    /// answer only. ``DerivedLibrary/titleOrigin(for:)`` is the authoritative one:
    /// it also knows whether a hand-written name already wins.
    var origin: DerivedTitleOrigin {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed?.isEmpty == false else { return .none }
        switch kind {
        case .suppressed:
            return .none
        case .manual:
            return .kept
        case .auto:
            // `generatedAt == nil` marks a kept name carried forward by
            // ``DerivedLibrary/allowAutomaticTitle(for:)``: still the user's words,
            // but now replaceable by the next rebuild.
            return generatedAt == nil ? .kept : .auto
        }
    }
}

// MARK: - Notifications

extension Notification.Name {
    /// Posted on the main actor after a visible suggested title changed.
    ///
    /// Carries no text: a reader asks ``DerivedLibrary/title(for:)`` again, which
    /// applies the current consent and precedence.
    static let derivedLibraryTitlesDidChange = Notification.Name(
        "com.snapglass.derivedLibraryTitlesDidChange"
    )
}

// MARK: - Source revision

extension DerivedLibrary {
    /// The source revision this layer compares before it accepts a write.
    ///
    /// Exposed so a reader can tell whether a stored hit still describes the row
    /// on screen; the value changes whenever the media, its publication state or
    /// an edit changed.
    ///
    /// - Parameter item: Library row to fingerprint.
    /// - Returns: A stable revision derived from the row's identifying fields.
    func revision(of item: LibraryCore.LibraryItem) -> Int {
        let seed: String
        switch item {
        case .screenshot(let entry):
            seed = [
                "shot",
                String(entry.timestamp.timeIntervalSince1970),
                String(entry.textContent.utf8.count),
                entry.imageRevision?.uuidString ?? "-",
                "\(entry.pixelWidth ?? 0)x\(entry.pixelHeight ?? 0)",
            ].joined(separator: "|")
        case .recording(let group):
            let segments = group.segments.map {
                "\($0.id.uuidString):\($0.duration):\($0.state.rawValue):\($0.byteSize)"
            }.joined(separator: ",")
            seed = [
                "rec",
                String(group.startedAt.timeIntervalSince1970),
                String(group.duration),
                String(group.byteSize),
                String(group.state.missingCount),
                segments,
            ].joined(separator: "|")
        }
        return Int(DerivedDigest.hex(seed).prefix(8), radix: 16) ?? 0
    }
}
