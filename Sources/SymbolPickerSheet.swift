import SwiftUI
import StockDockCore

/// Lets the user pick which tracked stock to add an alert for.
struct SymbolPickerSheet: View {
    let symbols: [String]
    let onPick: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if symbols.isEmpty {
                    Text("Add stocks to your watchlist or a portfolio first.")
                        .font(.appFootnote).foregroundStyle(SD.secondaryText)
                        .listRowBackground(SD.card)
                } else {
                    ForEach(symbols, id: \.self) { s in
                        Button { onPick(s) } label: {
                            Text(s).font(.appHeadline).foregroundStyle(SD.primaryText)
                        }
                        .listRowBackground(SD.card)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(SD.background.ignoresSafeArea())
            .navigationTitle("Choose a stock")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}
