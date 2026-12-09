import Foundation
import StockDockCore

/// Where the price on screen comes from: the regular session, Yahoo's Pre/Post,
/// or the Hyperliquid 24/7 perpetual. One rule for every tag in the app.
enum PriceSource: Equatable {
    case regular, pre, post, allHours

    @MainActor
    static func of(_ quote: StockQuote, extendedHours: Bool) -> PriceSource {
        if HyperliquidService.shared.quote(for: quote) != nil { return .allHours }
        guard extendedHours else { return .regular }
        switch quote.lastTrade().source {
        case .pre: return .pre
        case .post: return .post
        case .regular: return .regular
        }
    }

    /// The tag for a total made of several quotes: 24/7 wins, then Post, then Pre.
    @MainActor
    static func of(_ quotes: [StockQuote], extendedHours: Bool) -> PriceSource {
        let sources = Set(quotes.map { of($0, extendedHours: extendedHours) })
        return [.allHours, .post, .pre].first(where: sources.contains) ?? .regular
    }
}

