import Foundation

public enum SourceFetchError: Error, LocalizedError, Equatable {
    case invalidURL
    case rateLimited(host: String, until: Date)
    case challengeDetected(url: URL)
    case httpError(statusCode: Int)
    case lockedChapter(unlocksAt: Date?)
    case emptyResponse

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid source URL."
        case .rateLimited(let host, let until):
            let mins = max(1, Int(ceil(until.timeIntervalSinceNow / 60)))
            return "Rate-limited on \(host). Cooldown active for ~\(mins)m."
        case .challengeDetected:
            return "Site requires browser verification. Open in Safari to continue."
        case .httpError(let code):
            return "HTTP error \(code)."
        case .lockedChapter(let unlocksAt):
            if let unlocksAt {
                let remaining = max(0, Int(unlocksAt.timeIntervalSinceNow))
                return "Chapter is timer-locked (\(TimeFormatter.format(TimeInterval(remaining))) remaining)."
            }
            return "Chapter is currently locked."
        case .emptyResponse:
            return "No readable content returned."
        }
    }
}

/// Sequential, jittered HTTP client with per-host cooldowns and response caching.
public actor RateLimitedHTTPClient {
    public static let shared = RateLimitedHTTPClient()

    private struct CachedEntry {
        let data: Data
        let fetchedAt: Date
        let etag: String?
    }

    private var lastRequestByHost: [String: Date] = [:]
    private var cooldownUntilByHost: [String: Date] = [:]
    private var cache: [URL: CachedEntry] = [:]
    private var logs: [String] = []
    private let session: URLSession

    private static let defaultCooldownSeconds: TimeInterval = 180 // 3 minutes

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func cooldownUntil(for host: String, now: Date = Date()) -> Date? {
        guard let until = cooldownUntilByHost[host], until > now else { return nil }
        return until
    }

    public func getLogs() -> [String] {
        logs
    }

    public func clearCooldown(for host: String) {
        cooldownUntilByHost.removeValue(forKey: host)
    }

    private func appendLog(_ message: String) {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm:ss"
        logs.append("[\(fmt.string(from: Date()))] \(message)")
        if logs.count > 40 {
            logs.removeFirst(logs.count - 40)
        }
    }

    public func cooldownRemaining(for host: String, now: Date = Date()) -> TimeInterval? {
        guard let until = cooldownUntilByHost[host], until > now else { return nil }
        return until.timeIntervalSince(now)
    }

    public func fetchData(
        url: URL,
        cacheTTL: TimeInterval = 900,
        forceRefresh: Bool = false
    ) async throws -> Data {
        let host = url.host ?? "unknown"
        let now = Date()

        if let until = cooldownUntilByHost[host], until > now {
            appendLog("BLOCKED (cooldown) \(url.absoluteString)")
            throw SourceFetchError.rateLimited(host: host, until: until)
        }

        if !forceRefresh, let entry = cache[url], now.timeIntervalSince(entry.fetchedAt) < cacheTTL {
            appendLog("CACHE HIT \(url.absoluteString) (\(entry.data.count)B)")
            return entry.data
        }

        // Enforce sequential 2.5s - 4.0s jittered spacing per host.
        if let last = lastRequestByHost[host] {
            let minGap = Double.random(in: 2.5...4.0)
            let elapsed = now.timeIntervalSince(last)
            if elapsed < minGap {
                try await Task.sleep(for: .seconds(minGap - elapsed))
            }
        }
        lastRequestByHost[host] = Date()

        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("init.Books/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
        if !forceRefresh, let etag = cache[url]?.etag {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }

        appendLog("GET \(url.absoluteString)")
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            appendLog("FAILED \(url.absoluteString): \(error.localizedDescription)")
            throw error
        }
        guard let http = response as? HTTPURLResponse else {
            appendLog("FAILED \(url.absoluteString): empty response")
            throw SourceFetchError.emptyResponse
        }

        if http.statusCode == 304, let cached = cache[url] {
            appendLog("HTTP 304 \(url.absoluteString)")
            cache[url] = CachedEntry(data: cached.data, fetchedAt: Date(), etag: cached.etag)
            return cached.data
        }

        if RateLimitedHTTPClient.isChallengePage(data: data) {
            appendLog("HTTP \(http.statusCode) CHALLENGE \(url.absoluteString)")
            throw SourceFetchError.challengeDetected(url: url)
        }

        if http.statusCode == 429 || http.statusCode == 403 || http.statusCode == 503 {
            let until = Date().addingTimeInterval(Self.defaultCooldownSeconds)
            appendLog("HTTP \(http.statusCode) RATE-LIMIT \(url.absoluteString)")
            cooldownUntilByHost[host] = until
            throw SourceFetchError.rateLimited(host: host, until: until)
        }

        guard (200..<300).contains(http.statusCode) else {
            appendLog("HTTP \(http.statusCode) ERROR \(url.absoluteString)")
            throw SourceFetchError.httpError(statusCode: http.statusCode)
        }

        appendLog("HTTP \(http.statusCode) OK (\(data.count)B)")
        let etag = http.value(forHTTPHeaderField: "ETag")
        cache[url] = CachedEntry(data: data, fetchedAt: Date(), etag: etag)
        return data
    }

    public static func isChallengePage(data: Data) -> Bool {
        guard let body = String(data: data, encoding: .utf8) else { return false }
        return body.localizedCaseInsensitiveContains("_cf_chl_opt")
            || body.localizedCaseInsensitiveContains("challenges.cloudflare.com")
            || body.localizedCaseInsensitiveContains("<title>Just a moment...</title>")
            || body.localizedCaseInsensitiveContains("cf-browser-verification")
    }
}
