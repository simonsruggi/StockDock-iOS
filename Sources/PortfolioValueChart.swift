import SwiftUI
import Charts
import StockDockCore

/// The value curve of the portfolio card. `Equatable` so that a price tick, which redraws the
/// header once a second, leaves the hundreds of marks here alone until the curve itself changes.
struct PortfolioValueChart: View, Equatable {
    let points: [ValuePoint]
    let lineColor: Color
    let hideBalances: Bool
    let currencySymbol: String
    let decimals: Int
    /// Called with the date of the sample under the finger, nil when it lifts.
    let onScrub: (Date?) -> Void

    @State private var cursor = ChartCursor()

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.lineColor == b.lineColor && a.hideBalances == b.hideBalances
            && a.currencySymbol == b.currencySymbol && a.decimals == b.decimals && a.points == b.points
    }

    var body: some View {
        let yDomain = ChartDomain.padded(points.map(\.value)) ?? 0...1
        Chart {
            ForEach(points) { p in
                // The area is anchored to the bottom of the *visible* domain, not
                // to zero: a zero-baselined AreaMark under a domain that excludes
                // zero is drawn far below the plot and its fill bleeds out of the
                // card (most visible in the loss red).
                AreaMark(x: .value("Date", p.date),
                         yStart: .value("Base", yDomain.lowerBound),
                         yEnd: .value("Value", p.value))
                    .foregroundStyle(.linearGradient(colors: [lineColor.opacity(0.25), lineColor.opacity(0.02)],
                                                     startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Date", p.date), y: .value("Value", p.value))
                    .foregroundStyle(lineColor)
                    .interpolationMethod(.monotone)
            }
        }
        // Scale to the values, like the macOS PortfolioOverview: the AreaMark's
        // zero baseline would otherwise flatten the whole curve.
        .chartYScale(domain: yDomain)
        .chartXSelection(value: Binding(get: { nil }, set: scrub))
        // No value bubble here: the header above already reads out the
        // scrubbed value and date, and at 30pt it's the readable one.
        .chartOverlay { proxy in
            ChartCrosshair(cursor: cursor, proxy: proxy, color: lineColor) { _ in EmptyView() }
        }
        // Another range: the finger's old sample may not exist on the new curve.
        .onChange(of: points.first?.date) { cursor.move(to: nil) }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(SD.border.opacity(0.5))
                AxisValueLabel().font(.appFootnote).foregroundStyle(SD.secondaryText)
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine().foregroundStyle(SD.border)
                if !hideBalances {
                    AxisValueLabel().font(.appFootnote).foregroundStyle(SD.secondaryText)
                }
            }
        }
        .frame(height: 190)
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Value chart"))
        .accessibilityValue(Text(accessibilitySummary))
    }

    private func scrub(to date: Date?) {
        let sample = date.flatMap { ChartScrub.nearest(points, to: $0) }
        guard sample != cursor.point else { return }
        cursor.move(to: sample)
        onScrub(sample?.date)
    }

    /// A line is unreadable to VoiceOver; describe its span and its ends.
    private var accessibilitySummary: String {
        guard let first = points.first, let last = points.last else {
            return String(localized: "No data")
        }
        let from = money(first.value)
        let to = money(last.value)
        return String(localized: "From \(from) on \(first.date.formatted(date: .abbreviated, time: .omitted)) to \(to) on \(last.date.formatted(date: .abbreviated, time: .omitted)).")
    }

    private func money(_ value: Double) -> String {
        BalancePrivacy.masked(StorageService.formatAmount(value, symbol: currencySymbol, decimals: decimals), hidden: hideBalances)
    }
}
