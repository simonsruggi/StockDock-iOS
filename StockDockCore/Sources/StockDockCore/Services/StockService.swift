import Foundation

@MainActor
public class StockService: ObservableObject {
    public static let shared = StockService()

    @Published public var quotes: [String: StockQuote] = [:]
    @Published public var isLoading = false
    @Published public var exchangeRates: [String: Double] = [:]  // e.g. "USDEUR" -> 0.92 (rate to preferred currency)
    @Published public var historicalRates: [String: Double] = [:]  // e.g. "USDEUR:1704067200" -> 0.9045 (rate at date)
    @Published public var news: [NewsArticle] = []
    @Published public var isLoadingNews = false
    /// Daily close history per symbol (~2 years, full daily resolution) for the
    /// 7D/1M/1Y ranges. Cached ~1h.
    @Published public var priceHistory: [String: [PricePoint]] = [:]
    /// Monthly close history over the full available range, for the "All" range.
    /// Cached ~6h. (Yahoo downsamples daily+max to coarse data, so "All" needs its
    /// own monthly series and the shorter ranges need the daily 2y series.)
    @Published public var priceHistoryMax: [String: [PricePoint]] = [:]
    /// Intraday (5-minute) closes for the "24H" chart range. Cached ~5min.
    @Published public var intradayHistory: [String: [PricePoint]] = [:]
    /// Hourly closes over ~7 days for the "7D" chart range. Cached ~15min.
    @Published public var intradayWeek: [String: [PricePoint]] = [:]
    /// 5-minute closes including pre/post-market, for the portfolio "24H" range
    /// with extended hours on. Cached ~5min.
    @Published public var intradayExtended: [String: [PricePoint]] = [:]

    let session: URLSession
    var crumb: String?
    var lastNewsFetch: Date?
    var priceHistoryFetchedAt: [String: Date] = [:]
    var priceHistoryMaxAt: [String: Date] = [:]
    var intradayFetchedAt: [String: Date] = [:]
    var intradayWeekAt: [String: Date] = [:]
    var intradayExtendedAt: [String: Date] = [:]
    /// Daily closes of an FX pair ("USDEUR" → USDEUR=X) over 5 years, so the
    /// estimated value curve converts each day at that day's rate. Cached ~6h.
    @Published public var fxHistory: [String: [PricePoint]] = [:]
    var fxHistoryAt: [String: Date] = [:]
    /// Whether `intradayExtended` was filled with 24/7 prices.
    var intradayExtendedAllHours: [String: Bool] = [:]
    var sparkFetchedAt: Date?

    // MARK: - Reachability

    /// Why the last quote refresh failed, or nil when the data is good.
    ///
    /// Every network call in this service swallows its error, which is the
    /// right call for a single chart that can retry — but it left the UI with
    /// no way to tell "loading" from "Yahoo is unreachable". Rows spun forever
    /// and the News tab claimed the watchlist was empty. This is the one signal
    /// the views need to say something true.
    public enum FeedProblem: Equatable {
        /// The device has no usable connection.
        case offline
        /// We reached the network but Yahoo didn't answer usefully.
        case unreachable
    }

    @Published public private(set) var feedProblem: FeedProblem?
    /// When quotes last landed successfully — drives the "as of" line.
    @Published public private(set) var lastSuccessfulRefresh: Date?

    /// Classifies a URLSession failure. `URLError` distinguishes a dead radio
    /// from a service that answered badly, and the two deserve different words.
    nonisolated static func problem(for error: Error) -> FeedProblem {
        guard let urlError = error as? URLError else { return .unreachable }
        switch urlError.code {
        case .notConnectedToInternet, .networkConnectionLost,
             .dataNotAllowed, .internationalRoamingOff:
            return .offline
        default:
            return .unreachable
        }
    }

    private init() {
        let config = URLSessionConfiguration.default
        config.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)"
        ]
        config.httpCookieAcceptPolicy = .always
        config.httpCookieStorage = .shared
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config)
        // Le ultime quotazioni viste, così il primo fotogramma dopo un avvio da
        // zero non è vuoto. Restano marcate con il loro `asOf`: sono le regole
        // di sessione a decidere se valgono ancora, non il fatto di esserci.
        quotes = QuoteCache.load()
    }

    /// Ultima scrittura della cache, per non riscriverla a ogni giro quando il
    /// polling è fitto.
    private var lastQuotePersist: Date?

    /// Scrive su disco le quotazioni correnti.
    ///
    /// Chiamata dopo ogni refresh andato a buon fine e quando l'app lascia il
    /// primo piano. Salvare solo all'uscita non basta: se l'app viene terminata
    /// dal sistema mentre è sospesa, o riavvii il telefono, l'ultimo salvataggio
    /// utile è quello del refresh, non quello dell'uscita.
    ///
    /// `force` salta l'intervallo minimo — serve all'uscita, dove il prossimo
    /// giro non ci sarà.
    public func persistQuotes(force: Bool = false) {
        if !force, let last = lastQuotePersist, Date().timeIntervalSince(last) < 30 { return }
        lastQuotePersist = Date()
        QuoteCache.save(quotes)
    }

    public static func collectSymbols(storageService: StorageService) -> Set<String> {
        var syms = Set(storageService.watchlist)
        for portfolio in storageService.portfolios {
            for holding in portfolio.holdings {
                syms.insert(holding.symbol)
            }
        }
        return syms
    }

    /// Full refresh: quotes (REST) + exchange rates. Use only at startup or when WSS is down.
    public func refreshAll(storageService: StorageService) async {
        let allSymbols = Self.collectSymbols(storageService: storageService)
        guard !allSymbols.isEmpty else { return }
        isLoading = true
        defer { isLoading = false }

        // Evict quotes for symbols no longer tracked
        let staleKeys = Set(quotes.keys).subtracting(allSymbols)
        for key in staleKeys { quotes.removeValue(forKey: key) }

        await fetchQuotes(symbols: Array(allSymbols))
        await refreshExchangeRates(storageService: storageService)

        // A refresh that produced no quote at all for a non-empty watchlist is
        // a failure the user should see, not an endless spinner.
        if quotes.isEmpty {
            feedProblem = lastNetworkError.map(Self.problem(for:)) ?? .unreachable
        } else {
            feedProblem = nil
            lastSuccessfulRefresh = Date()
            persistQuotes()
        }
        lastNetworkError = nil
    }

    /// Segna che un refresh sta per partire, prima ancora che il `Task` che lo
    /// esegue venga schedulato.
    ///
    /// `refreshAll` alza `isLoading` da dentro il Task, che parte al primo giro
    /// libero del MainActor — cioè, tipicamente, *dopo* il primo ridisegno. In
    /// quel frame le viste vedevano `isLoading == false` e disegnavano la quote
    /// vecchia come se fosse buona: il prezzo di ieri appariva per un istante
    /// anche con tutte le altre guardie al loro posto. Va chiamata in modo
    /// sincrono da chi sta per lanciare il refresh, e solo se il refresh
    /// avverrà davvero (altrimenti nessuno riabbassa il flag).
    public func markRefreshStarted() {
        isLoading = true
    }

    /// Last transport error seen during the current refresh, used only to tell
    /// "offline" from "Yahoo said no".
    var lastNetworkError: Error?

    /// Records a transport failure for the current refresh cycle.
    func note(_ error: Error) { lastNetworkError = error }

    // MARK: - WebSocket ticks (coalescing)

    /// Tick già trasformati in quote ma non ancora pubblicati su `quotes`.
    var pendingTicks: [String: StockQuote] = [:]
    var tickFlushTask: Task<Void, Never>?

    /// Ogni quanto i tick accumulati finiscono in `quotes`.
    ///
    /// Il socket di Yahoo spara più tick al secondo per simbolo; con una watchlist di
    /// qualche decina di titoli, in orario di mercato, sono decine di mutazioni al secondo
    /// di una property `@Published`. Ogni mutazione fa scattare `objectWillChange`, quindi
    /// invalida OGNI vista che osserva `StockService` — e `WatchlistView` a ogni giro
    /// riordina l'intera lista. Una volta al secondo, come sul Mac: un prezzo che
    /// cambia più spesso non si fa in tempo a leggerlo, e ogni giro ridisegna anche
    /// le schede nascoste.
    public static let tickFlushInterval: Duration = .seconds(1)

    // MARK: - News state

    /// Why the news feed is empty, or nil when it simply has no stories.
    @Published public internal(set) var newsProblem: FeedProblem?
    /// Latest stories per symbol, for its detail page (see `ensureNews`).
    @Published public internal(set) var symbolNews: [String: [NewsArticle]] = [:]
    var symbolNewsAt: [String: Date] = [:]
    /// How far the rotating news window has advanced across refreshes.
    var newsRotation = 0
}
