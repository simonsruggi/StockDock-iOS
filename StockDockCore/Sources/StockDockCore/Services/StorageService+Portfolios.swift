import Foundation
import SwiftUI  // for Array.move(fromOffsets:toOffset:) / remove(atOffsets:) — cross-platform

extension StorageService {
    public func addToWatchlist(_ symbol: String) {
        guard !watchlist.contains(symbol) else { return }
        watchlist.append(symbol)
    }

    public func removeFromWatchlist(_ symbol: String) {
        watchlist.removeAll { $0 == symbol }
    }

    public func moveWatchlistItem(from source: IndexSet, to destination: Int) {
        let before = watchlist
        watchlist.move(fromOffsets: source, toOffset: destination)
        if watchlist != before { arrangeWatchlist() }
    }

    public func addPortfolio(name: String) {
        portfolios.append(Portfolio(name: name))
    }

    public func renamePortfolio(id: UUID, name: String) {
        guard let index = portfolios.firstIndex(where: { $0.id == id }) else { return }
        portfolios[index].name = name
    }

    /// Appends a holding to a portfolio (by id) on the live store.
    public func addHolding(_ holding: Holding, to portfolioId: UUID) {
        guard let index = portfolios.firstIndex(where: { $0.id == portfolioId }) else { return }
        portfolios[index].holdings.append(holding)
    }

    /// Replaces an existing holding (matched by holding id) in a portfolio.
    /// No-op if the portfolio or holding no longer exists.
    public func updateHolding(_ holding: Holding, in portfolioId: UUID) {
        guard let pIndex = portfolios.firstIndex(where: { $0.id == portfolioId }),
              let hIndex = portfolios[pIndex].holdings.firstIndex(where: { $0.id == holding.id })
        else { return }
        portfolios[pIndex].holdings[hIndex] = holding
    }

    public func deletePortfolio(at offsets: IndexSet) {
        let removedIds = offsets.map { portfolios[$0].id.uuidString }
        portfolios.remove(atOffsets: offsets)
        removedIds.forEach {
            portfolioNotifications[$0] = nil
            portfolioSnapshots[$0] = nil
        }
    }

    public func deletePortfolio(id: UUID) {
        portfolios.removeAll { $0.id == id }
        portfolioNotifications[id.uuidString] = nil
        portfolioSnapshots[id.uuidString] = nil
    }

    public func addHolding(to portfolioId: UUID, symbol: String, quantity: Double, avgPrice: Double, purchaseDate: Date? = nil, leverage: Double? = nil, fees: Double? = nil) {
        guard let index = portfolios.firstIndex(where: { $0.id == portfolioId }) else { return }
        let holding = Holding(symbol: symbol, quantity: quantity, avgPrice: avgPrice, purchaseDate: purchaseDate, leverage: leverage, fees: fees)
        portfolios[index].holdings.append(holding)
    }

    public func removeHolding(from portfolioId: UUID, holdingId: UUID) {
        guard let pIndex = portfolios.firstIndex(where: { $0.id == portfolioId }) else { return }
        portfolios[pIndex].holdings.removeAll { $0.id == holdingId }
    }

    public func updateHolding(in portfolioId: UUID, holdingId: UUID, quantity: Double, avgPrice: Double, purchaseDate: Date? = nil, leverage: Double? = nil, fees: Double? = nil) {
        guard let pIndex = portfolios.firstIndex(where: { $0.id == portfolioId }),
              let hIndex = portfolios[pIndex].holdings.firstIndex(where: { $0.id == holdingId })
        else { return }
        portfolios[pIndex].holdings[hIndex].quantity = quantity
        portfolios[pIndex].holdings[hIndex].avgPrice = avgPrice
        portfolios[pIndex].holdings[hIndex].purchaseDate = purchaseDate
        portfolios[pIndex].holdings[hIndex].leverage = leverage
        portfolios[pIndex].holdings[hIndex].fees = fees
    }
}
