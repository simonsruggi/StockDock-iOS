import SwiftUI
import StockDockCore

/// Single active sheet for the portfolio detail. Using one enum-driven
/// `.sheet(item:)` instead of stacking several `.sheet` modifiers on the same
/// view — stacked sheets conflict on iOS and the middle one (edit) silently
/// stopped applying its changes.
private enum PortfolioSheet: Identifiable {
    case add
    case notifications

    var id: String {
        switch self {
        case .add: return "add"
        case .notifications: return "notifications"
        }
    }
}

struct PortfolioDetailView: View {
    let portfolioID: UUID
    @EnvironmentObject private var storage: StorageService
    @EnvironmentObject private var stocks: StockService
    @State private var activeSheet: PortfolioSheet?
    @State private var showingRename = false
    @State private var renameText = ""

    private var portfolio: Portfolio? {
        storage.portfolios.first(where: { $0.id == portfolioID })
    }

    var body: some View {
        Group {
            if let p = portfolio {
                List {
                    Section {
                        PortfolioOverviewView(scope: .portfolio(portfolioID))
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                            .listRowSeparator(.hidden)
                    }
                    Section {
                        // Several buys of one ticker are one row that opens on the
                        // buys — as on the Mac.
                        let groups = HoldingGroups.grouped(p.holdings)
                        ForEach(groups) { group in
                            if group.isGroup {
                                DisclosureGroup {
                                    ForEach(group.holdings) { h in
                                        NavigationLink(value: HoldingRoute(portfolioID: portfolioID, holdingID: h.id)) {
                                            HoldingRow(holding: h, showsDate: true)
                                        }
                                    }
                                } label: {
                                    HoldingRow(holding: group.combined, lots: group.holdings)
                                }
                            } else {
                                // Push the full position detail (chart, stat strip,
                                // 52w range, facts) — mirrors the macOS HoldingDetail.
                                // Edit now lives in that screen's toolbar.
                                NavigationLink(value: HoldingRoute(portfolioID: portfolioID, holdingID: group.combined.id)) {
                                    HoldingRow(holding: group.combined)
                                }
                            }
                        }
                        .onDelete { offsets in
                            let removed = Set(offsets.flatMap { groups[$0].holdings.map(\.id) })
                            var updated = p
                            updated.holdings.removeAll { removed.contains($0.id) }
                            replace(updated)
                        }
                        .listRowBackground(SD.card)
                        .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
                        .listRowSeparatorTint(SD.border)
                        ForEach(p.cash ?? [], id: \.currency) { balance in
                            CashRow(balance: balance)
                        }
                        .listRowBackground(SD.card)
                        .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
                        .listRowSeparatorTint(SD.border)
                    } header: {
                        Text("Positions").sectionLabelStyle()
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(SD.background.ignoresSafeArea())
                .navigationTitle(p.name)
                .navigationDestination(for: HoldingRoute.self) { route in
                    HoldingDetailView(portfolioID: route.portfolioID, holdingID: route.holdingID)
                }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { activeSheet = .notifications } label: { Image(systemName: "bell") }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { activeSheet = .add } label: { Image(systemName: "plus") }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            renameText = p.name
                            showingRename = true
                        } label: { Image(systemName: "pencil") }
                    }
                }
                .alert("Rename portfolio", isPresented: $showingRename) {
                    TextField("Name", text: $renameText)
                    Button("Save") {
                        let name = renameText.trimmingCharacters(in: .whitespaces)
                        if !name.isEmpty { storage.renamePortfolio(id: portfolioID, name: name) }
                    }
                    Button("Cancel", role: .cancel) { }
                }
                .sheet(item: $activeSheet) { sheet in
                    switch sheet {
                    case .add:
                        AddHoldingView(editing: nil) { holding in
                            appendHolding(holding)
                        }
                    case .notifications:
                        PortfolioNotificationsView(portfolioID: portfolioID)
                    }
                }
            }
        }
    }

    private func replace(_ updated: Portfolio) {
        guard let idx = storage.portfolios.firstIndex(where: { $0.id == updated.id }) else { return }
        storage.portfolios[idx] = updated
    }

    private func appendHolding(_ holding: Holding) {
        storage.addHolding(holding, to: portfolioID)
    }
}
