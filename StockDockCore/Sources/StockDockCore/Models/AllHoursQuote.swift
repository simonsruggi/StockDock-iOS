import Foundation

/// A Hyperliquid 24/7 price, measured against the last regular close.
public struct AllHoursQuote: Equatable {
    public let coin: String
    public let price: Double
    public let change: Double
    public let changePercent: Double

    public init(coin: String, price: Double, change: Double, changePercent: Double) {
        self.coin = coin
        self.price = price
        self.change = change
        self.changePercent = changePercent
    }
}
