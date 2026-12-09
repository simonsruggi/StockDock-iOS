import Foundation
import Combine
import WidgetKit
import StockDockCore

/// Drives the live data pipeline while the app is foregrounded, mirroring the
/// macOS AppDelegate: Yahoo WebSocket for ticks + a 60s REST poll that both
/// refreshes quotes/rates and revives a silently-dead socket (ensureConnected).
@MainActor
final class LiveFeed {
    static let shared = LiveFeed()

    private var pollTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()
    private var started = false
    private lazy var alertMonitor = AlertMonitor(storage: StorageService.shared)
    private lazy var portfolioMonitor = PortfolioMonitor(storage: StorageService.shared,
                                                         stockService: StockService.shared)

    private init() {}

    /// Evaluate price alerts + portfolio notifications against the latest quotes.
    /// Pure in-memory work, safe to run often.
    private func runMonitors() {
        alertMonitor.check(quotes: StockService.shared.quotes)
        portfolioMonitor.check()
    }

    /// Everything a background wake-up should do once fresh quotes are in:
    /// evaluate alerts, roll the daily snapshot, refresh the widget.
    func runBackgroundChecks() {
        runMonitors()
        recordSnapshots()
        Self.publishWidgetSnapshot()
    }

    /// Writes today's value/cost for each portfolio into the snapshot log.
    ///
    /// Nothing on iOS ever called `recordSnapshot`, so `portfolioSnapshots`
    /// stayed empty forever: the overview always fell back to the *estimated*
    /// curve reconstructed from price history, and the real "value history"
    /// series the model, the storage layer and their tests all exist for was
    /// never populated. One snapshot per calendar day (today's is replaced, so
    /// the latest intraday value wins).
    private func recordSnapshots() {
        let storage = StorageService.shared
        let stocks = StockService.shared
        for portfolio in storage.portfolios {
            var value = 0.0
            var cost = 0.0
            var hasQuote = false
            for h in portfolio.holdings {
                guard let q = stocks.quotes[h.symbol] else { continue }
                hasQuote = true
                let price = HyperliquidService.shared.livePrice(for: q, extendedHours: storage.showExtendedHours)
                value += h.marketValue(currentPrice: price) * stocks.rate(from: q.currency)
                cost += h.costBasisLocal * stocks.costRate(for: h, currency: q.currency)
            }
            // Skip portfolios whose quotes haven't loaded yet — recording a zero
            // would put a fake crash-to-zero in the history chart.
            guard hasQuote else { continue }
            storage.recordSnapshot(for: portfolio.id, totalValue: value, totalCost: cost)
        }
    }

    func start() {
        let storage = StorageService.shared
        let stocks = StockService.shared

        if !started {
            started = true
            NotificationManager.shared.requestAuthorization()
            // Ticks land here and flow into the shared quote store.
            WebSocketService.shared.onTick = { ticker in
                _ = StockService.shared.applyTick(ticker)
            }
            // Alerts used to be evaluated only by the 60s poll, so a threshold
            // could be crossed and sit unreported for a full minute while the
            // live price was already on screen. Ticks are coalesced to one a second by
            // StockService; throttling to 2s keeps the evaluation cheap without
            // giving the latency back.
            StockService.shared.$quotes
                .throttle(for: .seconds(2), scheduler: RunLoop.main, latest: true)
                .sink { [weak self] _ in self?.runMonitors() }
                .store(in: &cancellables)

            // Watchlist/holdings edits (local or from iCloud) → resubscribe.
            storage.$watchlist
                .combineLatest(storage.$portfolios)
                .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
                .sink { [weak self] _, _ in
                    let symbols = StockService.collectSymbols(storageService: StorageService.shared)
                    WebSocketService.shared.updateSymbols(Array(symbols))
                    self?.syncAllHoursFeed()
                    Task {
                        await StockService.shared.refreshAll(storageService: StorageService.shared)
                        Self.publishWidgetSnapshot()
                    }
                }
                .store(in: &cancellables)

            storage.$showAllHoursPrices
                .combineLatest(storage.$showExtendedHours)
                .map { $0 && $1 }
                .removeDuplicates()
                .dropFirst()
                .sink { [weak self] _ in self?.syncAllHoursFeed() }
                .store(in: &cancellables)

            // 24/7 prices move the portfolio value, so the widget follows them.
            HyperliquidService.shared.$mids
                .dropFirst()
                .throttle(for: .seconds(60), scheduler: RunLoop.main, latest: true)
                .sink { _ in Self.publishWidgetSnapshot() }
                .store(in: &cancellables)
        }

        let symbols = StockService.collectSymbols(storageService: storage)
        WebSocketService.shared.connect(symbols: Array(symbols))
        syncAllHoursFeed()
        // Prima del Task, non dentro: il primo ridisegno arriva prima che il Task
        // sia schedulato, e senza questo vedrebbe ancora "nessun refresh in
        // corso" con in mano le quote della sessione precedente.
        if !symbols.isEmpty { stocks.markRefreshStarted() }
        Task {
            await stocks.refreshAll(storageService: storage)
            self.runBackgroundChecks()
        }

        // REST refresh + socket resurrection. The interval follows the market:
        // polling every 60s through the night and the weekend spent battery and
        // bandwidth re-fetching numbers that cannot have moved.
        pollTask?.cancel()
        pollTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Self.pollInterval()))
                guard !Task.isCancelled else { return }
                let syms = StockService.collectSymbols(storageService: StorageService.shared)
                WebSocketService.shared.ensureConnected(symbols: Array(syms))
                await StockService.shared.refreshAll(storageService: StorageService.shared)
                self.runBackgroundChecks()
            }
        }
    }

    /// Seconds between REST polls, derived from the market state of the symbols
    /// we actually track. The rule lives in `PollCadence` (StockDockCore) so it
    /// can be unit-tested; this just feeds it the live states.
    private static func pollInterval() -> Int {
        let now = Date()
        return PollCadence.interval(sessions: Set(StockService.shared.quotes.values.map { $0.session(now: now) }))
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
        WebSocketService.shared.disconnect()
        // I tick arrivati nell'ultima frazione di secondo sono ancora in stagione:
        // pubblicali prima dello snapshot, o il widget mostrerebbe un prezzo vecchio.
        StockService.shared.flushPendingTicks()
        StockService.shared.persistQuotes(force: true)
        Self.publishWidgetSnapshot()
        HyperliquidService.shared.stop()
    }

    /// Hyperliquid runs only with the 24/7 setting on and a tracked symbol it lists.
    private func syncAllHoursFeed() {
        let storage = StorageService.shared
        HyperliquidService.shared.update(symbols: Array(StockService.collectSymbols(storageService: storage)),
                                         enabled: storage.allHoursActive)
    }

    /// Mirrors the current watchlist quotes into the App Group so the widget
    /// stays fresh, then asks WidgetKit to redraw.
    static func publishWidgetSnapshot() {
        let storage = StorageService.shared
        let stocks = StockService.shared
        let quotes = stocks.quotes
        let entries = storage.watchlist.compactMap { symbol -> WidgetSnapshot.Entry? in
            guard let q = quotes[symbol] else { return nil }
            return WidgetSnapshot.Entry(
                symbol: symbol,
                name: q.name,
                price: HyperliquidService.shared.livePrice(for: q, extendedHours: storage.showExtendedHours),
                changePercent: q.changePercent,
                decimals: storage.resolvedPriceDecimals(symbol: symbol, price: q.price))
        }
        let portfolio = portfolioSummary(storage: storage, stocks: stocks)
        // Save if either the watchlist or a portfolio has data; a portfolio-only
        // user (empty watchlist) still gets the total-value widget populated.
        guard !entries.isEmpty || portfolio != nil else { return }
        WidgetSnapshot(entries: entries, portfolio: portfolio, updatedAt: .now).save()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Aggregate value + today's change across all portfolios, mirroring the
    /// header math in PortfolioOverviewView (extended-hours-aware, FX-converted).
    private static func portfolioSummary(storage: StorageService, stocks: StockService) -> WidgetSnapshot.PortfolioSummary? {
        let holdings = storage.portfolios.flatMap { $0.holdings }
        guard !holdings.isEmpty else { return nil }
        var totalValue = 0.0
        var totalCost = 0.0
        var dayChangeValue = 0.0
        var hasQuote = false
        for h in holdings {
            guard let q = stocks.quotes[h.symbol] else { continue }
            hasQuote = true
            let price = HyperliquidService.shared.livePrice(for: q, extendedHours: storage.showExtendedHours)
            let change = HyperliquidService.shared.liveChange(for: q, extendedHours: storage.showExtendedHours)
            let rate = stocks.rate(from: q.currency)
            totalValue += h.marketValue(currentPrice: price) * rate
            totalCost += h.costBasisLocal * stocks.costRate(for: h, currency: q.currency)
            dayChangeValue += change * h.quantity * h.effectiveLeverage * rate
        }
        guard hasQuote else { return nil }
        let base = totalValue - dayChangeValue
        let dayChangePercent = abs(base) >= 0.01 ? dayChangeValue / abs(base) * 100 : 0
        let totalPnl = totalValue - totalCost
        let totalPnlPercent = abs(totalCost) >= 0.01 ? totalPnl / abs(totalCost) * 100 : 0
        let cash = CashSetting.includeInTotal
            ? storage.portfolios.reduce(0) { sum, p in sum + p.cashValue { stocks.rate(from: $0) } }
            : 0
        return WidgetSnapshot.PortfolioSummary(
            totalValue: totalValue + cash,
            dayChangeValue: dayChangeValue,
            dayChangePercent: dayChangePercent,
            totalPnlValue: totalPnl,
            totalPnlPercent: totalPnlPercent,
            currencySymbol: storage.preferredCurrencySymbol,
            amountDecimals: storage.amountDecimals,
            hidesBalances: BalancePrivacy.isHidden)
    }
}
