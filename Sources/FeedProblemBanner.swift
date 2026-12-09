import SwiftUI
import StockDockCore

/// Banner shown when the quote or news feed can't be reached.
///
/// Every network call in `StockService` swallows its error, so the UI used to
/// have no way to distinguish "still loading" from "there is no connection":
/// watchlist rows spun forever and the News tab told users with a full
/// watchlist to go add symbols.
struct FeedProblemBanner: View {
    let problem: StockService.FeedProblem
    var retry: (() async -> Void)?

    private var title: LocalizedStringKey {
        switch problem {
        case .offline: return "No internet connection"
        case .unreachable: return "Can't reach Yahoo Finance"
        }
    }

    private var detail: LocalizedStringKey {
        switch problem {
        case .offline: return "Prices will update as soon as you're back online."
        case .unreachable: return "The price service isn't answering. This usually clears on its own."
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: problem == .offline ? "wifi.slash" : "exclamationmark.icloud")
                .foregroundStyle(SD.loss)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.appSubheadline).foregroundStyle(SD.primaryText)
                Text(detail).font(.appFootnote).foregroundStyle(SD.secondaryText)
            }
            Spacer(minLength: 8)
            if let retry {
                Button("Retry") { Task { await retry() } }
                    .font(.inter(12, weight: .semibold, relativeTo: .caption))
                    .foregroundStyle(SD.accent)
            }
        }
        .padding(12)
        .background(SD.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(SD.loss.opacity(0.35), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}
