import SwiftUI

/// Terminal-style `[ ]` or `[✓]` checkbox indicator.
public struct TermCheckbox: View {
    public let isChecked: Bool
    public let accentColor: Color

    public init(isChecked: Bool, accentColor: Color = TerminalTheme.accentGreen) {
        self.isChecked = isChecked
        self.accentColor = accentColor
    }

    public var body: some View {
        Text(isChecked ? "[✓]" : "[ ]")
            .font(TerminalTheme.mono(13, weight: .bold))
            .foregroundStyle(isChecked ? accentColor : TerminalTheme.dimText)
    }
}
