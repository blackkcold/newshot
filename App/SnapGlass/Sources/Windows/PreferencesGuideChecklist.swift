import SwiftUI

/// A one-line checklist naming the three settings worth opening first.
///
/// It is a shortcut, not a tutorial: each item jumps to its page and ticks
/// itself off, three ticks (or `Dismiss`) put the strip away for this window,
/// and nothing underneath is blocked. The strip is intentionally short — one
/// line of caption text with dot separators — so it never pushes a page down.
struct PreferencesGuideChecklist: View {
    /// Called with the page the item points at.
    let onSelect: (PreferencesSection) -> Void

    @State private var completed: Set<PreferencesSection> = []
    @State private var isDismissed = false

    private static let steps: [(section: PreferencesSection, title: LocalizedStringKey)] = [
        (.appearance, "Choose a theme"),
        (.capture, "Place the screenshot shelf"),
        (.shortcuts, "Set your shortcuts"),
    ]

    var body: some View {
        if !isDismissed, completed.count < Self.steps.count {
            ViewThatFits(in: .horizontal) {
                singleLine
                compact
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondary.opacity(0.06))
        }
    }

    /// The normal shape: header, three items, and `Dismiss` on one line.
    private var singleLine: some View {
        HStack(spacing: 5) {
            header

            separator

            ForEach(Array(Self.steps.enumerated()), id: \.offset) { index, step in
                if index > 0 {
                    separator
                }

                stepButton(step)
            }

            Spacer(minLength: 8)

            dismissButton
        }
    }

    /// Narrow windows get two caption lines instead of clipped labels, which
    /// still stays under the strip's 44 pt budget.
    private var compact: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                header
                Spacer(minLength: 8)
                dismissButton
            }

            HStack(spacing: 5) {
                ForEach(Array(Self.steps.enumerated()), id: \.offset) { index, step in
                    if index > 0 {
                        separator
                    }

                    stepButton(step)
                }
            }
        }
    }

    private var header: some View {
        Text("Get started")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }

    private var dismissButton: some View {
        Button("Dismiss") {
            isDismissed = true
        }
        .buttonStyle(.plain)
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private var separator: some View {
        Text(verbatim: "·")
            .font(.caption)
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
    }

    private func stepButton(_ step: (section: PreferencesSection, title: LocalizedStringKey)) -> some View {
        let isDone = completed.contains(step.section)

        return Button {
            onSelect(step.section)
            completed.insert(step.section)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(isDone ? DS.Semantic.orbitAccent : Color.secondary)

                Text(step.title)
                    .font(.caption)
                    .foregroundStyle(isDone ? Color.secondary : Color.primary)
                    .strikethrough(isDone, color: .secondary)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isDone ? [.isSelected] : [])
    }
}
