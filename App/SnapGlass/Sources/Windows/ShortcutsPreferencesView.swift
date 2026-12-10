import KeyboardShortcuts
import SharedKit
import SwiftUI

struct ShortcutsPreferencesView: View {
    @State private var pinShortcut = PinSelectionShortcut.current
    @EnvironmentObject private var router: PreferencesRouter
    @State private var highlightedCard: String?
    @State private var lastHandledJumpID: UUID?
    @StateObject private var jumpScroll = PreferencesDeferredScroll()

    private enum Card {
        static let global = "Global Shortcuts"
        static let quickMenu = "Quick Menu"
        static let areaSelection = "During Area Selection"
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                PreferencesCardGrid {
                    globalShortcutsCard
                        .id(Card.global)
                        .preferencesSearchHighlight(highlightedCard == Card.global)

                    // The quick menu's own switches are the reason most people open
                    // this page, so the whole card stays on the first screen.
                    QuickMenuPreferencesCard()
                        .id(Card.quickMenu)
                        .preferencesSearchHighlight(highlightedCard == Card.quickMenu)

                    areaSelectionCard
                        .id(Card.areaSelection)
                        .preferencesSearchHighlight(highlightedCard == Card.areaSelection)
                }
            }
            .onAppear { applyJumpIfNeeded(proxy: proxy) }
            .onChange(of: router.jumpRequest) { _ in applyJumpIfNeeded(proxy: proxy) }
            .task(id: highlightedCard) {
                guard highlightedCard != nil else { return }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.2)) {
                    highlightedCard = nil
                }
            }
        }
    }

    private func applyJumpIfNeeded(proxy: ScrollViewProxy) {
        guard let request = router.jumpRequest,
            request.section == .shortcuts,
            request.id != lastHandledJumpID
        else { return }

        lastHandledJumpID = request.id
        highlightedCard = request.cardTitle
        jumpScroll.schedule {
            withAnimation(.easeInOut(duration: 0.25)) {
                proxy.scrollTo(request.cardTitle, anchor: .center)
            }
            router.jumpRequest = nil
        }
    }

    private var globalShortcutsCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "keyboard", title: "Global Shortcuts") {
                Button("Reset All") {
                    KeyboardShortcuts.reset(.captureArea)
                    KeyboardShortcuts.reset(.captureWindow)
                    KeyboardShortcuts.reset(.captureFullscreen)
                    KeyboardShortcuts.reset(.ocrFromClipboard)
                    KeyboardShortcuts.reset(.screenshotShelf)
                    KeyboardShortcuts.reset(.screenRecording)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            VStack(spacing: 0) {
                shortcutRow(
                    title: "Area Capture",
                    systemImage: "viewfinder",
                    name: .captureArea
                )
                Divider()

                shortcutRow(
                    title: "Window Capture",
                    systemImage: "macwindow",
                    name: .captureWindow
                )
                Divider()

                shortcutRow(
                    title: "Fullscreen Capture",
                    systemImage: "rectangle.inset.filled",
                    name: .captureFullscreen
                )
                Divider()

                shortcutRow(
                    title: "OCR from Clipboard",
                    systemImage: "text.viewfinder",
                    name: .ocrFromClipboard
                )
                Divider()

                shortcutRow(
                    title: "Toggle Screenshot Shelf",
                    systemImage: "rectangle.stack",
                    name: .screenshotShelf
                )
                Divider()

                shortcutRow(
                    title: "Start Screen Recording",
                    systemImage: "record.circle",
                    name: .screenRecording
                )
            }
        }
    }

    private var areaSelectionCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "viewfinder.circle", title: "During Area Selection") {
                Button("Reset") {
                    PinSelectionShortcut.resetToDefault()
                    pinShortcut = PinSelectionShortcut.current
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            HStack(spacing: 12) {
                Label {
                    Text("Pin Image")
                        .font(.body)
                        .foregroundStyle(.primary)
                } icon: {
                    Image(systemName: "pin")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.secondary)
                        .frame(width: 18)
                }
                .frame(width: 200, alignment: .leading)

                Spacer(minLength: 0)

                ShortcutRecorderView(
                    shortcut: pinShortcut,
                    onRecord: { shortcut in
                        PinSelectionShortcut.set(shortcut)
                        pinShortcut = shortcut
                    },
                    onClear: {
                        PinSelectionShortcut.clear()
                        pinShortcut = nil
                    }
                )
                .fixedSize()
            }
            .padding(.vertical, 6)

            PreferencesCardCaption(
                text: "Only applies while the area-selection overlay is active.")
        }
    }

    private func shortcutRow(
        title: String,
        systemImage: String,
        name: KeyboardShortcuts.Name
    ) -> some View {
        HStack(spacing: 12) {
            Label {
                Text(title)
                    .font(.body)
                    .foregroundStyle(.primary)
            } icon: {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.secondary)
                    .frame(width: 18)
            }
            .frame(width: 200, alignment: .leading)

            Spacer(minLength: 0)

            KeyboardShortcuts.Recorder(for: name)
                .fixedSize()
        }
        .padding(.vertical, 6)
    }
}
