import SwiftUI
import StockDockCore

/// Latest stories about one symbol, at the bottom of its detail page. Draws
/// nothing when there are none or when News is turned off in Settings; the page
/// loads them with `ensureNews`.
struct RelatedNewsCard: View {
    @EnvironmentObject private var stocks: StockService
    @EnvironmentObject private var storage: StorageService
    @Environment(\.openURL) private var openURL
    @Environment(\.locale) private var locale
    let symbol: String

    private var articles: [NewsArticle] {
        storage.showNewsTab ? Array((stocks.symbolNews[symbol] ?? []).prefix(5)) : []
    }

    var body: some View {
        if !articles.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text("Related news").sectionLabelStyle().padding(.bottom, 4)
                ForEach(articles) { article in
                    row(article)
                    if article.id != articles.last?.id { Divider().overlay(SD.border) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .premiumCard()
        }
    }

    private func row(_ article: NewsArticle) -> some View {
        Button {
            if let url = article.url { openURL(url) }
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(article.title).font(.appBody).foregroundStyle(SD.primaryText)
                        .lineLimit(2).multilineTextAlignment(.leading)
                    Text([article.publisher, article.relativeTime(locale: locale)]
                        .filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.appFootnote).foregroundStyle(SD.secondaryText).lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "arrow.up.right").font(.caption2).foregroundStyle(SD.secondaryText)
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
