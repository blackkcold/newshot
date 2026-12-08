#if DEBUG
    import AppKit
    import HistoryCore
    import SwiftUI

    extension ShowcaseImageExporter {
        /// Demo entry for the library showcase.
        private struct LibrarySeed {
            let app: String
            let title: String
            let mode: String
            let minutesAgo: Double
            let favourite: Bool
            let text: String
        }

        /// Renders the unified library with demo entries in the app's real views.
        static func libraryImage() -> NSImage? {
            let model = LibraryViewModel()
            model.isLoading = false
            model.isRefreshing = false
            model.section = .all
            model.viewMode = .list
            model.isInspectorPresented = true

            let entries = seedLibrary(model)
            model.screenshots = entries
            if let first = entries.first {
                model.selectedItemID = "shot:\(first.id.uuidString)"
            }

            let capture = CaptureViewModel()
            let size = CGSize(width: 1440, height: 900)
            let content = HStack(alignment: .top, spacing: DS.Space.s10) {
                LibrarySidebar(viewModel: model)
                VStack(spacing: 0) {
                    LibraryHeader(viewModel: model, isWide: true, openInspector: {})
                    Divider().opacity(0.55)
                    LibraryContent(
                        viewModel: model,
                        captureViewModel: capture,
                        isInspectorSheetPresented: false
                    )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if model.isInspectorPresented, let item = model.selectedItem {
                    LibraryInspector(viewModel: model, item: item, captureViewModel: capture)
                        .frame(width: 300)
                }
            }
            .padding(DS.Space.s12)
            .frame(width: size.width, height: size.height)
            .background(Rectangle().fill(.ultraThinMaterial))

            return hostedImage(
                content,
                size: size,
                background: NSColor.windowBackgroundColor,
                settle: 0.8
            )
        }

        /// Seeds the showcase library and returns the demo entries in display order.
        private static func seedLibrary(_ model: LibraryViewModel) -> [HistoryEntry] {
            let now = Date()
            var entries: [HistoryEntry] = []
            for (index, seed) in librarySeeds.enumerated() {
                guard let thumbnail = demoThumbnail(index: index) else { continue }
                let fileURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("snapglass-showcase-library-\(index).png")
                if let data = pngData(from: thumbnail) {
                    try? data.write(to: fileURL, options: .atomic)
                }
                let entry = HistoryEntry(
                    timestamp: now.addingTimeInterval(-seed.minutesAgo * 60),
                    textContent: seed.text,
                    ocrConfidence: seed.text.isEmpty ? 0 : 0.96,
                    captureMode: seed.mode,
                    sourceAppName: seed.app,
                    sourceWindowTitle: seed.title,
                    imagePath: fileURL,
                    thumbnailPath: fileURL,
                    isFavourite: seed.favourite,
                    isProtected: seed.favourite
                )
                entries.append(entry)
                model.thumbnails["shot:\(entry.id.uuidString)"] = nsImage(from: thumbnail)
            }
            return entries
        }

        /// Demo entries shown in the library screenshot.
        private static var librarySeeds: [LibrarySeed] {
            [
                LibrarySeed(
                    app: "Safari",
                    title: "NewShot — macOS 截图、滚动截图、OCR 与录屏",
                    mode: "window",
                    minutesAgo: 18,
                    favourite: true,
                    text: "NewShot — macOS 截图、滚动截图、OCR 与录屏"
                ),
                LibrarySeed(
                    app: "Xcode",
                    title: "CapturePipeline.swift",
                    mode: "area",
                    minutesAgo: 96,
                    favourite: false,
                    text: ""
                ),
                LibrarySeed(
                    app: "Finder",
                    title: "release",
                    mode: "window",
                    minutesAgo: 245,
                    favourite: false,
                    text: ""
                ),
                LibrarySeed(
                    app: "Figma",
                    title: "官网首页",
                    mode: "area",
                    minutesAgo: 1_560,
                    favourite: false,
                    text: ""
                ),
            ]
        }
    }

#endif
