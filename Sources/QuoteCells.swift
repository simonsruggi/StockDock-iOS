import Combine
import Foundation
import StockDockCore

/// One observable per symbol, nudged only when that symbol's price moves.
///
/// `StockService` and `HyperliquidService` publish as a whole: a view that
/// observes them redraws on every tick of every symbol. A row observing its
/// own cell redraws when its own quote changes, and the list around it is
/// left alone — no diff and no relayout of the other cells every second.
@MainActor
final class QuoteCells {
    static let shared = QuoteCells()

    final class Cell: ObservableObject {
        @Published fileprivate(set) var revision = 0
    }

    private var cells: [String: Cell] = [:]
    private var seen: [String: StockQuote] = [:]
    private var subscriptions: Set<AnyCancellable> = []

    private init() {
        StockService.shared.$quotes
            .sink { [weak self] quotes in self?.update(quotes) }
            .store(in: &subscriptions)
        // The 24/7 price can change any row's price: every cell, at most every
        // 2s (the feed's own coalescing) and only while the feed runs.
        HyperliquidService.shared.$mids
            .dropFirst()
            .sink { [weak self] _ in self?.cells.values.forEach { $0.revision &+= 1 } }
            .store(in: &subscriptions)
    }

    func cell(for symbol: String) -> Cell {
        if let cell = cells[symbol] { return cell }
        let cell = Cell()
        cells[symbol] = cell
        return cell
    }

    private func update(_ quotes: [String: StockQuote]) {
        for (symbol, cell) in cells where quotes[symbol] != seen[symbol] {
            seen[symbol] = quotes[symbol]
            cell.revision &+= 1
        }
    }
}
