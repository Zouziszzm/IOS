import InitBooksCore
import SwiftUI

/// Subtle breathing pulse animation for terminal skeleton placeholders.
public struct SkeletonPulseModifier: ViewModifier {
    @State private var isBright = false

    public init() {}

    public func body(content: Content) -> some View {
        content
            .opacity(isBright ? 0.55 : 0.22)
            .animation(.easeInOut(duration: 0.85).repeatForever(autoreverses: true), value: isBright)
            .onAppear { isBright = true }
    }
}

public extension View {
    func skeletonPulse() -> some View {
        modifier(SkeletonPulseModifier())
    }
}

/// 3-column skeleton placeholder grid matching manhwa cover cards.
public struct ManhwaSkeletonGrid: View {
    public let count: Int

    public init(count: Int = 9) {
        self.count = count
    }

    public var body: some View {
        let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
        LazyVGrid(columns: cols, spacing: 10) {
            ForEach(0..<count, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 4) {
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(TerminalTheme.border)
                            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 145, maxHeight: 145)
                            .skeletonPulse()
                        HStack {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(TerminalTheme.background.opacity(0.6))
                                .frame(width: 44, height: 12)
                            Spacer()
                            RoundedRectangle(cornerRadius: 2)
                                .fill(TerminalTheme.background.opacity(0.6))
                                .frame(width: 26, height: 12)
                        }
                        .padding(4)
                    }
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(TerminalTheme.border.opacity(0.6), lineWidth: 1))

                    RoundedRectangle(cornerRadius: 2)
                        .fill(TerminalTheme.border)
                        .frame(height: 10)
                        .padding(.trailing, 18)
                        .skeletonPulse()
                }
            }
        }
    }
}

/// Skeleton placeholder list matching manhwa list rows.
public struct ManhwaSkeletonList: View {
    public let count: Int

    public init(count: Int = 6) {
        self.count = count
    }

    public var body: some View {
        LazyVStack(spacing: 8) {
            ForEach(0..<count, id: \.self) { _ in
                HStack(alignment: .top, spacing: 10) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(TerminalTheme.border)
                        .frame(width: 54, height: 76)
                        .skeletonPulse()
                    VStack(alignment: .leading, spacing: 6) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(TerminalTheme.border)
                            .frame(height: 12)
                            .padding(.trailing, 30)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(TerminalTheme.border)
                            .frame(height: 10)
                            .padding(.trailing, 60)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(TerminalTheme.border)
                            .frame(height: 10)
                            .padding(.trailing, 90)
                    }
                    .skeletonPulse()
                    Spacer()
                }
                .padding(8)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(TerminalTheme.border.opacity(0.6), lineWidth: 1))
            }
        }
    }
}

/// Collapsible API debug log panel displaying `RateLimitedHTTPClient` requests, cache hits, and errors.
public struct ManhwaDebugPanel: View {
    public let logs: [String]
    public let activeSummary: String
    public let onRefresh: () -> Void

    public init(logs: [String], activeSummary: String, onRefresh: @escaping () -> Void) {
        self.logs = logs
        self.activeSummary = activeSummary
        self.onRefresh = onRefresh
    }

    public var body: some View {
        TermCard(title: "debug", comment: "\(logs.count) events") {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(activeSummary)
                        .font(TerminalTheme.mono(10, weight: .semibold))
                        .foregroundStyle(TerminalTheme.accentOrange)
                        .lineLimit(2)
                    Spacer()
                    Button("refresh", action: onRefresh)
                        .font(TerminalTheme.mono(10, weight: .semibold))
                        .foregroundStyle(TerminalTheme.dimText)
                        .buttonStyle(.plain)
                }

                if logs.isEmpty {
                    Text("no requests logged yet")
                        .font(TerminalTheme.mono(10))
                        .foregroundStyle(TerminalTheme.dimText)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(Array(logs.reversed().enumerated()), id: \.offset) { _, line in
                                Text(line)
                                    .font(TerminalTheme.mono(10))
                                    .foregroundStyle(
                                        line.contains("FAILED") || line.contains("ERROR") || line.contains("BLOCKED") || line.contains("RATE-LIMIT")
                                            ? TerminalTheme.accentOrange
                                            : (line.contains("CACHE HIT") ? Color(hex: "#C4B5FD") : TerminalTheme.dimText)
                                    )
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .frame(maxHeight: 110)
                }
            }
        }
    }
}
