import SwiftUI
import StockDockCore

struct HoldingRow: View {
    let holding: Holding
    /// The buys behind a grouped row: valued one by one, since each keeps its
    /// own cost rate. Empty for a single holding.
    var lots: [Holding] = []
    /// A lot inside a group: the caption adds its purchase date.
    var showsDate = false
    @EnvironmentObject private var storage: StorageService
    @EnvironmentObject private var stocks: StockService
    @ObservedObject private var allHours = HyperliquidService.shared

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(holding.symbol).font(.appHeadline).foregroundStyle(SD.primaryText)
                    if let q = stocks.quotes[holding.symbol] {
                        SessionTag(source: PriceSource.of(q, extendedHours: storage.showExtendedHours))
                    }
                    if holding.isShort {
                        Text("SHORT").font(.inter(10, weight: .bold))
                            .padding(.horizontal, 4).padding(.vertical, 1)
                            .background(.orange.opacity(0.2), in: Capsule())
                            .foregroundStyle(.orange)
                    }
                    if holding.effectiveLeverage != 1 {
                        Text("\(StorageService.formatNumber(holding.effectiveLeverage, decimals: 0))x")
                            .font(.inter(10, weight: .bold))
                            .padding(.horizontal, 4).padding(.vertical, 1)
                            .background(.blue.opacity(0.2), in: Capsule())
                            .foregroundStyle(.blue)
                    }
                }
                Text(caption)
                    .font(.appCaption).foregroundStyle(SD.secondaryText)
            }
            Spacer()
            if let v = valuation {
                VStack(alignment: .trailing, spacing: 3) {
                    Text(StorageService.formatAmount(v.value,
                                                     symbol: storage.preferredCurrencySymbol,
                                                     decimals: storage.amountDecimals))
                        .font(.appNumber(17))
                        .foregroundStyle(SD.primaryText)
                    ChangePill(value: v.pnlPercent)
                }
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var valuation: HoldingValuation? {
        lots.count > 1 ? PortfolioMath.value(of: lots, stocks: stocks, extendedHours: storage.showExtendedHours)
                       : PortfolioMath.value(of: holding, stocks: stocks, extendedHours: storage.showExtendedHours)
    }

    private var caption: String {
        let text = "\(shares) @ \(display.price(holding.avgPrice))"
        guard showsDate, let date = holding.purchaseDate else { return text }
        return text + " · " + date.formatted(date: .abbreviated, time: .omitted)
    }

    private var display: PriceDisplay {
        PriceDisplay(symbol: holding.symbol, quote: stocks.quotes[holding.symbol],
                     storage: storage, stocks: stocks)
    }

    private var shares: String {
        let isWhole = holding.quantity == holding.quantity.rounded()
        return StorageService.formatNumber(abs(holding.quantity), decimals: isWhole ? 0 : 4)
    }
}
