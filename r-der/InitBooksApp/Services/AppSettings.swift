import Foundation
import SwiftUI

/// User preferences persisted in UserDefaults.
@Observable
public final class AppSettings {
    public var dailyGoalMinutes: Int {
        didSet { UserDefaults.standard.set(dailyGoalMinutes, forKey: "dailyGoalMinutes") }
    }
    public var readerUseSerif: Bool {
        didSet { UserDefaults.standard.set(readerUseSerif, forKey: "readerUseSerif") }
    }
    public var readerFontSize: Double {
        didSet { UserDefaults.standard.set(readerFontSize, forKey: "readerFontSize") }
    }
    public var readerMargin: Double {
        didSet { UserDefaults.standard.set(readerMargin, forKey: "readerMargin") }
    }
    public var readerThemeRaw: String {
        didSet { UserDefaults.standard.set(readerThemeRaw, forKey: "readerThemeRaw") }
    }
    public var reminderEnabled: Bool {
        didSet { UserDefaults.standard.set(reminderEnabled, forKey: "reminderEnabled") }
    }
    public var reminderHour: Int {
        didSet { UserDefaults.standard.set(reminderHour, forKey: "reminderHour") }
    }
    public var reminderMinute: Int {
        didSet { UserDefaults.standard.set(reminderMinute, forKey: "reminderMinute") }
    }
    public var displayName: String {
        didSet { UserDefaults.standard.set(displayName, forKey: "displayName") }
    }
    public var selectedNovelSourceRaw: String {
        didSet { UserDefaults.standard.set(selectedNovelSourceRaw, forKey: "selectedNovelSourceRaw") }
    }
    public var selectedManhwaSourcesRaw: String {
        didSet { UserDefaults.standard.set(selectedManhwaSourcesRaw, forKey: "selectedManhwaSourcesRaw") }
    }
    public var chapterNotificationsEnabled: Bool {
        didSet { UserDefaults.standard.set(chapterNotificationsEnabled, forKey: "chapterNotificationsEnabled") }
    }
    /// Ephemeral 18+ mode (in-memory only — resets to false when the app closes).
    public var isAdultMode: Bool = false
    public var selectedAdultSources: Set<AdultManhwaSourceOption> = Set(AdultManhwaSourceOption.allCases)

    public var readerTheme: ReaderTheme {
        get { ReaderTheme(rawValue: readerThemeRaw) ?? .dark }
        set { readerThemeRaw = newValue.rawValue }
    }

    public var dailyGoalSeconds: TimeInterval {
        TimeInterval(max(1, dailyGoalMinutes) * 60)
    }

    public init() {
        let defaults = UserDefaults.standard
        let storedGoal = defaults.integer(forKey: "dailyGoalMinutes")
        self.dailyGoalMinutes = storedGoal > 0 ? storedGoal : 5
        self.readerUseSerif = defaults.bool(forKey: "readerUseSerif")
        let storedSize = defaults.double(forKey: "readerFontSize")
        self.readerFontSize = storedSize > 0 ? storedSize : 16
        let storedMargin = defaults.double(forKey: "readerMargin")
        self.readerMargin = storedMargin > 0 ? storedMargin : 20
        self.readerThemeRaw = defaults.string(forKey: "readerThemeRaw") ?? ReaderTheme.dark.rawValue
        self.reminderEnabled = defaults.bool(forKey: "reminderEnabled")
        self.reminderHour = defaults.object(forKey: "reminderHour") as? Int ?? 21
        self.reminderMinute = defaults.object(forKey: "reminderMinute") as? Int ?? 0
        self.displayName = defaults.string(forKey: "displayName") ?? "reader"
        self.selectedNovelSourceRaw = defaults.string(forKey: "selectedNovelSourceRaw")
            ?? [NovelSourceOption.asuraScans, .gutendex, .opdsCatalog].map(\.rawValue).joined(separator: ",")
        self.selectedManhwaSourcesRaw = defaults.string(forKey: "selectedManhwaSourcesRaw")
            ?? [ManhwaSourceOption.mangaDex, .flameComics, .weebCentral].map(\.rawValue).joined(separator: ",")
        self.chapterNotificationsEnabled = defaults.object(forKey: "chapterNotificationsEnabled") as? Bool ?? true
    }

    public var selectedManhwaSources: Set<ManhwaSourceOption> {
        let parts = selectedManhwaSourcesRaw.split(separator: ",").map { String($0) }
        return Set(parts.compactMap { ManhwaSourceOption(rawValue: $0) })
    }

    public func toggleAdultSource(_ option: AdultManhwaSourceOption) {
        if selectedAdultSources.contains(option) {
            if selectedAdultSources.count > 1 { selectedAdultSources.remove(option) }
        } else {
            selectedAdultSources.insert(option)
        }
    }

    public func toggleManhwaSource(_ option: ManhwaSourceOption) {
        var current = selectedManhwaSources
        if current.contains(option) {
            if current.count > 1 { current.remove(option) }
        } else {
            current.insert(option)
        }
        selectedManhwaSourcesRaw = ManhwaSourceOption.allCases.filter { current.contains($0) }.map(\.rawValue).joined(separator: ",")
    }
    public var selectedNovelSources: Set<NovelSourceOption> {
        let parts = selectedNovelSourceRaw.split(separator: ",").map { String($0) }
        let parsed = Set(parts.compactMap { NovelSourceOption(rawValue: $0) })
        let online = parsed.filter { $0 != .localFiles && $0 != .mangaDex }
        return online.isEmpty ? [.asuraScans, .gutendex, .opdsCatalog] : online
    }

    public func toggleNovelSource(_ option: NovelSourceOption) {
        var current = selectedNovelSources
        if current.contains(option) {
            if current.count > 1 { current.remove(option) }
        } else {
            current.insert(option)
        }
        selectedNovelSourceRaw = NovelSourceOption.onlineCases.filter { current.contains($0) }.map(\.rawValue).joined(separator: ",")
    }

    public var selectedNovelSource: NovelSourceOption {
        selectedNovelSources.first ?? .asuraScans
    }

    public func resetToDefaults() {
        dailyGoalMinutes = 5
        readerUseSerif = false
        readerFontSize = 16
        readerMargin = 20
        readerThemeRaw = ReaderTheme.dark.rawValue
        reminderEnabled = false
        reminderHour = 21
        reminderMinute = 0
        displayName = "reader"
        selectedNovelSourceRaw = NovelSourceOption.onlineCases.map(\.rawValue).joined(separator: ",")
    }
}

public enum LibrarySortOption: String, CaseIterable, Identifiable {
    case recent = "recent"
    case chaptersHigh = "chapters ↓"
    case progress = "progress"
    case title = "a-z"

    public var id: String { rawValue }
}

public enum NovelSourceOption: String, CaseIterable, Identifiable, Hashable {
    case asuraScans = "AsuraScans"
    case gutendex = "Gutendex"
    case opdsCatalog = "Standard Ebooks"
    case localFiles = "Files & iCloud"
    case mangaDex = "MangaDex"

    public static let onlineCases: [NovelSourceOption] = [.asuraScans, .gutendex, .opdsCatalog]

    public var id: String { rawValue }

    public var subtitle: String {
        switch self {
        case .localFiles: return "EPUB & TXT from device"
        case .opdsCatalog: return "Open Atom · curated EPUBs"
        case .gutendex: return "Open JSON · 70k+ Gutenberg EPUBs"
        case .asuraScans: return "Web novels · 20m cooldown"
        case .mangaDex: return "Open API · Korean manhwa"
        }
    }
}

public enum ManhwaSourceOption: String, CaseIterable, Identifiable, Hashable {
    case mangaDex = "MangaDex"
    case flameComics = "FlameComics"
    case weebCentral = "WeebCentral"
    case asuraScans = "AsuraScans"

    public var id: String { rawValue }

    public var subtitle: String {
        switch self {
        case .mangaDex: return "Open API · Korean manhwa"
        case .flameComics: return "Open · Manhwa scanlations"
        case .weebCentral: return "Open · Large manhwa library"
        case .asuraScans: return "Catalog only · Safari chapters"
        }
    }
}

public enum AdultManhwaSourceOption: String, CaseIterable, Identifiable, Hashable {
    case mangaDex18 = "MangaDex 18+"
    case toonily = "Toonily"
    case manhwa18 = "Manhwa18"

    public var id: String { rawValue }
}

public enum AdultCensorshipFilter: String, CaseIterable, Identifiable {
    case all = "all"
    case uncensored = "uncensored"
    case censored = "censored"

    public var id: String { rawValue }
}
