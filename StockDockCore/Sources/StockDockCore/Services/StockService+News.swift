import Foundation

extension StockService {
    public func search(query: String) async -> [SearchResult] {
        guard !query.isEmpty else { return [] }
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        guard let url = URL(string: "https://query2.finance.yahoo.com/v1/finance/search?q=\(encoded)&quotesCount=10&newsCount=0") else { return [] }

        do {
            let (data, _) = try await session.data(from: url)
            let response = try JSONDecoder().decode(YahooSearchResponse.self, from: data)
            return response.quotes
        } catch {
            return []
        }
    }

    // MARK: - Finance News (Home tab)

    /// Refresh the Home news feed. Pulls stories related to the user's tracked
    /// symbols (or general market news when nothing is tracked), from the same
    /// Yahoo search endpoint used for quote lookup — no API key required.
    /// Throttled to at most once every 5 minutes unless `force` is set.
    public func refreshNews(storageService: StorageService, force: Bool = false) async {
        if !force, !news.isEmpty, let last = lastNewsFetch,
           Date().timeIntervalSince(last) < 300 {
            return
        }
        isLoadingNews = true
        defer { isLoadingNews = false }

        let symbols = Self.collectSymbols(storageService: storageService).sorted()
        // The window rotates: taking `prefix(6)` of an alphabetically sorted
        // list meant a 30-symbol watchlist only ever produced news for the same
        // six, and the other 24 never surfaced a single story.
        let window = Self.newsWindow(symbols, offset: newsRotation, size: 6)
        newsRotation &+= 6

        // Seed with what's already on screen so the rotating window *accumulates*
        // coverage instead of swapping the whole feed out every five minutes.
        // Stories of symbols no longer tracked go.
        var collected = force ? [] : news.filter { $0.sourceSymbol.map(symbols.contains) ?? symbols.isEmpty }
        var seen = Set(collected.map(\.id))
        var lastError: Error?
        await withTaskGroup(of: Result<[NewsArticle], Error>.self) { group in
            if symbols.isEmpty {
                group.addTask { [weak self] in
                    do { return .success(try await self?.fetchNews(query: "stock market") ?? []) } catch { return .failure(error) }
                }
            }
            for symbol in window {
                let name = quotes[symbol]?.name
                group.addTask { [weak self] in
                    do { return .success(try await self?.stories(about: symbol, name: name) ?? []) } catch { return .failure(error) }
                }
            }
            for await result in group {
                guard case .success(let chunk) = result else {
                    if case .failure(let error) = result { lastError = error }
                    continue
                }
                for article in chunk where !article.link.isEmpty && seen.insert(article.id).inserted {
                    collected.append(article)
                }
            }
        }
        collected.sort { $0.publishTime > $1.publishTime }
        // An empty result after a failed fetch used to render as "No news yet —
        // add stocks to your watchlist", which is wrong and confusing when the
        // watchlist is full and the network is simply down.
        if collected.isEmpty, let error = lastError {
            newsProblem = Self.problem(for: error)
        } else {
            newsProblem = nil
            news = Array(collected.prefix(40))
            lastNewsFetch = Date()
        }
    }

    /// `size` symbols starting at `offset`, wrapping around the end of the
    /// list, so every tracked symbol gets its turn. Never returns duplicates
    /// when the list is shorter than the window.
    nonisolated static func newsWindow(_ symbols: [String], offset: Int, size: Int) -> [String] {
        guard !symbols.isEmpty else { return [] }
        guard symbols.count > size else { return symbols }
        let start = ((offset % symbols.count) + symbols.count) % symbols.count
        return (0..<size).map { symbols[(start + $0) % symbols.count] }
    }
}
