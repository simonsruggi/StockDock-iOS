import Foundation
import StockDockCore

/// Everything a watchlist row shows, read by the list and handed down.
///
/// The rows used to observe `StockService`, `StorageService` and the 24/7
/// feed themselves, so any change anywhere — one symbol's tick, the news,
/// a price history landing — redrew every visible row. As a value they redraw
/// only when what they show changes.
struct WatchlistRowModel: Equatable {
    let symbol: String
    /// Nil when the company name is hidden in Settings.
    let name: String?
    let quote: StockQuote?
    let allHours: AllHoursQuote?
    let livePrice: Double
    let display: PriceDisplay
    let source: PriceSource?
    let isStale: Bool
    let showExtendedHours: Bool
    let showAbsoluteChange: Bool
    let showDayRange: Bool
    let show52WeekBar: Bool
    let percentDecimals: Int

    @MainActor
    init(symbol: String, storage: StorageService, stocks: StockService, allHoursService: HyperliquidService) {
        let quote = stocks.quotes[symbol]
        let extended = storage.showExtendedHours
        self.symbol = symbol
        self.quote = quote
        self.name = storage.showCompanyName ? quote?.name.nilIfEmpty : nil
        self.allHours = quote.flatMap { allHoursService.quote(for: $0) }
        self.livePrice = quote.map { allHoursService.livePrice(for: $0, extendedHours: extended) } ?? 0
        self.display = PriceDisplay(symbol: symbol, quote: quote, storage: storage, stocks: stocks)
        self.source = quote.map { PriceSource.of($0, extendedHours: extended) }
        self.isStale = quote?.isStale() ?? false
        self.showExtendedHours = extended
        self.showAbsoluteChange = storage.showAbsoluteChange
        self.showDayRange = storage.showDayRange
        self.show52WeekBar = storage.show52WeekBar
        self.percentDecimals = storage.percentDecimals
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
