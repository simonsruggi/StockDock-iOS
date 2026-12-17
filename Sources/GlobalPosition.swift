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
    let pct: Double           // P&L vs. money paid, same basis as `pnl` and `cost`
    let value: Double         // market value (preferred currency), for sorting
    let pnl: Double           // unrealised P&L (preferred currency), same math as the portfolios
    let cost: Double          // total paid at the purchase-date FX (preferred currency)
    let quantity: Double      // net quantity across portfolios (negative = short)
    let name: String          // company name from the quote
    let source: PriceSource   // session the current price comes from
    var symbol: String { id }

    /// Per-symbol weighted-average buy price across all portfolios (`Σ qty·avg / Σ qty`),
    /// Value, paid, P&L and P&L% all come from `PortfolioValuation` (cost at the
    /// purchase-date FX, value at today's), so the row adds up. Sorted by market value.
    @MainActor
    static func all(storage: StorageService, stocks: StockService) -> [GlobalPosition] {
        var qty: [String: Double] = [:]
        var qtyPrice: [String: Double] = [:]
        var pnl: [String: Double] = [:]
        var cost: [String: Double] = [:]
        var worth: [String: Double] = [:]
        for portfolio in storage.portfolios {
            for h in portfolio.holdings {
                qty[h.symbol, default: 0] += h.quantity
                qtyPrice[h.symbol, default: 0] += h.quantity * h.avgPrice
                if let v = PortfolioMath.value(of: h, stocks: stocks, extendedHours: storage.showExtendedHours) {
                    pnl[h.symbol, default: 0] += v.pnl
                    cost[h.symbol, default: 0] += v.cost
                    worth[h.symbol, default: 0] += v.value
                }
            }
        }
        return qty.compactMap { symbol, q -> GlobalPosition? in
            guard abs(q) >= 1e-9, let quote = stocks.quotes[symbol] else { return nil }
            let avg = qtyPrice[symbol, default: 0] / q
            let price = HyperliquidService.shared.livePrice(for: quote, extendedHours: storage.showExtendedHours)
            let paid = abs(cost[symbol, default: 0])
            let gain = pnl[symbol, default: 0]
            let pct = paid >= 0.01 ? gain / paid * 100 : 0
            // These rows used to pick the currency *symbol* from the "Stock price
            // currency" setting while leaving the value in the quote's own
            // currency — labelling a dollar figure with a €. PriceDisplay
            // converts and labels together, so they can't drift apart again.
            let display = PriceDisplay(symbol: symbol, quote: quote, storage: storage, stocks: stocks)
            let value = abs(worth[symbol, default: 0])
            return GlobalPosition(id: symbol,
                                  avgPrice: display.price(avg),
                                  currentPrice: display.price(price),
                                  pct: pct, value: value,
                                  pnl: gain,
                                  cost: paid,
                                  quantity: q, name: CompanyName.short(quote.name),
                                  source: PriceSource.of(quote, extendedHours: storage.showExtendedHours))
        }
        .sorted { $0.value > $1.value }
    }
}
