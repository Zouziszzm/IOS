import InitBooksCore
import SwiftUI

/// Split chapter badge shown beside the source badge on cover cards.
/// Top line shows the highest chapter (including locked); bottom line shows the highest unlocked chapter when applicable.
public struct ManhwaChapterBadge: View {
    public let latestChapter: String?
    public let latestUnlockedChapter: String?

    public init(latestChapter: String?, latestUnlockedChapter: String? = nil) {
        self.latestChapter = latestChapter
        self.latestUnlockedChapter = latestUnlockedChapter
    }

    public var body: some View {
        if let latestChapter, !latestChapter.isEmpty {
            VStack(alignment: .trailing, spacing: 1) {
                Text("ch \(latestChapter)")
                    .font(TerminalTheme.mono(8, weight: .bold))
                    .foregroundStyle(TerminalTheme.primaryText)
                if let unlocked = latestUnlockedChapter, !unlocked.isEmpty {
                    Text(unlocked)
                        .font(TerminalTheme.mono(8, weight: .bold))
                        .foregroundStyle(TerminalTheme.accentOrange)
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .background(TerminalTheme.background.opacity(0.9))
            .overlay(RoundedRectangle(cornerRadius: 2).stroke(TerminalTheme.border.opacity(0.8), lineWidth: 0.5))
        }
    }
}

/// Terminal-styled prev/next pagination bar for catalog browsers.
public struct CatalogPaginationBar: View {
    public let currentPage: Int
    public let hasNextPage: Bool
    public let isLoading: Bool
    public let onPrev: () -> Void
    public let onNext: () -> Void

    public init(
        currentPage: Int,
        hasNextPage: Bool,
        isLoading: Bool,
        onPrev: @escaping () -> Void,
        onNext: @escaping () -> Void
    ) {
        self.currentPage = currentPage
        self.hasNextPage = hasNextPage
        self.isLoading = isLoading
        self.onPrev = onPrev
        self.onNext = onNext
    }

    public var body: some View {
        HStack(spacing: 12) {
            Button(action: onPrev) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left").font(.system(size: 10, weight: .bold))
                    Text("prev")
                }
                .font(TerminalTheme.mono(11, weight: .semibold))
                .foregroundStyle(currentPage > 1 && !isLoading ? TerminalTheme.accentOrange : TerminalTheme.dimText.opacity(0.5))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .overlay(CornerBracketsShape(length: 4).stroke(
                    currentPage > 1 && !isLoading ? TerminalTheme.accentOrange : TerminalTheme.border,
                    lineWidth: 1
                ))
            }
            .buttonStyle(.plain)
            .disabled(currentPage <= 1 || isLoading)

            Spacer()

            Text("page \(currentPage)")
                .font(TerminalTheme.mono(11, weight: .semibold))
                .foregroundStyle(TerminalTheme.dimText)

            Spacer()

            Button(action: onNext) {
                HStack(spacing: 4) {
                    Text("next")
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                }
                .font(TerminalTheme.mono(11, weight: .semibold))
                .foregroundStyle(hasNextPage && !isLoading ? TerminalTheme.accentOrange : TerminalTheme.dimText.opacity(0.5))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .overlay(CornerBracketsShape(length: 4).stroke(
                    hasNextPage && !isLoading ? TerminalTheme.accentOrange : TerminalTheme.border,
                    lineWidth: 1
                ))
            }
            .buttonStyle(.plain)
            .disabled(!hasNextPage || isLoading)
        }
        .padding(.top, 8)
        .padding(.bottom, 4)
    }
}

/// Unified multi-source filter bar supporting sort, multi-select status, and multi-select normalized genres.
public struct ManhwaMultiFilterBar: View {
    @Binding public var selectedSort: ManhwaSortOption
    @Binding public var selectedChapterFilter: ManhwaChapterFilter
    @Binding public var selectedStatuses: Set<String>
    @Binding public var selectedGenres: Set<String>
    public let availableGenres: [String]
    public let onServerFilterChanged: () -> Void
    public let onClearAll: () -> Void

    private let statuses = ["ongoing", "completed", "hiatus", "cancelled"]

    public init(
        selectedSort: Binding<ManhwaSortOption>,
        selectedChapterFilter: Binding<ManhwaChapterFilter> = .constant(.all),
        selectedStatuses: Binding<Set<String>>,
        selectedGenres: Binding<Set<String>>,
        availableGenres: [String],
        onServerFilterChanged: @escaping () -> Void,
        onClearAll: @escaping () -> Void
    ) {
        self._selectedSort = selectedSort
        self._selectedChapterFilter = selectedChapterFilter
        self._selectedStatuses = selectedStatuses
        self._selectedGenres = selectedGenres
        self.availableGenres = availableGenres
        self.onServerFilterChanged = onServerFilterChanged
        self.onClearAll = onClearAll
    }

    private var hasActiveFilters: Bool {
        selectedSort != .popular || selectedChapterFilter != .all || !selectedStatuses.isEmpty || !selectedGenres.isEmpty
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(ManhwaSortOption.allCases) { option in
                            let active = selectedSort == option
                            Button(option.rawValue) {
                                if selectedSort != option {
                                    selectedSort = option
                                    onServerFilterChanged()
                                }
                            }
                            .font(TerminalTheme.mono(10, weight: active ? .bold : .regular))
                            .foregroundStyle(active ? TerminalTheme.accentOrange : TerminalTheme.dimText)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .overlay(CornerBracketsShape(length: 4).stroke(
                                active ? TerminalTheme.accentOrange : TerminalTheme.border,
                                lineWidth: 1
                            ))
                            .buttonStyle(.plain)
                        }
                    }
                }
                if hasActiveFilters {
                    Button("clear", action: onClearAll)
                        .font(TerminalTheme.mono(10, weight: .semibold))
                        .foregroundStyle(TerminalTheme.accentOrange)
                        .buttonStyle(.plain)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    let allStatusActive = selectedStatuses.isEmpty
                    Button("all") {
                        if !selectedStatuses.isEmpty {
                            selectedStatuses.removeAll()
                            onServerFilterChanged()
                        }
                    }
                    .font(TerminalTheme.mono(11, weight: allStatusActive ? .bold : .regular))
                    .foregroundStyle(allStatusActive ? TerminalTheme.accentOrange : TerminalTheme.dimText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .overlay(CornerBracketsShape(length: 4).stroke(
                        allStatusActive ? TerminalTheme.accentOrange : TerminalTheme.border,
                        lineWidth: 1
                    ))
                    .buttonStyle(.plain)

                    ForEach(statuses, id: \.self) { status in
                        let active = selectedStatuses.contains(status)
                        Button(status) {
                            if active { selectedStatuses.remove(status) } else { selectedStatuses.insert(status) }
                            onServerFilterChanged()
                        }
                        .font(TerminalTheme.mono(11, weight: active ? .bold : .regular))
                        .foregroundStyle(active ? TerminalTheme.accentOrange : TerminalTheme.dimText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .overlay(CornerBracketsShape(length: 4).stroke(
                            active ? TerminalTheme.accentOrange : TerminalTheme.border,
                            lineWidth: 1
                        ))
                        .buttonStyle(.plain)
                    }
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(ManhwaChapterFilter.allCases) { chip in
                        let active = selectedChapterFilter == chip
                        Button(chip.rawValue) {
                            selectedChapterFilter = chip
                        }
                        .font(TerminalTheme.mono(10, weight: active ? .bold : .regular))
                        .foregroundStyle(active ? TerminalTheme.accentOrange : TerminalTheme.dimText)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .overlay(CornerBracketsShape(length: 4).stroke(
                            active ? TerminalTheme.accentOrange : TerminalTheme.border,
                            lineWidth: 1
                        ))
                        .buttonStyle(.plain)
                    }
                }
            }

            if !availableGenres.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        let allGenresActive = selectedGenres.isEmpty
                        Button("all tags") {
                            selectedGenres.removeAll()
                        }
                        .font(TerminalTheme.mono(10, weight: allGenresActive ? .bold : .regular))
                        .foregroundStyle(allGenresActive ? TerminalTheme.accentOrange : TerminalTheme.dimText)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .overlay(CornerBracketsShape(length: 4).stroke(
                            allGenresActive ? TerminalTheme.accentOrange : TerminalTheme.border,
                            lineWidth: 1
                        ))
                        .buttonStyle(.plain)

                        ForEach(availableGenres, id: \.self) { genre in
                            let active = selectedGenres.contains(genre)
                            Button(genre) {
                                if active { selectedGenres.remove(genre) } else { selectedGenres.insert(genre) }
                            }
                            .font(TerminalTheme.mono(10, weight: active ? .bold : .regular))
                            .foregroundStyle(active ? TerminalTheme.accentOrange : TerminalTheme.dimText)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .overlay(CornerBracketsShape(length: 4).stroke(
                                active ? TerminalTheme.accentOrange : TerminalTheme.border,
                                lineWidth: 1
                            ))
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }
}

/// Detail popup sheet that lazily loads description and chapter counts from the source when missing from catalog responses.
public struct ManhwaDetailPopupSheet: View {
    public let sourceName: String
    public let summary: AsuraNovelSummary
    public let isSelected: Bool
    public let isAlreadySaved: Bool
    public let isAdultOnly: Bool
    public let onToggleSelect: () -> Void
    public let onOpenInReader: (() -> Void)?
    public let onClose: () -> Void
    public let onDetailResolved: (ManhwaSeriesDetail) -> Void

    @State private var descriptionText: String
    @State private var latestChapter: String?
    @State private var latestUnlockedChapter: String?
    @State private var isLoadingDetails = false

    public init(
        sourceName: String,
        summary: AsuraNovelSummary,
        isSelected: Bool,
        isAlreadySaved: Bool = false,
        isAdultOnly: Bool = false,
        onToggleSelect: @escaping () -> Void,
        onOpenInReader: (() -> Void)? = nil,
        onClose: @escaping () -> Void,
        onDetailResolved: @escaping (ManhwaSeriesDetail) -> Void
    ) {
        self.sourceName = sourceName
        self.summary = summary
        self.isSelected = isSelected
        self.isAlreadySaved = isAlreadySaved
        self.isAdultOnly = isAdultOnly
        self.onToggleSelect = onToggleSelect
        self.onOpenInReader = onOpenInReader
        self.onClose = onClose
        self.onDetailResolved = onDetailResolved
        self._descriptionText = State(initialValue: summary.description)
        self._latestChapter = State(initialValue: summary.latestChapter)
        self._latestUnlockedChapter = State(initialValue: summary.latestUnlockedChapter)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(summary.title)
                    .font(TerminalTheme.mono(14, weight: .bold))
                    .foregroundStyle(TerminalTheme.primaryText)
                Spacer()
                Button("close", action: onClose)
                    .font(TerminalTheme.mono(12, weight: .semibold))
                    .foregroundStyle(TerminalTheme.accentOrange)
            }

            HStack(spacing: 8) {
                Text("source: \(sourceName)\(isAdultOnly ? " · online stream only" : "")")
                    .font(TerminalTheme.mono(11))
                    .foregroundStyle(TerminalTheme.dimText)
                if let latestChapter {
                    let chLabel = latestUnlockedChapter.map { "ch \(latestChapter) (open \($0))" } ?? "ch \(latestChapter)"
                    Text("· \(chLabel)")
                        .font(TerminalTheme.mono(11, weight: .semibold))
                        .foregroundStyle(TerminalTheme.accentOrange)
                }
            }

            if !summary.genres.isEmpty {
                Text(summary.genres.prefix(6).joined(separator: " · "))
                    .font(TerminalTheme.mono(10))
                    .foregroundStyle(TerminalTheme.dimText)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let coverURL = summary.coverURL {
                        RemoteImageView(url: coverURL, contentMode: .fit)
                            .frame(maxWidth: .infinity, maxHeight: 240)
                    }
                    if isLoadingDetails && descriptionText.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            RoundedRectangle(cornerRadius: 2).fill(TerminalTheme.border).frame(height: 11)
                            RoundedRectangle(cornerRadius: 2).fill(TerminalTheme.border).frame(height: 11).padding(.trailing, 24)
                            RoundedRectangle(cornerRadius: 2).fill(TerminalTheme.border).frame(height: 11).padding(.trailing, 56)
                        }
                        .skeletonPulse()
                    } else if !descriptionText.isEmpty {
                        Text(descriptionText)
                            .font(TerminalTheme.mono(11))
                            .foregroundStyle(TerminalTheme.dimText)
                    } else {
                        Text("No description provided by source.")
                            .font(TerminalTheme.mono(11))
                            .foregroundStyle(TerminalTheme.dimText.opacity(0.7))
                    }
                }
            }

            HStack(spacing: 10) {
                if isAlreadySaved, let onOpenInReader {
                    Button {
                        onOpenInReader()
                    } label: {
                        Text("open in reader")
                            .font(TerminalTheme.mono(12, weight: .bold))
                            .foregroundStyle(TerminalTheme.primaryText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .overlay(CornerBracketsShape(length: 5).stroke(Color(hex: "#C4B5FD"), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    onToggleSelect()
                    onClose()
                } label: {
                    Text(isSelected ? "deselect" : (isAlreadySaved ? "select anyway" : "select"))
                        .font(TerminalTheme.mono(12, weight: .bold))
                        .foregroundStyle(TerminalTheme.accentOrange)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .overlay(CornerBracketsShape(length: 5).stroke(TerminalTheme.accentOrange, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(TerminalTheme.background.ignoresSafeArea())
        .task(id: summary.seriesURL) {
            guard descriptionText.isEmpty || latestChapter == nil else { return }
            isLoadingDetails = true
            defer { isLoadingDetails = false }
            if let detail = try? await ManhwaSourceRouter.fetchSeriesDetail(seriesURL: summary.seriesURL) {
                if !detail.description.isEmpty {
                    descriptionText = detail.description
                }
                if let ch = detail.latestChapter {
                    latestChapter = ch
                }
                if let unlocked = detail.latestUnlockedChapter {
                    latestUnlockedChapter = unlocked
                }
                onDetailResolved(detail)
            }
        }
    }
}
