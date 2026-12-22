import SwiftUI

/// Terminal card with corner-only brackets (no connected border).
public struct TermCard<Content: View>: View {
    private let title: String?
    private let comment: String?
    private let accentColor: Color
    private let content: Content

    public init(
        title: String? = nil,
        comment: String? = nil,
        accentColor: Color = TerminalTheme.border,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.comment = comment
        self.accentColor = accentColor
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                HStack(spacing: 6) {
                    Text(title)
                        .foregroundStyle(TerminalTheme.primaryText)
                        .fontWeight(.semibold)
                    if let comment {
                        Text(comment)
                            .foregroundStyle(TerminalTheme.dimText)
                            .lineLimit(1)
                    }
                    Spacer()
                }
                .font(TerminalTheme.mono(12))
                .padding(.horizontal, 12)
                .padding(.top, 8)
            }

            content
                .padding(.horizontal, 12)
                .padding(.vertical, title == nil ? 12 : 6)
        }
        .padding(.bottom, title == nil ? 0 : 8)
        .background(Color.clear)
        .overlay(CornerBracketsShape(length: 10).stroke(accentColor.opacity(0.8), lineWidth: 1))
    }
}

public struct CornerBracketsShape: Shape {
    public let length: CGFloat

    public init(length: CGFloat = 10) {
        self.length = length
    }

    public func path(in rect: CGRect) -> Path {
        var path = Path()
        let l = min(length, min(rect.width, rect.height) / 2)

        // Top-left
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + l))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + l, y: rect.minY))

        // Top-right
        path.move(to: CGPoint(x: rect.maxX - l, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + l))

        // Bottom-left
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY - l))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + l, y: rect.maxY))

        // Bottom-right
        path.move(to: CGPoint(x: rect.maxX - l, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - l))

        return path
    }
}

private enum RemoteImageMemoryCache {
    static let cache: NSCache<NSURL, UIImage> = {
        let c = NSCache<NSURL, UIImage>()
        c.countLimit = 80
        c.totalCostLimit = 80 * 1024 * 1024
        return c
    }()
}

/// Background image prefetcher that warms `RemoteImageMemoryCache` with upcoming panels.
public enum RemoteImagePrefetcher {
    public static func prefetch(urls: [URL], maxCount: Int = 6) async {
        for url in urls.prefix(maxCount) {
            if Task.isCancelled { break }
            if RemoteImageMemoryCache.cache.object(forKey: url as NSURL) != nil { continue }
            var request = URLRequest(url: url)
            request.setValue("init.Books/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
            request.timeoutInterval = 15
            if let (data, _) = try? await URLSession.shared.data(for: request),
               let img = UIImage(data: data) {
                let cost = Int(img.size.width * img.size.height * img.scale * 4)
                RemoteImageMemoryCache.cache.setObject(img, forKey: url as NSURL, cost: max(1, cost))
            }
        }
    }
}

/// URLSession-backed image loader with custom User-Agent and in-memory cache (avoids AsyncImage cancellations).
@MainActor
public struct RemoteImageView: View {
    public let url: URL?
    public let contentMode: ContentMode
    public let placeholderMinHeight: CGFloat?

    @State private var uiImage: UIImage?
    @State private var failed = false

    public init(url: URL?, contentMode: ContentMode = .fill, placeholderMinHeight: CGFloat? = nil) {
        self.url = url
        self.contentMode = contentMode
        self.placeholderMinHeight = placeholderMinHeight
    }

    public var body: some View {
        Group {
            if let uiImage {
                Image(uiImage: uiImage)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else if failed {
                Rectangle()
                    .fill(TerminalTheme.border.opacity(0.2))
                    .frame(minHeight: placeholderMinHeight)
                    .overlay(
                        Image(systemName: "photo")
                            .font(.system(size: 16))
                            .foregroundStyle(TerminalTheme.dimText)
                    )
            } else {
                Rectangle()
                    .fill(TerminalTheme.border)
                    .frame(minHeight: placeholderMinHeight)
                    .skeletonPulse()
            }
        }
        .task(id: url) {
            await load()
        }
    }

    private func load() async {
        failed = false
        guard let url else { failed = true; return }
        if let cached = RemoteImageMemoryCache.cache.object(forKey: url as NSURL) {
            uiImage = cached
            return
        }
        uiImage = nil
        var request = URLRequest(url: url)
        request.setValue("init.Books/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15
        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            if let img = UIImage(data: data) {
                let cost = Int(img.size.width * img.size.height * img.scale * 4)
                RemoteImageMemoryCache.cache.setObject(img, forKey: url as NSURL, cost: max(1, cost))
                uiImage = img
            } else {
                failed = true
            }
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }
}
