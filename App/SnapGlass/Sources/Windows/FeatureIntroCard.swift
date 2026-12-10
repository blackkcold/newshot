import SharedKit
import SwiftUI

/// A one-pass demonstration of the quick menu.
///
/// Settings rows explain state; a ring of actions is easier to understand by
/// watching it. The animation runs once and can be replayed, so a settings page
/// does not keep moving while the user reads the controls around it.
struct QuickMenuDemo: View {
    /// The shortcut to print in the centre, already formatted for display.
    let shortcut: String
    /// Whether the system asked for reduced motion; the demo then stays static.
    let reduceMotion: Bool

    @State private var highlighted: Int?
    @State private var runToken = 0

    private static let symbols = [
        "viewfinder",
        "macwindow",
        "rectangle.inset.filled",
        "text.viewfinder",
        "record.circle",
    ]

    private let diameter: CGFloat = 132

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(Color.primary.opacity(0.04))
                    .frame(width: diameter, height: diameter)

                ForEach(Array(Self.symbols.enumerated()), id: \.offset) { index, symbol in
                    let isOn = highlighted == index
                    ZStack {
                        Circle()
                            .fill(
                                isOn
                                    ? DS.Semantic.orbitAccent.opacity(0.18)
                                    : Color.primary.opacity(0.05)
                            )
                            .frame(width: 30, height: 30)
                        Image(systemName: symbol)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(isOn ? DS.Semantic.orbitAccent : Color.secondary)
                    }
                    .scaleEffect(isOn ? 1.08 : 1)
                    .offset(slotOffset(index: index))
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: highlighted)
                }

                Text(shortcut.isEmpty ? "Set a shortcut" : shortcut)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.primary.opacity(0.05), in: Capsule())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: diameter * 0.62)
            }
            .frame(width: diameter, height: diameter)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                Text("Press the shortcut, then move to an action in the ring.")
            )

            if !reduceMotion {
                Button("Replay") {
                    runToken += 1
                }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .task(id: runToken) {
            guard !reduceMotion else {
                highlighted = nil
                return
            }
            highlighted = nil
            for index in Self.symbols.indices {
                try? await Task.sleep(nanoseconds: 750_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.24)) {
                    highlighted = index
                }
            }
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.24)) {
                highlighted = nil
            }
        }
    }

    /// Places slot 0 at the top and moves clockwise, matching the real ring.
    private func slotOffset(index: Int) -> CGSize {
        let step = (2 * Double.pi) / Double(Self.symbols.count)
        let angle = -Double.pi / 2 + step * Double(index)
        let radius = Double(diameter) * 0.36
        return CGSize(width: cos(angle) * radius, height: sin(angle) * radius)
    }
}

/// A short, dismissible explanation shown the first time a feature is turned on.
///
/// The "seen" flag is persisted, so the same introduction never returns after an
/// update. It stays inline inside the feature's own card: a modal would interrupt
/// the very setting the user just changed.
struct FeatureIntroCard<Content: View>: View {
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    @ViewBuilder var content: Content
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .foregroundStyle(DS.Semantic.orbitAccent)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
                Button("Got it", action: onDismiss)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }

            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            content
                .frame(maxWidth: .infinity)
        }
        .padding(12)
        .background(
            DS.Semantic.orbitAccent.opacity(0.08),
            in: RoundedRectangle(cornerRadius: DS.Corner.c10, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: DS.Corner.c10, style: .continuous)
                .strokeBorder(DS.Semantic.orbitAccent.opacity(0.18), lineWidth: 1)
        }
    }
}
