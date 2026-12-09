import SwiftUI
import StockDockCore

/// One symbol's recap across all portfolios: quantity and name, average vs.
/// current price, market value and P&L.
struct GlobalPositionRow: View {
    let position: GlobalPosition
    @EnvironmentObject private var storage: StorageService

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(position.symbol)
                    .font(.appHeadline)
                    .foregroundStyle(SD.primaryText)
                    .lineLimit(1)
                Text(holdingLine)
                    .font(.appCaption)
                    .foregroundStyle(SD.primaryText)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text("avg \(position.avgPrice)")
                        .foregroundStyle(SD.secondaryText)
                    Text("now \(position.currentPrice)")
                        .foregroundStyle(position.source == .allHours ? SD.allHours : SD.primaryText)
                    SessionTag(source: position.source, size: 9)
                }
                .font(.appCaption)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(amount(position.value))
                    .font(.appNumber(17))
                    .foregroundStyle(SD.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text("paid \(amount(position.cost))")
                    .font(.appCaption)
                    .foregroundStyle(SD.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(amount(position.pnl, signed: true))
                    .font(.appCaption)
                    .foregroundStyle(position.pnl >= 0 ? SD.gain : SD.loss)
                    .lineLimit(1)
                ChangePill(value: position.pct)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("\(position.symbol), \(holdingLine), average buy price \(position.avgPrice), now \(position.currentPrice), paid \(amount(position.cost))"))
    }

    private var holdingLine: String {
        let q = abs(position.quantity)
        let shares = StorageService.formatNumber(q, decimals: q == q.rounded() ? 0 : 4)
        let short = position.quantity < 0 ? " SHORT" : ""
        guard !position.name.isEmpty, position.name != position.symbol else { return shares + short }
        return "\(shares)\(short) \(position.name)"
    }

    private func amount(_ value: Double, signed: Bool = false) -> String {
        StorageService.formatAmount(value, symbol: storage.preferredCurrencySymbol,
                                    decimals: storage.amountDecimals, signed: signed)
    }
}
