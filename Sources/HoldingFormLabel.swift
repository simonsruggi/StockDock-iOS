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
        guard let symbol, let currency = stocks.quotes[symbol]?.currency, !currency.isEmpty
        else { return "Average price" }
        return "Average price (\(currency))"
    }
}
