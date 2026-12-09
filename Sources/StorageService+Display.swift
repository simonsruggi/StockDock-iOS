import Foundation
import StockDockCore

extension StorageService {
    /// Symbol of the portfolio currency, e.g. "€" for EUR.
    var preferredCurrencySymbol: String {
        StorageService.currencySymbol(for: preferredCurrency)
    }
}
