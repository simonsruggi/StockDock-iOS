import SwiftUI
import StockDockCore

/// Home/News tab: a feed of finance stories related to the user's tracked
/// symbols (or general market news when nothing is tracked yet). Mirrors the
/// premium card style used across the rest of the app.
struct NewsView: View {
    @EnvironmentObject private var storage: StorageService
    @EnvironmentObject private var stocks: StockService
    @Environment(\.openURL) private var openURL
    @State private var query = ""

    private var filteredArticles: [NewsArticle] {
        guard !query.isEmpty else { return stocks.news }
        let q = query.lowercased()
        return stocks.news.filter {
            $0.title.lowercased().contains(q)
                || $0.publisher.lowercased().contains(q)
                || ($0.sourceSymbol?.lowercased().contains(q) ?? false)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if stocks.isLoadingNews && stocks.news.isEmpty {
                    ProgressView()
                        .tint(SD.accent)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let problem = stocks.newsProblem, stocks.news.isEmpty {
                    // Was: "Add stocks to your watchlist" — shown even to a user
                    // with 30 symbols whose only problem was a dead connection.
                    VStack {
                        FeedProblemBanner(problem: problem) {
                            await stocks.refreshNews(storageService: storage, force: true)
                        }
                        .padding(16)
                        Spacer()
                    }
                } else if stocks.news.isEmpty {
                    ContentUnavailableView(
                        "No news yet",
                        systemImage: "newspaper",
                        description: Text("Add stocks to your watchlist to see related stories here.")
                    )
                    .tint(SD.accent)
                    .foregroundStyle(SD.secondaryText)
                } else if filteredArticles.isEmpty {
                    ContentUnavailableView.search(text: query)
                        .tint(SD.accent)
                        .foregroundStyle(SD.secondaryText)
                } else {
                    List(filteredArticles) { article in
                        Button {
                            if let url = article.url { openURL(url) }
                        } label: {
                            NewsRow(article: article)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(SD.background.ignoresSafeArea())
            .navigationTitle("News")
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Title, publisher or symbol")
            .task { await stocks.refreshNews(storageService: storage) }
            .refreshable { await stocks.refreshNews(storageService: storage, force: true) }
        }
    }
}
