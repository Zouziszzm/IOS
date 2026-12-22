import Foundation

/// Fetches love, unrequited love, and yearning quotes from online APIs with a curated literary fallback.
public enum QuoteService {
    public struct QuotePayload: Sendable, Equatable {
        public let text: String
        public let author: String
        public let source: String
    }

    /// Curated literary fallback quotes on love, unrequited love, and yearning.
    public static let curatedFallback: [QuotePayload] = [
        QuotePayload(text: "Whatever our souls are made of, his and mine are the same.", author: "Emily Brontë", source: "curated"),
        QuotePayload(text: "You pierce my soul. I am half agony, half hope.", author: "Jane Austen", source: "curated"),
        QuotePayload(text: "I have waited for this opportunity for more than half a century, to repeat to you once again my vow of eternal fidelity.", author: "Gabriel García Márquez", source: "curated"),
        QuotePayload(text: "It is a curious thought, but it is only when you see people looking ridiculous that you realize just how much you love them.", author: "Agatha Christie", source: "curated"),
        QuotePayload(text: "If I loved you less, I might be able to talk about it more.", author: "Jane Austen", source: "curated"),
        QuotePayload(text: "To love or have loved, that is enough. Ask nothing further.", author: "Victor Hugo", source: "curated"),
        QuotePayload(text: "I would rather share one lifetime with you than face all the ages of this world alone.", author: "J.R.R. Tolkien", source: "curated"),
        QuotePayload(text: "He was my North, my South, my East and West, my working week and my Sunday rest.", author: "W.H. Auden", source: "curated"),
        QuotePayload(text: "I have not ceased to think of you, not for a single hour, since the day we parted.", author: "Ivan Turgenev", source: "curated"),
        QuotePayload(text: "The heart was made to be broken.", author: "Oscar Wilde", source: "curated"),
        QuotePayload(text: "She had not known before how much one could miss someone who was sitting right across the room.", author: "Anonymous", source: "curated"),
        QuotePayload(text: "I carry your heart with me (I carry it in my heart).", author: "E.E. Cummings", source: "curated")
    ]

    /// Picks a deterministic daily quote from cached/fallback quotes.
    public static func dailyQuote(from cached: [Quote], date: Date = Date(), calendar: Calendar = .current) -> QuotePayload {
        let dayOfYear = calendar.ordinality(of: .day, in: .year, for: date) ?? 1
        let year = calendar.component(.year, from: date)
        let seed = year * 366 + dayOfYear

        if !cached.isEmpty {
            let picked = cached[seed % cached.count]
            return QuotePayload(text: picked.text, author: picked.author, source: picked.source)
        }
        return curatedFallback[seed % curatedFallback.count]
    }

    /// Fetches literary quotes from a valid HTTPS endpoint (falls back gracefully if offline).
    public static func fetchOnlineLoveQuotes(session: URLSession = .shared) async -> [QuotePayload] {
        guard let url = URL(string: "https://dummyjson.com/quotes?limit=20") else {
            return []
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return []
            }
            struct APIResponse: Decodable {
                struct Item: Decodable {
                    let quote: String
                    let author: String
                }
                let quotes: [Item]
            }
            let decoded = try JSONDecoder().decode(APIResponse.self, from: data)
            return decoded.quotes.map { QuotePayload(text: $0.quote, author: $0.author, source: "dummyjson") }
        } catch {
            return []
        }
    }
}
