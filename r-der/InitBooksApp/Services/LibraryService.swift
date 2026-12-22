import Foundation
import InitBooksCore
import SwiftData

/// Handles importing EPUB/TXT files into the app's local library directory.
public enum LibraryService {
    public static var libraryDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("Library", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    public static func fileURL(for book: Book) -> URL {
        libraryDirectory.appendingPathComponent(book.fileName)
    }

    @MainActor
    public static func importFile(
        from sourceURL: URL,
        categoryName: String = "reading",
        context: ModelContext,
        existingBooksCount: Int
    ) throws -> Book {
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { sourceURL.stopAccessingSecurityScopedResource() }
        }

        let ext = sourceURL.pathExtension.lowercased()
        let format: BookFormat = (ext == "epub") ? .epub : .txt
        let parsed: ParsedBook = (format == .epub)
            ? try EPUBParser.parse(url: sourceURL)
            : try TXTParser.parse(url: sourceURL)

        let storedName = "\(UUID().uuidString).\(format.rawValue)"
        let destination = libraryDirectory.appendingPathComponent(storedName)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: sourceURL, to: destination)

        let colorHex = BookAccentPalette.colorHex(forIndex: existingBooksCount)
        let book = Book(
            title: parsed.title,
            author: parsed.author,
            fileName: storedName,
            format: format,
            colorHex: colorHex,
            categoryName: categoryName,
            totalWords: parsed.totalWords
        )
        context.insert(book)
        ensureCategoryExists(name: categoryName, context: context)
        try context.save()
        return book
    }

    @MainActor
    public static func importEPUBData(
        _ data: Data,
        fallbackTitle: String,
        categoryName: String = "reading",
        context: ModelContext,
        existingBooksCount: Int
    ) throws -> Book {
        let parsed = try EPUBParser.parse(data: data, fallbackTitle: fallbackTitle)
        let storedName = "\(UUID().uuidString).epub"
        let destination = libraryDirectory.appendingPathComponent(storedName)
        try data.write(to: destination)
        let book = Book(
            title: parsed.title,
            author: parsed.author,
            fileName: storedName,
            format: .epub,
            colorHex: BookAccentPalette.colorHex(forIndex: existingBooksCount),
            categoryName: categoryName,
            totalWords: parsed.totalWords
        )
        context.insert(book)
        ensureCategoryExists(name: categoryName, context: context)
        try context.save()
        return book
    }

    @MainActor
    public static func importTextBook(
        title: String,
        author: String,
        text: String,
        categoryName: String = "web",
        coverURLString: String? = nil,
        summary: String? = nil,
        context: ModelContext,
        existingBooksCount: Int
    ) throws -> Book {
        let parsed = try TXTParser.parse(text: text, title: title, author: author)
        let storedName = "\(UUID().uuidString).txt"
        let destination = libraryDirectory.appendingPathComponent(storedName)
        try Data(text.utf8).write(to: destination)
        let book = Book(
            title: parsed.title,
            author: parsed.author,
            fileName: storedName,
            format: .txt,
            colorHex: BookAccentPalette.colorHex(forIndex: existingBooksCount),
            categoryName: categoryName,
            totalWords: parsed.totalWords,
            coverURLString: coverURLString,
            summary: summary
        )
        context.insert(book)
        ensureCategoryExists(name: categoryName, context: context)
        try context.save()
        return book
    }

    @MainActor
    public static func importAsuraNovel(
        title: String,
        author: String = "AsuraScans",
        seriesURLString: String,
        coverURLString: String?,
        summary: String?,
        entries: [StoredChapterEntry],
        categoryName: String = "asura",
        mediaType: MediaType = .novel,
        isAdult: Bool = false,
        context: ModelContext,
        existingBooksCount: Int
    ) throws -> Book {
        let storedName = "\(UUID().uuidString).txt"
        let destination = libraryDirectory.appendingPathComponent(storedName)
        try Data(title.utf8).write(to: destination)

        let totalWords = entries.compactMap(\.content).reduce(0) {
            $0 + $1.split { $0.isWhitespace || $0.isNewline }.count
        }
        let book = Book(
            title: title,
            author: author,
            fileName: storedName,
            format: .txt,
            colorHex: BookAccentPalette.colorHex(forIndex: existingBooksCount),
            categoryName: categoryName,
            totalWords: totalWords,
            coverURLString: coverURLString,
            summary: summary,
            sourceURLString: seriesURLString,
            mediaType: mediaType,
            isAdult: isAdult
        )
        context.insert(book)
        ensureCategoryExists(name: categoryName, context: context)
        saveChapterEntries(entries, for: book.id)
        try context.save()
        return book
    }

    public static func chaptersFileURL(for bookID: UUID) -> URL {
        libraryDirectory.appendingPathComponent("\(bookID.uuidString).chapters.lzfse")
    }

    public static func saveChapterEntries(_ entries: [StoredChapterEntry], for bookID: UUID) {
        if let raw = try? JSONEncoder().encode(entries) as NSData,
           let compressed = try? raw.compressed(using: .lzfse) {
            try? (compressed as Data).write(to: chaptersFileURL(for: bookID))
        }
    }

    public static func loadChapterEntries(for bookID: UUID) -> [StoredChapterEntry]? {
        let compressedURL = chaptersFileURL(for: bookID)
        if let compressedData = try? Data(contentsOf: compressedURL),
           let decompressed = try? (compressedData as NSData).decompressed(using: .lzfse) as Data,
           let entries = try? JSONDecoder().decode([StoredChapterEntry].self, from: decompressed) {
            return entries
        }
        let legacyURL = libraryDirectory.appendingPathComponent("\(bookID.uuidString).chapters.json")
        guard let data = try? Data(contentsOf: legacyURL) else { return nil }
        return try? JSONDecoder().decode([StoredChapterEntry].self, from: data)
    }

    @MainActor
    public static func updateChapterEntries(
        _ entries: [StoredChapterEntry],
        for book: Book,
        context: ModelContext
    ) {
        saveChapterEntries(entries, for: book.id)
        book.totalWords = entries.compactMap(\.content).reduce(0) {
            $0 + $1.split { $0.isWhitespace || $0.isNewline }.count
        }
        try? context.save()
    }

    @MainActor
    public static func ensureCategoryExists(name: String, context: ModelContext) {
        let descriptor = FetchDescriptor<InitBooksCore.Category>(predicate: #Predicate { $0.name == name })
        let existing = (try? context.fetch(descriptor)) ?? []
        if existing.isEmpty {
            let all = (try? context.fetch(FetchDescriptor<InitBooksCore.Category>())) ?? []
            context.insert(InitBooksCore.Category(name: name, sortOrder: all.count))
        }
    }

    @MainActor
    public static func deleteBook(_ book: Book, context: ModelContext) {
        let url = fileURL(for: book)
        try? FileManager.default.removeItem(at: url)
        try? FileManager.default.removeItem(at: chaptersFileURL(for: book.id))
        context.delete(book)
        try? context.save()
    }

    @MainActor
    public static func resetAllLocalData(context: ModelContext) {
        ManhwaCacheService.clearAllCache()
        try? FileManager.default.removeItem(at: libraryDirectory)

        try? context.delete(model: Book.self)
        try? context.delete(model: BookBookmark.self)
        try? context.delete(model: InitBooksCore.Category.self)
        try? context.delete(model: ReadingSession.self)
        try? context.delete(model: DayLog.self)
        try? context.delete(model: StreakState.self)
        try? context.delete(model: Badge.self)
        try? context.delete(model: Quote.self)
        context.insert(StreakState())
        try? context.save()
    }
}
