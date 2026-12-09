import Foundation

/// A point-in-time valuation of a portfolio, captured once per calendar day so
/// the Portfolio window can chart value and P&L over time.
///
/// Snapshots accumulate *forward* from the day the feature ships. There is no
/// historical backfill: StockDock stores current positions, not a log of past
/// buys/sells, so a reconstructed past value ("as if today's holdings were held
/// all along") would be fiction. The per-symbol price chart in the detail view
/// uses Yahoo's real history instead.
public struct PortfolioSnapshot: Identifiable, Codable, Equatable {
    public var id: UUID
    /// The day this snapshot belongs to (normalized to the start of the local day
    /// when recorded), used for one-per-day de-duplication.
    public var date: Date
    /// Total market value in the user's preferred currency at capture time.
    public var totalValue: Double
    /// Total cost basis in the preferred currency at capture time.
    public var totalCost: Double

    public init(id: UUID = UUID(), date: Date, totalValue: Double, totalCost: Double) {
        self.id = id
        self.date = date
        self.totalValue = totalValue
        self.totalCost = totalCost
    }

    public var totalPnl: Double { totalValue - totalCost }

    /// Return on cost. Uses the magnitude of the cost basis so mixed long/short
    /// baskets (where the signed cost can be near zero) still report a sensible %.
    public var pnlPercent: Double {
        abs(totalCost) >= 0.01 ? (totalPnl / abs(totalCost)) * 100 : 0
    }
}

/// Pure aggregation of a portfolio's value and cost in the preferred currency.
/// FX rates and the display price are resolved by the caller (which has the live
/// quotes), keeping the math here testable without any services.
public enum PortfolioValuation {
    /// One holding's resolved inputs. Holdings without a live quote are simply
    /// omitted by the caller rather than represented here.
    public struct Input {
        public var holding: Holding
        /// Display price in the stock's own currency (already respects the
        /// extended-hours preference).
        public var price: Double
        /// Stock currency → preferred currency, at the current rate.
        public var rate: Double
        /// Stock currency → preferred currency, at the holding's purchase date.
        public var costRate: Double

        public init(holding: Holding, price: Double, rate: Double, costRate: Double) {
            self.holding = holding
            self.price = price
            self.rate = rate
            self.costRate = costRate
        }
    }

    /// Aggregate market value and cost basis in the preferred currency, reusing
    /// the signed, leverage-aware math on `Holding`.
    public static func totals(_ inputs: [Input]) -> (value: Double, cost: Double) {
        var value = 0.0
        var cost = 0.0
        for i in inputs {
            value += i.holding.marketValue(currentPrice: i.price) * i.rate
            cost += i.holding.costBasisLocal * i.costRate
        }
        return (value, cost)
    }

    /// One holding valued in the preferred currency. The rule (shared with the
    /// macOS app): market **value** uses the *current* FX rate while **cost**
    /// uses the FX rate at the purchase date, so P&L captures the currency move
    /// as well as the price move. P&L% is measured against the money actually
    /// paid (|cost|), keeping it consistent with the value/cost shown — never a
    /// price-only return.
    public static func value(_ input: Input) -> HoldingValuation {
        let value = input.holding.marketValue(currentPrice: input.price) * input.rate
        let cost = input.holding.costBasisLocal * input.costRate
        let pnl = value - cost
        let pct = abs(cost) >= 0.01 ? pnl / abs(cost) * 100 : 0
        return HoldingValuation(value: value, cost: cost, pnl: pnl, pnlPercent: pct)
    }
}

/// A holding valued in the preferred currency (value/cost/P&L/P&L%).
public struct HoldingValuation: Equatable {
    public let value: Double
    public let cost: Double
    public let pnl: Double
    public let pnlPercent: Double

    public init(value: Double, cost: Double, pnl: Double, pnlPercent: Double) {
        self.value = value; self.cost = cost; self.pnl = pnl; self.pnlPercent = pnlPercent
    }
}

/// Pure operations on a portfolio's snapshot log. Keeps at most one entry per
/// calendar day.
public enum SnapshotLog {
    /// Inserts a snapshot keeping at most one per calendar day: an existing entry
    /// for the same day is replaced (so the latest intraday value wins), otherwise
    /// the snapshot is appended. The result is always sorted chronologically.
    public static func upsert(_ snapshot: PortfolioSnapshot,
                       into log: [PortfolioSnapshot],
                       calendar: Calendar = .current) -> [PortfolioSnapshot] {
        var out = log.filter { !calendar.isDate($0.date, inSameDayAs: snapshot.date) }
        out.append(snapshot)
        out.sort { $0.date < $1.date }
        return out
    }

    /// True when the log has no entry for the given day yet.
    public static func isNewDay(_ date: Date, in log: [PortfolioSnapshot], calendar: Calendar = .current) -> Bool {
        !log.contains { calendar.isDate($0.date, inSameDayAs: date) }
    }
}
