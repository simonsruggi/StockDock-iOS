import SwiftUI
import StockDockCore

struct NewsRow: View {
    let article: NewsArticle

    private var relativeDate: String {
        guard article.publishTime > 0 else { return "" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: article.publishedAt, relativeTo: Date())
    }

    /// Up to 2 related tickers, excluding the source symbol (already shown as the primary pill).
    private var extraTickers: [String] {
        let source = article.sourceSymbol
        return Array(article.relatedTickers.filter { $0 != source }.prefix(2))
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                if let thumbnailURL = article.thumbnailURL, let url = URL(string: thumbnailURL) {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image.resizable().aspectRatio(contentMode: .fill)
                        } else {
                            SD.fill
                        }
                    }
                } else {
                    SD.fill.overlay(
                        Image(systemName: "newspaper")
                            .font(.system(size: 20, weight: .regular))
                            .foregroundStyle(SD.secondaryText)
                    )
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 6) {
                Text(article.title)
                    .font(.appHeadline)
                    .foregroundStyle(SD.primaryText)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)

                HStack(spacing: 6) {
                    Text(article.publisher)
                        .lineLimit(1)
                    if !relativeDate.isEmpty {
                        Text("·")
                        Text(relativeDate)
                    }
                }
                .font(.appCaption)
                .foregroundStyle(SD.secondaryText)

                if article.sourceSymbol != nil || !extraTickers.isEmpty {
                    HStack(spacing: 6) {
                        if let symbol = article.sourceSymbol, !symbol.isEmpty {
                            tickerPill(symbol, isPrimary: true)
                        }
                        ForEach(extraTickers, id: \.self) { symbol in
                            tickerPill(symbol, isPrimary: false)
                        }
                    }
                }
            }
        }
        .premiumCard()
    }

    @ViewBuilder
    private func tickerPill(_ symbol: String, isPrimary: Bool) -> some View {
        Text(symbol)
            .font(.inter(11, weight: .semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(isPrimary ? SD.accent : SD.fill, in: Capsule())
            .foregroundStyle(isPrimary ? Color.black : SD.secondaryText)
    }
}
