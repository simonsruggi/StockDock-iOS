import SwiftUI
import StockDockCore

struct WatchlistView: View {
    @EnvironmentObject private var storage: StorageService
    /// Read, not observed: the list must not redraw on every price tick. Each
    /// row follows its own symbol (`LiveWatchlistRow`); what the list itself
    /// takes from the prices is refreshed below, at its own pace.
    private var stocks: StockService { .shared }
    @State private var feedProblem: StockService.FeedProblem?
    /// Bumped when a performance-sorted list must re-rank.
    @State private var rankRevision = 0
    @State private var showingSearch = false
    @State private var filter = ""
    /// Il filtro gira su questo valore, aggiornato ~250ms dopo l'ultimo tasto: ogni
    /// carattere altrimenti rivaluta il body e fa ricalcolare a List l'intera lista.
    @State private var debouncedFilter = ""
    @State private var quickAddSymbol: QuickAddTarget?

    private var sortedSymbols: [String] {
        WatchlistOrdering.sortedSymbols(storage: storage, stocks: stocks)
    }

    private var displayedSymbols: [String] {
        WatchlistOrdering.filter(sortedSymbols, by: debouncedFilter, storage: storage, stocks: stocks)
    }

    private var sortLabel: String { WatchlistOrdering.sortLabel(for: storage.watchlistSort) }

    var body: some View {
        NavigationStack {
            Group {
                if storage.watchlist.isEmpty {
                    ContentUnavailableView(
                        "No symbols yet",
                        systemImage: "chart.line.uptrend.xyaxis",
                        description: Text("Add stocks, ETFs, crypto or indices to follow them live.")
                    )
                    .tint(SD.accent)
                    .foregroundStyle(SD.secondaryText)
                } else {
                    watchlistList
                }
            }
            .background(SD.background.ignoresSafeArea())
            .navigationTitle("Watchlist")
            .searchable(text: $filter, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Filter")
            .task(id: filter) {
                // Svuotare il filtro è immediato; mentre si digita si aspetta una breve
                // pausa (il task viene cancellato e ricreato a ogni carattere).
                if filter.isEmpty {
                    debouncedFilter = ""
                    return
                }
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                debouncedFilter = filter
            }
            .toolbar { watchlistToolbar }
            .sheet(isPresented: $showingSearch) { SymbolSearchView() }
            .sheet(item: $quickAddSymbol) { target in
                QuickAddHoldingView(symbol: target.symbol)
            }
            .refreshable { await stocks.refreshAll(storageService: storage) }
            .onReceive(StockService.shared.$feedProblem.removeDuplicates()) { feedProblem = $0 }
            // The ranking by today's move follows the prices every few seconds;
            // the other orders don't depend on them.
            .onReceive(StockService.shared.$quotes.throttle(for: .seconds(5), scheduler: RunLoop.main, latest: true)) { _ in
                if storage.watchlistSort == "performance" { rankRevision &+= 1 }
            }
        }
    }

    private var watchlistList: some View {
        List {
            if let problem = feedProblem {
                FeedProblemBanner(problem: problem) {
                    await stocks.refreshAll(storageService: storage)
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
            }
            ForEach(displayedSymbols, id: \.self) { symbol in
                NavigationLink {
                    StockDetailView(symbol: symbol)
                } label: {
                    LiveWatchlistRow(symbol: symbol, cell: QuoteCells.shared.cell(for: symbol))
                }
                .listRowBackground(SD.card)
                .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
                .listRowSeparatorTint(SD.border)
                .swipeActions(edge: .leading) {
                    Button {
                        quickAddSymbol = QuickAddTarget(symbol: symbol)
                    } label: {
                        Label("Add to Portfolio", systemImage: "briefcase")
                    }
                    .tint(SD.accent)
                }
                .contextMenu {
                    Button {
                        quickAddSymbol = QuickAddTarget(symbol: symbol)
                    } label: {
                        Label("Add to Portfolio", systemImage: "briefcase")
                    }
                }
            }
            .onDelete { idx in
                idx.map { displayedSymbols[$0] }.forEach(storage.removeFromWatchlist)
            }
            .onMove { from, to in
                // Reordering only makes sense in manual order with no active
                // filter; ignore otherwise so a sorted/filtered view can't
                // corrupt stored order.
                guard storage.watchlistSort == "manual", filter.isEmpty else { return }
                storage.moveWatchlistItem(from: from, to: to)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    @ToolbarContentBuilder
    private var watchlistToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button { showingSearch = true } label: { Image(systemName: "plus") }
        }
        ToolbarItem(placement: .topBarLeading) { EditButton() }
        ToolbarItem(placement: .topBarLeading) {
            Menu {
                Button {
                    storage.watchlistSort = "manual"
                } label: {
                    Label("Manual", systemImage: storage.watchlistSort == "manual" ? "checkmark" : "")
                }
                Button {
                    storage.watchlistSort = "type"
                } label: {
                    Label("Type", systemImage: storage.watchlistSort == "type" ? "checkmark" : "")
                }
                Button {
                    storage.watchlistSort = "alpha"
                } label: {
                    Label("A–Z", systemImage: storage.watchlistSort == "alpha" ? "checkmark" : "")
                }
                Button {
                    storage.watchlistSort = "performance"
                } label: {
                    Label("Performance", systemImage: storage.watchlistSort == "performance" ? "checkmark" : "")
                }
            } label: {
                Label(sortLabel, systemImage: "arrow.up.arrow.down")
                    .font(.appFootnote)
            }
        }
    }
}

/// Identifiable wrapper for `.sheet(item:)`, avoiding a global `String: Identifiable` conformance.
private struct QuickAddTarget: Identifiable {
    let symbol: String
    var id: String { symbol }
}
