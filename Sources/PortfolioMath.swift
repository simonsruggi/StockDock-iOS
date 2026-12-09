import Foundation
import StockDockCore

/// Valuation helper (mirrors the macOS currency handling).
@MainActor
enum PortfolioMath {
    /// Resolve one holding's FX/price inputs from the live quotes. Market value
    /// uses the *current* rate + display price; cost uses the purchase-date rate
    /// (see `PortfolioValuation` — mirrors the macOS app).
    private static func input(_ h: Holding, stocks: StockService, extendedHours: Bool) -> PortfolioValuation.Input? {
        guard let q = stocks.quotes[h.symbol] else { return nil }
        return PortfolioValuation.Input(
            holding: h,
            price: HyperliquidService.shared.livePrice(for: q, extendedHours: extendedHours),
            rate: stocks.rate(from: q.currency),
            costRate: stocks.costRate(for: h, currency: q.currency))
    }

    /// Full valuation (value / cost / P&L / P&L%) in the preferred currency.
    static func value(of h: Holding, stocks: StockService, extendedHours: Bool) -> HoldingValuation? {
        input(h, stocks: stocks, extendedHours: extendedHours).map(PortfolioValuation.value)
    }

    /// Several holdings valued as one position (the buys of a grouped row):
    /// each lot keeps its own cost rate, so they are summed, not averaged.
    static func value(of holdings: [Holding], stocks: StockService, extendedHours: Bool) -> HoldingValuation? {
        let inputs = holdings.compactMap { input($0, stocks: stocks, extendedHours: extendedHours) }
        guard !inputs.isEmpty else { return nil }
        let t = PortfolioValuation.totals(inputs)
        let pnl = t.value - t.cost
        return HoldingValuation(value: t.value, cost: t.cost, pnl: pnl, pnlPercent: abs(t.cost) >= 0.01 ? pnl / abs(t.cost) * 100 : 0)
    }

    static func totals(of p: Portfolio, stocks: StockService, extendedHours: Bool) -> (value: Double, pnl: Double, costBasis: Double) {
        let inputs = p.holdings.compactMap { input($0, stocks: stocks, extendedHours: extendedHours) }
        let t = PortfolioValuation.totals(inputs)
        return (t.value, t.value - t.cost, t.cost)
    }
}
