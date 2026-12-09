import SwiftUI
import StockDockCore

/// Portfolio cash in the positions list, in the preferred currency.
struct CashRow: View {
    let balance: CashBalance
    @EnvironmentObject private var storage: StorageService
    @EnvironmentObject private var stocks: StockService

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Cash").font(.appHeadline).foregroundStyle(SD.primaryText)
                if balance.currency != storage.preferredCurrency {
                    Text("\(StorageService.formatNumber(balance.amount, decimals: storage.amountDecimals)) \(balance.currency)")
                        .font(.appCaption).foregroundStyle(SD.secondaryText)
                }
            }
            Spacer()
            Text(StorageService.formatAmount(balance.amount * stocks.rate(from: balance.currency),
                                             symbol: storage.preferredCurrencySymbol,
                                             decimals: storage.amountDecimals))
                .font(.appNumber(17))
                .foregroundStyle(SD.primaryText)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
