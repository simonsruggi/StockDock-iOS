import Foundation

/// Gain of the current positions over a period (7D/1M/1Y), with money put in
/// during the period left out.
///
/// The value curve rises on every buy, so its span (last − first) counts
/// deposits as profit: a portfolio mostly bought last month read +690% over
/// 1Y. Here each lot is measured on its own:
///  - held before the period starts → price move since the start;
///  - bought inside the period → its P&L on cost.
/// The percentage is on the sum of those starting amounts.
public enum PortfolioPeriodReturn {
    public struct Lot {
        public let holding: Holding
        public let livePrice: Double
        /// Today's FX rate to the preferred currency (as the live total uses).
        public let rate: Double
        /// FX rate the cost was booked at (as the P&L uses).
        public let costRate: Double
        public let history: [PricePoint]

        public init(holding: Holding, livePrice: Double, rate: Double, costRate: Double, history: [PricePoint]) {
            self.holding = holding
            self.livePrice = livePrice
            self.rate = rate
            self.costRate = costRate
            self.history = history
        }
    }

    public struct Result: Equatable {
        public let value: Double
        public let percent: Double
    }

    /// Gain from `start` to `end`.
    /// - `start` nil → all-time: every lot measured on its cost.
    /// - `end` nil → now, at the live price; otherwise the close at `end`
    ///   (chart scrubbing), with lots bought after it left out.
    /// nil when a lot held across the start has no price history yet.
    public static func compute(lots: [Lot], since start: Date?, until end: Date? = nil) -> Result? {
        guard !lots.isEmpty else { return nil }
        var gain = 0.0
        var base = 0.0
        for lot in lots {
            let h = lot.holding
            // Start of day, as the curve counts a lot from the day it was bought.
            if let end, let bought = h.purchaseDate, Calendar.current.startOfDay(for: bought) > end { continue }
            let endPrice: Double
            if let end {
                guard let p = price(at: end, in: lot.history) else { return nil }
                endPrice = p
            } else {
                endPrice = lot.livePrice
            }
            let endValue = h.marketValue(currentPrice: endPrice) * lot.rate
            let costBased: Bool
            if let start { costBased = h.purchaseDate.map { $0 >= start } ?? false } else { costBased = true }
            if costBased {
                let cost = h.costBasisLocal * lot.costRate
                gain += endValue - cost
                base += cost
            } else {
                guard let start, let startPrice = price(at: start, in: lot.history) else { return nil }
                let startValue = h.marketValue(currentPrice: startPrice) * lot.rate
                gain += endValue - startValue
                base += startValue
            }
        }
        let percent = abs(base) >= 0.01 ? gain / abs(base) * 100 : 0
        return Result(value: gain, percent: percent)
    }

    /// Last close at or before `date`; the first close when the history begins
    /// later (a listing younger than the period).
    static func price(at date: Date, in history: [PricePoint]) -> Double? {
        // One pass, no sort: this runs on every price tick.
        var before: PricePoint?
        var earliest: PricePoint?
        for p in history {
            if p.date <= date, p.date > (before?.date ?? .distantPast) { before = p }
            if p.date < (earliest?.date ?? .distantFuture) { earliest = p }
        }
        return (before ?? earliest)?.close
    }
}

extension StockService {
    /// Lots for `PortfolioPeriodReturn`, priced like the live total
    /// (holdings without a quote are left out, as there).
    public func periodLots(for holdings: [Holding], history: [String: [PricePoint]],
                           extendedHours: Bool) -> [PortfolioPeriodReturn.Lot] {
        holdings.compactMap { h in
            guard let q = quotes[h.symbol] else { return nil }
            return PortfolioPeriodReturn.Lot(
                holding: h,
                livePrice: HyperliquidService.shared.livePrice(for: q, extendedHours: extendedHours),
                rate: rate(from: q.currency),
                costRate: costRate(for: h, currency: q.currency),
                history: history[h.symbol] ?? [])
        }
    }
}
