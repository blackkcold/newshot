import AppKit
import SwiftUI

/// Marks the Settings window so shared cards can drop nested glass there while
/// other windows that reuse them (for example the Recordings window) keep it.
private struct UsesFlatPreferencesSurfacesKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var usesFlatPreferencesSurfaces: Bool {
        get { self[UsesFlatPreferencesSurfacesKey.self] }
        set { self[UsesFlatPreferencesSurfacesKey.self] = newValue }
    }
}

enum PreferencesSpacing {
    static let cardGap: CGFloat = 16
    static let pagePadding: CGFloat = 20
    static let cardPadding: CGFloat = 14
    static let rowGap: CGFloat = 12
    static let cornerRadius: CGFloat = 14
    static let minCardWidth: CGFloat = 296

    // MARK: - Responsive window sizing
    static let minWindowWidth: CGFloat = 700
    static let minWindowHeight: CGFloat = 520
    static let idealWindowWidth: CGFloat = 940
    static let idealWindowHeight: CGFloat = 620
    static let minWindowCornerRadius: CGFloat = 14
    static let maxWindowCornerRadius: CGFloat = 30
    static let cornerRadiusReferenceWidth: CGFloat = 1400

    static func resolvedWindowCornerRadius(forWidth width: CGFloat) -> CGFloat {
        let clampedWidth = min(max(width, minWindowWidth), cornerRadiusReferenceWidth)
        let progress = (clampedWidth - minWindowWidth) / (cornerRadiusReferenceWidth - minWindowWidth)
        return minWindowCornerRadius + (maxWindowCornerRadius - minWindowCornerRadius) * progress
    }
}

struct PreferencesCardGrid<Content: View>: View {
    var spacing: CGFloat = PreferencesSpacing.cardGap
    @ViewBuilder var content: Content

    var body: some View {
        LazyVGrid(
            columns: [
                GridItem(
                    .adaptive(minimum: PreferencesSpacing.minCardWidth, maximum: .infinity),
                    spacing: spacing
                )
            ],
            alignment: .leading,
            spacing: spacing
        ) {
            content
        }
        .padding(PreferencesSpacing.pagePadding)
    }
}

struct PreferencesCard<Content: View>: View {
    var cornerRadius: CGFloat = PreferencesSpacing.cornerRadius
    @Environment(\.usesFlatPreferencesSurfaces) private var usesFlatPreferencesSurfaces
    @ViewBuilder var content: Content

    var body: some View {
        if usesFlatPreferencesSurfaces {
            cardContent
                .flatPreferencesSurface(cornerRadius: cornerRadius)
        } else {
            cardContent
                .glassSurface(in: .concentric(minimumRadius: cornerRadius))
        }
    }

    private var cardContent: some View {
        VStack(alignment: .leading, spacing: PreferencesSpacing.rowGap) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(PreferencesSpacing.cardPadding)
    }
}

struct PreferencesCardHeader<Accessory: View>: View {
    @Environment(\.usesFlatPreferencesSurfaces) private var usesFlatPreferencesSurfaces

    let systemImage: String
    let title: LocalizedStringKey
    @ViewBuilder var accessory: Accessory

    init(systemImage: String, title: LocalizedStringKey, @ViewBuilder accessory: () -> Accessory) {
        self.systemImage = systemImage
        self.title = title
        self.accessory = accessory()
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .foregroundStyle(usesFlatPreferencesSurfaces ? Color.secondary : Color.accentColor)
            Text(title)
                .font(.headline)
            Spacer(minLength: 0)
            accessory
        }
    }
}

extension PreferencesCardHeader where Accessory == EmptyView {
    init(systemImage: String, title: LocalizedStringKey) {
        self.init(systemImage: systemImage, title: title) { EmptyView() }
    }
}

/// Remembers which advanced groups are open, so leaving a page and coming back
/// (or a search jump expanding a group) finds the same groups open.
///
/// The key is `section|title`, which survives a page being rebuilt on every
/// navigation and keeps two groups with the same title on different pages apart.
@MainActor
final class PreferencesExpansionState: ObservableObject {
    /// One store for the whole Settings window.
    static let shared = PreferencesExpansionState()

    @Published private var expandedKeys: Set<String> = []

    /// The stable key for one advanced group. The title is the English base
    /// string the page already passes to `PreferencesAdvancedSection`.
    nonisolated static func key(section: PreferencesSection, title: String) -> String {
        "\(section.rawValue)|\(title)"
    }

    func isExpanded(_ key: String) -> Bool {
        expandedKeys.contains(key)
    }

    func setExpanded(_ isExpanded: Bool, for key: String) {
        if isExpanded {
            expandedKeys.insert(key)
        } else {
            expandedKeys.remove(key)
        }
    }

    func binding(for key: String) -> Binding<Bool> {
        Binding(
            get: { self.isExpanded(key) },
            set: { self.setExpanded($0, for: key) }
        )
    }
}

/// A collapsed container for the controls most people never change.
///
/// Second-tier settings stay on the same page instead of moving behind a
/// separate navigation target, but they must not push the common settings off
/// the first screen. The label row is a card-shaped button so it lines up with
/// the cards below instead of being indented like a `DisclosureGroup`.
struct PreferencesAdvancedSection<Content: View>: View {
    let title: LocalizedStringKey
    @Binding var isExpanded: Bool
    @ViewBuilder var content: Content

    init(
        title: LocalizedStringKey = "Advanced",
        isExpanded: Binding<Bool>,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self._isExpanded = isExpanded
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: PreferencesSpacing.cardGap) {
            label

            if isExpanded {
                content
            }
        }
        .animation(.easeInOut(duration: 0.18), value: isExpanded)
    }

    private var label: some View {
        Button {
            isExpanded.toggle()
        } label: {
            HStack(spacing: 8) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
            }
            .padding(.horizontal, PreferencesSpacing.cardPadding)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .flatPreferencesSurface()
        .accessibilityLabel(Text(title))
        .accessibilityAddTraits(isExpanded ? .isSelected : [])
    }
}

/// A temporary outline around the card a search result jumped to.
///
/// It sits outside the card's own surface, so it never fights the flat
/// Settings fill and disappears without moving anything.
private struct PreferencesSearchHighlight: ViewModifier {
    let isHighlighted: Bool

    func body(content: Content) -> some View {
        content
            .overlay {
                RoundedRectangle(
                    cornerRadius: PreferencesSpacing.cornerRadius + 3,
                    style: .continuous
                )
                .strokeBorder(DS.Semantic.orbitAccent, lineWidth: 2)
                .opacity(isHighlighted ? 1 : 0)
                .allowsHitTesting(false)
            }
            .animation(.easeInOut(duration: 0.2), value: isHighlighted)
    }
}

extension View {
    /// Outlines a settings card for a moment after a search jump lands on it.
    func preferencesSearchHighlight(_ isHighlighted: Bool) -> some View {
        modifier(PreferencesSearchHighlight(isHighlighted: isHighlighted))
    }
}

/// Runs one scroll action after SwiftUI has laid out newly expanded content.
///
/// `ScrollViewProxy` is deliberately not `Sendable`, so it cannot be captured by
/// an async task or a dispatch closure. Parking the action in this main-actor
/// box keeps the proxy inside the main actor and lets the page wait one beat
/// without a `Task` that the compiler must reject.
@MainActor
final class PreferencesDeferredScroll: ObservableObject {
    private var pendingAction: (() -> Void)?
    private var generation = 0

    /// Replaces any pending action; a newer jump must win over an older one.
    func schedule(after seconds: Double = 0.2, _ action: @escaping () -> Void) {
        generation &+= 1
        let token = generation
        pendingAction = action

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard token == self.generation, let action = self.pendingAction else { return }
            self.pendingAction = nil
            action()
        }
    }
}

/// Holds a control still while the card around it changes height.
///
/// The rows under a picker can add or remove a whole block of the card, so the document changes
/// height while the user is looking at that picker. The scroll view keeps its offset and lets the
/// clip view clamp it, which drags the control down once the page is scrolled to its end; a
/// multi-pass height update can also leave the offset short of the real end. Reading the control's
/// window position before the change and restoring the offset that reproduces it afterwards is the
/// only way to keep it in place without reserving empty space for the rows that were removed.
///
/// The anchor is inert by design: it never takes a hit test, it is only armed by a change of
/// `token`, and a live scroll disarms it, so a click or a scroll always reaches the control and the
/// user's own offset always wins.
struct PreferencesScrollAnchor: NSViewRepresentable {
    /// The value whose change resizes the card; the anchor acts only when it changes.
    var token: String

    func makeNSView(context: Context) -> AnchorView { AnchorView() }

    func updateNSView(_ view: AnchorView, context: Context) {
        view.apply(token: token)
    }

    final class AnchorView: NSView {
        private var token: String?
        private var armed = false
        private var baselineY: CGFloat = 0
        private var baselineDocumentHeight: CGFloat = 0
        private var armingGeneration = 0
        private weak var observedDocument: NSView?
        private weak var observedScrollView: NSScrollView?

        private var windowY: CGFloat { convert(bounds, to: nil).minY }
        private var documentHeight: CGFloat {
            enclosingScrollView?.documentView?.frame.height ?? 0
        }

        /// The anchor only measures: a click must reach the picker it sits behind.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        deinit {
            removeObservations()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observeScrollView()
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            // A page switch removes the view; drop the observers and any pending restore with it.
            guard newWindow == nil else { return }
            disarm()
            removeObservations()
        }

        override func layout() {
            super.layout()
            observeScrollView()
        }

        /// The first token only establishes a baseline: the page must not scroll on open.
        func apply(token newToken: String) {
            observeScrollView()
            guard let previous = token else {
                token = newToken
                return
            }
            guard newToken != previous else { return }
            token = newToken
            guard window != nil, bounds.height > 0 else { return }

            armed = true
            baselineY = windowY
            baselineDocumentHeight = documentHeight
            // A document resize that never comes must not leave the anchor armed for a later one.
            armingGeneration &+= 1
            let generation = armingGeneration
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard let self, generation == self.armingGeneration else { return }
                self.armed = false
            }
        }

        /// Ends the current arming and invalidates every task that was working for it.
        private func disarm() {
            armed = false
            armingGeneration &+= 1
        }

        /// The scroll view may not resolve until the picker has been laid out once.
        private func observeScrollView() {
            guard let scrollView = enclosingScrollView else { return }
            if scrollView !== observedScrollView {
                removeScrollObservations()
                observedScrollView = scrollView
                NotificationCenter.default.addObserver(
                    self,
                    selector: #selector(userStartedScrolling),
                    name: NSScrollView.willStartLiveScrollNotification,
                    object: scrollView
                )
                NotificationCenter.default.addObserver(
                    self,
                    selector: #selector(userFinishedScrolling),
                    name: NSScrollView.didEndLiveScrollNotification,
                    object: scrollView
                )
            }
            observeDocument(in: scrollView)
        }

        private func observeDocument(in scrollView: NSScrollView) {
            guard let document = scrollView.documentView else { return }
            guard document !== observedDocument else { return }
            if let previous = observedDocument {
                NotificationCenter.default.removeObserver(
                    self,
                    name: NSView.frameDidChangeNotification,
                    object: previous
                )
            }
            observedDocument = document
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(documentResized),
                name: NSView.frameDidChangeNotification,
                object: document
            )
        }

        private func removeScrollObservations() {
            guard let scrollView = observedScrollView else { return }
            NotificationCenter.default.removeObserver(
                self,
                name: NSScrollView.willStartLiveScrollNotification,
                object: scrollView
            )
            NotificationCenter.default.removeObserver(
                self,
                name: NSScrollView.didEndLiveScrollNotification,
                object: scrollView
            )
            observedScrollView = nil
        }

        private func removeObservations() {
            removeScrollObservations()
            if let document = observedDocument {
                NotificationCenter.default.removeObserver(
                    self,
                    name: NSView.frameDidChangeNotification,
                    object: document
                )
                observedDocument = nil
            }
        }

        /// A live scroll means the user owns the offset now; the anchor must not pull it back.
        @objc private func userStartedScrolling() {
            disarm()
        }

        /// Momentum can outlast the drag; the offset the user stopped on stays untouched.
        @objc private func userFinishedScrolling() {
            disarm()
        }

        @objc private func documentResized() {
            guard armed else { return }
            guard abs(documentHeight - baselineDocumentHeight) > 0.5 else { return }
            // The new height settles over more than one pass; restore after this one. A second
            // change before then re-arms with a newer generation, and this restore must not use it.
            let generation = armingGeneration
            Task { @MainActor [weak self] in
                guard let self, self.armed, generation == self.armingGeneration else { return }
                self.restorePosition(generation: generation)
            }
        }

        private func restorePosition(generation: Int) {
            guard armed, generation == armingGeneration, let scrollView = enclosingScrollView else {
                return
            }
            armed = false
            armingGeneration &+= 1

            // Two rounds cover a layout that settles over more than one pass; after that the
            // offset stays where it is rather than chasing a moving document.
            for _ in 0..<2 {
                let drift = windowY - baselineY
                guard abs(drift) > 0.5 else { return }
                let maxY = max(
                    0,
                    (scrollView.documentView?.frame.height ?? 0)
                        - scrollView.contentView.bounds.height
                )
                var origin = scrollView.contentView.bounds.origin
                origin.y = min(max(0, origin.y - drift), maxY)
                guard abs(origin.y - scrollView.contentView.bounds.origin.y) > 0.01 else { return }
                scrollView.contentView.scroll(to: origin)
                scrollView.reflectScrolledClipView(scrollView.contentView)
            }
        }
    }
}

struct PreferencesCardCaption: View {
    let text: LocalizedStringKey

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension View {
    /// Opaque system surface used by the Settings window. It is not glass, so it
    /// needs no transparency fallback: the fill and boundary hold under Reduce
    /// Transparency, Increase Contrast, light, and dark appearance.
    func flatPreferencesSurface(
        cornerRadius: CGFloat = PreferencesSpacing.cornerRadius
    ) -> some View {
        background(
            Color(nsColor: .controlBackgroundColor),
            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
        }
    }
}
