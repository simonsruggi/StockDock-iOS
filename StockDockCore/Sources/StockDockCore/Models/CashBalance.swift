import Foundation

/// Uninvested money in one currency.
public struct CashBalance: Codable, Equatable, Sendable {
    public var currency: String
    public var amount: Double

    public init(currency: String, amount: Double) {
        self.currency = currency
        self.amount = amount
    }
}

extension Portfolio {
    /// Cash in the preferred currency; `rate` converts from a cash currency.
    public func cashValue(rate: (String) -> Double) -> Double {
        (cash ?? []).reduce(0) { $0 + $1.amount * rate($1.currency) }
    }
}
