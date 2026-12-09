import Foundation

/// A reconstructed point on the estimated portfolio value curve.
public struct ValuePoint: Identifiable, Equatable {
    public let date: Date
    public let value: Double
    public var id: Date { date }

    public init(date: Date, value: Double) {
        self.date = date
        self.value = value
    }
}

/// Estimates a past portfolio-value curve from each holding's real daily price
/// history times the *current* position — so the Overview chart shows a trend on
/// day one, before real daily snapshots accumulate.
///
/// This is explicitly an estimate (labelled as such in the UI): it assumes each
/// position was held at its current size since its purchase date, and uses the
/// current FX rate. Real snapshots, once present, take precedence.
public enum PortfolioBackfill {
    public static func series(holdings: [Holding],
                       historyBySymbol: [String: [PricePoint]],
                       rateBySymbol: [String: Double],
                       rateHistoryBySymbol: [String: [PricePoint]] = [:]) -> [ValuePoint] {
        var historyFor: [String: [PricePoint]] = [:]
        for holding in holdings {
            guard let points = historyBySymbol[holding.symbol], !points.isEmpty else { return [] }
            historyFor[holding.symbol] = points.sorted { $0.date < $1.date }
        }

        // Each position counts only from the day it was bought, and the curve as a
        // whole starts at the oldest purchase. Without this, "All" projects today's
        // share counts back to the earliest quote Yahoo has and draws a portfolio
        // decades older than it is (a 2026 position charted from 2005).
        // Holdings with no purchase date (imported, or saved before the field
        // existed) keep the old behaviour: valued across the whole window.
        let ownedFrom: [UUID: Date] = holdings.reduce(into: [:]) { acc, holding in
            if let date = holding.purchaseDate { acc[holding.id] = Calendar.current.startOfDay(for: date) }
        }

        // The curve starts once every counted position has a price. Each symbol
        // then keeps its last close until its next bar: symbols from different
        // exchanges print at different times (Milan 09:00, New York 15:30 CET) and
        // on different holidays, so requiring the same timestamp for all of them
        // left 24H/7D empty for a mixed portfolio.
        var start = ownedFrom.values.min() ?? .distantPast
        for holding in holdings {
            guard let first = historyFor[holding.symbol]?.first?.date else { continue }
            if let from = ownedFrom[holding.id], first <= from { continue }
            start = max(start, first)
        }

        let dates = Set(historyFor.values.flatMap { $0.map(\.date) }).filter { $0 >= start }.sorted()
        guard !dates.isEmpty else { return [] }

        // The FX rate of each day, where a daily series is given; today's otherwise.
        let rateHistory = rateHistoryBySymbol.filter { !$0.value.isEmpty }.mapValues { $0.sorted { $0.date < $1.date } }
        var rateCursor: [String: Int] = [:]
        var lastRate: [String: Double] = [:]
        var cursor: [String: Int] = [:]
        var lastClose: [String: Double] = [:]
        return dates.map { date in
            for (symbol, points) in historyFor {
                var i = cursor[symbol] ?? 0
                while i < points.count, points[i].date <= date {
                    lastClose[symbol] = points[i].close
                    i += 1
                }
                cursor[symbol] = i
            }
            for (symbol, points) in rateHistory {
                var i = rateCursor[symbol] ?? 0
                while i < points.count, points[i].date <= date {
                    lastRate[symbol] = points[i].close
                    i += 1
                }
                rateCursor[symbol] = i
                if lastRate[symbol] == nil { lastRate[symbol] = points.first?.close }
            }
            var total = 0.0
            for holding in holdings {
                if let from = ownedFrom[holding.id], date < from { continue }
                let close = lastClose[holding.symbol] ?? 0
                let rate = lastRate[holding.symbol] ?? rateBySymbol[holding.symbol] ?? 1
                total += close * holding.quantity * holding.effectiveLeverage * rate
            }
            return ValuePoint(date: date, value: total)
        }
    }
}

extension PortfolioBackfill {
    /// Ends the curve on the live portfolio value. The bars lag the live quote
    /// (cached for minutes to an hour, and without the extended-hours move when
    /// it is off), so without this the curve — and the period pill computed from
    /// it — stopped at the last bar while the headline showed the live total.
    public static func pinnedToLive(_ points: [ValuePoint], totalValue: Double, now: Date = Date()) -> [ValuePoint] {
        guard let last = points.last, abs(last.value - totalValue) > 0.01 else { return points }
        return points + [ValuePoint(date: max(now, last.date.addingTimeInterval(1)), value: totalValue)]
    }
}

/// Change of a drawn value curve over its own span — the delta between its first
/// and last points. Drives the hero pill so it reflects the *selected* period
/// (24H/7D/1M/…) instead of always showing the day-over-day change.
public enum PortfolioPeriodChange {
    /// Absolute change (last − first) over the series, or nil if under 2 points.
    public static func value(_ points: [ValuePoint]) -> Double? {
        guard let first = points.first?.value, let last = points.last?.value,
              points.count >= 2 else { return nil }
        return last - first
    }

    /// Percentage change vs the first point, or nil if the span is degenerate
    /// (fewer than 2 points, or a starting value too close to zero to divide by).
    public static func percent(_ points: [ValuePoint]) -> Double? {
        guard let first = points.first?.value, let last = points.last?.value,
              points.count >= 2, abs(first) >= 0.01 else { return nil }
        return (last - first) / abs(first) * 100
    }
}

/// Resolves the Overview hero pill (value / percent / label) for the selected
/// range, mirroring the macOS PortfolioOverview exactly:
///  - **24H** → the real, extended-hours-aware day change (matches the TODAY stat).
///  - **All** → the real all-time P&L on cost — NOT the reconstructed-curve span,
///    whose first point is an arbitrary historical price × current position (a
///    basis unrelated to cost) and reads a bogus figure (e.g. −0.5% when true
///    P&L is +5%).
///  - **7D/1M/1Y** → `periodReturn` (gain net of buys in the period) when given,
///    else the span of the drawn curve, falling back to the day change when the
///    curve is too sparse to span the window.
public enum PortfolioHeroChange {
    public struct Result: Equatable {
        public let value: Double
        public let percent: Double
        public let label: String
        public init(value: Double, percent: Double, label: String) {
            self.value = value; self.percent = percent; self.label = label
        }
    }

    public static func resolve(isDay: Bool, isAll: Bool,
                               points: [ValuePoint],
                               dayChangeValue: Double, dayChangePercent: Double,
                               totalPnl: Double, totalPnlPercent: Double,
                               rangeLabel: String,
                               periodReturn: PortfolioPeriodReturn.Result? = nil) -> Result {
        if isDay {
            return Result(value: dayChangeValue, percent: dayChangePercent, label: "today")
        }
        if isAll {
            return Result(value: totalPnl, percent: totalPnlPercent, label: "all-time")
        }
        if let periodReturn {
            return Result(value: periodReturn.value, percent: periodReturn.percent, label: rangeLabel)
        }
        let spanValue = PortfolioPeriodChange.value(points)
        let spanPercent = PortfolioPeriodChange.percent(points)
        return Result(value: spanValue ?? dayChangeValue,
                      percent: spanPercent ?? dayChangePercent,
                      label: spanPercent != nil ? rangeLabel : "today")
    }
}
