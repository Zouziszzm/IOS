import InitBooksCore
import SwiftUI

/// Dot-dust scatter + line chart for daily, weekly, and monthly reading trends.
public struct DustAreaChartView: View {
    public let points: [(label: String, seconds: TimeInterval)]

    public init(points: [(label: String, seconds: TimeInterval)]) {
        self.points = points
    }

    public var body: some View {
        let maxSecs = max(1.0, points.map(\.seconds).max() ?? 1.0)
        VStack(spacing: 8) {
            Canvas { context, size in
                guard points.count > 1 else { return }
                let count = points.count
                let stepX = size.width / CGFloat(count - 1)
                let topPad: CGFloat = 10
                let bottomPad: CGFloat = 6
                let usableH = max(10, size.height - topPad - bottomPad)

                var coords: [CGPoint] = []
                for (idx, pt) in points.enumerated() {
                    let x = CGFloat(idx) * stepX
                    let norm = min(1.0, max(0.0, pt.seconds / maxSecs))
                    let y = topPad + usableH * (1.0 - CGFloat(norm))
                    coords.append(CGPoint(x: x, y: y))
                }

                // Stippled dust particles beneath the curve
                let cols = 38
                let rows = 12
                for c in 0...cols {
                    let tx = Double(c) / Double(cols)
                    let px = CGFloat(tx) * size.width
                    let curveY = interpolatedY(atX: px, coords: coords)
                    for r in 0...rows {
                        let py = topPad + (CGFloat(r) / CGFloat(rows)) * usableH
                        guard py >= curveY else { continue }
                        let distFrac = Double((py - curveY) / max(1, usableH))
                        // Deterministic pseudo-random jitter so particles look organic without flickering
                        let hash = abs(sin(Double(c * 31 + r * 17)))
                        if hash > distFrac * 0.85 {
                            let radius = 0.8 + (1.0 - distFrac) * 0.9
                            let alpha = max(0.08, (1.0 - distFrac) * 0.65)
                            let rect = CGRect(x: px - radius, y: py - radius, width: radius * 2, height: radius * 2)
                            let color = distFrac < 0.35 ? TerminalTheme.accentOrange : TerminalTheme.dimText
                            context.fill(Path(ellipseIn: rect), with: .color(color.opacity(alpha)))
                        }
                    }
                }

                // Connecting line
                var linePath = Path()
                linePath.move(to: coords[0])
                for pt in coords.dropFirst() {
                    linePath.addLine(to: pt)
                }
                context.stroke(linePath, with: .color(TerminalTheme.accentOrange), lineWidth: 1.5)

                // Peak nodes
                for pt in coords {
                    let nodeRect = CGRect(x: pt.x - 3, y: pt.y - 3, width: 6, height: 6)
                    context.fill(Path(ellipseIn: nodeRect), with: .color(TerminalTheme.primaryText))
                }
            }
            .frame(height: 110)

            HStack {
                ForEach(Array(points.enumerated()), id: \.offset) { _, pt in
                    VStack(spacing: 2) {
                        Text(pt.label)
                            .font(TerminalTheme.mono(10))
                            .foregroundStyle(TerminalTheme.dimText)
                        Text(TimeFormatter.format(pt.seconds))
                            .font(TerminalTheme.mono(9))
                            .foregroundStyle(pt.seconds > 0 ? TerminalTheme.primaryText : TerminalTheme.dimText.opacity(0.6))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func interpolatedY(atX x: CGFloat, coords: [CGPoint]) -> CGFloat {
        guard let first = coords.first, let last = coords.last else { return 0 }
        if x <= first.x { return first.y }
        if x >= last.x { return last.y }
        for i in 0..<(coords.count - 1) {
            let a = coords[i], b = coords[i + 1]
            if x >= a.x && x <= b.x {
                let t = (x - a.x) / max(0.001, b.x - a.x)
                return a.y + (b.y - a.y) * t
            }
        }
        return last.y
    }
}
