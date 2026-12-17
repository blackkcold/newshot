import AVFoundation
import AVKit
import AppKit
import CaptureCore
import HistoryCore
import LibraryCore
import SwiftUI

struct LibraryInspector: View {
    @ObservedObject var viewModel: LibraryViewModel
    let item: LibraryCore.LibraryItem
    let captureViewModel: CaptureViewModel

    @State private var titleDraft = ""
    @State private var tagsDraft = ""
    @State private var noteDraft = ""
    @State private var showsTitleEvidence = false
    @State private var titleEvidence: [DerivedHit] = []
    @State private var isLoadingTitleEvidence = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.s12) {
                header
                LibraryInspectorPreview(item: item, viewModel: viewModel)
                    .frame(height: 170)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                titleSection
                metadataSection
                if let group = item.recordingGroup {
                    tagAndNoteSection(group)
                    segmentSection(group)
                }
                actionSection
            }
            .padding(DS.Space.s12)
        }
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(.white.opacity(0.18), lineWidth: 0.5)
        }
        .onAppear {
            titleDraft = item.recordingGroup?.title ?? ""
            tagsDraft = item.recordingGroup?.tags.joined(separator: ", ") ?? ""
            noteDraft = item.recordingGroup?.note ?? ""
            consumeTitleEvidenceRequest()
        }
        .onChange(of: viewModel.pendingTitleEvidenceItemID) { _ in
            consumeTitleEvidenceRequest()
        }
        .onChange(of: item.id) { _ in
            titleDraft = item.recordingGroup?.title ?? ""
            tagsDraft = item.recordingGroup?.tags.joined(separator: ", ") ?? ""
            noteDraft = item.recordingGroup?.note ?? ""
            showsTitleEvidence = false
            titleEvidence = []
            consumeTitleEvidenceRequest()
        }
        .onDisappear {
            // Closing details ends the jump: the media lease must not outlive
            // the surface that is playing it.
            viewModel.evidence.stop()
        }
    }

    private var header: some View {
        HStack(spacing: DS.Space.s6) {
            Text(typeLabel(item.mediaKind))
                .font(DS.Typography.caption)
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(typeColor(item.mediaKind), in: Capsule())

            if let group = item.recordingGroup, group.isGrouped {
                Text(AppLocalization.string("%@ segments", String(group.segmentCount)))
                    .font(DS.Typography.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                Task { await viewModel.toggleFavourite(item) }
            } label: {
                Image(systemName: item.isFavourite ? "star.fill" : "star")
                    .foregroundStyle(item.isFavourite ? Color.orange : .secondary)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)

            Button {
                // The sheet binding, the wide panel and the Escape key all end
                // up at this one state value.
                viewModel.isInspectorPresented = false
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Close"))
        }
    }

    @ViewBuilder
    private var titleSection: some View {
        switch item {
        case .screenshot(let entry):
            VStack(alignment: .leading, spacing: 3) {
                if libraryOverlayTitle(item) != nil {
                    HStack(alignment: .firstTextBaseline, spacing: DS.Space.s6) {
                        Text(itemTitle(item))
                            .font(DS.Typography.title)
                            .lineLimit(2)
                        Spacer(minLength: 4)
                        titleMenu(for: item)
                    }
                    nameOriginCaption
                } else {
                    Text(itemTitle(item))
                        .font(DS.Typography.title)
                        .lineLimit(2)
                }
                Text(entry.timestamp, format: .dateTime.year().month().day().hour().minute())
                    .font(DS.Typography.caption)
                    .foregroundStyle(.secondary)
            }
        case .recording(let group):
            VStack(alignment: .leading, spacing: 5) {
                if let overlay = libraryOverlayTitle(item) {
                    HStack(alignment: .firstTextBaseline, spacing: DS.Space.s6) {
                        Text(overlay)
                            .font(DS.Typography.title)
                            .lineLimit(2)
                            .textSelection(.enabled)
                        Spacer(minLength: 4)
                        titleMenu(for: item)
                    }
                    nameOriginCaption
                } else {
                    HStack(alignment: .firstTextBaseline) {
                        Spacer(minLength: 0)
                        titleMenu(for: item)
                    }
                }
                if showsTitleEvidence {
                    titleEvidenceSection
                }
                TextField("Recording name", text: $titleDraft)
                    .textFieldStyle(.roundedBorder)
                    .font(DS.Typography.body)
                    .onSubmit {
                        Task { await viewModel.renameSelectedRecording(to: titleDraft) }
                    }
                HStack {
                    Text(
                        group.kind == .audio
                            ? AppLocalization.string("Audio recording")
                            : AppLocalization.string("Screen recording"))
                    Text("·")
                    Text(group.startedAt, format: .dateTime.year().month().day().hour().minute())
                }
                .font(DS.Typography.caption)
                .foregroundStyle(.secondary)
            }
        }
    }

    /// One caption that tells the truth about the name above it.
    ///
    /// Only a live suggestion is presented as a suggestion and offers its
    /// evidence. A name the user kept or typed is shown as theirs, with no
    /// "why this name" pitch attached to it.
    @ViewBuilder
    private var nameOriginCaption: some View {
        let source = libraryTitleSource(item)
        HStack(spacing: 4) {
            Image(systemName: source == .suggested ? "sparkles" : "pencil")
                .font(.system(size: 8, weight: .semibold))
            if source == .suggested {
                Text("Suggested on this Mac")
                Spacer(minLength: 4)
                // Every label here is a literal key, so the four languages stay
                // in one place when they are filled in.
                if showsTitleEvidence {
                    Button("Hide evidence") { toggleTitleEvidence() }
                        .buttonStyle(.link)
                } else {
                    Button("Why this name") { toggleTitleEvidence() }
                        .buttonStyle(.link)
                }
            } else {
                Text("Your name, kept on this Mac")
            }
        }
        .font(DS.Typography.caption)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }

    /// "View evidence / reset / stop suggesting" for one row's name.
    ///
    /// Nothing here writes a suggestion into the ordinary metadata file: the
    /// only permanent name is the one the user types into the field above.
    @ViewBuilder
    private func titleMenu(for item: LibraryCore.LibraryItem) -> some View {
        Menu {
            if libraryTitleSource(item) == .suggested {
                Button {
                    toggleTitleEvidence()
                } label: {
                    Label("Why this name", systemImage: "text.quote")
                }
                Button {
                    viewModel.keepSuggestedTitle(for: item)
                } label: {
                    Label("Keep this name", systemImage: "checkmark")
                }
                Divider()
            }
            if libraryOverlayTitle(item) != nil {
                Button {
                    Task { await viewModel.restoreDefaultTitle(for: item) }
                } label: {
                    Label("Reset name to date", systemImage: "arrow.uturn.backward")
                }
                Divider()
            }
            // Automatic naming is a switch, not a one-way door: whichever way
            // it currently stands, the menu offers the other direction.
            if LibraryDerivedBridge.allowsAutomaticTitle(item) {
                Button {
                    viewModel.stopAutomaticTitle(for: item)
                } label: {
                    Label("Don't suggest a name", systemImage: "hand.raised")
                }
            } else {
                Button {
                    viewModel.resumeAutomaticTitle(for: item)
                } label: {
                    Label("Resume automatic naming", systemImage: "arrow.clockwise")
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 12))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Name options")
        .accessibilityLabel(Text("Name options"))
    }

    /// What the current name was built from, inline in the panel.
    ///
    /// Inline on purpose: a second sheet over the details sheet is exactly the
    /// presentation this window cannot do reliably, and the evidence belongs
    /// next to the name it explains.
    private var titleEvidenceSection: some View {
        VStack(alignment: .leading, spacing: DS.Space.s4) {
            if isLoadingTitleEvidence {
                HStack(spacing: DS.Space.s6) {
                    ProgressView().controlSize(.mini)
                    Text("Looking for the words this name came from…")
                }
            } else if titleEvidence.isEmpty {
                Text(
                    """
                    This name was put together on this Mac without text the library can quote back. \
                    Nothing is sent anywhere.
                    """
                )
                .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(titleEvidence) { passage in
                    titleEvidenceRow(passage)
                }
                Text("Times are inside the segment. Opening one keeps your filters.")
            }
        }
        .font(DS.Typography.caption)
        .foregroundStyle(.secondary)
        .padding(DS.Space.s8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color(nsColor: .controlBackgroundColor),
            in: RoundedRectangle(cornerRadius: DS.Corner.c6, style: .continuous)
        )
    }

    private func titleEvidenceRow(_ passage: DerivedHit) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: DS.Space.s4) {
                if let group = item.recordingGroup, let media = passage.passage {
                    Text(libraryPassageLocation(media, in: group))
                        .monospacedDigit()
                }
                Spacer(minLength: DS.Space.s4)
                if passage.passage != nil {
                    Button("Listen from here") {
                        Task { await viewModel.openContentHit(passage, autoplay: true) }
                    }
                    .controlSize(.mini)
                }
            }
            Text(passage.excerpt)
                .foregroundStyle(.primary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Opens the inline evidence when another surface asked for it.
    private func consumeTitleEvidenceRequest() {
        guard viewModel.pendingTitleEvidenceItemID == item.id else { return }
        viewModel.pendingTitleEvidenceItemID = nil
        if !showsTitleEvidence {
            toggleTitleEvidence()
        }
    }

    private func toggleTitleEvidence() {
        // Only a suggestion has candidates to explain.
        guard libraryTitleSource(item) == .suggested else { return }
        showsTitleEvidence.toggle()
        guard showsTitleEvidence else { return }
        isLoadingTitleEvidence = true
        Task {
            titleEvidence = await viewModel.derived.titleEvidence(for: item)
            isLoadingTitleEvidence = false
        }
    }

    private var metadataSection: some View {
        VStack(spacing: 0) {
            metadataRow("Type", typeLabelText(item.mediaKind))
            metadataRow("Date", item.date.formatted(date: .abbreviated, time: .shortened))
            if let duration = item.duration {
                metadataRow("Duration", libraryDuration(duration))
            }
            if let size = item.byteSize, size > 0 {
                metadataRow("Size", librarySize(size))
            }
            if let group = item.recordingGroup {
                metadataRow("Segments", "\(group.segmentCount)")
                metadataRow("Status", statusText(group))
                metadataRow("Location", group.roots.first?.path ?? "—")
                if group.roots.count > 1 {
                    metadataRow(
                        "Copies",
                        AppLocalization.string(
                            "%@ locations",
                            String(group.roots.count)
                        )
                    )
                }
            }
        }
    }

    private func metadataRow(_ label: LocalizedStringKey, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.s8) {
            Text(label)
                .font(DS.Typography.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text(value)
                .font(DS.Typography.caption)
                .multilineTextAlignment(.trailing)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
        .padding(.vertical, 4)
        .overlay(alignment: .bottom) {
            Divider().opacity(0.5)
        }
    }

    private func tagAndNoteSection(_ group: LibraryRecordingGroup) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.s6) {
            Text("Tags")
                .font(DS.Typography.captionStrong)
                .foregroundStyle(.secondary)

            TextField("Add tags separated by commas", text: $tagsDraft)
                .textFieldStyle(.roundedBorder)

            Text("Note")
                .font(DS.Typography.captionStrong)
                .foregroundStyle(.secondary)
                .padding(.top, DS.Space.s2)

            TextEditor(text: $noteDraft)
                .font(DS.Typography.body)
                .frame(height: 64)
                .padding(4)
                .background(
                    Color(nsColor: .textBackgroundColor),
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
                }

            HStack {
                Spacer()
                Button("Save") {
                    Task {
                        await viewModel.updateTags(for: group, text: tagsDraft)
                        await viewModel.updateNote(for: group, text: noteDraft)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.isBusy)
            }
        }
    }

    private func segmentSection(_ group: LibraryRecordingGroup) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Segments")
                .font(DS.Typography.captionStrong)
                .foregroundStyle(.secondary)
                .padding(.top, DS.Space.s2)

            ForEach(group.segments) { segment in
                HStack(spacing: DS.Space.s6) {
                    Text("\(segment.displayIndex)")
                        .font(DS.Typography.caption)
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 17, height: 17)
                        .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                    Text(libraryDuration(segment.duration))
                        .font(DS.Typography.caption)
                        .monospacedDigit()
                    if segment.state == .missing {
                        Text("Missing")
                            .font(DS.Typography.caption)
                            .foregroundStyle(.red)
                    }
                    Spacer()
                    if let url = segment.videoURL ?? segment.audioURL {
                        Button {
                            NSWorkspace.shared.open(url)
                        } label: {
                            Image(systemName: "play.fill")
                                .font(.system(size: 8))
                        }
                        .buttonStyle(.plain)
                        .frame(width: 20, height: 20)
                    }
                }
                .frame(minHeight: 22)
            }
        }
    }

    private var actionSection: some View {
        VStack(spacing: DS.Space.s6) {
            if let group = item.recordingGroup {
                if group.isManualGroup {
                    Button {
                        Task { await viewModel.ungroup(group) }
                    } label: {
                        Label("Ungroup", systemImage: "rectangle.3.group")
                            .frame(maxWidth: .infinity)
                    }
                }

                Button {
                    viewModel.selectedItemID = item.id
                    viewModel.isShowingMergeSheet = true
                } label: {
                    Label("Merge & Export…", systemImage: "square.stack.3d.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(group.segmentCount < 2 || group.state != .complete)
            }

            if item.mediaKind == .screenshot, let entry = item.screenshot {
                Button {
                    Task { await viewModel.openScreenshot(entry, using: captureViewModel) }
                } label: {
                    Label("Open in Editor", systemImage: "pencil.and.outline")
                        .frame(maxWidth: .infinity)
                }
            }

            Button {
                viewModel.selection = [item.id]
                viewModel.isSelecting = true
                viewModel.isShowingExportSheet = true
            } label: {
                Label("Export…", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }

            Button {
                viewModel.revealInFinder(item)
            } label: {
                Label("Show in Finder", systemImage: "folder")
                    .frame(maxWidth: .infinity)
            }

            Button(role: .destructive) {
                viewModel.selection = [item.id]
                viewModel.isSelecting = true
                viewModel.requestDeleteSelection()
            } label: {
                Label("Delete…", systemImage: "trash")
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.top, DS.Space.s2)
    }
}

// MARK: - Metadata labels

extension LibraryInspector {
    private func statusText(_ group: LibraryRecordingGroup) -> String {
        switch group.state {
        case .complete:
            return AppLocalization.string("Complete")
        case .partial(let missing):
            return AppLocalization.string("%@ segment(s) missing", String(missing))
        case .offline:
            return AppLocalization.string("Offline")
        }
    }

    private func typeLabelText(_ kind: LibraryMediaKind) -> String {
        switch kind {
        case .screenshot: return AppLocalization.string("Screenshot")
        case .audio: return AppLocalization.string("Audio")
        case .video: return AppLocalization.string("Video")
        }
    }
}

// MARK: - Preview

private struct LibraryInspectorPreview: View {
    let item: LibraryCore.LibraryItem
    @ObservedObject var viewModel: LibraryViewModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var image: NSImage?
    @State private var player: AVPlayer?
    @State private var audioPlayer: AVAudioPlayer?
    @State private var isPlaying = false

    var body: some View {
        ZStack {
            Color(nsColor: .controlBackgroundColor)

            if viewModel.evidence.itemID == item.id,
                viewModel.evidence.player != nil || viewModel.evidence.phase == .locating
            {
                // A search hit owns the surface while it is open: this is the
                // segment the passage lives in, not the first file of the group.
                LibraryEvidencePlayerView(evidence: viewModel.evidence)
                    .padding(viewModel.evidence.isAudio ? DS.Space.s12 : 0)
            } else {
                switch item.mediaKind {
                case .screenshot:
                    if let image {
                        GeometryReader { proxy in
                            Image(nsImage: image)
                                .resizable()
                                .scaledToFit()
                                .frame(width: proxy.size.width, height: proxy.size.height)
                                .overlay {
                                    if let highlight = matchingHighlight {
                                        LibraryEvidenceHighlightOverlay(
                                            rect: highlight.rect,
                                            imageSize: image.size,
                                            containerSize: proxy.size,
                                            reduceMotion: reduceMotion
                                        )
                                    }
                                }
                        }
                    } else {
                        placeholder(icon: "photo")
                    }
                case .video:
                    if let player {
                        VideoPlayer(player: player)
                    } else {
                        placeholder(icon: "play.rectangle")
                    }
                case .audio:
                    audioPreview
                }
            }
        }
        .overlay(alignment: .bottomLeading) {
            if let note = evidenceNote {
                Text(note)
                    .font(DS.Typography.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, DS.Space.s6)
                    .padding(.vertical, 3)
                    .background(.thinMaterial, in: Capsule())
                    .padding(DS.Space.s6)
            }
        }
        .task(id: item.id) {
            await load()
        }
        .onDisappear {
            player?.pause()
            audioPlayer?.stop()
        }
    }

    private var matchingHighlight: LibraryScreenshotHighlight? {
        guard let highlight = viewModel.evidence.highlight,
            highlight.itemID == item.id
        else { return nil }
        return highlight
    }

    /// One short line about the jump: where it landed, or why it could not.
    private var evidenceNote: String? {
        guard viewModel.evidence.itemID == item.id else { return nil }
        switch viewModel.evidence.phase {
        case .failed(let reason), .unsupported(let reason):
            return reason
        case .positioned where matchingHighlight != nil:
            return viewModel.evidence.locationText
        case .playing:
            return viewModel.evidence.locationText
        default:
            return nil
        }
    }

    private var audioPreview: some View {
        VStack(spacing: DS.Space.s8) {
            HStack(spacing: 3) {
                ForEach(Array((0..<32).enumerated()), id: \.offset) { index, _ in
                    Capsule()
                        .fill(Color.purple.opacity(0.65))
                        .frame(width: 3, height: CGFloat(12 + (index * 7) % 42))
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 70)

            Button {
                guard let audioPlayer else { return }
                if audioPlayer.isPlaying {
                    audioPlayer.pause()
                    isPlaying = false
                } else {
                    audioPlayer.play()
                    isPlaying = true
                }
            } label: {
                Label(isPlaying ? "Pause" : "Play", systemImage: isPlaying ? "pause.fill" : "play.fill")
            }
            .disabled(audioPlayer == nil)
        }
        .padding(DS.Space.s12)
    }

    private func placeholder(icon: String) -> some View {
        VStack(spacing: DS.Space.s6) {
            Image(systemName: icon)
                .font(.system(size: 28, weight: .light))
            Text("Preview unavailable")
                .font(DS.Typography.caption)
        }
        .foregroundStyle(.secondary)
    }

    private func load() async {
        #if DEBUG
            // The showcase renders demo entries that are not in the encrypted history store.
            if ProcessInfo.processInfo.environment["SNAPGLASS_SHOWCASE"] == "1",
                let cached = viewModel.thumbnails[item.id]
            {
                image = cached
                return
            }
        #endif
        switch item {
        case .screenshot(let entry):
            guard let history = HistoryActor.shared,
                let data = try? await history.imageData(for: entry.id)
            else { return }
            image = NSImage(data: data)
        case .recording(let group):
            let url = group.mediaURL
            if group.kind == .screen, let url {
                player = AVPlayer(url: url)
            } else if let url {
                audioPlayer = try? AVAudioPlayer(contentsOf: url)
                audioPlayer?.prepareToPlay()
            }
        }
    }
}
