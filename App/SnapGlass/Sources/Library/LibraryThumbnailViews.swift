import AppKit
import CaptureCore
import LibraryCore
import SwiftUI

// MARK: - Thumbnails and artwork

struct LibraryThumbnailView: View {
    let item: LibraryCore.LibraryItem
    @ObservedObject var viewModel: LibraryViewModel
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            // A screenshot is shown whole: cropping the cover hid the edges of
            // the capture the user is actually looking for. Letterboxing on the
            // card's own surface keeps the aspect ratio intact. Recordings keep
            // cover semantics, so their poster art still fills the tile.
            Color(nsColor: .controlBackgroundColor)

            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: item.mediaKind == .screenshot ? .fit : .fill)
            } else {
                LinearGradient(
                    colors: placeholderColors,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Image(systemName: placeholderIcon)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
        .task(id: item.id) {
            image = await viewModel.thumbnail(for: item)
        }
    }

    private var placeholderColors: [Color] {
        switch item.mediaKind {
        case .screenshot: [Color(nsColor: .windowBackgroundColor), Color(nsColor: .controlBackgroundColor)]
        case .audio: [Color.purple.opacity(0.75), Color.purple.opacity(0.35)]
        case .video: [Color.blue.opacity(0.8), Color.teal.opacity(0.45)]
        }
    }

    private var placeholderIcon: String {
        switch item.mediaKind {
        case .screenshot: "photo"
        case .audio: "waveform"
        case .video: "play.rectangle"
        }
    }
}

struct AudioArtwork: View {
    let group: LibraryRecordingGroup
    private let bars: [CGFloat] = [
        0.18, 0.32, 0.24, 0.48, 0.36, 0.62, 0.44, 0.72, 0.38, 0.56, 0.30, 0.66,
        0.42, 0.78, 0.34, 0.52, 0.26, 0.60, 0.40, 0.70, 0.30, 0.46, 0.22, 0.36,
    ]

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 2) {
                ForEach(Array(bars.enumerated()), id: \.offset) { _, value in
                    Capsule()
                        .fill(.white.opacity(0.78))
                        .frame(width: 2, height: max(3, geo.size.height * value * 0.7))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                LinearGradient(
                    colors: [Color.purple.opacity(0.85), Color.purple.opacity(0.38)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay(alignment: .bottomLeading) {
                HStack(spacing: 4) {
                    Image(systemName: group.layout == .separateTracks ? "rectangle.3.group" : "waveform")
                    Text(group.kind == .audio ? "Audio" : "Video")
                }
                .font(DS.Typography.caption)
                .foregroundStyle(.white.opacity(0.9))
                .padding(6)
            }
        }
    }
}
