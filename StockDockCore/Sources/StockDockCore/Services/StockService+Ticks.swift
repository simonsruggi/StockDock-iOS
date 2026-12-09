import Foundation

extension StockService {
    /// Update a quote from a WebSocket tick. Returns true if the quote was meaningful.
    ///
    /// Il tick viene messo in stagione e pubblicato al più tardi dopo
    /// `tickFlushInterval`; `flushPendingTicks()` lo forza subito.
    @discardableResult
    public func applyTick(_ ticker: Yaticker) -> Bool {
        // I tick nello stesso intervallo si accumulano l'uno sull'altro: il valore di
        // partenza è quello in stagione, se c'è, altrimenti quello pubblicato.
        let existing = pendingTicks[ticker.id] ?? quotes[ticker.id]
        guard let quote = Self.quote(from: ticker, existing: existing) else { return false }

        pendingTicks[quote.symbol] = quote
        scheduleTickFlush()
        return true
    }

    /// Pubblica subito i tick accumulati. Da chiamare quando la latenza conta più del
    /// numero di render: disconnessione del socket, app che va in background, test.
    public func flushPendingTicks() {
        tickFlushTask?.cancel()
        tickFlushTask = nil
        guard !pendingTicks.isEmpty else { return }
        // Una sola mutazione di `quotes` per l'intero batch = un solo objectWillChange.
        quotes.merge(pendingTicks) { _, new in new }
        pendingTicks.removeAll()
    }

    private func scheduleTickFlush() {
        guard tickFlushTask == nil else { return }   // un flush è già in volo
        tickFlushTask = Task { [weak self] in
            try? await Task.sleep(for: Self.tickFlushInterval)
            guard let self, !Task.isCancelled else { return }
            self.tickFlushTask = nil
            self.flushPendingTicks()
        }
    }

    /// Costruisce la quote risultante da un tick, senza toccare lo stato pubblicato.
    /// Pura: è qui che vivono le regole pre/post-market, ed è questa che testano
    /// `ApplyTickTests`.
    static func quote(from ticker: Yaticker, existing: StockQuote?) -> StockQuote? {
        let symbol = ticker.id
        guard !symbol.isEmpty, ticker.price > 0 else { return nil }

        let tickSession: String
        switch ticker.marketHours {
        case .preMarket: tickSession = "PRE"
        case .postMarket, .extendedHoursMarket: tickSession = "POST"
        case .regularMarket: tickSession = "REGULAR"
        default: tickSession = existing?.marketState ?? "CLOSED"
        }
        let isRegular = (tickSession == "REGULAR")
        // During pre/post Yahoo re-sends the previous official close as a
        // REGULAR_MARKET tick stamped at the close time: a valid regular price,
        // but not a sign the session is open.
        let marketState = (isRegular && isStaleRegularTick(ticker)) ? (existing?.marketState ?? "CLOSED") : tickSession

        let tickPrice = Double(ticker.price)
        let tickChange = Double(ticker.change)
        let tickChangePercent = Double(ticker.changePercent)

        // Only a REGULAR-session tick updates the regular price. A PRE/POST tick
        // must not overwrite it — otherwise a user with extended hours off would
        // see the pre/post price where they expect the last regular close. The
        // extended value is routed into the pre/post fields below instead.
        let price: Double
        let change: Double
        let changePercent: Double
        if isRegular {
            price = tickPrice
            change = tickChange
            changePercent = tickChangePercent
        } else if let existing {
            price = existing.price
            change = existing.change
            changePercent = existing.changePercent
        } else {
            // Tick extended senza una quote precedente (il socket ha battuto sul
            // tempo il primo refresh REST). La chiusura regolare si ricava: la
            // variazione del tick è riferita proprio a quella. La variazione di
            // giornata invece resta ignota fino al REST — meglio zero che il
            // delta after-hours mostrato come se fosse quello di giornata.
            price = tickPrice - tickChange
            change = 0
            changePercent = 0
        }

        // Keep extended hours data from existing quote if WSS doesn't provide it
        let quote = StockQuote(
            symbol: symbol,
            name: existing?.name ?? ticker.shortName,
            price: price,
            change: change,
            changePercent: changePercent,
            currency: ticker.currency.isEmpty ? (existing?.currency ?? "USD") : ticker.currency,
            marketState: marketState,
            dayHigh: existing?.dayHigh,
            dayLow: existing?.dayLow,
            fiftyTwoWeekHigh: existing?.fiftyTwoWeekHigh,
            fiftyTwoWeekLow: existing?.fiftyTwoWeekLow,
            preMarketPrice: tickSession == "PRE" ? tickPrice : existing?.preMarketPrice,
            preMarketChange: tickSession == "PRE" ? tickChange : existing?.preMarketChange,
            preMarketChangePercent: tickSession == "PRE" ? tickChangePercent : existing?.preMarketChangePercent,
            postMarketPrice: tickSession == "POST" ? tickPrice : existing?.postMarketPrice,
            postMarketChange: tickSession == "POST" ? tickChange : existing?.postMarketChange,
            postMarketChangePercent: tickSession == "POST" ? tickChangePercent : existing?.postMarketChangePercent,
            exchangeTimeZone: existing?.exchangeTimeZone,
            // Un tick è uno scambio appena avvenuto: datandolo, `lastTrade` lo
            // preferisce ai valori del REST, che sono più vecchi per costruzione.
            regularMarketTime: isRegular ? (tickDate(ticker) ?? Date()) : existing?.regularMarketTime,
            preMarketTime: tickSession == "PRE" ? Date() : existing?.preMarketTime,
            postMarketTime: tickSession == "POST" ? Date() : existing?.postMarketTime
        )

        return quote
    }

    static func tickDate(_ ticker: Yaticker) -> Date? {
        ticker.time > 0 ? Date(timeIntervalSince1970: Double(ticker.time) / 1000) : nil
    }

    /// A REGULAR_MARKET tick older than a few minutes is the replayed close,
    /// not live trading. Ticks without a timestamp are taken as live.
    static func isStaleRegularTick(_ ticker: Yaticker, now: Date = Date()) -> Bool {
        guard let date = tickDate(ticker) else { return false }
        return now.timeIntervalSince(date) > 15 * 60
    }
}
