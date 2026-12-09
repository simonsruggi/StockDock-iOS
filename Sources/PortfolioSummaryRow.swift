import SwiftUI
import StockDockCore

struct PortfolioSummaryRow: View {
    let portfolio: Portfolio
    @EnvironmentObject private var storage: StorageService
    @EnvironmentObject private var stocks: StockService
    @ObservedObject private var allHours = HyperliquidService.shared
    @AppStorage(CashSetting.key) private var includeCash = true

    var body: some View {
        let t = PortfolioMath.totals(of: portfolio, stocks: stocks, extendedHours: storage.showExtendedHours)
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(portfolio.name).font(.appHeadline).foregroundStyle(SD.primaryText)
                Text("\(HoldingGroups.grouped(portfolio.holdings).count) positions")
                    .font(.appCaption).foregroundStyle(SD.secondaryText)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(amount(t.value + (includeCash ? portfolio.cashValue { stocks.rate(from: $0) } : 0)))
                    .font(.appNumber(17))
                    .foregroundStyle(SD.primaryText)
                if abs(t.costBasis) >= 0.01 {
                    ChangePill(value: t.pnl / abs(t.costBasis) * 100)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    /// Was "12345.67 EUR" — a raw `String(format:)` with the currency *code*
    /// appended, while every other screen showed "€12.345,67".
    private func amount(_ v: Double) -> String {
        StorageService.formatAmount(v,
                                    symbol: storage.preferredCurrencySymbol,
                                    decimals: storage.amountDecimals)
    }
}
