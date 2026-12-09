import SwiftUI

/// The "24/7" tag on Hyperliquid prices: its own colour and an outline, so it
/// never reads as a Pre/Post session of the same market.
struct AllHoursBadge: View {
    var size: CGFloat = 10

    var body: some View {
        Text(verbatim: "24/7")
            .font(.inter(size, weight: .bold, relativeTo: .caption2))
            .foregroundStyle(SD.allHours)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(SD.allHours.opacity(0.7), lineWidth: 1))
            .accessibilityLabel(Text("Hyperliquid perpetual (trade.xyz), trades 24/7 — not the official exchange price"))
    }
}
