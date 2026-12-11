import SwiftUI
import StockDockCore

/// Change over the chart's selected range, from its first point to the live
/// price: amount and percent, like the Mac chart card.
struct PeriodChangeLabel: View {
    let points: [PricePoint]
    let livePrice: Double
    let display: PriceDisplay

    var body: some View {
        if points.count >= 2, let first = points.first?.close, first > 0, livePrice > 0 {
            let delta = livePrice - first
            HStack(spacing: 6) {
                Text(display.signedPrice(delta, like: livePrice))
                    .font(.appNumber(13, weight: .semibold, relativeTo: .caption))
                    .foregroundStyle(delta >= 0 ? SD.gain : SD.loss)
                ChangePill(value: delta / first * 100)
            }
            .accessibilityElement(children: .combine)
        }
    }
}
