import SwiftUI
import StockDockCore

struct PortfoliosView: View {
    @EnvironmentObject private var storage: StorageService
    @EnvironmentObject private var stocks: StockService
    @ObservedObject private var allHours = HyperliquidService.shared
    @State private var newPortfolioName = ""
    @State private var showingNewPortfolio = false
    @State private var filter = ""
    @State private var renamingPortfolio: Portfolio?
    @State private var renameText = ""
    @State private var portfolioExportURL: ExportFile?

    /// Portfolios matching the search text by name or by any holding symbol
    /// (case-insensitive). Empty filter = everything. Only drives the list
    /// below — the aggregate overview always uses `storage.portfolios`.
    private var filteredPortfolios: [Portfolio] {
        let q = filter.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return storage.portfolios }
        return storage.portfolios.filter { p in
            p.name.localizedCaseInsensitiveContains(q)
                || p.holdings.contains { $0.symbol.localizedCaseInsensitiveContains(q) }
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if storage.portfolios.isEmpty {
                    ContentUnavailableView(
                        "No portfolios",
                        systemImage: "chart.pie",
                        description: Text("Create a portfolio to track P&L on your positions.")
                    )
                    .tint(SD.accent)
                    .foregroundStyle(SD.secondaryText)
                } else {
                    List {
                        // Aggregate net-worth overview across ALL portfolios (unfiltered).
                        if storage.portfolios.count > 1 {
                            Section {
                                PortfolioOverviewView(scope: .all)
                                    .listRowBackground(Color.clear)
                                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                                    .listRowSeparator(.hidden)
                            } header: {
                                Text("All portfolios").sectionLabelStyle()
                            }
                        }
                        globalPositionsSection
                        portfoliosSection
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(SD.background.ignoresSafeArea())
            .navigationTitle("Portfolios")
            .searchable(text: $filter, prompt: "Filter")
            .navigationDestination(for: UUID.self) { id in
                if let p = storage.portfolios.first(where: { $0.id == id }) {
                    PortfolioDetailView(portfolioID: p.id)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingNewPortfolio = true } label: { Image(systemName: "plus") }
                }
            }
            .sheet(item: $portfolioExportURL) { file in
                ShareSheet(activityItems: [file.url])
            }
            .alert("New portfolio", isPresented: $showingNewPortfolio) {
                TextField("Name", text: $newPortfolioName)
                Button("Create") {
                    let name = newPortfolioName.trimmingCharacters(in: .whitespaces)
                    if !name.isEmpty { storage.addPortfolio(name: name) }
                    newPortfolioName = ""
                }
                Button("Cancel", role: .cancel) { newPortfolioName = "" }
            }
            .alert("Rename portfolio", isPresented: Binding(
                get: { renamingPortfolio != nil },
                set: { if !$0 { renamingPortfolio = nil } }
            )) {
                TextField("Name", text: $renameText)
                Button("Save") {
                    if let p = renamingPortfolio {
                        let name = renameText.trimmingCharacters(in: .whitespaces)
                        if !name.isEmpty { storage.renamePortfolio(id: p.id, name: name) }
                    }
                    renamingPortfolio = nil
                    renameText = ""
                }
                Button("Cancel", role: .cancel) {
                    renamingPortfolio = nil
                    renameText = ""
                }
            }
        }
    }

    @ViewBuilder
    private var globalPositionsSection: some View {
        let globals = GlobalPosition.all(storage: storage, stocks: stocks)
        if !globals.isEmpty {
            Section {
                ForEach(globals) { p in
                    GlobalPositionRow(position: p)
                        .listRowBackground(SD.card)
                        .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
                        .listRowSeparatorTint(SD.border)
                }
            } header: {
                Text("Average buy price").sectionLabelStyle()
            }
        }
    }

    @ViewBuilder
    private var portfoliosSection: some View {
        Section {
            ForEach(filteredPortfolios) { portfolio in
                NavigationLink(value: portfolio.id) {
                    PortfolioSummaryRow(portfolio: portfolio)
                }
                .listRowBackground(SD.card)
                .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
                .listRowSeparatorTint(SD.border)
                .swipeActions(edge: .trailing) {
                    // Explicit Delete: a custom trailing swipe action replaces the
                    // automatic swipe-to-delete that `.onDelete` would otherwise
                    // provide, so without this button the row can't be deleted.
                    Button(role: .destructive) {
                        storage.deletePortfolio(id: portfolio.id)
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                    Button {
                        renameText = portfolio.name
                        renamingPortfolio = portfolio
                    } label: {
                        Label("Rename", systemImage: "pencil")
                    }
                    .tint(SD.accent)
                }
                .swipeActions(edge: .leading) {
                    Button {
                        exportPortfolio(portfolio)
                    } label: {
                        Label("Export", systemImage: "square.and.arrow.up")
                    }
                    .tint(SD.secondaryText)
                }
                .contextMenu {
                    Button {
                        exportPortfolio(portfolio)
                    } label: {
                        Label("Export", systemImage: "square.and.arrow.up")
                    }
                }
            }
            .onDelete { offsets in
                // Delete by id (filtered offsets != full-array offsets); the
                // by-id path also clears the portfolio's notifications/snapshots.
                offsets.map { filteredPortfolios[$0].id }.forEach(storage.deletePortfolio(id:))
            }
        } header: {
            if storage.portfolios.count > 1 {
                Text("Portfolios").sectionLabelStyle()
            }
        }
    }

    /// Exports a single portfolio as JSON and presents the share sheet (mirrors
    /// the macOS per-portfolio "Export" context-menu action). Settings still
    /// offers the export-all path.
    private func exportPortfolio(_ portfolio: Portfolio) {
        guard let data = storage.exportPortfolios([portfolio]) else { return }
        let safeName = portfolio.name
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .joined(separator: "-")
        let base = safeName.isEmpty ? "portfolio" : safeName
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("StockDock-\(base).json")
        do {
            try data.write(to: url, options: .atomic)
            portfolioExportURL = ExportFile(url: url)
        } catch {
            // Best-effort export; silently no-ops on write failure.
        }
    }
}
