import Foundation
import StockDockCore

/// Resolves how a *market price* is shown: in which currency, at which rate,
/// with how many decimals, formatted for the user's locale.
///
/// Three bugs used to live in the places this replaces:
///  - `stockPriceCurrency` ("Stock price currency" in Settings) was never
///    applied — `StockService.priceRate` had no caller, so the setting either
///    did nothing or, in the Portfolios "Average buy price" rows, swapped the
///    currency *symbol* while leaving the value in the quote's own currency.
///  - prices went through `String(format: "%.2f")`, so they carried no
///    thousands separator and always used a dot, even in locales that use a
///    comma (an Italian user saw `65025.00`, never `65.025,00`).
///  - several call sites hardcoded 2 decimals, ignoring both the Auto rule for
///    sub-dollar/forex instruments and the manual "Value decimals" override.
///
/// The rules themselves live in `PriceFormat` (StockDockCore) where they're
/// unit-tested; this is the thin @MainActor adapter that reads the live rate
/// and preferences out of the services.
@MainActor
struct PriceDisplay: Equatable {
    /// Multiplier from the quote's own currency to the display currency.
    let rate: Double
    /// Currency symbol to prefix, or "" for indices (which have no currency).
    let currencySymbol: String

    private let symbol: String
    private let manualDecimals: Int

    init(symbol: String, quote: StockQuote?, storage: StorageService, stocks: StockService) {
        self.symbol = symbol
        self.manualDecimals = storage.valueDecimals
        // The rate and the symbol come from one decision, never from two
        // independent reads: `priceRate` used to fall back to a silent 1.0 when
        // the FX pair hadn't loaded while the symbol was taken straight from
        // the preference, so a $190 stock briefly read "€190".
        let priced: (rate: Double, currency: String) =
            quote.map { stocks.priceDisplay(for: $0.currency) } ?? (rate: 1, currency: "")
        self.rate = priced.rate
        self.currencySymbol = PriceFormat.currencySymbol(
            symbol: symbol,
            type: storage.type(for: symbol),
            quoteCurrency: quote?.currency ?? "",
            preference: priced.currency)
    }

    /// Decimals for a raw (quote-currency) price, resolved *after* conversion so
    /// precision follows the figure the user actually reads.
    func decimals(for rawPrice: Double) -> Int {
        PriceFormat.decimals(symbol: symbol, rawPrice: rawPrice, rate: rate, manual: manualDecimals)
    }

    /// Both ends of a low–high range at the same precision.
    func rangeDecimals(_ low: Double, _ high: Double) -> Int {
        PriceFormat.rangeDecimals(symbol: symbol, low: low, high: high, rate: rate, manual: manualDecimals)
    }

    /// Converted, grouped, locale-aware price with its currency symbol — e.g.
    /// `€1.234,56` (it) / `$1,234.56` (en).
    func price(_ rawPrice: Double) -> String {
        StorageService.formatAmount(rawPrice * rate,
                                    symbol: currencySymbol,
                                    decimals: decimals(for: rawPrice))
    }

    /// Same, with an explicit `+`/`-` — for absolute daily change.
    ///
    /// `like:` is the price the delta belongs to. Resolving precision from the
    /// delta itself reads wrong: a €0.325 move on a €23.90 stock is under 1, so
    /// the Auto rule hands it 4 decimals and the row shows "+€0,3250" next to a
    /// price written "23,90". A change is quoted at the precision of its price.
    func signedPrice(_ rawChange: Double, like rawPrice: Double? = nil) -> String {
        StorageService.formatAmount(rawChange * rate,
                                    symbol: currencySymbol,
                                    decimals: decimals(for: rawPrice ?? rawChange),
                                    signed: true)
    }

    /// Converted number without the currency symbol, for the compact low/high
    /// labels flanking a range bar.
    func plain(_ rawPrice: Double, decimals: Int? = nil) -> String {
        StorageService.formatNumber(rawPrice * rate,
                                    decimals: decimals ?? self.decimals(for: rawPrice))
    }

    /// "low – high" in the display currency, both ends at the same precision.
    func range(_ low: Double, _ high: Double) -> String {
        let decimals = rangeDecimals(low, high)
        return "\(plain(low, decimals: decimals)) – \(plain(high, decimals: decimals))"
    }
}
