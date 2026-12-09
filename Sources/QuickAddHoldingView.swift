import SwiftUI
import StockDockCore

/// Sheet presented from a watchlist row's swipe action / context menu to add
/// that symbol as a holding to an existing portfolio, without leaving the
/// Watchlist tab.
struct QuickAddHoldingView: View {
    let symbol: String
    @EnvironmentObject private var storage: StorageService
    @EnvironmentObject private var stocks: StockService
    @Environment(\.dismiss) private var dismiss

    @State private var quantity = ""
    @State private var avgPrice = ""
    @State private var selectedPortfolioId: UUID?
    @State private var purchaseDate = Date()
    @State private var hasPurchaseDate = true

    init(symbol: String) {
        self.symbol = symbol
    }

    private var hasPortfolios: Bool { !storage.portfolios.isEmpty }

    var body: some View {
        NavigationStack {
            Group {
                if hasPortfolios {
                    form
                } else {
                    ContentUnavailableView(
                        "No portfolios yet",
                        systemImage: "briefcase",
                        description: Text("Create a portfolio first, then add positions from the watchlist.")
                    )
                    .tint(SD.accent)
                    .foregroundStyle(SD.secondaryText)
                }
            }
            .background(SD.background.ignoresSafeArea())
            .navigationTitle("Add \(symbol)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .decimalKeyboardToolbar()
            .onAppear {
                if selectedPortfolioId == nil { selectedPortfolioId = storage.portfolios.first?.id }
                // `String(price)` rendered raw Double text ("233.66000000000001")
                // with a dot the user's decimal pad may not even produce.
                if avgPrice.isEmpty, let price = stocks.quotes[symbol]?.price {
                    let decimals = storage.resolvedPriceDecimals(symbol: symbol, price: price)
                    avgPrice = NumberEntry.text(price, decimals: decimals)
                }
            }
        }
    }


    private func avgPriceLabel(_ sym: String?) -> String {
        HoldingFormLabel.averagePrice(for: sym, stocks: stocks)
    }

    private var form: some View {
        Form {
            Section {
                LabeledContent("Symbol", value: symbol)
                Picker("Portfolio", selection: $selectedPortfolioId) {
                    ForEach(storage.portfolios) { portfolio in
                        Text(portfolio.name).tag(Optional(portfolio.id))
                    }
                }
                TextField("Quantity", text: $quantity)
                    .keyboardType(.decimalPad)
                TextField(avgPriceLabel(symbol), text: $avgPrice)
                    .keyboardType(.decimalPad)
                // Quick-add used to stamp today unconditionally, so a position
                // bought years ago got the wrong historical FX rate for its
                // cost basis and started the "All" curve at the wrong date.
                Toggle("Set purchase date", isOn: $hasPurchaseDate)
                if hasPurchaseDate {
                    DatePicker("Purchase date", selection: $purchaseDate,
                               in: ...Date(), displayedComponents: .date)
                }
            } header: {
                Text("Position").sectionLabelStyle()
            }
            .listRowBackground(SD.card)

            Section {
                Button {
                    addHolding()
                } label: {
                    PremiumButtonLabel(title: "Add")
                }
                .disabled(!canAdd)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            .listRowBackground(SD.card)
        }
        .scrollContentBackground(.hidden)
    }

    private var canAdd: Bool {
        selectedPortfolioId != nil
            && NumberEntry.parse(quantity).map { $0 > 0 } == true
            && NumberEntry.parse(avgPrice).map { $0 > 0 } == true
    }

    private func addHolding() {
        guard let portfolioId = selectedPortfolioId,
              let qty = NumberEntry.parse(quantity), qty > 0,
              let price = NumberEntry.parse(avgPrice), price > 0
        else { return }
        let holding = Holding(symbol: symbol, quantity: qty, avgPrice: price,
                              purchaseDate: hasPurchaseDate ? purchaseDate : nil)
        storage.addHolding(holding, to: portfolioId)
        RatingGate.shared.registerPositiveEvent()
        dismiss()
    }
}
