import HistoryCore
import SharedKit
import SwiftUI

/// One read-only summary of everything the library keeps on this Mac.
///
/// Screenshots, audio, video, colours, deleted items and rebuildable caches are
/// measured from the same folders the app reads. The capacity slider below the
/// figures is the screenshot history's limit, and it says so: the previous copy
/// called it "Maximum storage" while recordings were never covered by it.
struct HistoryStorageDashboard: View {
    @Binding var storageSizeGB: Double
    let onCapacityCommit: () -> Void

    @Environment(\.openWindow) private var openWindow
    @State private var breakdown: LibraryStorageBreakdown?
    @State private var isLoading = true
    /// Debounces capacity commits from dragging or keyboard nudges.
    @State private var commitTask: Task<Void, Never>?

    private let history = HistoryActor.shared
    private let colorHistory = ColorHistoryStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s14) {
            header

            if isLoading {
                loading
            } else if let breakdown {
                storageContent(breakdown)
            } else {
                unavailable
            }

            Divider()

            capacityControl
        }
        .padding(DS.Space.s14)
        .flatPreferencesSurface(cornerRadius: DS.Corner.c14)
        .task { await refresh() }
    }

    private var header: some View {
        HStack(spacing: DS.Space.s8) {
            Image(systemName: "internaldrive")
                .foregroundStyle(DS.Semantic.orbitAccent)
                .accessibilityHidden(true)
            Text("Library Storage")
                .font(.headline)
            Spacer(minLength: 0)
            Button {
                Task { await refresh() }
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(isLoading)
        }
    }

    private var loading: some View {
        HStack(spacing: DS.Space.s8) {
            ProgressView()
                .controlSize(.small)
            Text("Loading storage statistics…")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, DS.Space.s24)
    }

    private var unavailable: some View {
        Text("Storage statistics unavailable.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, DS.Space.s24)
    }

    // MARK: - Figures

    private func storageContent(_ breakdown: LibraryStorageBreakdown) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.s12) {
            totalRow(breakdown)
            categoryBar(breakdown)
            categoryRows(breakdown)
            footerRow(breakdown)
        }
    }

    private func totalRow(_ breakdown: LibraryStorageBreakdown) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.s8) {
            Text(Self.bytes(breakdown.totalBytes))
                .font(.system(size: DS.Typography.t24, weight: .semibold))
                .monospacedDigit()
            Text("total on this Mac")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            if breakdown.isPartial {
                Label("Some folders could not be read", systemImage: "exclamationmark.triangle")
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .labelStyle(.titleAndIcon)
            }
        }
    }

    private func categoryRows(_ breakdown: LibraryStorageBreakdown) -> some View {
        VStack(spacing: 0) {
            row(
                symbol: "photo.on.rectangle",
                title: "Screenshots",
                detail: AppLocalization.string("%lld items", breakdown.screenshotCount),
                bytes: breakdown.screenshotsBytes,
                color: Self.screenshotColor
            )
            Divider()
            row(
                symbol: "waveform",
                title: "Audio",
                detail: nil,
                bytes: breakdown.audioBytes,
                color: Self.audioColor
            )
            Divider()
            row(
                symbol: "film",
                title: "Video",
                detail: nil,
                bytes: breakdown.videoBytes,
                color: Self.videoColor
            )
            Divider()
            row(
                symbol: "eyedropper",
                title: "Colors",
                detail: AppLocalization.string("%lld items", breakdown.colorCount),
                bytes: breakdown.colorBytes,
                color: Self.colorColor
            )
            Divider()
            row(
                symbol: "trash",
                title: "Recently Deleted",
                detail: AppLocalization.string("%lld items", breakdown.trashCount),
                bytes: breakdown.trashBytes,
                color: Self.trashColor
            )
            Divider()
            row(
                symbol: "square.stack.3d.up",
                title: "Cache",
                detail: nil,
                bytes: breakdown.cacheBytes + breakdown.metadataBytes,
                color: Self.cacheColor
            )
        }
    }

    private func footerRow(_ breakdown: LibraryStorageBreakdown) -> some View {
        HStack(spacing: DS.Space.s8) {
            Button("Open Library") {
                AppWindowPresenter.present(id: "history") {
                    openWindow(id: "history")
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            if LibraryFeature.isEnabled {
                Button("Manage Storage…") {
                    LibraryDeepLink.shared.send(sessionID: nil, action: .storage)
                    AppWindowPresenter.present(id: "history") {
                        openWindow(id: "history")
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if breakdown.isEmpty {
                Text("Nothing saved yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            Text(
                AppLocalization.string(
                    "Last checked %@",
                    breakdown.scannedAt.formatted(date: .omitted, time: .shortened)
                )
            )
            .font(.caption2)
            .foregroundStyle(.tertiary)
        }
    }

    /// A single proportional bar; every segment also has a labelled row below, so
    /// the bar is an overview, never the only way to read a number.
    private func categoryBar(_ breakdown: LibraryStorageBreakdown) -> some View {
        let segments: [(bytes: UInt64, color: Color)] = [
            (breakdown.screenshotsBytes, Self.screenshotColor),
            (breakdown.audioBytes, Self.audioColor),
            (breakdown.videoBytes, Self.videoColor),
            (breakdown.colorBytes, Self.colorColor),
            (breakdown.trashBytes, Self.trashColor),
            (breakdown.cacheBytes + breakdown.metadataBytes, Self.cacheColor),
        ]
        let total = max(breakdown.totalBytes, 1)

        return GeometryReader { proxy in
            HStack(spacing: 1) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                    if segment.bytes > 0 {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(segment.color)
                            .frame(
                                width: max(
                                    2,
                                    proxy.size.width * CGFloat(Double(segment.bytes) / Double(total))
                                )
                            )
                    }
                }
            }
            .frame(height: 8)
            .clipShape(Capsule())
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }

    private func row(
        symbol: String,
        title: LocalizedStringKey,
        detail: String?,
        bytes: UInt64,
        color: Color
    ) -> some View {
        HStack(spacing: DS.Space.s8) {
            Image(systemName: symbol)
                .font(.system(size: DS.Typography.t12, weight: .medium))
                .foregroundStyle(color)
                .frame(width: 18)
                .accessibilityHidden(true)

            Text(title)
                .font(.callout)

            if let detail {
                Text(verbatim: "· \(detail)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: DS.Space.s8)

            Text(Self.bytes(bytes))
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, DS.Space.s6)
    }

    // MARK: - Capacity

    /// The limit only governs screenshots; recordings are cleaned from the library
    /// itself. Saying so here is cheaper than a support thread about a 5 GB limit
    /// and a 20 GB folder.
    private var capacityControl: some View {
        VStack(alignment: .leading, spacing: DS.Space.s6) {
            LabeledContent("Screenshot storage limit") {
                HStack(spacing: 2) {
                    Text(storageSizeGB, format: .number.precision(.fractionLength(1)))
                        .font(.body.weight(.semibold))
                        .monospacedDigit()
                    Text(verbatim: " GB")
                        .foregroundStyle(.secondary)
                }
            }

            Slider(
                value: $storageSizeGB,
                in: 0.1...10.0,
                step: 0.1
            )
            .accessibilityLabel(Text("Screenshot storage limit"))
            .onChange(of: storageSizeGB) { _ in
                // Dragging and keyboard nudges both settle through this debounce,
                // so the limit is committed even when the slider reports no
                // editing-end event (keyboard, VoiceOver).
                commitTask?.cancel()
                commitTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    guard !Task.isCancelled else { return }
                    onCapacityCommit()
                }
            }

            PreferencesCardCaption(
                text: LocalizedStringKey(
                    "Applies to the screenshot history only. Audio and video recordings are kept "
                        + "in their own folders and are never deleted by this limit."
                )
            )
        }
    }

    // MARK: - Data

    private func refresh() async {
        isLoading = true
        let roots = RecordingExportRoots.current()
        breakdown = await LibraryStorageScanner.scan(
            history: history,
            colors: colorHistory,
            roots: roots
        )
        isLoading = false
    }

    private static func bytes(_ value: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(min(value, UInt64(Int64.max))), countStyle: .file)
    }

    // MARK: - Category colours

    // System colours follow light/dark and increase contrast; each is paired with
    // an icon and a label, so colour is never the only signal.
    private static let screenshotColor = DS.Semantic.orbitAccent
    private static let audioColor = Color(nsColor: .systemTeal)
    private static let videoColor = Color(nsColor: .systemBlue)
    private static let colorColor = Color(nsColor: .systemPink)
    private static let trashColor = Color(nsColor: .systemGray)
    private static let cacheColor = Color(nsColor: .systemBrown)
}
