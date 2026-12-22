import InitBooksCore
import SafariServices
import SwiftData
import SwiftUI

/// On-demand browser for OPDS catalogs and AsuraScans with rate-limit and lock protection.
public struct SourceBrowserView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppSettings.self) private var settings

    @Query private var books: [Book]

    public let mediaType: MediaType
    public let onOpenBook: ((Book) -> Void)?

    @State private var opdsEntries: [OPDSEntry] = []
    @State private var isLoading = false
    @State private var statusMessage: String?
    @State private var challengeURL: URL?

    public init(mediaType: MediaType = .manhwa, onOpenBook: ((Book) -> Void)? = nil) {
        self.mediaType = mediaType
        self.onOpenBook = onOpenBook
    }

    public var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(settings.isAdultMode ? "18+ manhwa" : (mediaType == .manhwa ? "manhwa sources" : "novel sources"))
                        .font(TerminalTheme.mono(15, weight: .bold))
                        .foregroundStyle(TerminalTheme.primaryText)
                    Spacer()
                    Button("close") { dismiss() }
                        .font(TerminalTheme.mono(12, weight: .semibold))
                        .foregroundStyle(TerminalTheme.accentOrange)
                }

                if let statusMessage {
                    Text(statusMessage)
                        .font(TerminalTheme.mono(11))
                        .foregroundStyle(TerminalTheme.accentOrange)
                }

                if settings.isAdultMode {
                    AdultManhwaBrowserView { book in
                        dismiss()
                        onOpenBook?(book)
                    }
                } else if mediaType == .manhwa {
                    MangaDexCatalogBrowserView { book in
                        dismiss()
                        onOpenBook?(book)
                    }
                } else {
                    NovelCatalogBrowserView(
                        onChallenge: { blockedURL in
                            challengeURL = blockedURL
                        },
                        onOpenSavedBook: { book in
                            dismiss()
                            onOpenBook?(book)
                        }
                    )
                }

                Spacer()
            }
            .padding(16)
            .background(TerminalTheme.background.ignoresSafeArea())
            .sheet(item: Binding(
                get: { challengeURL.map { SafariItem(url: $0) } },
                set: { challengeURL = $0?.url }
            )) { item in
                SafariView(url: item.url)
            }
        }
    }

    private var opdsBrowser: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                Task { await loadOPDS() }
            } label: {
                Text(isLoading ? "loading..." : "[fetch catalog]")
                    .font(TerminalTheme.mono(12, weight: .semibold))
                    .foregroundStyle(TerminalTheme.accentOrange)
            }
            .disabled(isLoading)

            ScrollView {
                VStack(spacing: 8) {
                    ForEach(opdsEntries) { entry in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.title)
                                    .font(TerminalTheme.mono(13, weight: .semibold))
                                    .foregroundStyle(TerminalTheme.primaryText)
                                Text(entry.author)
                                    .font(TerminalTheme.mono(11))
                                    .foregroundStyle(TerminalTheme.dimText)
                            }
                            Spacer()
                            if let url = entry.epubURL {
                                Button("+ add") {
                                    Task { await downloadOPDSBook(entry: entry, url: url) }
                                }
                                .font(TerminalTheme.mono(12, weight: .semibold))
                                .foregroundStyle(TerminalTheme.accentOrange)
                            }
                        }
                        .padding(10)
                        .overlay(CornerBracketsShape(length: 6).stroke(TerminalTheme.border, lineWidth: 1))
                    }
                }
            }
        }
    }

    private func loadOPDS() async {
        isLoading = true
        statusMessage = nil
        defer { isLoading = false }
        do {
            opdsEntries = try await OPDSCatalogService.fetchCatalog()
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func downloadOPDSBook(entry: OPDSEntry, url: URL) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let data = try await RateLimitedHTTPClient.shared.fetchData(url: url, cacheTTL: 86_400)
            _ = try LibraryService.importEPUBData(
                data,
                fallbackTitle: entry.title,
                context: modelContext,
                existingBooksCount: books.count
            )
            statusMessage = "Imported \(entry.title)"
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}

private struct SafariItem: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

private struct SafariView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }
    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}
