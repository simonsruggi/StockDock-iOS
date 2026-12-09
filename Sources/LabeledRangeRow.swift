import SwiftUI

/// A captioned low–bar–high range row (e.g. "Day" or "52W").
struct LabeledRangeRow: View {
    let caption: LocalizedStringKey
    let low: Double
    let high: Double
    let current: Double
    let display: PriceDisplay

    var body: some View {
        HStack(spacing: 8) {
            Text(caption)
                .sectionLabelStyle()
                .font(.inter(9, weight: .semibold, relativeTo: .caption2))
                // The width used to be a hard 26pt, enough for "Day" and "52W"
                // and nothing else: once translated, "GIORNO" and "52 SETT."
                // wrapped onto three lines and shoved the bar down the row.
                // One line, allowed to shrink, with a floor that keeps the bars
                // aligned across rows.
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(minWidth: 44, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)
            LabeledRangeBar(low: low, high: high, current: current, display: display)
        }
    }
}
