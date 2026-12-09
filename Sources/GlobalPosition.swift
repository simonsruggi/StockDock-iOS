import Foundation
import StockDockCore

/// Global average buy price (US-23, ported from macOS).
///
/// One row per symbol: the quantity-weighted average buy price aggregated
/// across ALL portfolios, plus the current price return vs. that average.
struct GlobalPosition: Identifiable {
    let id: String            // symbol
    let avgPrice: String      // weighted avg buy price, already formatted
    let currentPrice: String  // latest quote price, already formatted
    let pct: Double           // price return vs. avg (position-direction aware)
    let value: Double         // market value (preferred currency), for sorting
    let pnl: Double           // unrealised P&L (preferred currency), same math as the portfolios
    let cost: Double          // total paid, Σ qty·avg (preferred currency)
    let quantity: Double      // net quantity across portfolios (negative = short)
    let name: String          // company name from the quote
    let source: PriceSource   // session the current price comes from
    var symbol: String { id }

    /// Per-symbol weighted-average buy price across all portfolios (`Σ qty·avg / Σ qty`),
    /// with the current price return vs. that average. Sorted by market value.
    /// Short positions flip the return sign. Mirrors the macOS `globalPositions`.
    @MainActor
    static func all(storage: StorageService, stocks: StockService) -> [GlobalPosition] {
        var qty: [String: Double] = [:]
        var qtyPrice: [String: Double] = [:]
        var pnl: [String: Double] = [:]
        for portfolio in storage.portfolios {
            for h in portfolio.holdings {
                qty[h.symbol, default: 0] += h.quantity
                qtyPrice[h.symbol, default: 0] += h.quantity * h.avgPrice
                if let v = PortfolioMath.value(of: h, stocks: stocks, extendedHours: storage.showExtendedHours) {
                    pnl[h.symbol, default: 0] += v.pnl
                }
            }
        }
        return qty.compactMap { symbol, q -> GlobalPosition? in
            guard abs(q) >= 1e-9, let quote = stocks.quotes[symbol] else { return nil }
            let avg = qtyPrice[symbol, default: 0] / q
            let price = HyperliquidService.shared.livePrice(for: quote, extendedHours: storage.showExtendedHours)
            let rawPct = abs(avg) >= 1e-6 ? (price / avg - 1) * 100 : 0
            // A short position gains when the price falls, so flip the sign.
            let pct = q >= 0 ? rawPct : -rawPct
            // These rows used to pick the currency *symbol* from the "Stock price
            // currency" setting while leaving the value in the quote's own
            // currency — labelling a dollar figure with a €. PriceDisplay
            // converts and labels together, so they can't drift apart again.
            let display = PriceDisplay(symbol: symbol, quote: quote, storage: storage, stocks: stocks)
            let value = abs(price * q) * stocks.rate(from: quote.currency)
            return GlobalPosition(id: symbol,
                                  avgPrice: display.price(avg),
                                  currentPrice: display.price(price),
                                  pct: pct, value: value,
                                  pnl: pnl[symbol, default: 0],
                                  cost: abs(qtyPrice[symbol, default: 0]) * stocks.rate(from: quote.currency),
                                  quantity: q, name: CompanyName.short(quote.name),
                                  source: PriceSource.of(quote, extendedHours: storage.showExtendedHours))
        }
        .sorted { $0.value > $1.value }
    }
}
