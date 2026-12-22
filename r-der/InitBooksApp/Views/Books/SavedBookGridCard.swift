import InitBooksCore
import SwiftUI

/// Cover-image grid card for saved manhwas/mangas/books in the library.
public struct SavedBookGridCard: View {
    public let book: Book
    public let readToday: Bool
    public let isSelected: Bool
    public let hasUpdate: Bool
    public let bookStreak: Int
    public let onOpen: () -> Void
    public let onToggleSelect: () -> Void

    @State private var latestChapter: String?
    @State private var latestUnlockedChapter: String?

    public init(
        book: Book,
        readToday: Bool,
        isSelected: Bool,
        hasUpdate: Bool = false,
        bookStreak: Int,
        onOpen: @escaping () -> Void,
        onToggleSelect: @escaping () -> Void
    ) {
        self.book = book
        self.readToday = readToday
        self.isSelected = isSelected
        self.hasUpdate = hasUpdate
        self.bookStreak = bookStreak
        self.onOpen = onOpen
        self.onToggleSelect = onToggleSelect
    }

    private var coverURL: URL? {
        guard let str = book.coverURLString, !str.isEmpty else { return nil }
        return URL(string: str)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ZStack(alignment: .topLeading) {
                if let coverURL {
                    RemoteImageView(url: coverURL, contentMode: .fill)
                        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 145, maxHeight: 145)
                        .clipped()
                } else {
                    Rectangle()
                        .fill(Color(hex: book.colorHex).opacity(0.18))
                        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 145, maxHeight: 145)
                        .overlay(
                            VStack(spacing: 4) {
                                Image(systemName: book.mediaType == .manhwa ? "photo.on.rectangle" : "book.closed")
                                    .font(.system(size: 18))
                                    .foregroundStyle(Color(hex: book.colorHex))
                                Text(book.title)
                                    .font(TerminalTheme.mono(9, weight: .semibold))
                                    .foregroundStyle(TerminalTheme.primaryText)
                                    .lineLimit(3)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 6)
                            }
                        )
                }

                HStack(alignment: .top, spacing: 2) {
                    Text(book.author)
                        .font(TerminalTheme.mono(8, weight: .bold))
                        .foregroundStyle(TerminalTheme.primaryText)
                        .lineLimit(1)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(TerminalTheme.background.opacity(0.85))
                    Spacer(minLength: 2)
                    ManhwaChapterBadge(
                        latestChapter: latestChapter,
                        latestUnlockedChapter: latestUnlockedChapter
                    )
                }
                .padding(4)

                VStack {
                    Spacer()
                    HStack(spacing: 4) {
                        if hasUpdate {
                            Text("new")
                                .font(TerminalTheme.mono(7, weight: .bold))
                                .foregroundStyle(TerminalTheme.background)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(TerminalTheme.accentOrange)
                        }
                        if readToday {
                            Circle()
                                .fill(TerminalTheme.accentOrange)
                                .frame(width: 6, height: 6)
                        }
                        if bookStreak > 0 {
                            Text("🔥\(bookStreak)")
                                .font(TerminalTheme.mono(8, weight: .bold))
                                .foregroundStyle(TerminalTheme.accentOrange)
                        }
                        Spacer()
                        Text("\(Int(book.progress * 100))%")
                            .font(TerminalTheme.mono(8, weight: .bold))
                            .foregroundStyle(TerminalTheme.primaryText)
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(TerminalTheme.background.opacity(0.8))
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(isSelected ? TerminalTheme.accentOrange : TerminalTheme.border, lineWidth: isSelected ? 2 : 1)
            )

            Text(book.title)
                .font(TerminalTheme.mono(10, weight: .medium))
                .foregroundStyle(TerminalTheme.primaryText)
                .lineLimit(1)
        }
        .contentShape(Rectangle())
        .onTapGesture { onOpen() }
        .onLongPressGesture { onToggleSelect() }
        .task(id: book.id) {
            loadChapterCounts()
        }
    }

    private func loadChapterCounts() {
        guard let entries = LibraryService.loadChapterEntries(for: book.id), !entries.isEmpty else {
            latestChapter = nil
            latestUnlockedChapter = nil
            return
        }
        let now = Date()
        var maxAll: Double?
        var maxUnlocked: Double?
        var hasLocked = false

        for entry in entries {
            let num = extractChapterNumber(from: entry.title) ?? extractChapterNumber(from: entry.urlString)
            if let num {
                maxAll = max(maxAll ?? num, num)
            }
            if entry.isCurrentlyLocked(now: now) {
                hasLocked = true
            } else if let num {
                maxUnlocked = max(maxUnlocked ?? num, num)
            }
        }

        if let maxAll {
            latestChapter = formatNum(maxAll)
            if hasLocked, let maxUnlocked, maxUnlocked < maxAll {
                latestUnlockedChapter = formatNum(maxUnlocked)
            } else {
                latestUnlockedChapter = nil
            }
        } else {
            latestChapter = "\(entries.count)"
            if hasLocked {
                let openCount = entries.filter { !$0.isCurrentlyLocked(now: now) }.count
                latestUnlockedChapter = openCount < entries.count ? "\(openCount)" : nil
            } else {
                latestUnlockedChapter = nil
            }
        }
    }

    private func formatNum(_ val: Double) -> String {
        val.rounded() == val ? String(Int(val)) : String(format: "%g", val)
    }

    private func extractChapterNumber(from text: String) -> Double? {
        guard let regex = try? NSRegularExpression(pattern: #"(?:ch(?:apter)?\.?\s*[-/]?\s*)(\d+(?:\.\d+)?)"#, options: [.caseInsensitive]) else {
            return nil
        }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges >= 2,
              match.range(at: 1).location != NSNotFound else { return nil }
        return Double(ns.substring(with: match.range(at: 1)))
    }
}

/// Compact 1-line quick-resume card for the most recently read title.
public struct ContinueReadingStrip: View {
    public let book: Book
    public let onResume: () -> Void

    public init(book: Book, onResume: @escaping () -> Void) {
        self.book = book
        self.onResume = onResume
    }

    public var body: some View {
        Button(action: onResume) {
            HStack(spacing: 8) {
                Image(systemName: "play.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(TerminalTheme.accentOrange)
                Text("continue:")
                    .font(TerminalTheme.mono(11, weight: .semibold))
                    .foregroundStyle(TerminalTheme.dimText)
                Text(book.title)
                    .font(TerminalTheme.mono(11, weight: .bold))
                    .foregroundStyle(TerminalTheme.primaryText)
                    .lineLimit(1)
                Spacer()
                Text("ch \(book.lastChapterIndex + 1) · \(Int(book.progress * 100))%")
                    .font(TerminalTheme.mono(10))
                    .foregroundStyle(TerminalTheme.accentOrange)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .overlay(CornerBracketsShape(length: 6).stroke(TerminalTheme.accentOrange.opacity(0.65), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

/// Collapsible search and sort bar for the saved library.
public struct LibrarySearchSortBar: View {
    @Binding public var query: String
    @Binding public var sortOption: LibrarySortOption

    public init(query: Binding<String>, sortOption: Binding<LibrarySortOption>) {
        self._query = query
        self._sortOption = sortOption
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField("filter library...", text: $query)
                    .font(TerminalTheme.mono(11))
                    .foregroundStyle(TerminalTheme.primaryText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(7)
                    .overlay(CornerBracketsShape(length: 5).stroke(TerminalTheme.border, lineWidth: 1))
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11))
                            .foregroundStyle(TerminalTheme.dimText)
                            .padding(7)
                            .overlay(CornerBracketsShape(length: 4).stroke(TerminalTheme.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(LibrarySortOption.allCases) { opt in
                        let active = sortOption == opt
                        Button(opt.rawValue) { sortOption = opt }
                            .font(TerminalTheme.mono(10, weight: active ? .bold : .regular))
                            .foregroundStyle(active ? TerminalTheme.accentOrange : TerminalTheme.dimText)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .overlay(CornerBracketsShape(length: 4).stroke(active ? TerminalTheme.accentOrange : TerminalTheme.border, lineWidth: 1))
                            .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}
