import Foundation

public struct StockQuote: Identifiable, Codable, Equatable {
    public let symbol: String
    public let name: String
    public let price: Double
    public let change: Double
    public let changePercent: Double
    public let currency: String
    public let marketState: String

    // Extended hours
    public let dayHigh: Double?
    public let dayLow: Double?

    // 52-week range
    public let fiftyTwoWeekHigh: Double?
    public let fiftyTwoWeekLow: Double?

    public let preMarketPrice: Double?
    public let preMarketChange: Double?
    public let preMarketChangePercent: Double?
    public let postMarketPrice: Double?
    public let postMarketChange: Double?
    public let postMarketChangePercent: Double?

    /// `exchangeTimezoneName` di Yahoo, il fuso della borsa su cui il titolo è
    /// quotato: è quello che permette di sapere in che sessione siamo senza
    /// chiedere niente alla rete.
    public let exchangeTimeZone: String?

    /// Quando questi dati sono stati ricevuti. Serve a distinguere un prezzo
    /// live da uno rimasto in memoria da prima che l'app finisse in background.
    public let asOf: Date

    /// Orario dell'ultimo scambio di ciascuna sessione. Sono questi a dire qual
    /// è il prezzo più recente: la sessione in cui ci troviamo non basta,
    /// perché in pre-market può non esserci ancora stato un solo scambio mentre
    /// l'after-hours della sera prima ha un prezzo vero e più recente della
    /// chiusura.
    public let regularMarketTime: Date?
    public let preMarketTime: Date?
    public let postMarketTime: Date?

    public init(symbol: String, name: String, price: Double, change: Double, changePercent: Double,
                currency: String, marketState: String, dayHigh: Double?, dayLow: Double?,
                fiftyTwoWeekHigh: Double?, fiftyTwoWeekLow: Double?,
                preMarketPrice: Double?, preMarketChange: Double?, preMarketChangePercent: Double?,
                postMarketPrice: Double?, postMarketChange: Double?, postMarketChangePercent: Double?,
                exchangeTimeZone: String? = nil, asOf: Date = Date(),
                regularMarketTime: Date? = nil, preMarketTime: Date? = nil,
                postMarketTime: Date? = nil) {
        self.symbol = symbol
        self.name = name
        self.price = price
        self.change = change
        self.changePercent = changePercent
        self.currency = currency
        self.marketState = marketState
        self.dayHigh = dayHigh
        self.dayLow = dayLow
        self.fiftyTwoWeekHigh = fiftyTwoWeekHigh
        self.fiftyTwoWeekLow = fiftyTwoWeekLow
        self.preMarketPrice = preMarketPrice
        self.preMarketChange = preMarketChange
        self.preMarketChangePercent = preMarketChangePercent
        self.postMarketPrice = postMarketPrice
        self.postMarketChange = postMarketChange
        self.postMarketChangePercent = postMarketChangePercent
        self.exchangeTimeZone = exchangeTimeZone
        self.asOf = asOf
        self.regularMarketTime = regularMarketTime
        self.preMarketTime = preMarketTime
        self.postMarketTime = postMarketTime
    }

    public var id: String { symbol }

    public var isPositive: Bool { change >= 0 }

    /// Position of the current price within the 52-week range, 0 (low) … 1 (high).
    /// nil when range data is missing or degenerate (high == low).
    public var fiftyTwoWeekPosition: Double? {
        guard let high = fiftyTwoWeekHigh, let low = fiftyTwoWeekLow, high > low else { return nil }
        let pos = (price - low) / (high - low)
        return min(max(pos, 0), 1)
    }

    /// True when the day's change belongs to today. On weekends, on holidays and
    /// before the opening it is still the one of the last session.
    public func hasTradedToday(now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard let regularMarketTime else { return true }
        return calendar.isDate(regularMarketTime, inSameDayAs: now)
    }

    /// La sessione dichiarata dal server nell'ultima risposta ricevuta.
    public var serverSession: MarketSession { MarketSession(stateCode: marketState) }

    /// La sessione in cui il titolo si trova adesso.
    ///
    /// Comanda l'orologio della borsa, con una sola eccezione: l'orologio non
    /// conosce le festività, quindi se dice "mercato aperto" mentre il server
    /// dice il contrario vince il server. Al contrario — server "REGULAR" e
    /// orologio "post" — vince l'orologio: quel REGULAR è per definizione
    /// vecchio, ed è il caso in cui l'app mostrava la chiusura come se fosse un
    /// prezzo live.
    ///
    /// Nei giorni di festa l'orologio dice "pre" e "post" mentre la borsa è
    /// chiusa: se la risposta è arrivata in questa stessa finestra di oggi e il
    /// server dice CLOSED, vince il server. Altrimenti il prezzo restava fermo
    /// alla chiusura del giorno prima e il feed 24/7 non partiva.
    public func session(now: Date = Date()) -> MarketSession {
        guard let schedule = TradingSchedule.known(timeZoneID: exchangeTimeZone) else {
            return serverSession
        }
        let clock = MarketSession.at(now, schedule: schedule)
        if clock == .regular, serverSession != .regular { return serverSession }
        if clock != .closed, serverSession == .closed,
           MarketSession.at(asOf, schedule: schedule) == clock,
           schedule.sameDay(asOf, now) {
            return .closed
        }
        return clock
    }

    /// True quando questi dati sono di una sessione ormai chiusa.
    ///
    /// È il caso forte: la quote rimasta in RAM da ieri sera non contiene alcun
    /// prezzo della sessione in cui siamo, quindi `effectivePrice` ripiega sulla
    /// chiusura regolare. Quel numero è vero ma non è quanto vale il titolo
    /// adesso — chi disegna deve poterlo distinguere da un prezzo buono.
    public func isFromPastSession(now: Date = Date()) -> Bool {
        session(now: now) != serverSession
    }

    /// True quando questi dati non descrivono più il momento presente: o sono di
    /// una sessione ormai passata, o sono più vecchi di due giri di polling.
    public func isStale(now: Date = Date()) -> Bool {
        if isFromPastSession(now: now) { return true }
        return now.timeIntervalSince(asOf) > Double(PollCadence.interval(sessions: [session(now: now)]) * 2)
    }

    /// Da quale sessione viene un prezzo.
    public enum TradeSource: String, Codable, Sendable {
        case regular, pre, post
    }

    /// L'ultimo prezzo a cui il titolo ha davvero scambiato, con la sessione che
    /// l'ha prodotto.
    ///
    /// Sceglie per orario di scambio, non per sessione corrente, ed è la
    /// differenza che conta: alle 05:40 di New York Micron era in PRE senza
    /// ancora un solo print pre-market, ma aveva scambiato fino alle 19:59 della
    /// sera prima a 876,20. Chiedere "il prezzo della sessione PRE" non trovava
    /// nulla e ripiegava sulla chiusura delle 16:00 (893,19) — il prezzo di ieri
    /// pomeriggio, più vecchio di quello che stavamo scartando.
    ///
    /// Senza orari (quote nate da un tick del socket o dal fallback v8) si ricade
    /// sulla scelta per sessione.
    public func lastTrade(now: Date = Date()) -> (price: Double, source: TradeSource) {
        var best: (price: Double, time: Date, source: TradeSource)?
        func consider(_ candidate: Double?, _ time: Date?, _ source: TradeSource) {
            guard let candidate, let time else { return }
            if best == nil || time > best!.time { best = (candidate, time, source) }
        }
        consider(price, regularMarketTime, .regular)
        consider(preMarketPrice, preMarketTime, .pre)
        consider(postMarketPrice, postMarketTime, .post)
        if let best { return (best.price, best.source) }

        switch session(now: now) {
        case .pre:
            if let preMarketPrice { return (preMarketPrice, .pre) }
        case .post, .closed:
            if let postMarketPrice { return (postMarketPrice, .post) }
        case .regular:
            break
        }
        return (price, .regular)
    }

    /// Il prezzo da mostrare quando le sessioni estese sono attive.
    public func effectivePrice(now: Date = Date()) -> Double {
        lastTrade(now: now).price
    }

    /// Price to evaluate alerts against. Returns nil during PRE/POST when the
    /// extended-hours price has not arrived yet, so alerts don't fire against the
    /// stale previous regular close. When the market is CLOSED, `price` is today's
    /// real close, so it's a valid fallback.
    public func alertPrice(now: Date = Date()) -> Double? {
        switch session(now: now) {
        case .pre: return preMarketPrice
        case .post: return postMarketPrice
        case .closed: return postMarketPrice ?? price
        case .regular: return price
        }
    }

    /// True quando il prezzo mostrato viene da una sessione estesa.
    public func isExtendedHours(now: Date = Date()) -> Bool {
        lastTrade(now: now).source != .regular
    }

    /// Variazione della sessione estesa, rispetto alla chiusura regolare.
    /// Segue il prezzo effettivamente mostrato, non la sessione dell'orologio.
    public func extendedChange(now: Date = Date()) -> Double? {
        switch lastTrade(now: now).source {
        case .pre: return preMarketChange
        case .post: return postMarketChange
        case .regular: return nil
        }
    }

    /// Extended hours change percent
    public func extendedChangePercent(now: Date = Date()) -> Double? {
        switch lastTrade(now: now).source {
        case .pre: return preMarketChangePercent
        case .post: return postMarketChangePercent
        case .regular: return nil
        }
    }

    /// Price respecting the extended hours preference
    public func displayPrice(extendedHours: Bool, now: Date = Date()) -> Double {
        extendedHours ? effectivePrice(now: now) : price
    }

    /// Day change per share CONSISTENT with `displayPrice(extendedHours:)` — from
    /// the previous regular close to the price actually shown. With extended hours
    /// on and pre/post data present it adds the extended move, so a portfolio
    /// valued at the extended price and its "today" figure agree in sign
    /// (otherwise the value reflects the after-hours move while "today" only sees
    /// the regular session, giving opposite signs on a gap day).
    public func effectiveChange(extendedHours: Bool, now: Date = Date()) -> Double {
        guard extendedHours, isExtendedHours(now: now), let ext = extendedChange(now: now) else { return change }
        // In pre-market `change` is the previous session's move: today's move is
        // the pre-market one alone, measured from that session's close.
        return lastTrade(now: now).source == .pre ? ext : change + ext
    }

    /// L'etichetta accanto al prezzo. Quando il prezzo mostrato viene da una
    /// sessione estesa dice da quale; altrimenti — nessuno scambio fuori orario,
    /// l'ultimo prezzo è la chiusura — descrive lo stato del mercato.
    public func marketStateLabel(now: Date = Date()) -> String {
        switch lastTrade(now: now).source {
        case .pre: return "Pre"
        case .post: return "Post"
        case .regular:
            switch session(now: now) {
            case .regular: return ""
            case .pre: return "Pre"
            case .post: return "Post"
            case .closed: return "Closed"
            }
        }
    }
}

public struct Portfolio: Identifiable, Codable {
    public var id: UUID
    public var name: String
    public var holdings: [Holding]
    /// Uninvested money in the portfolio, per currency. Nil when there is none.
    public var cash: [CashBalance]?

    public init(id: UUID = UUID(), name: String, holdings: [Holding] = [], cash: [CashBalance]? = nil) {
        self.id = id
        self.name = name
        self.holdings = holdings
        self.cash = cash
    }
}

public struct Holding: Identifiable, Codable {
    public var id: UUID
    public var symbol: String
    /// Number of shares. Negative means a short position (gated behind the
    /// "Advanced" setting in the UI).
    public var quantity: Double
    public var avgPrice: Double
    /// Purchase date for historical exchange rate in cost basis calculation
    public var purchaseDate: Date?
    /// Leverage multiplier applied to P&L and exposure (1.0 = unlevered).
    /// Optional so portfolios saved before 1.7.1 decode cleanly as unlevered.
    public var leverage: Double?
    /// Rate the cost was booked at, from the stock's currency to
    /// `costRateCurrency`. It wins over the
    /// purchase-day rate: a position bought over several days has no single
    /// day whose rate gives back the euros paid.
    public var costRate: Double?
    public var costRateCurrency: String?
    /// Commissions paid on this position, in the stock's currency like
    /// `avgPrice`. Added to the cost, so P&L is net of them.
    public var fees: Double?

    public init(id: UUID = UUID(), symbol: String, quantity: Double, avgPrice: Double, purchaseDate: Date? = nil, leverage: Double? = nil,
                costRate: Double? = nil, costRateCurrency: String? = nil, fees: Double? = nil) {
        self.id = id
        self.symbol = symbol
        self.quantity = quantity
        self.avgPrice = avgPrice
        self.purchaseDate = purchaseDate
        self.leverage = leverage
        self.costRate = costRate
        self.costRateCurrency = costRateCurrency
        self.fees = fees
    }

    /// The booked cost rate, when it converts into `currency`.
    public func purchaseRate(to currency: String) -> Double? {
        guard let rate = costRate, rate > 0, costRateCurrency == currency else { return nil }
        return rate
    }

    /// Leverage multiplier, defaulting to 1x when unset or invalid.
    public var effectiveLeverage: Double {
        guard let l = leverage, l > 0 else { return 1 }
        return l
    }

    /// True for a short position (negative quantity).
    public var isShort: Bool { quantity < 0 }

    /// Cost basis in the stock's own currency, signed and leverage-adjusted.
    /// Negative for shorts. Multiply by an FX rate for the preferred currency.
    public var costBasisLocal: Double {
        avgPrice * quantity * effectiveLeverage + feesLocal
    }

    /// Commissions in the stock's currency; never negative.
    public var feesLocal: Double { max(fees ?? 0, 0) }

    public func pnl(currentPrice: Double) -> Double {
        (currentPrice - avgPrice) * quantity * effectiveLeverage - feesLocal
    }

    public func pnlPercent(currentPrice: Double) -> Double {
        guard avgPrice > 0 else { return 0 }
        // Exposure-relative return: a short gains when the price falls, so flip
        // the sign for negative quantities. Leverage scales P&L and exposure
        // equally, so it cancels out of the per-position percentage.
        let direction: Double = quantity < 0 ? -1 : 1
        let exposure = avgPrice * abs(quantity) * effectiveLeverage
        if feesLocal > 0, exposure > 0 { return pnl(currentPrice: currentPrice) / exposure * 100 }
        return ((currentPrice - avgPrice) / avgPrice) * 100 * direction
    }

    public func marketValue(currentPrice: Double) -> Double {
        currentPrice * quantity * effectiveLeverage
    }
}

public struct SearchResult: Identifiable, Codable {
    public let symbol: String
    public let name: String
    public let exchange: String
    public let type: String

    public var id: String { symbol }

    private enum CodingKeys: String, CodingKey {
        case symbol
        case name = "longname"
        case exchange
        case type = "quoteType"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        symbol = try container.decode(String.self, forKey: .symbol)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        exchange = try container.decodeIfPresent(String.self, forKey: .exchange) ?? ""
        type = try container.decodeIfPresent(String.self, forKey: .type) ?? ""
    }

    public init(symbol: String, name: String, exchange: String, type: String) {
        self.symbol = symbol
        self.name = name
        self.exchange = exchange
        self.type = type
    }
}
