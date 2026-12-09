import SwiftUI
import StockDockCore

/// Lets the user pick which portfolio to add a notification for.
struct PortfolioPickerSheet: View {
    let portfolios: [Portfolio]
    let onPick: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(portfolios) { p in
                    Button { onPick(p.id) } label: {
                        HStack {
                            Text(p.name).font(.appHeadline).foregroundStyle(SD.primaryText)
                            Spacer()
                            Text("\(HoldingGroups.grouped(p.holdings).count) positions")
                                .font(.appFootnote).foregroundStyle(SD.secondaryText)
                        }
                    }
                    .listRowBackground(SD.card)
                }
            }
            .scrollContentBackground(.hidden)
            .background(SD.background.ignoresSafeArea())
            .navigationTitle("Choose a portfolio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}
