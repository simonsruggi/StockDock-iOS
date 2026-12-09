import SwiftUI

/// Labelled low – [bar] – high range row used in watchlist rows and detail.
///
/// Takes a `PriceDisplay` rather than a decimal count so the low/high labels
/// land in the same currency, with the same precision and the same locale
/// grouping as the price above them.
struct LabeledRangeBar: View {
    let low: Double
    let high: Double
    let current: Double
    let display: PriceDisplay

    private var position: Double {
        guard high > low else { return 0.5 }
        return (current - low) / (high - low)
    }

    /// Both ends share the wider of the two precisions, so a range never reads
    /// as "0.9 – 1.2345".
    private var decimals: Int {
        max(display.decimals(for: low), display.decimals(for: high))
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(display.plain(low, decimals: decimals))
                .font(.appFootnote).monospacedDigit()
                .foregroundStyle(SD.secondaryText)
            RangeBar(position: position)
                .frame(maxWidth: .infinity)
            Text(display.plain(high, decimals: decimals))
                .font(.appFootnote).monospacedDigit()
                .foregroundStyle(SD.secondaryText)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Range \(display.plain(low, decimals: decimals)) to \(display.plain(high, decimals: decimals)), currently \(display.plain(current, decimals: decimals))"))
    }
}
