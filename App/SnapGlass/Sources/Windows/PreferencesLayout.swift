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

/// A collapsed container for the controls most people never change.
///
/// Second-tier settings stay on the same page instead of moving behind a
/// separate navigation target, but they must not push the common settings off
/// the first screen. The section is a plain disclosure: the cards inside keep
/// their own flat Settings surfaces, so nothing is glass inside glass.
struct PreferencesAdvancedSection<Content: View>: View {
    let title: LocalizedStringKey
    let count: Int
    @State private var isExpanded = false
    @ViewBuilder var content: Content

    init(
        title: LocalizedStringKey = "Advanced",
        count: Int,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.count = count
        self.content = content()
    }

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            content
                .padding(.top, 4)
        } label: {
            HStack(spacing: 8) {
                Text(title)
                    .font(.subheadline.weight(.semibold))

                Spacer(minLength: 0)

                Text(verbatim: "\(count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.12), in: Capsule())
            }
            .padding(.horizontal, PreferencesSpacing.cardPadding)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .animation(.easeInOut(duration: 0.18), value: isExpanded)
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
