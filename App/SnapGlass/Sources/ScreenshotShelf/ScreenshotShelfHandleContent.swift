import SwiftUI

/// The rail and optional count badge shared by the live collapsed shelf and the
/// onboarding preview.
///
/// One implementation keeps the preview from drifting away from the shipped handle.
/// The caller owns the hit area: 56×14 at scale 1, scaled proportionally for the
/// onboarding preview. When the badge is hidden the remaining 34×8 rail centers
/// naturally, so the shelf stays visually centered without any manual offset.
struct ScreenshotShelfHandleContent: View {
    let showsCountBadge: Bool
    let isPointerInside: Bool
    let count: Int
    var reduceMotion: Bool = false
    /// 1 for the live handle; 2 for the onboarding preview. Scaling the metrics
    /// instead of applying `scaleEffect` keeps the text and strokes crisp.
    var scale: CGFloat = 1

    private var badgeSpacing: CGFloat { 4 * scale }
    private var badgeSize: CGFloat { 12 * scale }
    private var railWidth: CGFloat { 34 * scale }
    private var railHeight: CGFloat { 8 * scale }
    private var railLineWidth: CGFloat { 32 * scale }
    private var railCapWidth: CGFloat { 33 * scale }
    private var capWidth: CGFloat { 1.5 * scale }
    private var capHeight: CGFloat { 5 * scale }
    private var badgeFontSize: CGFloat { 8 * scale }
    private var badgeStrokeWidth: CGFloat { 0.5 * scale }

    var body: some View {
        HStack(spacing: badgeSpacing) {
            rail
            if showsCountBadge {
                badge
                    .transition(.opacity.combined(with: .scale(scale: 0.6)))
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: DS.Motion.fast), value: showsCountBadge)
        .animation(reduceMotion ? nil : .easeOut(duration: DS.Motion.fast), value: isPointerInside)
    }

    /// A miniature of the expanded rail so the collapsed shelf still reads as the same object.
    ///
    /// Without the badge the rail is the only visible affordance, so it gains contrast and
    /// thickness on its own. The idle opacity stays above the 3:1 non-text contrast floor on
    /// white, and hover still adds a visible thickness change so the dwell target answers the
    /// pointer. With the badge present the previous values are unchanged.
    private var rail: some View {
        let opacity =
            showsCountBadge
            ? (isPointerInside ? 0.46 : 0.26)
            : (isPointerInside ? 0.70 : 0.60)
        let thickness: CGFloat =
            isPointerInside
            ? (showsCountBadge ? 2.5 : 3.5) * scale
            : (showsCountBadge ? 2 : 3) * scale
        return ZStack {
            Capsule()
                .fill(Color.primary.opacity(opacity))
                .frame(width: railLineWidth, height: thickness)
            HStack(spacing: 0) {
                Capsule()
                    .fill(Color.primary.opacity(opacity))
                    .frame(width: capWidth, height: capHeight)
                Spacer(minLength: 0)
                Capsule()
                    .fill(Color.primary.opacity(opacity))
                    .frame(width: capWidth, height: capHeight)
            }
            .frame(width: railCapWidth)
        }
        .frame(width: railWidth, height: railHeight)
    }

    private var badge: some View {
        Text("\(count)")
            .font(.system(size: badgeFontSize, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: badgeSize, height: badgeSize)
            .background(Circle().fill(Color.accentColor))
            .overlay {
                Circle()
                    .strokeBorder(Color.white.opacity(isPointerInside ? 0.35 : 0), lineWidth: badgeStrokeWidth)
            }
            .scaleEffect(isPointerInside ? 1.06 : 1)
    }
}
