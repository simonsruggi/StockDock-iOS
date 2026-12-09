import SwiftUI
import StockDockCore

struct SymbolSearchView: View {
    @EnvironmentObject private var storage: StorageService
    @EnvironmentObject private var stocks: StockService
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [SearchResult] = []
    @State private var searchTask: Task<Void, Never>?

    /// True when the query is shaped like an ISIN (2 letters + 10 alphanumerics).
    private var queryLooksLikeISIN: Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.count == 12 && q.prefix(2).allSatisfy(\.isLetter) && q.dropFirst(2).allSatisfy { $0.isLetter || $0.isNumber }
    }

    var body: some View {
        NavigationStack {
            List(results) { result in
                Button {
                    storage.addToWatchlist(result.symbol)
                    storage.setType(result.type, for: result.symbol)
                    // If the user searched by ISIN, remember it so the watchlist
                    // filter box can later match this row by its ISIN (mirrors macOS).
                    if queryLooksLikeISIN {
                        storage.setISIN(query.trimmingCharacters(in: .whitespaces).uppercased(), for: result.symbol)
                    }
                    RatingGate.shared.registerPositiveEvent()
                    dismiss()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(result.symbol).font(.appHeadline)
                            Text(result.name).font(.appCaption).foregroundStyle(SD.secondaryText)
                        }
                        Spacer()
                        Text(result.exchange).font(.appFootnote).foregroundStyle(SD.secondaryText.opacity(0.7))
                        if storage.watchlist.contains(result.symbol) {
                            Image(systemName: "checkmark").foregroundStyle(SD.gain)
                        }
                    }
                }
                .tint(SD.primaryText)
                .listRowBackground(SD.card)
            }
            .scrollContentBackground(.hidden)
            .background(SD.background.ignoresSafeArea())
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Symbol or company")
            .onChange(of: query) { _, q in
                searchTask?.cancel()
                guard q.count >= 2 else { results = []; return }
                searchTask = Task {
                    try? await Task.sleep(for: .milliseconds(250))
                    guard !Task.isCancelled else { return }
                    results = await stocks.search(query: q)
                }
            }
            .navigationTitle("Add symbol")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
