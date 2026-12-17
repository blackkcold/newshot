import SwiftUI

/// A one-pass picture of what a suggestion actually is.
///
/// Switches explain state; they cannot show that a capture becomes a small card
/// which offers one next step. The sequence plays once when the page appears and
/// can be replayed, so the rest of the page stays still while the user reads the
/// controls. Reduced motion shows the finished frame with no travel and no replay.
struct IntelligencePreviewCard: View {
    /// Whether the system asked for reduced motion.
    let reduceMotion: Bool

    /// 0 empty, 1 selection, 2 action bar, 3 card, 4 highlighted suggestion.
    @State private var stage = 0
    @State private var runToken = 0

    private static let width: CGFloat = 260
    private static let height: CGFloat = 172

    var body: some View {
        ZStack(alignment: .topLeading) {
            PreferencesPreviewBackdrop(menuBarHeight: 12)

            selection
            actionBar
            card
        }
        .frame(width: Self.width, height: Self.height)
        .overlay(alignment: .bottomTrailing) { replayButton }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            Text(
                "A captured area becomes a small card that offers one suggestion. "
                    + "Nothing else on the screen is read."
            )
        )
        .task(id: runToken) { await play() }
    }

    // MARK: - Pieces

    private var selection: some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(DS.Semantic.orbitAccent.opacity(0.16))
            .overlay {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(
                        DS.Semantic.orbitAccent,
                        style: StrokeStyle(lineWidth: 1.4, dash: stage >= 1 ? [] : [4, 3])
                    )
            }
            .overlay { handles }
            .frame(width: 104, height: 64)
            .offset(x: 14, y: 30)
            .opacity(stage >= 1 ? 1 : 0)
            .scaleEffect(stage >= 1 ? 1 : 0.97, anchor: .topLeading)
    }

    private var handles: some View {
        ZStack {
            ForEach(0..<4, id: \.self) { corner in
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(Color.white)
                    .overlay {
                        RoundedRectangle(cornerRadius: 1, style: .continuous)
                            .strokeBorder(Color.black.opacity(0.45), lineWidth: 0.5)
                    }
                    .frame(width: 4, height: 4)
                    .offset(
                        x: corner % 2 == 0 ? -52 : 52,
                        y: corner < 2 ? -32 : 32
                    )
            }
        }
        .allowsHitTesting(false)
    }

    private var actionBar: some View {
        HStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(Color.white.opacity(0.28))
                    .frame(width: 12, height: 12)
                    .overlay {
                        Circle()
                            .strokeBorder(Color.white.opacity(0.35), lineWidth: 0.5)
                    }
                    .opacity(index == 0 ? 0.9 : 0.7)
            }

            Spacer(minLength: 0)

            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(DS.Semantic.orbitAccent)
                .frame(width: 20, height: 14)
                .overlay {
                    Image(systemName: "viewfinder")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Color.white)
                }
        }
        .padding(.horizontal, 6)
        .frame(width: 132, height: 26)
        .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 7))
        .overlay {
            RoundedRectangle(cornerRadius: 7)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
        }
        .offset(x: 14, y: 102)
        .opacity(stage >= 2 ? 1 : 0)
        .scaleEffect(stage >= 2 ? 1 : 0.96, anchor: .topLeading)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(Color.primary.opacity(0.18))
                    .frame(width: 34, height: 26)

                VStack(alignment: .leading, spacing: 3) {
                    Capsule()
                        .fill(Color.primary.opacity(0.28))
                        .frame(width: 50, height: 4)
                    Capsule()
                        .fill(Color.primary.opacity(0.16))
                        .frame(width: 34, height: 4)
                }
            }

            Spacer(minLength: 0)

            HStack(spacing: 4) {
                Image(systemName: "checklist")
                    .font(.system(size: 8, weight: .semibold))
                Capsule()
                    .fill(Color.primary.opacity(0.22))
                    .frame(width: 42, height: 4)
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 4)
            .background(
                stage >= 4
                    ? DS.Semantic.orbitAccent.opacity(0.20)
                    : Color.primary.opacity(0.06),
                in: Capsule()
            )
            .foregroundStyle(stage >= 4 ? DS.Semantic.orbitAccent : Color.secondary)
        }
        .padding(7)
        .frame(width: 108, height: 84)
        .background(
            Color(nsColor: .controlBackgroundColor),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.black.opacity(0.12), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.18), radius: 5, y: 2)
        .offset(x: 134, y: 46)
        .opacity(stage >= 3 ? 1 : 0)
        .scaleEffect(stage >= 3 ? 1 : 0.96, anchor: .topLeading)
    }

    @ViewBuilder private var replayButton: some View {
        if !reduceMotion {
            Button {
                runToken += 1
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: DS.Hit.small, height: DS.Hit.small)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Replay the demonstration")
            .accessibilityLabel(Text("Replay the demonstration"))
        }
    }

    // MARK: - Sequence

    private func play() async {
        guard !reduceMotion else {
            stage = 4
            return
        }

        stage = 0
        for next in 1...4 {
            try? await Task.sleep(nanoseconds: 420_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(PreferencesMotion.demo(reduceMotion)) {
                stage = next
            }
        }
    }
}
