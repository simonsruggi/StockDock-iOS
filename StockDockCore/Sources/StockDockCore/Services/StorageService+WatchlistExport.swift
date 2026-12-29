import Foundation

extension StorageService {
    /// The watchlist on its own, in the user's order; the Mac app reads and
    /// writes the same file. The key isn't `watchlist` on purpose: up to 1.14.8
    /// `isBackup` takes any file with that key for a full backup, and restoring
    /// one replaces everything on the device.
    struct WatchlistExport: Codable {
        struct Item: Codable {
            var symbol: String
            /// The Mac's custom name for the symbol; this app has none.
            var name: String?
            var type: String?
        }
        var version: Int = 1
        var exportDate: Date
        var watchlistSymbols: [Item]
    }

    public func exportWatchlist() -> Data? {
        let items = watchlist.map { WatchlistExport.Item(symbol: $0, type: symbolType[$0]) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(WatchlistExport(exportDate: Date(), watchlistSymbols: items))
    }

    /// Adds the symbols that aren't in the watchlist yet, after the existing
    /// ones; nothing is removed. Returns how many were added, or nil when `data`
    /// isn't a watchlist export.
    public func importWatchlist(from data: Data) -> Int? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let file = try? decoder.decode(WatchlistExport.self, from: data) else { return nil }
        var known = Set(watchlist)
        var added: [String] = []
        for item in file.watchlistSymbols {
            let symbol = item.symbol.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !symbol.isEmpty else { continue }
            if known.insert(symbol).inserted { added.append(symbol) }
            if type(for: symbol).isEmpty { setType(item.type ?? "", for: symbol) }
        }
        if !added.isEmpty { watchlist += added }
        return added.count
    }
}
