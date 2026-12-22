# init.Books

Terminal-inspired iOS 17+ novel reader (EPUB & TXT) built with SwiftUI and SwiftData.

## Structure
- `InitBooksCore/` — Pure Swift package with SwiftData models, EPUB/TXT parsers (`ZipArchive` + `XMLParser`), `StreakEngine` (auto-shield protection), `QuoteService` (online love/yearning quotes + offline fallback), `StatsCalculator`, and `TimeFormatter`.
- `InitBooksApp/` — iOS 17+ SwiftUI application:
  - `DesignSystem/` — `TerminalTheme`, `TermCard`, `TermCheckbox`, `TermBar`, `TermHatchedBar`, `TermPromptLine`, `TermHeader`
  - `Views/Books/` — `BooksTabView`, `BookRowView`, `WeekCalendarStripView`
  - `Views/Reader/` — `ReaderView` + `SessionTracker` (60s idle pause)
  - `Views/Stats/` — `StatsTabView` (ASCII heatmap, block charts, WPM, ETAs)
  - `Views/Profile/` — `ProfileTabView` (badges, levels, Files/iCloud import, reminders)
  - `Views/Quotes/` — `QuoteShareCardView` (`ImageRenderer` PNG export)

## Running Core Tests
```bash
swift test --package-path InitBooksCore
```

## Opening in Xcode
1. Install Xcode 15+ and select it: `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`
2. Create an iOS 17+ App project in Xcode, add `InitBooksCore` as a local Swift Package dependency, and include `InitBooksApp/` sources in the app target.
3. Enable Document Types (`public.epub`, `public.plain-text`) in Info.plist for Files / iCloud Drive / Share Sheet import.
