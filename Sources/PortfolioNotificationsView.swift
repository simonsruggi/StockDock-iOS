import SwiftUI
import StockDockCore

/// Recurring notification rules for a single portfolio (daily move, milestone,
/// daily summary). List of existing rules + a form to add a new one.
struct PortfolioNotificationsView: View {
    let portfolioID: UUID
    @EnvironmentObject private var storage: StorageService

    @State private var mode: PortfolioNotificationMode = .dailyPercent
    @State private var thresholdText: String = ""

    private var currencySymbol: String {
        storage.preferredCurrencySymbol
    }

    private var existing: [PortfolioNotification] {
        storage.portfolioNotifications[portfolioID.uuidString] ?? []
    }

    var body: some View {
        List {
            existingSection
            addSection
        }
        .scrollContentBackground(.hidden)
        .background(SD.background.ignoresSafeArea())
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { thresholdText = format(mode.defaultThreshold) }
        .onChange(of: mode) { _, newMode in thresholdText = format(newMode.defaultThreshold) }
    }

    // MARK: - Existing

    @ViewBuilder
    private var existingSection: some View {
        if !existing.isEmpty {
            Section {
                ForEach(existing) { notification in
                    notificationRow(notification)
                }
                .onDelete { offsets in
                    offsets.map { existing[$0] }.forEach {
                        storage.removePortfolioNotification(id: $0.id, from: portfolioID)
                    }
                }
            } header: {
                Text("Active notifications").sectionLabelStyle()
            }
            .listRowBackground(SD.card)
        }
    }

    @ViewBuilder
    private func notificationRow(_ notification: PortfolioNotification) -> some View {
        HStack(spacing: 10) {
            Image(systemName: notification.mode.systemImage)
                .foregroundStyle(notification.isEnabled ? SD.accent : SD.secondaryText)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(notification.mode.label)
                    .font(.appBody)
                    .foregroundStyle(SD.primaryText)
                Text(describe(notification))
                    .font(.appFootnote)
                    .foregroundStyle(SD.secondaryText)
            }
            Spacer()
            Toggle("", isOn: Binding(
                get: { notification.isEnabled },
                set: { storage.setPortfolioNotificationEnabled(id: notification.id, in: portfolioID, enabled: $0) }
            ))
            .labelsHidden()
            .tint(SD.accent)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                storage.removePortfolioNotification(id: notification.id, from: portfolioID)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private func describe(_ notification: PortfolioNotification) -> String {
        switch notification.mode.thresholdKind {
        case .percent:
            return "\u{2265} \(String(format: "%.1f", notification.threshold))%"
        case .currency:
            return "\u{2265} \(currencySymbol)\(StorageService.formatNumber(notification.threshold, decimals: 0))"
        case .hour:
            return String(localized: "After \(Int(notification.threshold)):00")
        }
    }

    // MARK: - Add form

    @ViewBuilder
    private var addSection: some View {
        Section {
            Picker("Type", selection: $mode) {
                ForEach(PortfolioNotificationMode.allCases, id: \.self) { m in
                    Text(m.label).tag(m)
                }
            }

            HStack {
                Text(thresholdLabel).foregroundStyle(SD.secondaryText)
                Spacer()
                TextField("Value", text: $thresholdText)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .foregroundStyle(SD.primaryText)
                Text(thresholdUnit).foregroundStyle(SD.secondaryText)
            }

            Text(mode.help)
                .font(.appFootnote)
                .foregroundStyle(SD.secondaryText)

            Button {
                addNotification()
            } label: {
                PremiumButtonLabel(title: "Add notification")
                    .opacity(canAdd ? 1 : 0.4)
            }
            .disabled(!canAdd)
            .listRowInsets(EdgeInsets())
            .padding(.vertical, 4)
            .buttonStyle(.plain)
        } header: {
            Text("New notification").sectionLabelStyle()
        }
        .listRowBackground(SD.card)
    }

    private var thresholdLabel: String {
        switch mode.thresholdKind {
        case .percent: return String(localized: "Move")
        case .currency: return String(localized: "Amount")
        case .hour: return String(localized: "Hour")
        }
    }

    private var thresholdUnit: String {
        switch mode.thresholdKind {
        case .percent: return "%"
        case .currency: return currencySymbol
        case .hour: return "h"
        }
    }

    /// Field text, not display text: no grouping separator, or "10.000" would parse back as 10.
    private func format(_ value: Double) -> String {
        mode.thresholdKind == .hour ? String(Int(value)) : NumberEntry.text(value, decimals: mode.thresholdKind == .percent ? 1 : 0)
    }

    private var normalizedThreshold: Double? { NumberEntry.parse(thresholdText) }

    private var canAdd: Bool {
        guard let value = normalizedThreshold else { return false }
        if mode.thresholdKind == .hour { return value >= 0 && value < 24 }
        return value > 0
    }

    private func addNotification() {
        guard let value = normalizedThreshold, canAdd else { return }
        storage.addPortfolioNotification(PortfolioNotification(mode: mode, threshold: value), to: portfolioID)
        thresholdText = format(mode.defaultThreshold)
    }
}
