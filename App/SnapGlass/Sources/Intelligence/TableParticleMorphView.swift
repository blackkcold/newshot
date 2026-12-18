import SwiftUI

/// Deterministic lightweight particle refresh. Only 36 points are drawn for
/// ~320 ms; Reduce Motion bypasses it entirely.
private struct TableParticleMorphView: View {
    let progress: Double

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            let cols = 6
            let rows = 5
            for index in 0..<36 {
                let seed = Double(index) * 12.9898
                let scatterX = abs(sin(seed)) * size.width
                let scatterY = abs(cos(seed * 1.31)) * size.height
                let targetCol = index % cols
                let targetRow = index / cols
                let targetX = rect.minX + rect.width * (CGFloat(targetCol) + 0.5) / CGFloat(cols)
                let targetY = rect.minY + rect.height * (CGFloat(targetRow) + 0.5) / CGFloat(rows)
                let eased = min(max(progress * 1.25 - Double(index % 7) * 0.025, 0), 1)
                let pointX = scatterX + (Double(targetX) - scatterX) * eased
                let pointY = scatterY + (Double(targetY) - scatterY) * eased
                let radius = max(0.7, 2.4 * (1 - progress))
                let pointRect = CGRect(x: pointX - radius, y: pointY - radius, width: radius * 2, height: radius * 2)
                let color =
                    index % 4 == 0
                    ? Color(red: 0.67, green: 0.63, blue: 1.0)
                    : Color.white
                context.fill(Path(ellipseIn: pointRect), with: .color(color.opacity(0.7 * (1 - progress * 0.55))))
            }
        }
        .blendMode(.plusLighter)
        .background(Color.black.opacity(0.08 * (1 - progress)))
    }
}
