import SwiftUI
import StockDockCore

struct AddHoldingView: View {
    /// The holding being edited, or nil when adding a new position.
    var editing: Holding?
    let onSave: (Holding) -> Void
    @EnvironmentObject private var storage: StorageService
    @EnvironmentObject private var stocks: StockService
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var results: [SearchResult] = []
    @State private var searchTask: Task<Void, Never>?
    @State private var selectedSymbol: String?
    @State private var quantity = ""
    @State private var avgPrice = ""
    @State private var isShort = false
    @State private var leverage = ""
    @State private var fees = ""
    @State private var purchaseDate = Date()
    /// Legacy/imported lots may genuinely have no date; forcing one on them
    /// would silently rewrite their cost basis at the wrong FX rate.
    @State private var hasPurchaseDate = true

    private var isEditing: Bool { editing != nil }

    init(editing: Holding?, onSave: @escaping (Holding) -> Void) {
        self.editing = editing
        self.onSave = onSave
        _selectedSymbol = State(initialValue: editing?.symbol)
        // `String(10.0)` renders "10.0" and `String(233.66)` can render
        // "233.66000000000001" — show the user the number they typed.
        _quantity = State(initialValue: editing.map { NumberEntry.text(abs($0.quantity), decimals: 6) } ?? "")
        _avgPrice = State(initialValue: editing.map { NumberEntry.text($0.avgPrice, decimals: 6) } ?? "")
        _isShort = State(initialValue: editing?.isShort ?? false)
        _leverage = State(initialValue: editing.flatMap { $0.leverage.map { NumberEntry.text($0, decimals: 2) } } ?? "")
        _purchaseDate = State(initialValue: editing?.purchaseDate ?? Date())
        _fees = State(initialValue: editing.flatMap { $0.fees.map { NumberEntry.text($0, decimals: 2) } } ?? "")
        _hasPurchaseDate = State(initialValue: editing.map { $0.purchaseDate != nil } ?? true)
    }


    private func avgPriceLabel(_ sym: String?) -> String {
        HoldingFormLabel.averagePrice(for: sym, stocks: stocks)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let symbol = selectedSymbol {
                    Section {
                        LabeledContent("Symbol", value: symbol)
                        TextField("Quantity", text: $quantity)
                            .keyboardType(.decimalPad)
                        TextField(avgPriceLabel(selectedSymbol), text: $avgPrice)
                            .keyboardType(.decimalPad)
                        TextField(HoldingFormLabel.commissions(for: selectedSymbol, stocks: stocks), text: $fees)
                            .keyboardType(.decimalPad)
                        // The purchase date drives the historical FX rate used
                        // for the cost basis and the start of the "All" curve —
                        // it used to be silently stamped as "today".
                        Toggle("Set purchase date", isOn: $hasPurchaseDate)
                        if hasPurchaseDate {
                            DatePicker("Purchase date", selection: $purchaseDate,
                                       in: ...Date(), displayedComponents: .date)
                        }
                        if storage.advancedPositions {
                            Toggle("Short position", isOn: $isShort)
                            TextField("Leverage (e.g. 2)", text: $leverage)
                                .keyboardType(.decimalPad)
                        }
                    } header: {
                        Text("Position").sectionLabelStyle()
                    } footer: {
                        if !hasPurchaseDate {
                            Text("Without a date the cost basis uses today's exchange rate and the \"All\" chart values this position across the whole window.")
                                .font(.appFootnote).foregroundStyle(SD.secondaryText)
                        }
                    }
                    .listRowBackground(SD.card)
                } else {
                    Section {
                        TextField("Search symbol", text: $query)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.characters)
                        ForEach(results) { r in
                            Button {
                                selectedSymbol = r.symbol
                                storage.setType(r.type, for: r.symbol)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.symbol).font(.appHeadline).foregroundStyle(SD.primaryText)
                                    Text(r.name).font(.appCaption).foregroundStyle(SD.secondaryText)
                                }
                            }
                            .tint(SD.primaryText)
                        }
                    } header: {
                        Text("Symbol").sectionLabelStyle()
                    }
                    .listRowBackground(SD.card)
                }

                // The Save button used to sit there silently inert on bad
                // input (e.g. a typo in the quantity). Say what's wrong.
                if let problem = validationMessage {
                    Section {
                        Label(problem, systemImage: "exclamationmark.triangle")
                            .font(.appFootnote)
                            .foregroundStyle(SD.loss)
                    }
                    .listRowBackground(SD.card)
                }
            }
            .scrollContentBackground(.hidden)
            .background(SD.background.ignoresSafeArea())
            .onChange(of: query) { _, q in
                searchTask?.cancel()
                guard q.count >= 2 else { results = []; return }
                searchTask = Task {
                    try? await Task.sleep(for: .milliseconds(250))
                    guard !Task.isCancelled else { return }
                    results = await stocks.search(query: q)
                }
            }
            .decimalKeyboardToolbar()
            .navigationTitle(isEditing ? "Edit position" : "Add position")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isEditing ? "Save" : "Add") { save() }
                        .disabled(!canSave)
                }
            }
        }
    }

    // MARK: - Validation & save

    private var parsedQuantity: Double? { NumberEntry.parse(quantity) }
    private var parsedPrice: Double? { NumberEntry.parse(avgPrice) }

    private var formState: HoldingFormState {
        HoldingForm.state(quantity: quantity, price: avgPrice,
                          leverage: leverage, advanced: storage.advancedPositions)
    }

    /// An enabled Save must actually save. It used to be enabled on an empty
    /// form too (no message = "nothing typed yet"), so tapping Add did nothing
    /// at all — the button looked broken rather than disabled.
    private var canSave: Bool { selectedSymbol != nil && formState.canSave }

    /// Nil when there's nothing to complain about; otherwise the problem, in words.
    private var validationMessage: LocalizedStringKey? {
        guard selectedSymbol != nil, let problem = formState.problem else { return nil }
        switch problem {
        case .quantityNotANumber: return "Quantity must be a number."
        case .quantityNotPositive: return "Quantity must be greater than zero."
        case .priceNotANumber: return "Average price must be a number."
        case .priceNotPositive: return "Average price must be greater than zero."
        case .leverageNotANumber: return "Leverage must be a number."
        case .leverageNotPositive: return "Leverage must be greater than zero."
        }
    }

    private func save() {
        guard let symbol = selectedSymbol,
              let qty = parsedQuantity, qty > 0,
              let price = parsedPrice, price > 0
        else { return }
        // Not `advancedPositions ? typed : nil`: with the setting off the field
        // is hidden, and editing a 2x position would have silently reset it.
        let lev = HoldingForm.resolvedLeverage(typed: leverage,
                                               advanced: storage.advancedPositions,
                                               existing: editing?.leverage)
        let holding = Holding(id: editing?.id ?? UUID(),
                              symbol: symbol,
                              quantity: isShort ? -qty : qty,
                              avgPrice: price,
                              purchaseDate: hasPurchaseDate ? purchaseDate : nil,
                              leverage: lev,
                              fees: NumberEntry.parse(fees).flatMap { $0 > 0 ? $0 : nil })
        onSave(holding)
        dismiss()
    }
}
