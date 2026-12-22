import SwiftUI

/// `$ section` header with optional `[done/total]` count.
public struct TermHeader: View {
    public let title: String
    public let trailing: String?
    public let isCollapsed: Bool?
    public let onTap: (() -> Void)?

    public init(
        _ title: String,
        trailing: String? = nil,
        isCollapsed: Bool? = nil,
        onTap: (() -> Void)? = nil
    ) {
        self.title = title
        self.trailing = trailing
        self.isCollapsed = isCollapsed
        self.onTap = onTap
    }

    public var body: some View {
        Button {
            onTap?()
        } label: {
            HStack(spacing: 6) {
                if let isCollapsed {
                    Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(TerminalTheme.dimText)
                }
                Text("$")
                    .foregroundStyle(TerminalTheme.accentCyan)
                Text(title)
                    .foregroundStyle(TerminalTheme.primaryText)
                    .fontWeight(.semibold)
                Spacer()
                if let trailing {
                    Text(trailing)
                        .foregroundStyle(TerminalTheme.dimText)
                }
            }
            .font(TerminalTheme.mono(13))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(onTap == nil)
    }
}
