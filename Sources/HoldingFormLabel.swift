import Foundation
import StockDockCore

/// Labels shared by the add/edit holding forms.
@MainActor
enum HoldingFormLabel {
    /// The avg price is entered and stored in the stock's own currency,
    /// whatever the "Stock price currency" setting shows the lists in. Naming
    /// that currency on the field is what stops it being converted by hand and
    /// then counted twice.
    static func averagePrice(for symbol: String?, stocks: StockService) -> String {
        guard let currency = currency(of: symbol, stocks: stocks) else { return String(localized: "Average price") }
        return String(localized: "Average price (\(currency))")
    }

    /// Commissions are in the stock's currency too, like the average price.
    static func commissions(for symbol: String?, stocks: StockService) -> String {
        guard let currency = currency(of: symbol, stocks: stocks) else { return String(localized: "Commissions") }
        return String(localized: "Commissions (\(currency))")
    }

    private static func currency(of symbol: String?, stocks: StockService) -> String? {
        guard let symbol, let currency = stocks.quotes[symbol]?.currency, !currency.isEmpty else { return nil }
        return currency
    }
}
