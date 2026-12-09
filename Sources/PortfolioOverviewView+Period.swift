import Foundation
import StockDockCore

extension PortfolioOverviewView {
    enum ChartRange: String, CaseIterable, Identifiable {
        case day = "24H", week = "7D", month = "1M", year = "1Y", all = "All"
        var id: String { rawValue }
        var days: Int? {
            switch self {
            case .day: return 1
            case .week: return 7
            case .month: return 30
            case .year: return 365
            case .all: return nil
            }
        }
        var changeLabel: String {
            switch self {
            case .day: return "today"
            case .week: return "past 7d"
            case .month: return "past 1M"
            case .year: return "past 1Y"
            case .all: return "all-time"
            }
        }
    }
}

extension PortfolioOverviewView.ChartRange {
    /// Where gains are measured from: the curve's first bar on 24H, the range
    /// cutoff on 7D/1M/1Y, nil (cost) on All.
    func periodStart(firstPoint: Date?, now: Date = Date()) -> Date? {
        switch self {
        case .day: return firstPoint
        case .all: return nil
        default: return days.flatMap { Calendar.current.date(byAdding: .day, value: -$0, to: now) }
        }
    }
}

extension StockService {
    /// The price series a range of the overview chart is built from.
    func history(for range: PortfolioOverviewView.ChartRange, extendedHours: Bool,
                 dailyCoversAll: Bool) -> [String: [PricePoint]] {
        switch range {
        case .day: return extendedHours ? intradayExtended : intradayHistory
        case .week: return intradayWeek
        case .all where !dailyCoversAll: return priceHistoryMax
        default: return priceHistory
        }
    }
}
