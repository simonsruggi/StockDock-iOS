import SwiftUI
import StockDockCore

/// Percent-change pill in brand colors, honoring the user's custom hexes.
struct SDChangePill: View {
    let value: Double
    var decimals: Int = 1
    var customGainHex: String = ""
    var customLossHex: String = ""

    private var color: Color {
        if value >= 0 { return customGainHex.isEmpty ? SD.gain : .fromHex(customGainHex) }
        return customLossHex.isEmpty ? SD.loss : .fromHex(customLossHex)
    }

    /// "+1,5%" in Italian, "+1.5%" in English — `String(format:)` always
    /// emitted a dot, whatever the locale.
    private var text: String {
        let sign = value >= 0 ? "+" : "-"
        return "\(sign)\(StorageService.formatNumber(abs(value), decimals: decimals))%"
    }

    var body: some View {
        Text(text)
            .font(.appNumber(12, weight: .semibold, relativeTo: .caption))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.16), in: Capsule())
            .foregroundStyle(color)
            .accessibilityLabel(Text(value >= 0
                ? "up \(StorageService.formatNumber(abs(value), decimals: decimals)) percent"
                : "down \(StorageService.formatNumber(abs(value), decimals: decimals)) percent"))
    }
}
