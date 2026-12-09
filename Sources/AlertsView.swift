import SwiftUI
import StockDockCore

/// Price alerts sheet for a single symbol: list of existing alerts + a form to
/// add a new one. Presented from `StockDetailView`'s bell toolbar button.
struct AlertsView: View {
    let symbol: String
    @EnvironmentObject private var storage: StorageService
    @EnvironmentObject private var stocks: StockService
    @Environment(\.dismiss) private var dismiss

    @State private var condition: AlertCondition = .priceAbove
    @State private var thresholdText: String = ""

    private var quote: StockQuote? { stocks.quotes[symbol] }

    private var currencySymbol: String {
        if let currency = quote?.currency, !currency.isEmpty {
            return StorageService.currencySymbol(for: currency)
        }
        return storage.preferredCurrencySymbol
    }

    private var symbolAlerts: [PriceAlert] {
        storage.alerts.filter { $0.symbol == symbol }
    }

    var body: some View {
        NavigationStack {
            List {
                existingAlertsSection
                addAlertSection
            }
            .scrollContentBackground(.hidden)
            .background(SD.background.ignoresSafeArea())
            .decimalKeyboardToolbar()
            .navigationTitle("Alerts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear(perform: prefillThreshold)
            .onChange(of: condition) { _, _ in prefillThreshold() }
        }
    }

    // MARK: - Existing alerts

    @ViewBuilder
    private var existingAlertsSection: some View {
        if !symbolAlerts.isEmpty {
            Section {
                ForEach(symbolAlerts) { alert in
                    alertRow(alert)
                }
                .onDelete { offsets in
                    offsets.map { symbolAlerts[$0] }.forEach { storage.removeAlert(id: $0.id) }
                }
            } header: {
                Text("Active alerts").sectionLabelStyle()
            }
            .listRowBackground(SD.card)
        }
    }

    @ViewBuilder
    private func alertRow(_ alert: PriceAlert) -> some View {
        HStack(spacing: 10) {
            Image(systemName: alert.condition.systemImage)
                .foregroundStyle(alert.isEnabled ? SD.accent : SD.secondaryText)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 4) {
                Text(AlertEvaluator.describe(alert, currencySymbol: currencySymbol))
                    .font(.appBody)
                    .foregroundStyle(SD.primaryText)
                if !alert.isEnabled {
                    Text("TRIGGERED")
                        .font(.inter(10, weight: .semibold))
                        .textCase(.uppercase)
                        .kerning(0.6)
                        .foregroundStyle(SD.secondaryText)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(SD.fill, in: Capsule())
                }
            }
            Spacer()
            if alert.isEnabled {
                Circle()
                    .fill(SD.gain)
                    .frame(width: 8, height: 8)
            } else {
                Button {
                    storage.setAlertEnabled(id: alert.id, enabled: true)
                } label: {
                    Text("Re-arm")
                        .font(.inter(12, weight: .semibold))
                        .foregroundStyle(SD.accent)
                }
                .buttonStyle(.plain)
            }
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                storage.removeAlert(id: alert.id)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    // MARK: - Add alert form

    private var needsThreshold: Bool {
        switch condition {
        case .priceAbove, .priceBelow, .dailyChangeUp, .dailyChangeDown: return true
        case .near52WeekHigh, .near52WeekLow: return false
        }
    }

    @ViewBuilder
    private var addAlertSection: some View {
        Section {
            Picker("Condition", selection: $condition) {
                ForEach(AlertCondition.allCases, id: \.self) { c in
                    Text(c.label).tag(c)
                }
            }

            if needsThreshold {
                HStack {
                    Text(condition.thresholdKind == .price ? "Price" : "Percent")
                        .foregroundStyle(SD.secondaryText)
                    Spacer()
                    TextField("Value", text: $thresholdText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .foregroundStyle(SD.primaryText)
                }
            } else {
                HStack {
                    Text("Within")
                        .foregroundStyle(SD.secondaryText)
                    Spacer()
                    TextField("Percent", text: $thresholdText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .foregroundStyle(SD.primaryText)
                    Text("%").foregroundStyle(SD.secondaryText)
                }
            }

            Button {
                addAlert()
            } label: {
                PremiumButtonLabel(title: "Add alert")
                    .opacity(canAdd ? 1 : 0.4)
            }
            .disabled(!canAdd)
            .listRowInsets(EdgeInsets())
            .padding(.vertical, 4)
            .buttonStyle(.plain)
        } header: {
            Text("New alert").sectionLabelStyle()
        }
        .listRowBackground(SD.card)
    }

    private var normalizedThreshold: Double? { NumberEntry.parse(thresholdText) }

    private var canAdd: Bool {
        guard let value = normalizedThreshold else { return false }
        return value > 0
    }

    private func prefillThreshold() {
        guard needsThreshold else { thresholdText = ""; return }
        if condition.thresholdKind == .price, let price = quote?.effectivePrice(), price > 0 {
            // Alert thresholds stay in the *quote's* own currency (the row above
            // labels it), so no display conversion here — but the number still
            // has to use the locale's decimal separator, or an Italian decimal
            // pad can't reproduce what we prefilled.
            let decimals = storage.resolvedPriceDecimals(symbol: symbol, price: price)
            thresholdText = NumberEntry.text(price, decimals: decimals)
        } else {
            thresholdText = ""
        }
    }

    private func addAlert() {
        guard let value = normalizedThreshold, value > 0 else { return }
        storage.addAlert(PriceAlert(symbol: symbol, condition: condition, threshold: value))
        thresholdText = ""
    }
}
