import SwiftUI

/// One row of the Settings sidebar.
///
/// Each page keeps a single colour from ``PreferencesSection/iconStyle`` here and
/// in its page header, so a page is recognisable in both places. Intelligence is
/// the only page that can carry a live dot, because it is the only page whose
/// switches change what the app is allowed to do.
struct PreferencesSidebarRow: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let section: PreferencesSection
    let isSelected: Bool
    /// Whether the page has a choice currently in force. Only Intelligence sets it.
    let isActive: Bool
    let collapsed: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                glyph
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .scaleEffect(isSelected ? 1.05 : 1)
                    .overlay(alignment: .topTrailing) { activityDot }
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
        .animation(PreferencesMotion.state(reduceMotion), value: isSelected)
        .accessibilityLabel(Text(section.title))
        .accessibilityValue(isActive ? Text("On") : Text(verbatim: ""))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// The gradient belongs to Intelligence alone, so the page that asks for new
    /// permissions cannot be mistaken for one that does not.
    @ViewBuilder private var glyph: some View {
        switch section.iconStyle {
        case let .tint(color):
            Image(systemName: section.systemImage)
                .symbolRenderingMode(.palette)
                .foregroundStyle(color, color.opacity(0.45))
                .opacity(isSelected ? 1 : 0.85)
        case let .gradient(first, second):
            Image(systemName: section.systemImage)
                .foregroundStyle(
                    LinearGradient(
                        colors: [first, second],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .opacity(isSelected ? 1 : 0.85)
        }
    }

    /// A quiet dot, not a badge count: it says "something on this page is on",
    /// which is the one thing a user must be able to see without opening the page.
    @ViewBuilder private var activityDot: some View {
        if section == .intelligence {
            Circle()
                .fill(DS.Semantic.orbitAccent)
                .frame(width: 6, height: 6)
                .overlay {
                    Circle().strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 1)
                }
                .opacity(isActive ? 1 : 0)
                .animation(PreferencesMotion.state(reduceMotion), value: isActive)
        }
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
