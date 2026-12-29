import SwiftUI
import UserNotifications
import StockDockCore

/// Central notifications hub, mirroring the macOS Settings → Notifications panel:
/// one place to see and manage every price alert and every portfolio
/// notification, add new ones, and clear them all. Reached from Settings.
struct NotificationCenterView: View {
    @EnvironmentObject private var storage: StorageService
    @EnvironmentObject private var stocks: StockService

    @State private var authStatus: UNAuthorizationStatus = .notDetermined
    @State private var pickingSymbol = false
    @State private var alertSymbol: String?
    @State private var pickingPortfolio = false
    @State private var notifPortfolioID: UUID?
    @State private var showClearAlerts = false
    @State private var showClearPortfolioNotifs = false

    var body: some View {
        List {
            permissionSection
            priceAlertsSection
            portfolioNotificationsSection
        }
        .scrollContentBackground(.hidden)
        .background(SD.background.ignoresSafeArea())
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .task { await refreshAuthStatus() }
        // Add a price alert: pick a symbol, then edit its alerts.
        .sheet(isPresented: $pickingSymbol) {
            SymbolPickerSheet(symbols: trackedSymbols) { picked in
                pickingSymbol = false
                alertSymbol = picked
            }
        }
        .sheet(item: Binding(get: { alertSymbol.map(IdentifiedSymbol.init) },
                             set: { alertSymbol = $0?.value })) { item in
            AlertsView(symbol: item.value)
        }
        // Add a portfolio notification: pick a portfolio, then edit its rules.
        .sheet(isPresented: $pickingPortfolio) {
            PortfolioPickerSheet(portfolios: storage.portfolios) { id in
                pickingPortfolio = false
                notifPortfolioID = id
            }
        }
        .sheet(item: Binding(get: { notifPortfolioID.map(IdentifiedUUID.init) },
                             set: { notifPortfolioID = $0?.value })) { item in
            NavigationStack { PortfolioNotificationsView(portfolioID: item.value) }
        }
        .alert("Clear all alerts", isPresented: $showClearAlerts) {
            Button("Cancel", role: .cancel) {}
            Button("Clear all", role: .destructive) { storage.removeAllAlerts() }
        } message: {
            Text("This deletes every price alert. This cannot be undone.")
        }
        .alert("Clear all portfolio notifications", isPresented: $showClearPortfolioNotifs) {
            Button("Cancel", role: .cancel) {}
            Button("Clear all", role: .destructive) { storage.removeAllPortfolioNotifications() }
        } message: {
            Text("This deletes every portfolio notification. This cannot be undone.")
        }
    }

    // MARK: - Permission

    @ViewBuilder
    private var permissionSection: some View {
        if authStatus != .authorized {
            Section {
                HStack(spacing: 10) {
                    Image(systemName: "bell.slash").foregroundStyle(SD.loss)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Notifications are off").font(.appBody).foregroundStyle(SD.primaryText)
                        Text(authStatus == .denied
                             ? "Enable them in iOS Settings to get alerts."
                             : "Allow notifications to get price & portfolio alerts.")
                            .font(.appFootnote).foregroundStyle(SD.secondaryText)
                    }
                    Spacer()
                    Button(authStatus == .denied ? "Open Settings" : "Enable") {
                        if authStatus == .denied {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        } else {
                            NotificationManager.shared.requestAuthorization()
                            Task { try? await Task.sleep(for: .seconds(1)); await refreshAuthStatus() }
                        }
                    }
                    .font(.appBody.weight(.semibold)).foregroundStyle(SD.accent)
                }
            }
            .listRowBackground(SD.card)
        }
    }

    // MARK: - Price alerts

    private var trackedSymbols: [String] {
        let syms = Set(storage.watchlist).union(storage.portfolios.flatMap { $0.holdings.map(\.symbol) })
        return syms.sorted()
    }

    @ViewBuilder
    private var priceAlertsSection: some View {
        Section {
            Button { pickingSymbol = true } label: {
                Label("Add price alert", systemImage: "plus.circle.fill")
                    .foregroundStyle(SD.accent)
            }
            if storage.alerts.isEmpty {
                Text("No price alerts yet. Add one for any stock you track.")
                    .font(.appFootnote).foregroundStyle(SD.secondaryText)
            } else {
                ForEach(storage.alerts) { alert in
                    alertRow(alert)
                }
                .onDelete { offsets in
                    offsets.map { storage.alerts[$0] }.forEach { storage.removeAlert(id: $0.id) }
                }
            }
        } header: {
            HStack {
                Text("Price alerts").sectionLabelStyle()
                Spacer()
                if !storage.alerts.isEmpty {
                    Button("Clear all") { showClearAlerts = true }
                        .font(.appFootnote).foregroundStyle(SD.loss).textCase(nil)
                }
            }
        }
        .listRowBackground(SD.card)
    }

    private func alertRow(_ alert: PriceAlert) -> some View {
        let currency = StorageService.currencySymbol(
            for: stocks.quotes[alert.symbol]?.currency ?? storage.preferredCurrency)
        return HStack(spacing: 10) {
            Image(systemName: alert.condition.systemImage)
                .foregroundStyle(alert.isEnabled ? SD.accent : SD.secondaryText)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(alert.symbol).font(.appHeadline).foregroundStyle(SD.primaryText)
                Text(AlertEvaluator.describe(alert, currencySymbol: currency))
                    .font(.appFootnote).foregroundStyle(SD.secondaryText)
            }
            Spacer()
            if alert.isEnabled {
                Circle().fill(SD.gain).frame(width: 8, height: 8)
            } else {
                Button("Re-arm") { storage.setAlertEnabled(id: alert.id, enabled: true) }
                    .font(.inter(12, weight: .semibold)).foregroundStyle(SD.accent)
                    .buttonStyle(.plain)
            }
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { storage.removeAlert(id: alert.id) } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    // MARK: - Portfolio notifications

    /// Portfolios that currently have at least one notification rule.
    private var portfoliosWithNotifs: [(portfolio: Portfolio, rules: [PortfolioNotification])] {
        storage.portfolios.compactMap { p in
            let rules = storage.portfolioNotifications[p.id.uuidString] ?? []
            return rules.isEmpty ? nil : (p, rules)
        }
    }

    @ViewBuilder
    private var portfolioNotificationsSection: some View {
        Section {
            Button { pickingPortfolio = true } label: {
                Label("Add portfolio notification", systemImage: "plus.circle.fill")
                    .foregroundStyle(SD.accent)
            }
            .disabled(storage.portfolios.isEmpty)
            if portfoliosWithNotifs.isEmpty {
                Text(storage.portfolios.isEmpty
                     ? "Create a portfolio first, then add notifications."
                     : "No portfolio notifications yet.")
                    .font(.appFootnote).foregroundStyle(SD.secondaryText)
            } else {
                ForEach(portfoliosWithNotifs, id: \.portfolio.id) { entry in
                    ForEach(entry.rules) { rule in
                        portfolioRow(portfolio: entry.portfolio, rule: rule)
                    }
                }
            }
        } header: {
            HStack {
                Text("Portfolio notifications").sectionLabelStyle()
                Spacer()
                if !portfoliosWithNotifs.isEmpty {
                    Button("Clear all") { showClearPortfolioNotifs = true }
                        .font(.appFootnote).foregroundStyle(SD.loss).textCase(nil)
                }
            }
        }
        .listRowBackground(SD.card)
    }

    private func portfolioRow(portfolio: Portfolio, rule: PortfolioNotification) -> some View {
        HStack(spacing: 10) {
            Image(systemName: rule.mode.systemImage)
                .foregroundStyle(rule.isEnabled ? SD.accent : SD.secondaryText)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(portfolio.name).font(.appHeadline).foregroundStyle(SD.primaryText)
                Text(ruleDescription(rule)).font(.appFootnote).foregroundStyle(SD.secondaryText)
            }
            Spacer()
            Toggle("", isOn: Binding(
                get: { rule.isEnabled },
                set: { storage.setPortfolioNotificationEnabled(id: rule.id, in: portfolio.id, enabled: $0) }
            ))
            .labelsHidden().tint(SD.accent)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                storage.removePortfolioNotification(id: rule.id, from: portfolio.id)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private func ruleDescription(_ rule: PortfolioNotification) -> String {
        let currency = storage.preferredCurrencySymbol
        switch rule.mode.thresholdKind {
        case .percent: return "\(rule.mode.label) · ≥ \(String(format: "%.1f", rule.threshold))%"
        case .currency: return "\(rule.mode.label) · ≥ \(currency)\(StorageService.formatNumber(rule.threshold, decimals: 0))"
        case .hour: return "\(rule.mode.label) · " + String(localized: "after \(Int(rule.threshold)):00")
        }
    }

    // MARK: - Helpers

    private func refreshAuthStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        authStatus = settings.authorizationStatus
    }
}

// Identifiable wrappers so plain String/UUID can drive `.sheet(item:)`.
private struct IdentifiedSymbol: Identifiable { let value: String; var id: String { value } }
private struct IdentifiedUUID: Identifiable { let value: UUID; var id: UUID { value } }
