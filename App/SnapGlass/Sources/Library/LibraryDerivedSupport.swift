import CoreGraphics
import Foundation
import LibraryCore
import SwiftUI

// MARK: - Search mode

/// Which corpus the library search box queries.
///
/// `titles` is the existing lookup over names, source app, window title and
/// tags. `content` asks the on-device index for passages inside recordings and
/// screenshots. It always receives the current library scope, never the whole
/// disk and never the network, and it never replaces the ordinary lookup.
enum LibrarySearchMode: String, CaseIterable, Identifiable {
    case titles
    case content

    var id: String { rawValue }

    var label: LocalizedStringKey {
        switch self {
        case .titles: "Titles"
        case .content: "Content"
        }
    }

    var systemImage: String {
        switch self {
        case .titles: "character.cursor.ibeam"
        case .content: "text.magnifyingglass"
        }
    }
}

// MARK: - Rebuild scope

/// Range a manual rebuild covers.
///
/// The scope only chooses what `rebuild(_:)` receives. `update(items:)` always
/// receives the whole legal corpus, so browsing with a filter can never shrink
/// what the library believes it owns.
enum LibraryRebuildScope: String, CaseIterable, Identifiable {
    case thisLibrary
    case selectedItems
    case lastSevenDays
    case lastThirtyDays

    var id: String { rawValue }

    var label: LocalizedStringKey {
        switch self {
        case .thisLibrary: "This library"
        case .selectedItems: "Selected items"
        case .lastSevenDays: "Last 7 days"
        case .lastThirtyDays: "Last 30 days"
        }
    }

    /// Selected items need a selection to mean anything.
    func isAvailable(selection: Set<String>) -> Bool {
        self != .selectedItems || !selection.isEmpty
    }

    /// Items inside this range, taken from the legal corpus the caller passes.
    func items(
        in items: [LibraryCore.LibraryItem],
        selection: Set<String>,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [LibraryCore.LibraryItem] {
        switch self {
        case .thisLibrary:
            return items
        case .selectedItems:
            return items.filter { selection.contains($0.id) }
        case .lastSevenDays:
            guard let start = calendar.date(byAdding: .day, value: -7, to: now) else { return [] }
            return items.filter { $0.date >= start }
        case .lastThirtyDays:
            guard let start = calendar.date(byAdding: .day, value: -30, to: now) else { return [] }
            return items.filter { $0.date >= start }
        }
    }
}

/// One completed manual rebuild, for the status line and the sheet.
struct LibraryRebuildRecord: Equatable {
    var scope: LibraryRebuildScope
    var itemCount: Int
    var date: Date
}

// MARK: - Index status

/// What the library can honestly say about the on-device index.
///
/// `processed` comes from `DerivedLibrary.status(for:)`, which reports how far
/// this Mac got with each item. Nothing here is inferred from the file list: an
/// item that was never processed is counted as pending, not as "no match".
struct LibraryIndexStatus: Equatable {
    /// Every row the window knows about.
    var libraryCount = 0
    /// Rows that may be searched at all (not protected, offline or unfinished).
    var eligibleCount = 0
    /// Rows with at least some processed units.
    var processedCount = 0
    /// Rows whose last attempt failed and stay unsearchable.
    var failedCount = 0
    var lastRebuild: LibraryRebuildRecord?

    var pendingCount: Int {
        max(0, eligibleCount - processedCount - failedCount)
    }

    var excludedCount: Int { max(0, libraryCount - eligibleCount) }

    var coverageText: String {
        AppLocalization.string(
            "%@ of %@ items can be searched",
            String(processedCount),
            String(libraryCount)
        )
    }

    var pendingText: String? {
        guard pendingCount > 0 else { return nil }
        return AppLocalization.string("%@ not processed yet", String(pendingCount))
    }

    var failureText: String? {
        guard failedCount > 0 else { return nil }
        return AppLocalization.string("%@ could not be processed", String(failedCount))
    }

    var exclusionText: String? {
        guard excludedCount > 0 else { return nil }
        return AppLocalization.string(
            "%@ protected, offline or unfinished items stay out",
            String(excludedCount)
        )
    }

    var rebuildText: String? {
        guard let lastRebuild else { return nil }
        return AppLocalization.string(
            "Rebuild requested for %@ items on %@",
            String(lastRebuild.itemCount),
            lastRebuild.date.formatted(date: .abbreviated, time: .shortened)
        )
    }
}

// MARK: - Content phase

/// What the content surface should show for the current query.
enum LibraryContentPhase: Equatable {
    /// Content search is off in Settings.
    case off
    /// No query yet.
    case idle
    case searching
    case results
    case noResults
}

// MARK: - Titles

/// Where the name a row shows comes from.
enum LibraryTitleSource: Equatable {
    /// A live local suggestion the user has not accepted.
    case suggested
    /// The user's own name: one they kept from a suggestion, or typed here.
    case user
    /// No derived name; the library shows its type-and-date description.
    case none
}

/// The one adapter between this window and the derived layer's title API.
///
/// Only the two actions below may change anything, and both are called from a
/// menu item or a button. Everything a view asks while drawing goes through
/// `origin(of:)`, `allowsAutomaticTitle(_:)` and `revision(of:)`, which are pure
/// queries: a badge or a menu label must never clear a lock or start a job.
@MainActor
enum LibraryDerivedBridge {
    /// Where the row's visible name comes from. Pure query.
    static func origin(of item: LibraryCore.LibraryItem) -> DerivedTitleOrigin {
        DerivedLibrary.shared.titleOrigin(for: item)
    }

    /// Whether automatic naming may run for this row right now. Pure query.
    ///
    /// Deliberately not `allowAutomaticTitle(for:)`: that one resumes naming and
    /// rewrites the row's stored record, which must never happen while a menu is
    /// being drawn.
    static func allowsAutomaticTitle(_ item: LibraryCore.LibraryItem) -> Bool {
        DerivedLibrary.shared.automaticTitleAllowed(for: item)
    }

    /// Stops suggestions for one row and keeps a name the user already kept.
    ///
    /// This is the "this row keeps my name" action, not a lock on the ordinary
    /// metadata: a kept name stays visible and no new result is written.
    static func stopAutomaticTitle(for item: LibraryCore.LibraryItem) {
        DerivedLibrary.shared.setAutomaticTitleAllowed(false, for: item)
    }

    /// Turns automatic naming back on after "don't suggest a name".
    static func resumeAutomaticTitle(for item: LibraryCore.LibraryItem) {
        _ = DerivedLibrary.shared.allowAutomaticTitle(for: item)
    }

    /// Source revision the index read the item at. Pure query.
    static func revision(of item: LibraryCore.LibraryItem) -> Int {
        DerivedLibrary.shared.revision(of: item)
    }
}

/// The name the derived overlay puts on `item`, whether or not the user kept it.
///
/// `DerivedLibrary.title(for:)` already applies the required precedence — a name
/// the user wrote, then a locked or suppressed row, then a valid local
/// suggestion — so the library never reorders it here.
@MainActor
func libraryOverlayTitle(_ item: LibraryCore.LibraryItem) -> String? {
    guard let title = DerivedLibrary.shared.title(for: item) else { return nil }
    let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
}

/// Where `item`'s visible name comes from.
@MainActor
func libraryTitleSource(_ item: LibraryCore.LibraryItem) -> LibraryTitleSource {
    guard libraryOverlayTitle(item) != nil else { return .none }
    switch LibraryDerivedBridge.origin(of: item) {
    case .auto:
        return .suggested
    case .kept, .manual:
        // The user's words, whichever store they came from.
        return .user
    case .none:
        // Suppressed, locked-empty or invalid: nothing is being suggested.
        return .none
    }
}

/// The overlay title only while it is still a live suggestion.
@MainActor
func librarySuggestedTitle(_ item: LibraryCore.LibraryItem) -> String? {
    guard libraryTitleSource(item) == .suggested else { return nil }
    return libraryOverlayTitle(item)
}

/// Whether `item` may take part in content search at all.
///
/// Protected screenshots and recordings that are offline or still missing
/// published pieces are never handed to the index, so their text cannot leak
/// through a count, a suggestion or an excerpt.
func libraryAllowsContent(_ item: LibraryCore.LibraryItem) -> Bool {
    switch item {
    case .screenshot(let entry):
        return !entry.isProtected
    case .recording(let group):
        return group.state == .complete
    }
}

// MARK: - Time codes

/// `00:14.2` for a position inside a segment.
///
/// The value is segment-local: the session-wide position needs the real segment
/// start and is owned by the evidence layer, not by the row.
func libraryTimecode(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0 else { return "00:00.0" }
    let totalMinutes = Int(seconds) / 60
    let remainder = seconds - Double(totalMinutes * 60)
    return String(format: "%02d:%04.1f", totalMinutes, remainder)
}

/// `第 2 段 00:14.2` for a passage inside a recording group.
func libraryPassageLocation(
    _ passage: MediaPassage,
    in group: LibraryRecordingGroup
) -> String {
    let segment = group.segments.first { $0.id == passage.segmentID }
    let name =
        segment.map {
            AppLocalization.string("Segment %@", String($0.displayIndex))
        } ?? AppLocalization.string("Segment")
    return "\(name) \(libraryTimecode(passage.seconds))"
}
