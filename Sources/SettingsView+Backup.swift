import SwiftUI
import StockDockCore

/// Settings → Backup: export, import and restore.
extension SettingsView {
    @ViewBuilder var dataSection: some View {
        Section {
            Button("Export backup") { exportBackup() }
            Button("Export portfolios only") { exportPortfolios() }
            Button("Export watchlist only") { exportWatchlist() }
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

    /// Whole-document backup — everything needed to move to a new iPhone.
    private func exportBackup() {
        guard let data = storage.exportBackup() else { return }
        share(data, named: "StockDock-backup.json")
    }

    private func exportPortfolios() {
        guard let data = storage.exportPortfolios(storage.portfolios) else { return }
        share(data, named: "StockDock-portfolios.json")
    }

    private func exportWatchlist() {
        guard let data = storage.exportWatchlist() else { return }
        share(data, named: "StockDock-watchlist.json")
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

    func handleImportResult(_ result: Result<URL, Error>) {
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
        // portfolios-only or watchlist-only export merges. Detected from the
        // payload so the user never has to know which button produced the file.
        if StorageService.isBackup(data) {
            pendingBackup = data
            showRestoreConfirm = true
        } else if let added = storage.importWatchlist(from: data) {
            importResultMessage = added == 0
                ? String(localized: "Every symbol in the file is already in your watchlist.")
                : String(localized: "Symbols added to your watchlist: \(added)")
            showImportResult = true
        } else if let imported = storage.importPortfolios(from: data) {
            // Regenerates UUIDs + de-dups names to avoid id collisions on re-import.
            storage.mergeImportedPortfolios(imported)
            importResultMessage = String(localized: "Imported \(imported.count) portfolios.")
            showImportResult = true
        } else {
            importResultMessage = String(localized: "That file wasn't exported from StockDock.")
            showImportResult = true
        }
    }

    func restorePendingBackup() {
        guard let data = pendingBackup else { return }
        pendingBackup = nil
        if storage.importBackup(from: data) {
            importResultMessage = String(localized: "Backup restored.")
        } else {
            importResultMessage = String(localized: "That backup could not be read.")
        }
        showImportResult = true
    }
}
