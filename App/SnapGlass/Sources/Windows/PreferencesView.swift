import ServiceManagement
import SharedKit
import SwiftUI

struct PreferencesView: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @EnvironmentObject private var router: PreferencesRouter
    @AppStorage(PreferenceKeys.developerMode)
    private var developerMode = PreferenceDefaults.developerMode
    @State private var isSidebarCollapsed = false
    @State private var windowWidth = PreferencesSpacing.idealWindowWidth
    @State private var searchText = ""
    @FocusState private var isSearchFocused: Bool
    /// Set when ⌘F expands a collapsed sidebar. The field does not exist at that
    /// moment, so the focus request is honoured when it appears instead.
    @State private var wantsSearchFocus = false
    @State private var highlightedEntry: PreferencesSearchEntry?
    /// Bumped on every jump so picking the same result twice restarts the
    /// two-second banner instead of inheriting the first countdown.
    @State private var highlightToken = UUID()

    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The Developer page exists only while Developer Mode is on, so the ordinary
    /// sidebar keeps its eight entries.
    private var visibleSections: [PreferencesSection] {
        PreferencesSection.allCases.filter { $0 != .developer || developerMode }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            sidebar

            content
        }
        .frame(
            minWidth: PreferencesSpacing.minWindowWidth,
            idealWidth: PreferencesSpacing.idealWindowWidth,
            maxWidth: .infinity,
            minHeight: PreferencesSpacing.minWindowHeight,
            idealHeight: PreferencesSpacing.idealWindowHeight,
            maxHeight: .infinity
        )
        .padding(12)
        .background { windowBackground }
        .background { windowSizeReader }
        .background { searchShortcut }
        .environment(\.usesFlatPreferencesSurfaces, true)
        // One accent for the whole window: system controls (toggles, sliders,
        // pickers) previously followed the system accent while selection used
        // Orbit, so the same page could show two different accent colours.
        .tint(DS.Semantic.orbitAccent)
        .containerShape(
            RoundedRectangle(
                cornerRadius: PreferencesSpacing.resolvedWindowCornerRadius(forWidth: windowWidth)
            )
        )
    }

    /// The window keeps a single material layer. With Reduce Transparency the
    /// material is replaced by an opaque system colour instead of a faint tint.
    @ViewBuilder
    private var windowBackground: some View {
        if reduceTransparency {
            Color(nsColor: .windowBackgroundColor)
        } else {
            Rectangle().fill(.ultraThinMaterial)
        }
    }

    private var windowSizeReader: some View {
        GeometryReader { geo in
            Color.clear
                .onChange(of: geo.size.width) { newWidth in
                    let snapped = newWidth.rounded()
                    if abs(snapped - windowWidth) > 4 {
                        windowWidth = snapped
                    }
                }
        }
        .allowsHitTesting(false)
    }

    /// ⌘F focuses the settings search. The button is invisible: macOS needs a
    /// real control to own the key equivalent, and a menu command would have to
    /// live in the app-level menu bar for only one window.
    private var searchShortcut: some View {
        Button(action: focusSearch) {
            Text(verbatim: "")
                .frame(width: 1, height: 1)
        }
        .buttonStyle(.plain)
        .keyboardShortcut("f", modifiers: .command)
        .opacity(0)
        .allowsHitTesting(false)
        .focusable(false)
        .accessibilityHidden(true)
    }

    private func focusSearch() {
        guard isSidebarCollapsed else {
            isSearchFocused = true
            return
        }
        wantsSearchFocus = true
        withAnimation(.easeInOut(duration: 0.2)) {
            isSidebarCollapsed = false
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            PreferencesSidebarHeader(collapsed: isSidebarCollapsed) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isSidebarCollapsed.toggle()
                }
                // The field disappears with the sidebar, so a leftover query
                // would filter the list with no visible reason.
                if isSidebarCollapsed {
                    searchText = ""
                    highlightedEntry = nil
                }
            }

            Divider()

            if !isSidebarCollapsed {
                searchField
                Divider()
            }

            ScrollView {
                if isSearching {
                    searchResults
                } else {
                    sectionList
                }
            }
        }
        .frame(width: isSidebarCollapsed ? 56 : 212)
        .frame(maxHeight: .infinity)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(Color(nsColor: .separatorColor))
                .frame(width: 1)
                .allowsHitTesting(false)
        }
        .animation(.easeInOut(duration: 0.2), value: isSidebarCollapsed)
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            TextField("Search settings", text: $searchText)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
                .focused($isSearchFocused)
                .onAppear {
                    guard wantsSearchFocus else { return }
                    wantsSearchFocus = false
                    isSearchFocused = true
                }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private var sectionList: some View {
        VStack(spacing: 6) {
            ForEach(visibleSections) { section in
                PreferencesSidebarRow(
                    section: section,
                    isSelected: section == router.selectedSection,
                    collapsed: isSidebarCollapsed
                ) {
                    highlightedEntry = nil
                    router.jumpRequest = nil
                    router.selectedSection = section
                }
            }
        }
        .padding(6)
    }

    /// Replaces the section list while a query is present, so the results and
    /// the pages never compete for the same narrow column.
    private var searchResults: some View {
        let results = PreferencesSearch.results(for: searchText)

        return VStack(spacing: 4) {
            if results.isEmpty {
                Text("No settings found")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
            } else {
                ForEach(results) { entry in
                    PreferencesSearchResultRow(entry: entry) {
                        jump(to: entry)
                    }
                }
            }
        }
        .padding(6)
    }

    /// Selects the result's page and asks it to reveal the matched card: the
    /// page expands the advanced group it lives in, scrolls to it, and outlines
    /// it for a moment. The banner only names it while it is highlighted.
    private func jump(to entry: PreferencesSearchEntry) {
        searchText = ""
        isSearchFocused = false
        highlightToken = UUID()
        withAnimation(.easeInOut(duration: 0.2)) {
            highlightedEntry = entry
        }
        router.jump(to: entry.section, cardTitle: entry.cardTitle)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            PreferencesPageHeader(section: router.selectedSection)

            Divider()

            PreferencesGuideChecklist { section in
                highlightedEntry = nil
                router.jumpRequest = nil
                router.selectedSection = section
            }

            if let highlightedEntry {
                searchMatchBanner(for: highlightedEntry)
            }

            Group {
                switch router.selectedSection {
                case .general: GeneralPreferencesView()
                case .capture: CapturePreferencesView()
                case .shelf: ShelfPreferencesView()
                case .recording: RecordingPreferencesPage()
                case .ocr: OCRPreferencesView()
                case .shortcuts: ShortcutsPreferencesView()
                case .history: HistoryPreferencesView()
                case .developer: DeveloperPreferencesPage()
                case .aboutAndUpdates: AboutAndUpdatesPreferencesPage()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// A quiet strip that names the matched card and fades out on its own. It is
    /// a hint, not a state: nothing else in the window depends on it.
    private func searchMatchBanner(for entry: PreferencesSearchEntry) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .accessibilityHidden(true)

            Text("Showing: \(Text(LocalizedStringKey(entry.cardTitle)))")
                .lineLimit(1)

            Spacer(minLength: 0)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 24)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.08))
        .transition(.opacity)
        .task(id: highlightToken) {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                highlightedEntry = nil
            }
        }
    }
}

private struct PreferencesSearchResultRow: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    let entry: PreferencesSearchEntry
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 1) {
                Text(LocalizedStringKey(entry.title))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                HStack(spacing: 4) {
                    Text(LocalizedStringKey(entry.cardTitle))
                    Text(verbatim: "·")
                    Text(entry.section.title)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
            .background(
                reduceTransparency ? Color.clear : Color.secondary.opacity(0.06),
                in: RoundedRectangle(cornerRadius: DS.Corner.c8, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(LocalizedStringKey(entry.title)))
        .accessibilityHint(Text(LocalizedStringKey(entry.cardTitle)))
    }
}

private struct PreferencesSidebarRow: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    let section: PreferencesSection
    let isSelected: Bool
    let collapsed: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: section.systemImage)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isSelected ? DS.Semantic.orbitAccent : Color.secondary)
                    .frame(width: 26, height: 26)
                    .accessibilityHidden(true)

                if !collapsed {
                    Text(section.title)
                        .lineLimit(1)
                        .font(.body.weight(isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? Color.primary : Color.secondary)

                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, alignment: collapsed ? .center : .leading)
            .padding(.horizontal, collapsed ? 0 : 8)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .background(
                selectionBackground,
                in: RoundedRectangle(cornerRadius: DS.Corner.c8, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(section.title))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Selection is carried by a quiet fill plus weight and icon colour, never by
    /// transparency alone. Reduce Transparency uses a real system selection fill.
    private var selectionBackground: Color {
        guard isSelected else { return .clear }
        if reduceTransparency {
            return Color(nsColor: .unemphasizedSelectedContentBackgroundColor)
        }
        return DS.Semantic.orbitAccent.opacity(0.14)
    }
}

struct GeneralPreferencesView: View {
    @AppStorage(PreferenceKeys.launchAtLogin)
    private var launchAtLogin = PreferenceDefaults.launchAtLogin
    @State private var launchError: String?
    @AppStorage(PreferenceKeys.appLanguage)
    private var appLanguage = PreferenceDefaults.appLanguage
    @AppStorage(PreferenceKeys.dockIconMode)
    private var dockIconMode = PreferenceDefaults.dockIconMode
    @AppStorage(PreferenceKeys.appearanceMode)
    private var appearanceMode = PreferenceDefaults.appearanceMode
    @EnvironmentObject private var router: PreferencesRouter
    @State private var highlightedCard: String?
    @State private var lastHandledJumpID: UUID?
    @StateObject private var jumpScroll = PreferencesDeferredScroll()

    private enum Card {
        static let theme = "Theme"
        static let language = "Language"
        static let startup = "Startup"
        static let dock = "Dock"
        static let developer = "Developer"
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                PreferencesCardGrid {
                    themeCard
                        .id(Card.theme)
                        .preferencesSearchHighlight(highlightedCard == Card.theme)

                    languageCard
                        .id(Card.language)
                        .preferencesSearchHighlight(highlightedCard == Card.language)

                    startupCard
                        .id(Card.startup)
                        .preferencesSearchHighlight(highlightedCard == Card.startup)

                    dockCard
                        .id(Card.dock)
                        .preferencesSearchHighlight(highlightedCard == Card.dock)

                    // Only a switch: the Developer page itself carries the controls.
                    DeveloperEntryCard()
                        .id(Card.developer)
                        .preferencesSearchHighlight(highlightedCard == Card.developer)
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
        .task {
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    private func applyJumpIfNeeded(proxy: ScrollViewProxy) {
        guard let request = router.jumpRequest,
            request.section == .general,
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

    /// The theme picker used to be its own sidebar page; it is a single visible
    /// choice, so it belongs at the top of General instead.
    private var themeCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "paintpalette", title: "Theme")

            ThemePreviewCard(selection: appearanceSelection)

            PreferencesCardCaption(text: "Changes apply immediately to every NewShot window.")
        }
    }

    /// The stored raw value stays the source of truth; the thumbnails only speak
    /// in `AppearanceMode`, so an unknown or empty value falls back to System.
    private var appearanceSelection: Binding<AppearanceMode> {
        Binding(
            get: { AppearanceMode(rawValue: appearanceMode) ?? .system },
            set: { appearanceMode = $0.rawValue }
        )
    }

    private var languageCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "globe", title: "Language")

            Picker("App language", selection: $appLanguage) {
                Text("System Default").tag(AppLanguage.system.rawValue)
                Text("English").tag(AppLanguage.english.rawValue)
                Text("Simplified Chinese").tag(AppLanguage.simplifiedChinese.rawValue)
                Text("Japanese").tag(AppLanguage.japanese.rawValue)
                Text("Korean").tag(AppLanguage.korean.rawValue)
            }
            .pickerStyle(.menu)

            PreferencesCardCaption(text: "Language changes apply immediately to open NewShot windows.")
        }
    }

    private var startupCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "play.circle", title: "Startup")

            Toggle("Launch at login", isOn: launchAtLoginBinding)

            if let launchError {
                Text(launchError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private var dockCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "dock.rectangle", title: "Dock")

            Picker("Show the Dock icon", selection: dockIconModeBinding) {
                Text("While windows are open").tag(DockIconMode.whileWindowsOpen.rawValue)
                Text("Always").tag(DockIconMode.always.rawValue)
                Text("Never").tag(DockIconMode.never.rawValue)
            }
            .pickerStyle(.menu)

            // Quote-free key on purpose: a catalog key containing a double quote
            // broke the whole table's parse once, which silently sent every language
            // back to English.
            PreferencesCardCaption(
                text: "NewShot lives in the menu bar. The Dock icon can follow the windows, stay, or never appear."
            )
        }
    }

    /// Applies the Dock choice immediately instead of on the next launch.
    ///
    /// The coordinator is the only object allowed to touch the activation policy, and
    /// it reads the mode through its provider, so writing the value and asking it to
    /// re-decide is the whole update — no second code path, no restart prompt.
    private var dockIconModeBinding: Binding<String> {
        Binding(
            get: { dockIconMode },
            set: { newValue in
                dockIconMode = newValue
                WindowPresentationCoordinator.shared.refreshDockIconPolicy()
            }
        )
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { launchAtLogin },
            set: { enabled in
                launchAtLogin = enabled
                launchError = nil
                Task { await updateLaunchAtLogin(enabled: enabled) }
            }
        )
    }

    private func updateLaunchAtLogin(enabled: Bool) async {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try await SMAppService.mainApp.unregister()
            }
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
            launchError = error.localizedDescription
        }
    }
}

struct OCRPreferencesView: View {
    @AppStorage(PreferenceKeys.ocrLanguagePriority)
    private var languagePriority = PreferenceDefaults.ocrLanguagePriority
    @State private var enabledLanguages = PreferenceDefaults.ocrEnabledLanguages
    @AppStorage(PreferenceKeys.ocrConfidenceThreshold)
    private var confidenceThreshold = PreferenceDefaults.ocrConfidenceThreshold
    @AppStorage(PreferenceKeys.ocrEngine)
    private var engine = PreferenceDefaults.ocrEngine
    @State private var showsLanguageDetails = false
    @EnvironmentObject private var router: PreferencesRouter
    @State private var highlightedCard: String?
    @State private var lastHandledJumpID: UUID?
    @StateObject private var jumpScroll = PreferencesDeferredScroll()

    private enum Card {
        static let recognition = "Recognition"
        static let quality = "Quality"
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                PreferencesCardGrid {
                    recognitionCard
                        .id(Card.recognition)
                        .preferencesSearchHighlight(highlightedCard == Card.recognition)

                    qualityCard
                        .id(Card.quality)
                        .preferencesSearchHighlight(highlightedCard == Card.quality)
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
        .onAppear {
            enabledLanguages = OCRLanguagePreferences.enabledLanguages()
        }
    }

    private func applyJumpIfNeeded(proxy: ScrollViewProxy) {
        guard let request = router.jumpRequest,
            request.section == .ocr,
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

    private var recognitionCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "text.viewfinder", title: "Recognition")

            Picker("OCR Engine:", selection: $engine) {
                Text("Apple Vision").tag("vision")
                Text("Tesseract (Vision fallback)").tag("tesseract")
            }
            .pickerStyle(.menu)

            Picker("Language Priority:", selection: $languagePriority) {
                Text("Automatic").tag("auto")
                Text("English First").tag("en")
                Text("Chinese First").tag("zh")
                Text("Japanese First").tag("ja")
                Text("Korean First").tag("ko")
            }
            .pickerStyle(.menu)

            Divider()

            DisclosureGroup(isExpanded: $showsLanguageDetails) {
                VStack(alignment: .leading, spacing: PreferencesSpacing.rowGap) {
                    ForEach(OCRLanguageOption.allCases) { option in
                        Toggle(option.displayName, isOn: enabledBinding(for: option.code))
                    }
                }
                .padding(.top, 4)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text("Enabled Languages")
                            .font(.subheadline.weight(.semibold))

                        Spacer(minLength: 0)

                        Text(
                            verbatim:
                                "\(enabledLanguages.count)/\(OCRLanguageOption.allCases.count)"
                        )
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    }

                    enabledLanguageSummary
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            PreferencesCardCaption(
                text: LocalizedStringKey(
                    "Disable languages you rarely use to prevent visually similar characters "
                        + "(such as Japanese kanji and Chinese hanzi) from being misrecognized."
                ))
        }
    }

    /// Names the languages that are actually on, so collapsing the switches never
    /// hides the current selection; VoiceOver reads the same names from the label.
    private var enabledLanguageSummary: Text {
        let enabled = OCRLanguageOption.allCases.filter { enabledLanguages.contains($0.code) }
        guard !enabled.isEmpty else { return Text("None") }

        return enabled.enumerated().reduce(Text("")) { summary, item in
            summary
                + (item.offset == 0 ? Text("") : Text(", "))
                + Text(item.element.displayName)
        }
    }

    private func enabledBinding(for code: String) -> Binding<Bool> {
        Binding(
            get: { enabledLanguages.contains(code) },
            set: { isOn in
                if isOn {
                    if !enabledLanguages.contains(code) {
                        enabledLanguages.append(code)
                    }
                } else {
                    enabledLanguages.removeAll { $0 == code }
                }
                OCRLanguagePreferences.setEnabledLanguages(enabledLanguages)
            }
        )
    }

    private var qualityCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "gauge.with.dots.needle.67percent", title: "Quality")

            VStack(alignment: .leading) {
                LabeledContent("Confidence threshold") {
                    Text(confidenceThreshold, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                }
                Slider(value: $confidenceThreshold, in: 0...1, step: 0.05)
            }
        }
    }
}
