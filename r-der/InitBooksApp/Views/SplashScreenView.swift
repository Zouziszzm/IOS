import CoreGraphics
import CoreText
import SwiftUI
import UIKit

/// Distinct dot-matrix `R-der` splash animation using Jacquarda Bastarda 9 with traveling shimmer.
public struct SplashScreenView: View {
    public let onFinished: () -> Void

    @State private var startDate = Date()
    @State private var hasFinished = false
    private let dots: [(nx: Double, ny: Double)] = Self.sampleTextDots("rder")

    private let totalDuration: Double = 2.0

    public init(onFinished: @escaping () -> Void) {
        self.onFinished = onFinished
    }

    public var body: some View {
        ZStack {
            TerminalTheme.background.ignoresSafeArea()

            TimelineView(.animation) { timeline in
                let elapsed = timeline.date.timeIntervalSince(startDate)
                let progress = min(1.0, max(0.0, elapsed / totalDuration))

                Canvas { context, size in
                    drawDotText(context: context, size: size, elapsed: elapsed, progress: progress)
                }
                .frame(width: 120, height: 45)
            }
        }
        .task {
            try? await Task.sleep(for: .seconds(totalDuration))
            guard !hasFinished else { return }
            hasFinished = true
            withAnimation(.easeInOut(duration: 0.3)) {
                onFinished()
            }
        }
    }

    private func drawDotText(context: GraphicsContext, size: CGSize, elapsed: Double, progress: Double) {
        let shimmerPos = (elapsed * 1.35).truncatingRemainder(dividingBy: 1.8) - 0.4
        let introAlpha = min(1.0, progress * 3.0)

        for (idx, pt) in dots.enumerated() {
            let px = pt.nx * size.width
            let py = pt.ny * size.height

            let diag = pt.nx * 0.85 + pt.ny * 0.15
            let dist = abs(diag - shimmerPos)
            let shimmer = max(0.0, 1.0 - dist * 3.6)

            let pulse = 0.78 + 0.22 * sin(elapsed * 4.5 + Double(idx) * 0.41)
            let radius = 0.45 + shimmer * 0.35
            let alpha = min(1.0, (0.42 + 0.58 * pulse + shimmer * 0.35) * introAlpha)

            let color: Color = shimmer > 0.45
                ? TerminalTheme.accentOrange
                : (shimmer > 0.15 ? TerminalTheme.primaryText : TerminalTheme.dimText.opacity(0.9))

            let rect = CGRect(x: px - radius, y: py - radius, width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: rect), with: .color(color.opacity(alpha)))
        }
    }

    private static func loadSplashFont(size: CGFloat) -> UIFont {
        if let font = UIFont(name: "JacquardaBastarda9-Regular", size: size) {
            return font
        }
        if let url = Bundle.main.url(forResource: "JacquardaBastarda9-Regular", withExtension: "ttf") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            if let font = UIFont(name: "JacquardaBastarda9-Regular", size: size) {
                return font
            }
        }
        return UIFont.monospacedSystemFont(ofSize: size, weight: .black)
    }

    private static func sampleTextDots(_ text: String) -> [(nx: Double, ny: Double)] {
        let width = 340
        let height = 128
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue
        ) else {
            return []
        }

        ctx.clear(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)

        UIGraphicsPushContext(ctx)
        let font = loadSplashFont(size: 88)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: UIColor.white
        ]
        let str = NSAttributedString(string: text, attributes: attrs)
        let textSize = str.size()
        let drawRect = CGRect(
            x: (CGFloat(width) - textSize.width) / 2,
            y: (CGFloat(height) - textSize.height) / 2,
            width: textSize.width,
            height: textSize.height
        )
        str.draw(in: drawRect)
        UIGraphicsPopContext()

        guard let data = ctx.data else { return [] }
        let ptr = data.bindMemory(to: UInt8.self, capacity: width * height)

        var sampled: [(nx: Double, ny: Double)] = []
        let step = 2
        for y in stride(from: 0, to: height, by: step) {
            for x in stride(from: 0, to: width, by: step) {
                if ptr[y * width + x] > 90 {
                    sampled.append((Double(x) / Double(width), Double(y) / Double(height)))
                }
            }
        }
        return sampled
    }
}
