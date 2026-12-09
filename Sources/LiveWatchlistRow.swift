import SwiftUI
import StockDockCore

/// A watchlist row that follows its own symbol's cell in `QuoteCells`, so a
/// tick redraws this row alone.
struct LiveWatchlistRow: View {
    let symbol: String
    @ObservedObject var cell: QuoteCells.Cell
    @EnvironmentObject private var storage: StorageService

    var body: some View {
        WatchlistRow(model: WatchlistRowModel(symbol: symbol, storage: storage, stocks: .shared,
                                              allHoursService: .shared))
            .equatable()
    }
}
