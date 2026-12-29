import Foundation
import StockDockCore

/// Display order and filtering of the watchlist rows, per `storage.watchlistSort`
/// and the local filter box.
@MainActor
enum WatchlistOrdering {
    /// Watchlist symbols in the order they should be displayed, per `storage.watchlistSort`.
    static func sortedSymbols(storage: StorageService, stocks: StockService) -> [String] {
        switch storage.watchlistSort {
        case "alpha":
            return storage.watchlist.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        case "type":
            return storage.watchlist.sorted { a, b in
                let ta = storage.type(for: a)
                let tb = storage.type(for: b)
                if ta != tb { return ta.localizedCaseInsensitiveCompare(tb) == .orderedAscending }
                return a.localizedCaseInsensitiveCompare(b) == .orderedAscending
            }
        case "performance":
            // During pre/post market the meaningful move is the extended-hours
            // one — sorting on `changePercent` alone froze the ranking at the
            // regular close. `sortedByExtendedPercent` (shared with macOS, and
            // already covered by ExtendedHoursSortTests) sinks rows with no
            // extended quote to the bottom instead of scattering them.
            let useExtended = storage.showExtendedHours
            return StorageService.sortedByExtendedPercent(storage.watchlist, ascending: false) { symbol in
                guard let quote = stocks.quotes[symbol] else { return nil }
                if let allHours = HyperliquidService.shared.quote(for: quote) { return allHours.changePercent }
                if useExtended, quote.isExtendedHours(), let ext = quote.extendedChangePercent() {
                    return ext
                }
                return quote.changePercent
            }
        default:
            return storage.watchlist
        }
    }

    /// `symbols` narrowed by the local filter box, matching symbol, company
    /// name or ISIN case-insensitively. Separate from the "add symbol" search
    /// sheet — this only hides/shows rows already on the watchlist.
    static func filter(_ symbols: [String], by text: String,
                       storage: StorageService, stocks: StockService) -> [String] {
        guard !text.isEmpty else { return symbols }
        return symbols.filter { symbol in
            if symbol.localizedCaseInsensitiveContains(text) { return true }
            if let name = stocks.quotes[symbol]?.name, name.localizedCaseInsensitiveContains(text) { return true }
            if let isin = storage.isinMap[symbol], isin.localizedCaseInsensitiveContains(text) { return true }
            return false
        }
    }

    static func sortLabel(for mode: String) -> String {
        switch mode {
        case "alpha": return "A–Z"
        case "type": return String(localized: "Type")
        case "performance": return String(localized: "Performance")
        default: return String(localized: "Manual")
        }
    }
}
