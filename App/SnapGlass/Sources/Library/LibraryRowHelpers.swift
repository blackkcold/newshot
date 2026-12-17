import CaptureCore
import Foundation
import LibraryCore
import SwiftUI

// MARK: - Helpers

/// Effective row title: the name the user wrote, then a valid on-device
/// suggestion, then the type and date description.
///
/// `libraryOverlayTitle` already applies that order inside the derived layer, so
/// a suggestion can never cover a name the user typed and is never copied into
/// the ordinary metadata file.
@MainActor
func itemTitle(_ item: LibraryCore.LibraryItem) -> String {
    if let overlay = libraryOverlayTitle(item) { return overlay }
    switch item {
    case .screenshot(let entry):
        return entry.sourceWindowTitle
            ?? entry.sourceAppName
            ?? AppLocalization.string("Screenshot")
    case .recording(let group):
        if !group.title.isEmpty { return group.title }
        return group.kind == .audio
            ? AppLocalization.string("Audio Recording")
            : AppLocalization.string("Screen Recording")
    }
}

@MainActor
func rowSubtitle(_ item: LibraryCore.LibraryItem) -> String {
    switch item {
    case .screenshot(let entry):
        return [
            entry.timestamp.formatted(date: .abbreviated, time: .shortened),
            entry.sourceAppName,
        ]
        .compactMap { $0 }
        .joined(separator: " · ")
    case .recording(let group):
        return [
            group.startedAt.formatted(date: .abbreviated, time: .shortened),
            librarySize(group.byteSize),
            group.segmentCount > 1 ? AppLocalization.string("%@ segments", String(group.segmentCount)) : nil,
        ]
        .compactMap { $0 }
        .joined(separator: " · ")
    }
}

@MainActor
func cardSubtitle(_ item: LibraryCore.LibraryItem) -> String {
    switch item {
    case .screenshot(let entry):
        return entry.sourceAppName ?? entry.captureMode
    case .recording(let group):
        return [
            group.startedAt.formatted(date: .abbreviated, time: .shortened),
            librarySize(group.byteSize),
        ].joined(separator: " · ")
    }
}

@MainActor
func libraryAccessibilityLabel(_ item: LibraryCore.LibraryItem) -> String {
    switch item {
    case .screenshot(let entry):
        return AppLocalization.string(
            "Screenshot, %@, %@",
            itemTitle(item),
            entry.timestamp.formatted(date: .abbreviated, time: .shortened)
        )
    case .recording(let group):
        return AppLocalization.string(
            "%@, %@, %@, %@ segments",
            group.kind == .audio
                ? AppLocalization.string("Audio recording")
                : AppLocalization.string("Video recording"),
            itemTitle(item),
            libraryDuration(group.duration),
            String(group.segmentCount)
        )
    }
}

func typeLabel(_ kind: LibraryMediaKind) -> LocalizedStringKey {
    switch kind {
    case .screenshot: "Screenshot"
    case .audio: "Audio"
    case .video: "Video"
    }
}

func typeColor(_ kind: LibraryMediaKind) -> Color {
    switch kind {
    case .screenshot: Color.gray.opacity(0.85)
    case .audio: Color.purple.opacity(0.9)
    case .video: Color.blue.opacity(0.9)
    }
}

func dayTitle(_ date: Date) -> String {
    let calendar = Calendar.current
    if calendar.isDateInToday(date) { return AppLocalization.string("Today") }
    if calendar.isDateInYesterday(date) { return AppLocalization.string("Yesterday") }
    return date.formatted(.dateTime.year().month().day().weekday(.wide))
}

func libraryDuration(_ seconds: TimeInterval) -> String {
    let formatter = DateComponentsFormatter()
    formatter.allowedUnits = [.hour, .minute, .second]
    formatter.unitsStyle = .positional
    formatter.zeroFormattingBehavior = [.pad]
    formatter.maximumUnitCount = 3
    return formatter.string(from: max(0, seconds.isFinite ? seconds : 0)) ?? "0:00"
}

func librarySize(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file)
}
