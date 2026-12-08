import SwiftUI

/// A row that pairs a group of controls with a picture of what they do.
///
/// It is deliberately *not* a `PreferencesCard`: a card owns its own glass
/// surface and page padding, while this only arranges the inside of a card that
/// already exists. Wide cards put the picture on the right at a fixed 260 pt so
/// every preview lines up down the page; narrow cards stack the picture above
/// the controls, because a 260 pt column next to sliders would squeeze both.
struct PreferencesPreviewCard<Controls: View, Preview: View>: View {
    /// An optional caption above the row, used when a card holds several previews.
    let title: LocalizedStringKey?

    private let controls: Controls
    private let preview: Preview

    /// Below this available width the picture and the controls stack.
    private static var sideBySideWidth: CGFloat { 560 }
    /// The picture's width in the side-by-side arrangement.
    private static var previewWidth: CGFloat { 260 }

    @State private var availableWidth: CGFloat = 0

    init(
        title: LocalizedStringKey? = nil,
        @ViewBuilder controls: () -> Controls,
        @ViewBuilder preview: () -> Preview
    ) {
        self.title = title
        self.controls = controls()
        self.preview = preview()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            arrangement
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { widthReader }
    }

    @ViewBuilder
    private var arrangement: some View {
        if availableWidth >= Self.sideBySideWidth {
            HStack(alignment: .top, spacing: PreferencesSpacing.cardGap) {
                controls
                    .frame(maxWidth: .infinity, alignment: .leading)

                framedPreview
            }
        } else {
            VStack(alignment: .leading, spacing: PreferencesSpacing.rowGap) {
                framedPreview
                controls
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var framedPreview: some View {
        preview
            .frame(width: Self.previewWidth)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .background(
                Color(nsColor: .controlBackgroundColor),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
            }
            .accessibilityHidden(true)
    }

    /// Measures the card without taking part in layout, then feeds the width back
    /// so the arrangement can switch. A `ViewThatFits` cannot be used here: its
    /// candidates are judged by ideal width, and these controls have none worth
    /// trusting once the labels differ per language.
    private var widthReader: some View {
        GeometryReader { geometry in
            Color.clear
                .onAppear { availableWidth = geometry.size.width }
                .onChange(of: geometry.size.width) { width in
                    guard abs(width - availableWidth) > 0.5 else { return }
                    availableWidth = width
                }
        }
    }
}

/// The painted desktop both Settings previews sit on.
///
/// A gradient plus a translucent menu bar is enough to read as "a screen", and
/// unlike a real backdrop it cannot sample the Settings window that contains it.
struct PreferencesPreviewBackdrop: View {
    var menuBarHeight: CGFloat = 14
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack(alignment: .top) {
            ShelfPreviewWallpaper()

            VStack(spacing: 0) {
                Rectangle()
                    .fill(colorScheme == .dark ? Color.black.opacity(0.34) : Color.white.opacity(0.62))
                    .frame(height: menuBarHeight)

                Rectangle()
                    .fill(Color.black.opacity(colorScheme == .dark ? 0.28 : 0.10))
                    .frame(height: 0.5)

                Spacer(minLength: 0)
            }
        }
    }
}

/// The painted wallpaper behind both Settings previews.
///
/// The soft colour fields matter: a blur over a flat gradient is invisible, and the Menu Bar
/// preview exists to show a gradient blur. The fields are abstract on purpose — drawing a window
/// would imply that app windows are sampled, which is exactly what the surface avoids.
struct ShelfPreviewWallpaper: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            let height = max(1, proxy.size.height)
            ZStack {
                LinearGradient(
                    colors: colorScheme == .dark
                        ? [
                            Color(red: 0.09, green: 0.11, blue: 0.18),
                            Color(red: 0.17, green: 0.15, blue: 0.22),
                        ]
                        : [
                            Color(red: 0.80, green: 0.86, blue: 0.94),
                            Color(red: 0.94, green: 0.89, blue: 0.84),
                        ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                Circle()
                    .fill(
                        colorScheme == .dark
                            ? Color.orange.opacity(0.30)
                            : Color.orange.opacity(0.24)
                    )
                    .frame(width: width * 0.60, height: width * 0.60)
                    .blur(radius: width * 0.07)
                    .offset(x: width * 0.18, y: height * 0.02)

                RoundedRectangle(cornerRadius: width * 0.07, style: .continuous)
                    .fill(
                        colorScheme == .dark
                            ? Color.blue.opacity(0.32)
                            : Color.blue.opacity(0.18)
                    )
                    .frame(width: width * 0.48, height: height * 0.42)
                    .blur(radius: width * 0.055)
                    .offset(x: -width * 0.24, y: height * 0.22)
            }
            .frame(width: width, height: height)
        }
    }
}
