import SharedKit
import SwiftUI

/// Three window thumbnails that choose the app's appearance.
///
/// A window with a title bar, a sidebar, and a few content blocks says "this is
/// what light looks like" faster than a sentence about macOS appearances, so the
/// thumbnails carry the choice and the labels stay to one word each.
struct ThemePreviewCard: View {
    @Binding var selection: AppearanceMode

    private let columns = [
        GridItem(.adaptive(minimum: 140, maximum: 160), spacing: 12, alignment: .top)
    ]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
            ForEach(AppearanceMode.allCases) { mode in
                ThemeOptionButton(mode: mode, isSelected: selection == mode) {
                    selection = mode
                }
            }
        }
    }
}

private struct ThemeOptionButton: View {
    let mode: AppearanceMode
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                ThemeWindowThumbnail(mode: mode)
                    .frame(height: 92)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(
                                isSelected ? DS.Semantic.orbitAccent : Color(nsColor: .separatorColor),
                                lineWidth: isSelected ? 2 : 1
                            )
                    }
                    .overlay(alignment: .topTrailing) {
                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(Color.white, DS.Semantic.orbitAccent)
                                .padding(6)
                        }
                    }

                Text(mode.title)
                    .font(.caption.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? DS.Semantic.orbitAccent : Color.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(mode.title))
        .accessibilityValue(isSelected ? Text("Selected") : Text(""))
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

/// A miniature app window. `system` splits it diagonally — light on the leading
/// half, dark on the trailing half — which is what "follow the system" means at
/// a glance.
private struct ThemeWindowThumbnail: View {
    let mode: AppearanceMode

    var body: some View {
        ZStack {
            switch mode {
            case .system:
                ThemeWindowChrome(palette: .light)

                ThemeWindowChrome(palette: .dark)
                    .mask {
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    stops: [
                                        .init(color: .clear, location: 0.48),
                                        .init(color: .black, location: 0.52),
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    }
            case .light:
                ThemeWindowChrome(palette: .light)
            case .dark:
                ThemeWindowChrome(palette: .dark)
            }
        }
    }
}

/// Title bar, sidebar, and content. Sizes come from the thumbnail contract:
/// a 12 pt title bar, a 28 pt sidebar, and content blocks inside the rest.
private struct ThemeWindowChrome: View {
    let palette: ThemePalette

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { _ in
                    Circle()
                        .fill(palette.trafficLight)
                        .frame(width: 3.5, height: 3.5)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 5)
            .frame(height: 12)
            .background(palette.titleBar)

            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(0..<3, id: \.self) { _ in
                        Capsule()
                            .fill(palette.sidebarLine)
                            .frame(height: 2)
                    }

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 4)
                .padding(.top, 5)
                .frame(width: 28)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(palette.sidebar)

                VStack(alignment: .leading, spacing: 4) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(palette.block)
                        .frame(height: 8)

                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(palette.block.opacity(0.7))
                        .frame(width: 40, height: 8)

                    Spacer(minLength: 0)
                }
                .padding(5)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(palette.content)
            }
        }
    }
}

private struct ThemePalette {
    let titleBar: Color
    let sidebar: Color
    let content: Color
    let block: Color
    let sidebarLine: Color
    let trafficLight: Color

    static let light = ThemePalette(
        titleBar: Color(white: 0.90),
        sidebar: Color(white: 0.95),
        content: Color(white: 0.99),
        block: Color(white: 0.86),
        sidebarLine: Color(white: 0.78),
        trafficLight: Color(white: 0.72)
    )

    static let dark = ThemePalette(
        titleBar: Color(white: 0.22),
        sidebar: Color(white: 0.16),
        content: Color(white: 0.12),
        block: Color(white: 0.30),
        sidebarLine: Color(white: 0.42),
        trafficLight: Color(white: 0.45)
    )
}

extension AppearanceMode {
    /// The one-word name shown under each thumbnail.
    var title: LocalizedStringKey {
        switch self {
        case .system: "Follow System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}
