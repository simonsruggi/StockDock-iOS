import Foundation

/// Pure rules for turning a raw market price into what the user reads.
///
/// This lives in the core, away from SwiftUI, for two reasons: it's the logic
/// that three separate bugs hid in before (an unapplied display currency, a
/// currency symbol that disagreed with its own value, and hardcoded decimals),
/// and it's the kind of thing that should be pinned by tests rather than
/// eyeballed in a running app.
public enum PriceFormat {

    /// Which currency a price is *shown* in: the user's "Stock price currency"
    /// when they picked one, otherwise the currency the quote came in.
    public static func displayCurrency(quoteCurrency: String, preference: String) -> String {
        preference.isEmpty ? quoteCurrency : preference
    }

    /// The symbol to prefix, or "" when there shouldn't be one.
    ///
    /// An index (^GSPC) is a level, not an amount, so prefixing "€" to it is
    /// simply wrong — and an unknown currency is better shown bare than with a
    /// guessed symbol.
    public static func currencySymbol(symbol: String, type: String?,
                                      quoteCurrency: String, preference: String) -> String {
        if StorageService.isIndex(symbol: symbol, type: type) { return "" }
        let currency = displayCurrency(quoteCurrency: quoteCurrency, preference: preference)
        guard !currency.isEmpty else { return "" }
        return StorageService.currencySymbol(for: currency)
    }

    /// Decimals for a price, resolved *after* conversion.
    ///
    /// Order matters: a sub-dollar instrument converted into a currency where
    /// it lands above 1 shouldn't keep 4 decimals, and a normal stock converted
    /// into a currency where it lands below 1 should gain them. `manual` is the
    /// "Value decimals" override (-1 = Auto).
    public static func decimals(symbol: String, rawPrice: Double, rate: Double, manual: Int) -> Int {
        if manual >= 0 { return manual }
        return StorageService.priceDecimals(symbol: symbol, price: rawPrice * rate)
    }

    /// Both ends of a low–high range share the wider precision, so a range
    /// never reads as "0.9 – 1.2345".
    public static func rangeDecimals(symbol: String, low: Double, high: Double,
                                     rate: Double, manual: Int) -> Int {
        max(decimals(symbol: symbol, rawPrice: low, rate: rate, manual: manual),
            decimals(symbol: symbol, rawPrice: high, rate: rate, manual: manual))
    }
}

/// Parsing and pre-filling numeric text fields.
///
/// Deliberately separate from display formatting: a field's contents must
/// round-trip through `Double`, so it carries the locale's decimal separator
/// but never a grouping separator — `1.234,56` would not parse back.
public enum NumberEntry {

    /// Accepts either decimal separator. An Italian decimal pad types "," while
    /// `Double(_:)` only understands ".".
    public static func parse(_ text: String) -> Double? {
        let normalized = text
            .trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: ",", with: ".")
        guard !normalized.isEmpty else { return nil }
        return Double(normalized)
    }

    /// Shortest faithful decimal form, localised.
    ///
    /// `String(describing: 10.0)` gives "10.0" and `String(describing: 233.66)`
    /// can give "233.66000000000001" — both were being handed straight to a
    /// text field for the user to edit.
    public static func text(_ value: Double, decimals: Int,
                            locale: Locale = .autoupdatingCurrent) -> String {
        var text = String(format: "%.\(decimals)f", value)
        if text.contains(".") {
            while text.hasSuffix("0") { text.removeLast() }
            if text.hasSuffix(".") { text.removeLast() }
        }
        let separator = locale.decimalSeparator ?? "."
        return text.replacingOccurrences(of: ".", with: separator)
    }
}

/// How often to re-poll the REST quote endpoint.
///
/// A fixed 60-second timer meant ~1,440 refreshes a day, most of them through
/// the night and the weekend re-fetching numbers that could not have moved.
public enum PollCadence {
    public static let trading: Int = 60
    public static let extendedHours: Int = 5 * 60
    public static let closed: Int = 15 * 60

    /// Derived from the market states we actually hold, not from a clock:
    /// a portfolio holding BTC-USD simply never leaves the fast cadence.
    /// An empty set means "no quotes yet", which is a reason to poll soon.
    public static func interval(marketStates: Set<String>) -> Int {
        interval(sessions: Set(marketStates.map(MarketSession.init(stateCode:))))
    }

    /// Come sopra, ma sulle sessioni *risolte* con l'orologio della borsa: dopo
    /// una notte in background gli stati dichiarati dal server sarebbero tutti
    /// "REGULAR" e l'app tornerebbe a martellare Yahoo ogni 60 secondi a mercati
    /// chiusi.
    public static func interval(sessions: Set<MarketSession>) -> Int {
        if sessions.contains(.regular) { return trading }
        if sessions.contains(.pre) || sessions.contains(.post) { return extendedHours }
        return sessions.isEmpty ? trading : closed
    }
}
