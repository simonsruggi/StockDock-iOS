import SwiftUI
import StockDockCore

/// Optional per-row detail lines (absolute change, extended hours, day/52-week
/// range bars) shown below the symbol/price header, gated by the matching
/// Settings toggles. Split out from `WatchlistRow` to keep body type-check
/// time reasonable.
struct WatchlistRowDetails: View {
    let model: WatchlistRowModel
    let quote: StockQuote

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if model.showAbsoluteChange {
                absoluteChangeLine
            }
            if let allHours = model.allHours {
                allHoursLine(allHours)
            } else if model.showExtendedHours, quote.isExtendedHours() {
                extendedHoursLine
            }
            if model.showDayRange, let low = quote.dayLow, let high = quote.dayHigh {
                LabeledRangeRow(caption: "Day", low: low, high: high, current: quote.price, display: model.display)
            }
            if model.show52WeekBar, let low = quote.fiftyTwoWeekLow, let high = quote.fiftyTwoWeekHigh {
                LabeledRangeRow(caption: "52W", low: low, high: high, current: quote.price, display: model.display)
            }
        }
    }

    private var absoluteChangeValue: Double {
        if let allHours = model.allHours { return allHours.change }
        if model.showExtendedHours, quote.isExtendedHours(), let extended = quote.extendedChange() {
            return extended
        }
        return quote.change
    }

    private var absoluteChangeLine: some View {
        Text(model.display.signedPrice(absoluteChangeValue, like: model.livePrice))
            .font(.appNumber(11))
            .foregroundStyle(absoluteChangeValue >= 0 ? SD.gain : SD.loss)
    }

    private var extendedHoursLine: some View {
        HStack(spacing: 6) {
            Text(quote.marketStateLabel())
                .font(.appFootnote)
                .foregroundStyle(SD.secondaryText)
            ChangePill(value: quote.extendedChangePercent() ?? 0)
        }
    }

    private func allHoursLine(_ allHours: AllHoursQuote) -> some View {
        HStack(spacing: 6) {
            AllHoursBadge()
            ChangePill(value: allHours.changePercent)
        }
    }
}
