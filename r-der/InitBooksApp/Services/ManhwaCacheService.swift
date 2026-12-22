import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// Optimizes and caches manhwa chapter panels (~1-2 MB per chapter via 760px HEIC + adaptive budget).
public enum ManhwaCacheService {
    private static let maxCacheBytes: Int = 250 * 1024 * 1024
    private static let maxPanelWidth: CGFloat = 760
    private static let targetChapterBytes: Int = 1_500_000

    public static var cacheRoot: URL {
        let dir = LibraryService.libraryDirectory.appendingPathComponent("ManhwaCache", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    public static func chapterDirectory(bookID: UUID, chapterURLString: String) -> URL {
        let hash = stableHexHash(chapterURLString)
        return cacheRoot
            .appendingPathComponent(bookID.uuidString, isDirectory: true)
            .appendingPathComponent(hash, isDirectory: true)
    }

    private static func stableHexHash(_ input: String) -> String {
        var hash: UInt64 = 14695981039346656037
        for byte in input.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return String(hash, radix: 16)
    }

    public static func savedPanelFiles(bookID: UUID, chapterURLString: String) -> [URL] {
        let dir = chapterDirectory(bookID: bookID, chapterURLString: chapterURLString)
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else {
            return []
        }
        return files.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    public static func saveOptimizedChapter(
        bookID: UUID,
        chapterURLString: String,
        panelURLs: [URL]
    ) async -> Int {
        _ = await saveOptimizedChapterWithBytes(
            bookID: bookID,
            chapterURLString: chapterURLString,
            panelURLs: panelURLs
        )
        return savedPanelFiles(bookID: bookID, chapterURLString: chapterURLString).count
    }

    /// Downloads panels with bounded concurrency (max 3) and returns total compressed bytes written.
    public static func saveOptimizedChapterWithBytes(
        bookID: UUID,
        chapterURLString: String,
        panelURLs: [URL]
    ) async -> Int {
        let dir = chapterDirectory(bookID: bookID, chapterURLString: chapterURLString)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let perPanelBudget = max(18_000, targetChapterBytes / max(1, panelURLs.count))
        var totalBytes = 0

        await withTaskGroup(of: Int.self) { group in
            var active = 0
            for (idx, url) in panelURLs.enumerated() {
                if active >= 3, let bytes = await group.next() {
                    totalBytes += bytes
                    active -= 1
                }
                active += 1
                group.addTask {
                    guard let (data, _) = try? await URLSession.shared.data(from: url),
                          let optimized = compressPanelData(data, maxBytes: perPanelBudget) else { return 0 }
                    let fileName = String(format: "%04d.heic", idx)
                    let dest = dir.appendingPathComponent(fileName)
                    if (try? optimized.write(to: dest)) != nil {
                        return optimized.count
                    }
                    return 0
                }
            }
            for await bytes in group {
                totalBytes += bytes
            }
        }
        trimCacheIfNeeded()
        return totalBytes
    }

    /// Downscales to <= 760px width and encodes as HEIC within `maxBytes` (target ~1-2 MB/chapter).
    public static func compressPanelData(_ rawData: Data, maxBytes: Int = 45_000) -> Data? {
        guard let image = UIImage(data: rawData) else { return nil }
        let resized: UIImage
        if image.size.width > maxPanelWidth {
            let scale = maxPanelWidth / image.size.width
            let newSize = CGSize(width: maxPanelWidth, height: image.size.height * scale)
            let renderer = UIGraphicsImageRenderer(size: newSize)
            resized = renderer.image { _ in
                image.draw(in: CGRect(origin: .zero, size: newSize))
            }
        } else {
            resized = image
        }

        if let cgImage = resized.cgImage {
            for quality in [0.55, 0.42, 0.30] {
                let mutable = NSMutableData()
                if let dest = CGImageDestinationCreateWithData(mutable, UTType.heic.identifier as CFString, 1, nil) {
                    let options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
                    CGImageDestinationAddImage(dest, cgImage, options as CFDictionary)
                    if CGImageDestinationFinalize(dest) {
                        let data = mutable as Data
                        if data.count <= maxBytes || quality == 0.30 {
                            return data
                        }
                    }
                }
            }
        }
        return resized.jpegData(compressionQuality: 0.48)
    }

    public static func totalCacheBytes() -> Int {
        guard let enumerator = FileManager.default.enumerator(
            at: cacheRoot,
            includingPropertiesForKeys: [.fileSizeKey]
        ) else { return 0 }
        var total = 0
        for case let url as URL in enumerator {
            if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                total += size
            }
        }
        return total
    }

    public static func clearAllCache() {
        try? FileManager.default.removeItem(at: cacheRoot)
    }

    private static func trimCacheIfNeeded() {
        guard totalCacheBytes() > maxCacheBytes,
              let enumerator = FileManager.default.enumerator(
                at: cacheRoot,
                includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]
              ) else { return }

        var files: [(url: URL, date: Date, size: Int)] = []
        for case let url as URL in enumerator {
            guard let vals = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]),
                  vals.isRegularFile == true else { continue }
            files.append((url, vals.contentModificationDate ?? .distantPast, vals.fileSize ?? 0))
        }
        files.sort { $0.date < $1.date }
        var currentTotal = files.reduce(0) { $0 + $1.size }
        for item in files where currentTotal > maxCacheBytes {
            try? FileManager.default.removeItem(at: item.url)
            currentTotal -= item.size
        }
    }
}
