import SwiftUI
import UIKit
import StoreKit
import UniformTypeIdentifiers
import StockDockCore

struct SettingsView: View {
    @EnvironmentObject private var storage: StorageService
    @Environment(\.openURL) private var openURL

    /// Il file arriva al foglio con l'apertura (`sheet(item:)`): con un Bool a parte,
    /// su iPhone il foglio poteva partire con l'URL ancora nil, cioe' vuoto.
    @State private var exportFile: ExportFile?
    @State private var isImporting = false
    @State private var importResultMessage: String?
    @State private var showImportResult = false
    @State private var showResetConfirm = false
    /// Backup bytes waiting for the user to confirm the (destructive) restore.
    @State private var pendingBackup: Data?
    @State private var showRestoreConfirm = false
    /// Shown once when the launch found an unreadable document and quarantined it.
    @State private var showCorruptNotice = false

    /// Types the import picker accepts. `.json` is the exported format, but files
    /// round-tripped through Files/AirDrop/other apps sometimes resolve to a
    /// broader UTI (public.text / public.data) and would otherwise be greyed out
    /// and unselectable. We accept those too; `importPortfolios` validates the
    /// contents and rejects anything that isn't a real portfolio file.
    private static let importTypes: [UTType] = [.json, .plainText, .text, .data]

    var body: some View {
        NavigationStack {
            Form {
                generalSection
                currencySection
                appearanceSection
                fontSection
                watchlistSection
                colorsSection
                advancedSection
                notificationsSection
                dataSection
                syncSection
                supportSection
                legalSection
                resetSection
            }
            .scrollContentBackground(.hidden)
            .background(SD.background.ignoresSafeArea())
            .navigationTitle("Settings")
            .sheet(item: $exportFile) { file in
                ShareSheet(activityItems: [file.url])
            }
            .fileImporter(isPresented: $isImporting, allowedContentTypes: Self.importTypes) { result in
                handleImportResult(result)
            }
            .alert("Import", isPresented: $showImportResult, presenting: importResultMessage) { _ in
                Button("OK", role: .cancel) {}
            } message: { message in
                Text(message)
            }
            .confirmationDialog(
                "Restore this backup? It replaces your current watchlist, portfolios, alerts and settings.",
                isPresented: $showRestoreConfirm,
                titleVisibility: .visible
            ) {
                Button("Replace everything", role: .destructive) { restorePendingBackup() }
                Button("Cancel", role: .cancel) { pendingBackup = nil }
            }
            .alert("Data file recovered", isPresented: $showCorruptNotice) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("StockDock couldn't read its saved data at launch and started fresh. Your old file was kept as \(storage.corruptDocumentBackupURL?.lastPathComponent ?? "a backup") in the app's folder, so nothing was overwritten.")
            }
            .onAppear { showCorruptNotice = storage.corruptDocumentBackupURL != nil }
        }
    }

    // MARK: - Sections

    @ViewBuilder private var generalSection: some View {
        Section {
            Toggle("Show extended hours", isOn: $storage.showExtendedHours)
            if storage.showExtendedHours {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Overnight & weekends (Hyperliquid)", isOn: $storage.showAllHoursPrices)
                    Text("Perpetual futures price when there is no Pre/Post session, not the official quote")
                        .font(.appFootnote)
                        .foregroundStyle(SD.secondaryText)
                }
                .padding(.leading, 16)
            }
            Toggle("Show News tab", isOn: $storage.showNewsTab)
        } header: {
            Text("General").sectionLabelStyle()
        }
        .listRowBackground(SD.card)
    }

    @ViewBuilder private var currencySection: some View {
        Section {
            Picker("Stock price currency", selection: $storage.stockPriceCurrency) {
                Text("Original").tag("")
                ForEach(StorageService.supportedCurrencies, id: \.self) { code in
                    Text(code).tag(code)
                }
            }
            Picker("Portfolio currency", selection: $storage.preferredCurrency) {
                ForEach(StorageService.supportedCurrencies, id: \.self) { code in
                    Text(code).tag(code)
                }
            }
        } header: {
            Text("Currency").sectionLabelStyle()
        }
        .listRowBackground(SD.card)
    }

    @ViewBuilder private var appearanceSection: some View {
        Section {
            Picker("Theme", selection: Binding(
                get: { storage.appearanceMode },
                set: { storage.appearanceMode = $0 }
            )) {
                ForEach(AppearanceMode.allCases, id: \.self) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            Picker("Value decimals", selection: $storage.valueDecimals) {
                Text("Auto").tag(-1)
                ForEach(0...4, id: \.self) { d in
                    Text("\(d)").tag(d)
                }
            }
            Stepper("Percent decimals: \(storage.percentDecimals)",
                    value: $storage.percentDecimals, in: 0...4)
        } header: {
            Text("Appearance").sectionLabelStyle()
        }
        .listRowBackground(SD.card)
    }

    @ViewBuilder private var fontSection: some View {
        Section {
            Picker("Font family", selection: $storage.fontFamily) {
                ForEach(FontRegistration.availableFonts, id: \.family) { font in
                    Text(font.label)
                        .font(.custom(font.family, size: 15))
                        .tag(font.family)
                }
            }
            HStack(spacing: 12) {
                Text("A").font(.custom(storage.fontFamily, size: 12)).foregroundStyle(SD.secondaryText)
                Slider(value: Binding(
                    get: { Double(storage.fontSizeLevel) },
                    set: { storage.fontSizeLevel = Int($0) }
                ), in: 7...13, step: 1)
                Text("A").font(.custom(storage.fontFamily, size: 20)).foregroundStyle(SD.secondaryText)
            }
        } header: {
            Text("Font").sectionLabelStyle()
        } footer: {
            Text("Size: \(storage.fontSizeLevel)")
                .font(.appFootnote)
                .foregroundStyle(SD.secondaryText)
        }
        .listRowBackground(SD.card)
    }

    @ViewBuilder private var resetSection: some View {
        Section {
            Button("Reset all settings", role: .destructive) {
                showResetConfirm = true
            }
            .confirmationDialog(
                "Reset all settings to defaults? Your watchlist and portfolios are kept.",
                isPresented: $showResetConfirm,
                titleVisibility: .visible
            ) {
                Button("Reset", role: .destructive) { storage.resetToDefaults() }
                Button("Cancel", role: .cancel) {}
            }
        }
        .listRowBackground(SD.card)
    }

    @ViewBuilder private var watchlistSection: some View {
        Section {
            Toggle("Company name", isOn: $storage.showCompanyName)
            Toggle("Day range", isOn: $storage.showDayRange)
            Toggle("52-week range bar", isOn: $storage.show52WeekBar)
            Toggle("Absolute change", isOn: $storage.showAbsoluteChange)
            Button("Reset to defaults") {
                storage.showCompanyName = true
                storage.showDayRange = true
                storage.show52WeekBar = true
                storage.showAbsoluteChange = true
            }
            .foregroundStyle(SD.accent)
        } header: {
            Text("Watchlist").sectionLabelStyle()
        }
        .listRowBackground(SD.card)
    }

    @ViewBuilder private var colorsSection: some View {
        Section {
            ColorPicker("Gain color", selection: gainColorBinding, supportsOpacity: false)
            ColorPicker("Loss color", selection: lossColorBinding, supportsOpacity: false)
            Button("Reset to default") {
                storage.gainColorHex = ""
                storage.lossColorHex = ""
            }
            .foregroundStyle(SD.accent)
        } header: {
            Text("Colors").sectionLabelStyle()
        }
        .listRowBackground(SD.card)
    }

    @ViewBuilder private var advancedSection: some View {
        Section {
            Toggle("Short positions & leverage", isOn: $storage.advancedPositions)
        } header: {
            Text("Advanced").sectionLabelStyle()
        }
        .listRowBackground(SD.card)
    }

    /// This section used to claim `Sync: iCloud` with a footer promising that
    /// "watchlist, portfolios and settings sync across your devices". They
    /// don't: the app deliberately leaves `StorageService.iCloudContainerIdentifier`
    /// nil and ships no CloudKit entitlement, so everything is local. Saying so
    /// plainly — and pointing at the backup that *does* work — beats a setting
    /// that lies.
    @ViewBuilder private var syncSection: some View {
        Section {
            LabeledContent("Storage", value: String(localized: "On this device"))
            LabeledContent("Version", value: appVersion)
        } header: {
            Text("About").sectionLabelStyle()
        } footer: {
            Text("Your data never leaves this iPhone — there is no account and no server. Use Backup below to move it to another device.")
                .font(.appFootnote)
                .foregroundStyle(SD.secondaryText)
        }
        .listRowBackground(SD.card)
    }

    @ViewBuilder private var notificationsSection: some View {
        Section {
            NavigationLink {
                NotificationCenterView()
            } label: {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Alerts & notifications").foregroundStyle(SD.primaryText)
                        Text(notificationsSummary).font(.appFootnote).foregroundStyle(SD.secondaryText)
                    }
                } icon: {
                    Image(systemName: "bell.badge").foregroundStyle(SD.accent)
                }
            }
            Toggle("Mirror to Discord/Slack", isOn: $storage.discordEnabled)
            TextField("Webhook URL", text: $storage.discordWebhookURL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            if !storage.discordWebhookURL.isEmpty {
                Text(webhookIsValid ? "Valid webhook URL" : "Not a recognized Discord/Slack webhook URL")
                    .font(.appFootnote)
                    .foregroundStyle(webhookIsValid ? SD.gain : SD.loss)
            }
            Button("Send test") {
                Task {
                    await WebhookNotifier.send(
                        to: storage.discordWebhookURL,
                        title: "StockDock",
                        body: "Test notification ✅",
                        color: WebhookNotifier.Color.neutral
                    )
                }
            }
            .disabled(!webhookIsValid)
        } header: {
            Text("Notifications").sectionLabelStyle()
        }
        .listRowBackground(SD.card)
    }

    @ViewBuilder private var dataSection: some View {
        Section {
            Button("Export backup") { exportBackup() }
            Button("Export portfolios only") { exportPortfolios() }
            Button("Import…") { isImporting = true }
        } header: {
            Text("Backup").sectionLabelStyle()
        } footer: {
            Text("A backup holds your watchlist, portfolios, alerts and settings — everything needed to move to a new iPhone. Import detects which kind of file you picked.")
                .font(.appFootnote)
                .foregroundStyle(SD.secondaryText)
        }
        .listRowBackground(SD.card)
    }

    @ViewBuilder private var supportSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text("Enjoying StockDock?")
                    .font(.appHeadline)
                Text("Free & open source forever.")
                    .font(.appFootnote)
                    .foregroundStyle(SD.secondaryText)
            }
            Button("Become a Sponsor") {
                openURL(URL(string: "https://github.com/sponsors/simonsruggi")!)
            }
            .foregroundStyle(Color.pink)
            Button("Rate the App") {
                // Settings review touchpoint: direct write-a-review link (the
                // native requestReview prompt lives only in the contextual gate).
                openURL(URL(string: "https://apps.apple.com/app/id6792590751?action=write-a-review")!)
            }
            Button("Contact") {
                SupportMailer.open(appDisplayName: "StockDock", subject: "StockDock Feedback", isPro: false)
            }
        } header: {
            Text("Support").sectionLabelStyle()
        }
        .listRowBackground(SD.card)
    }

    @ViewBuilder private var legalSection: some View {
        Section {
            // No self-hosted Privacy Policy page exists for StockDock yet
            // (see app-policies repo), so only the Apple standard EULA is
            // linked here for Terms. Do not add a Privacy link until a real
            // page is published — a broken link is worse than none.
            Button("Terms of Use") {
                openURL(URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
            }
        } header: {
            Text("Legal").sectionLabelStyle()
        }
        .listRowBackground(SD.card)
    }

    private var webhookIsValid: Bool {
        WebhookNotifier.isValid(storage.discordWebhookURL)
    }

    /// One-line count of configured alerts + portfolio notifications.
    private var notificationsSummary: String {
        let alerts = storage.alerts.count
        let notifs = storage.portfolioNotifications.values.reduce(0) { $0 + $1.count }
        if alerts == 0 && notifs == 0 { return "Add price & portfolio alerts" }
        var parts: [String] = []
        if alerts > 0 { parts.append("\(alerts) alert\(alerts == 1 ? "" : "s")") }
        if notifs > 0 { parts.append("\(notifs) portfolio rule\(notifs == 1 ? "" : "s")") }
        return parts.joined(separator: " · ")
    }

    /// Whole-document backup — the only way to move a watchlist off the device
    /// now that iCloud sync is off.
    private func exportBackup() {
        guard let data = storage.exportBackup() else { return }
        share(data, named: "StockDock-backup.json")
    }

    private func exportPortfolios() {
        guard let data = storage.exportPortfolios(storage.portfolios) else { return }
        share(data, named: "StockDock-portfolios.json")
    }

    private func share(_ data: Data, named name: String) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try data.write(to: url, options: .atomic)
            exportFile = ExportFile(url: url)
        } catch {
            importResultMessage = String(localized: "Could not prepare the file for export.")
            showImportResult = true
        }
    }

    private func handleImportResult(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else {
            importResultMessage = String(localized: "Could not import the selected file.")
            showImportResult = true
            return
        }
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            importResultMessage = String(localized: "Could not read the selected file.")
            showImportResult = true
            return
        }
        // A full backup replaces everything (destructive → confirm first); a
        // portfolios-only export merges. Detected from the payload so the user
        // never has to know which button produced the file.
        if StorageService.isBackup(data) {
            pendingBackup = data
            showRestoreConfirm = true
        } else if let imported = storage.importPortfolios(from: data) {
            // Regenerates UUIDs + de-dups names to avoid id collisions on re-import.
            storage.mergeImportedPortfolios(imported)
            importResultMessage = String(localized: "Imported \(imported.count) portfolios.")
            showImportResult = true
        } else {
            importResultMessage = String(localized: "That file isn't a StockDock backup or portfolio export.")
            showImportResult = true
        }
    }

    private func restorePendingBackup() {
        guard let data = pendingBackup else { return }
        pendingBackup = nil
        if storage.importBackup(from: data) {
            importResultMessage = String(localized: "Backup restored.")
        } else {
            importResultMessage = String(localized: "That backup could not be read.")
        }
        showImportResult = true
    }

    // MARK: - Color bindings

    private var gainColorBinding: Binding<Color> {
        Binding(
            get: { storage.gainColorHex.isEmpty ? SD.gain : .fromHex(storage.gainColorHex) },
            set: { storage.gainColorHex = $0.hexString }
        )
    }

    private var lossColorBinding: Binding<Color> {
        Binding(
            get: { storage.lossColorHex.isEmpty ? SD.loss : .fromHex(storage.lossColorHex) },
            set: { storage.lossColorHex = $0.hexString }
        )
    }

    private var appVersion: String {
        "\(Bundle.main.shortVersion) (\(Bundle.main.buildNumber))"
    }
}
