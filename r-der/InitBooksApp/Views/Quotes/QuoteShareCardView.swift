import InitBooksCore
import SwiftUI

/// Terminal-styled shareable quote card rendered to a PNG image via ImageRenderer.
public struct QuoteShareCardView: View {
    public let quote: QuoteService.QuotePayload

    public init(quote: QuoteService.QuotePayload) {
        self.quote = quote
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("user@init.Books $ quote")
                    .font(TerminalTheme.mono(12, weight: .semibold))
                    .foregroundStyle(TerminalTheme.accentGreen)
                Spacer()
                Text("init.Books")
                    .font(TerminalTheme.mono(11))
                    .foregroundStyle(TerminalTheme.dimText)
            }

            TermCard(title: "daily", comment: "love & yearning", accentColor: TerminalTheme.accentAmber) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("\"\(quote.text)\"")
                        .font(TerminalTheme.mono(15))
                        .foregroundStyle(TerminalTheme.primaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    Text("// — \(quote.author)")
                        .font(TerminalTheme.mono(12))
                        .foregroundStyle(TerminalTheme.dimText)
                }
                .padding(.vertical, 6)
            }
        }
        .padding(20)
        .frame(width: 360)
        .background(TerminalTheme.background)
    }

    @MainActor
    public func renderImage() -> UIImage? {
        let renderer = ImageRenderer(content: self)
        renderer.scale = 3.0
        return renderer.uiImage
    }
}
