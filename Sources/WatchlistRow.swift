import SwiftUI
import StockDockCore

/// A watchlist row, drawn from its `WatchlistRowModel` alone: it redraws when
/// the model changes, not on every update of the services.
struct WatchlistRow: View, Equatable {
    let model: WatchlistRowModel

    /// L'ultimo prezzo conosciuto si mostra sempre, anche se vecchio.
    ///
    /// Per un attimo si era provato a nasconderlo mentre il refresh era in volo:
    /// sbagliato. Da quando la scelta è `lastTrade` — l'ultimo scambio davvero
    /// avvenuto, non "il prezzo della sessione corrente" — quel numero non è più
    /// una chiusura travestita da quotazione live, ed è l'unica cosa vera che
    /// abbiamo finché la rete non risponde. Nasconderlo significava, per un
    /// titolo di Piazza Affari dopo le 17:30 (nessuna sessione estesa, quindi
    /// l'ultimo prezzo è per definizione la chiusura), lo spinner a ogni
    /// apertura. Resta l'attenuazione a dire che il dato non è confermato.
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            headerLine
            if let q = model.quote {
                WatchlistRowDetails(model: model, quote: q)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilitySummary)
    }

    /// One spoken sentence per row — VoiceOver would otherwise read the symbol,
    /// a bare number and "+1.2%" as three disconnected fragments.
    private var accessibilitySummary: String {
        guard let q = model.quote else { return String(localized: "\(model.symbol), loading price") }
        let price = model.display.price(model.livePrice)
        let pct = q.changePercent
        let direction = pct >= 0 ? String(localized: "up") : String(localized: "down")
        let magnitude = StorageService.formatNumber(abs(pct), decimals: model.percentDecimals)
        return "\(model.symbol), \(q.name), \(price), \(direction) \(magnitude)%"
    }

    private var headerLine: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.symbol)
                    .font(.inter(16, weight: .semibold))
                    .foregroundStyle(SD.primaryText)
                if let name = model.name {
                    Text(name)
                        .font(.appCaption)
                        .foregroundStyle(SD.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer()
            if let q = model.quote {
                VStack(alignment: .trailing, spacing: 3) {
                    HStack(spacing: 6) {
                        if let source = model.source { SessionTag(source: source) }
                        Text(model.display.price(model.livePrice))
                            .font(.appNumber(17))
                            .foregroundStyle(model.allHours != nil ? SD.allHours : SD.primaryText)
                    }
                    ChangePill(value: q.changePercent)
                }
                // Quote rimasta in memoria dalla sessione precedente: si mostra,
                // ma non con l'aria di un prezzo live.
                .opacity(model.isStale ? 0.45 : 1)
            } else {
                ProgressView().controlSize(.small)
            }
        }
    }
}
