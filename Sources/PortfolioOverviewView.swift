import SwiftUI
import Charts
import StockDockCore

/// Aggregated portfolio overview — mirrors the macOS PortfolioOverview. Works
/// across ALL portfolios (`.all`, the net-worth total) or a single one. Shows
/// total value + P&L + a period-selectable value chart reconstructed from each
/// holding's price history × current positions (so a curve exists even before
/// daily snapshots accumulate).
struct PortfolioOverviewView: View {
    enum Scope: Equatable {
        case all
        case portfolio(UUID)
    }

    let scope: Scope
    @EnvironmentObject private var storage: StorageService
    @EnvironmentObject private var stocks: StockService
    @ObservedObject private var allHours = HyperliquidService.shared
    @AppStorage(CashSetting.key) private var includeCash = true
    @AppStorage(BalancePrivacy.key) private var hideBalances = false

    @State private var range: ChartRange = .all

    // MARK: Data

    private var portfolios: [Portfolio] {
        switch scope {
        case .all: return storage.portfolios
        case .portfolio(let id): return storage.portfolios.filter { $0.id == id }
        }
    }

    private var allHoldings: [Holding] { portfolios.flatMap { $0.holdings } }

    private var currencySymbol: String { storage.preferredCurrencySymbol }

    /// Value of the shares alone: P&L and the curve are measured on this.
    private var holdingsValue: Double {
        allHoldings.reduce(0) { sum, h in
            guard let q = stocks.quotes[h.symbol] else { return sum }
            let price = HyperliquidService.shared.livePrice(for: q, extendedHours: storage.showExtendedHours)
            return sum + h.marketValue(currentPrice: price) * stocks.rate(from: q.currency)
        }
    }
    private var totalCost: Double {
        allHoldings.reduce(0) { sum, h in
            guard let q = stocks.quotes[h.symbol] else { return sum }
            return sum + h.costBasisLocal * stocks.costRate(for: h, currency: q.currency)
        }
    }
    /// Portfolio cash at today's rate. Its history is unknown, so the drawn
    /// curve carries today's amount across the whole range; changes and
    /// percentages are always measured on the shares alone.
    private var cashValue: Double {
        portfolios.reduce(0) { sum, p in sum + p.cashValue { stocks.rate(from: $0) } }
    }
    private var cashInTotal: Double { includeCash ? cashValue : 0 }
    private var totalValue: Double { holdingsValue + cashInTotal }
    private var totalPnl: Double { holdingsValue - totalCost }
    private var totalPnlPercent: Double { abs(totalCost) >= 0.01 ? totalPnl / abs(totalCost) * 100 : 0 }

    private var dayChangeValue: Double {
        allHoldings.reduce(0) { sum, h in
            guard let q = stocks.quotes[h.symbol] else { return sum }
            let change = HyperliquidService.shared.liveChange(for: q, extendedHours: storage.showExtendedHours)
            return sum + change * h.quantity * h.effectiveLeverage * stocks.rate(from: q.currency)
        }
    }
    private var dayChangePercent: Double {
        let base = holdingsValue - dayChangeValue
        return abs(base) >= 0.01 ? dayChangeValue / abs(base) * 100 : 0
    }

    /// Merged daily snapshot series across the scope.
    private var snapshotSeries: [PortfolioSnapshot] {
        let logs = portfolios.map { storage.snapshots(for: $0.id) }
        guard logs.contains(where: { !$0.isEmpty }) else { return [] }
        if logs.count == 1 { return logs[0] }
        var byDay: [Date: (v: Double, c: Double)] = [:]
        for log in logs { for s in log {
            byDay[s.date, default: (0, 0)].v += s.totalValue
            byDay[s.date, default: (0, 0)].c += s.totalCost
        } }
        return byDay.map { PortfolioSnapshot(date: $0.key, totalValue: $0.value.v, totalCost: $0.value.c) }
            .sorted { $0.date < $1.date }
    }

    private func valueSeries(from histBySymbol: [String: [PricePoint]]) -> [ValuePoint] {
        var rate: [String: Double] = [:]
        var rateHistory: [String: [PricePoint]] = [:]
        var hist: [String: [PricePoint]] = [:]
        for h in allHoldings {
            if let q = stocks.quotes[h.symbol] { rate[h.symbol] = stocks.rate(from: q.currency); rateHistory[h.symbol] = stocks.rateHistory(from: q.currency) }
            if let ph = histBySymbol[h.symbol] { hist[h.symbol] = ph }
        }
        return PortfolioBackfill.series(holdings: allHoldings, historyBySymbol: hist, rateBySymbol: rate, rateHistoryBySymbol: rateHistory)
    }

    /// Oldest purchase across the shown holdings — where the estimated curve starts
    /// (nil when no holding records a date, i.e. legacy/imported lots).
    private var ownedSince: Date? { allHoldings.compactMap(\.purchaseDate).min() }

    /// True when the whole owned window fits inside the 2y daily history, so "All"
    /// draws a real curve instead of a handful of monthly steps.
    private var allFitsDailyHistory: Bool {
        guard let since = ownedSince,
              let dailyStart = Calendar.current.date(byAdding: .year, value: -2, to: Date())
        else { return false }
        return since >= dailyStart
    }

    /// Cached chart series. Recomputing the reconstructed value curve
    /// (PortfolioBackfill over full history) is expensive, so it must NOT run on
    /// every price tick — only when the range, holdings, or freshly-loaded
    /// history change. The live header totals stay computed (cheap).
    @State private var chartPoints: [ValuePoint] = []

    /// Chiave (range + posizioni) con cui è stato calcolato `chartPoints`.
    @State private var lastComputedKey: String?
    @State private var lastComputedAt: Date?

    /// X position under the finger while scrubbing the chart.
    @State private var selectedDate: Date?

    /// `chartPoints` ending on the live holdings value, so the curve and the
    /// period pill agree with the headline. With extended hours off the 24H
    /// curve ends right after the last bar instead of stretching across the night.
    private var livePoints: [ValuePoint] {
        let atLastBar = range == .day && !storage.showExtendedHours
        return PortfolioBackfill.pinnedToLive(chartPoints, totalValue: holdingsValue, now: atLastBar ? .distantPast : Date())
    }
    /// Where the drawn curve ends: the live total and "now", moved every
    /// `chartEndInterval` rather than on every tick. Pinned per tick, the last
    /// point's date and value changed once a second, so the whole chart — area,
    /// gradient, hundreds of points — was rasterised again every second.
    /// The headline and the period change above it stay live.
    @State private var chartEnd: (value: Double, date: Date)?
    private static let chartEndInterval: TimeInterval = 30

    /// The curve as drawn: `chartPoints` ending on `chartEnd`, raised by the
    /// cash counted in the total.
    private var livePlotPoints: [ValuePoint] {
        let atLastBar = range == .day && !storage.showExtendedHours
        let end = chartEnd ?? (holdingsValue, Date())
        let cash = cashInTotal
        return PortfolioBackfill.pinnedToLive(chartPoints, totalValue: end.value, now: atLastBar ? .distantPast : end.date)
            .map { ValuePoint(date: $0.date, value: $0.value + cash) }
    }

    /// The curve to draw for the current range (mirrors macOS displaySeries).
    private func computeSeries() -> [ValuePoint] {
        switch range {
        case .day:
            return valueSeries(from: storage.showExtendedHours ? stocks.intradayExtended : stocks.intradayHistory)
        case .week:
            return valueSeries(from: stocks.intradayWeek)
        default:
            let cutoff = range.days.flatMap { Calendar.current.date(byAdding: .day, value: -$0, to: Date()) }
            let real = snapshotSeries
                .filter { cutoff == nil || $0.date >= cutoff! }
                .map { ValuePoint(date: $0.date, value: $0.totalValue) }
            // "All" needs the monthly max-history only when the portfolio actually
            // predates the 2y daily window (see `allFitsDailyHistory`).
            let estSource = (range == .all && !allFitsDailyHistory) ? stocks.priceHistoryMax : stocks.priceHistory
            let est = valueSeries(from: estSource).filter { cutoff == nil || $0.date >= cutoff! }
            if real.count >= 2 && real.count >= est.count { return real }
            if est.count >= 2 { return est }
            return real
        }
    }

    /// Hero pill (value / percent / label) resolved per range, mirroring macOS:
    /// 24H → real day change, All → real all-time P&L on cost (never the
    /// reconstructed-curve span, whose basis is unrelated to cost), 7D/1M/1Y →
    /// the drawn-curve span.
    private var hero: PortfolioHeroChange.Result {
        PortfolioHeroChange.resolve(
            isDay: range == .day, isAll: range == .all, points: livePoints,
            dayChangeValue: dayChangeValue, dayChangePercent: dayChangePercent,
            totalPnl: totalPnl, totalPnlPercent: totalPnlPercent,
            rangeLabel: range.changeLabel, periodReturn: periodReturn)
    }
    /// 7D/1M/1Y gain with the period's buys left out (see PortfolioPeriodReturn).
    private var periodReturn: PortfolioPeriodReturn.Result? {
        guard range != .day, range != .all else { return nil }
        return PortfolioPeriodReturn.compute(lots: periodLots, since: periodStart)
    }
    private var periodStart: Date? { range.periodStart(firstPoint: chartPoints.first?.date) }
    private var periodLots: [PortfolioPeriodReturn.Lot] {
        let history = stocks.history(for: range, extendedHours: storage.showExtendedHours, dailyCoversAll: allFitsDailyHistory)
        return stocks.periodLots(for: allHoldings, history: history, extendedHours: storage.showExtendedHours)
    }
    private var periodValue: Double { hero.value }
    private var periodPercent: Double { hero.percent }
    private var periodLabel: String { hero.label }

    /// True finché una delle quote che compongono il totale è rimasta in memoria
    /// dalla sessione precedente: il numero è il migliore che abbiamo, ma non è
    /// ancora quello di adesso.
    private var priceSource: PriceSource {
        PriceSource.of(allHoldings.compactMap { stocks.quotes[$0.symbol] }, extendedHours: storage.showExtendedHours)
    }

    private var hasStaleQuotes: Bool {
        let now = Date()
        return allHoldings.contains { stocks.quotes[$0.symbol]?.isStale(now: now) ?? false }
    }


    /// Stable signature so the recompute task only re-fires on real changes.
    private var holdingsKey: String {
        allHoldings.map { "\($0.symbol):\($0.quantity):\($0.effectiveLeverage)" }.joined(separator: ",")
    }

    private var cashKey: String {
        portfolios.flatMap { $0.cash ?? [] }.map { "\($0.currency):\($0.amount)" }.joined(separator: ",")
    }

    private var chartKey: String { "\(range.rawValue)|\(storage.showExtendedHours)|\(storage.allHoursActive)|\(holdingsKey)|\(includeCash ? cashKey : "")" }

    // MARK: View

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if chartPoints.count >= 2 {
                chart
            } else {
                Text("Value chart builds as prices load")
                    .font(.appFootnote).foregroundStyle(SD.secondaryText)
                    .frame(maxWidth: .infinity, minHeight: 60)
            }
            rangePicker
        }
        .premiumCard(padding: 16)
        // Recompute only on range / holdings changes (not per price tick).
        .task(id: chartKey) {
            // Il task riparte anche al ritorno sulla tab con la stessa chiave:
            // in quel caso la curva è già quella giusta e non si ricalcola.
            let key = chartKey
            // Stesso intervallo e stesse posizioni, calcolato da meno di 5 minuti (quanto dura
            // la cache dello storico): tornando sulla scheda non si rifà niente. Oltre, si
            // ricalcola per prendere lo snapshot del giorno e lo storico nuovo.
            if key == lastComputedKey, !chartPoints.isEmpty,
               let at = lastComputedAt, Date().timeIntervalSince(at) < 300 { return }
            // A selection from the previous range points at dates the new series
            // may not cover — drop it before the curve swaps under it.
            selectedDate = nil
            await loadHistory()
            chartPoints = computeSeries()
            chartEnd = (holdingsValue, Date())
            if !Task.isCancelled { lastComputedKey = key; lastComputedAt = Date() }
        }
        .onReceive(Timer.publish(every: Self.chartEndInterval, on: .main, in: .common).autoconnect()) { _ in
            chartEnd = (holdingsValue, Date())
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(scope == .all ? "Total value" : "Value").sectionLabelStyle()
                if scrub == nil { SessionTag(source: priceSource) }
                Spacer()
                BalancePrivacyButton()
                    .font(.appFootnote)
                    .foregroundStyle(SD.secondaryText)
            }
            // While scrubbing, the hero number *is* the readout: it shows the
            // portfolio as it was at the touched instant, with the change
            // measured from the start of the drawn range.
            Text(money(headerValue, symbol: currencySymbol, decimals: storage.amountDecimals))
                .font(.appNumber(30, weight: .bold))
                .foregroundStyle(SD.primaryText)
                .opacity(hasStaleQuotes ? 0.45 : 1)
                .contentTransition(.numericText())
                .animation(SD.tick, value: headerValue)
            HStack(spacing: 8) {
                Text("\(headerChange >= 0 ? "+" : "")\(StorageService.formatAmount(headerChange, symbol: currencySymbol, decimals: storage.amountDecimals))")
                    .font(.appNumber(14, weight: .semibold))
                    .foregroundStyle(headerChange >= 0 ? SD.gain : SD.loss)
                SDChangePill(value: headerPercent, decimals: storage.percentDecimals,
                             customGainHex: storage.gainColorHex, customLossHex: storage.lossColorHex)
                Text(headerLabel).font(.appFootnote).foregroundStyle(SD.secondaryText)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Spacer()
                Text("P&L \(totalPnl >= 0 ? "+" : "")\(StorageService.formatAmount(totalPnl, symbol: currencySymbol, decimals: storage.amountDecimals))")
                    .font(.appFootnote).monospacedDigit()
                    .foregroundStyle(totalPnl >= 0 ? SD.gain : SD.loss)
            }
            HStack(spacing: 6) {
                Text("Invested").font(.appFootnote).foregroundStyle(SD.secondaryText)
                Text(StorageService.formatAmount(totalCost, symbol: currencySymbol, decimals: storage.amountDecimals))
                    .font(.appNumber(14, weight: .semibold))
                    .foregroundStyle(SD.primaryText)
                    .contentTransition(.numericText())
                    .animation(SD.tick, value: totalCost)
                Spacer()
                if cashValue != 0 {
                    Text("Cash").font(.appFootnote).foregroundStyle(SD.secondaryText)
                    Text(StorageService.formatAmount(cashValue, symbol: currencySymbol, decimals: storage.amountDecimals))
                        .font(.appNumber(14, weight: .semibold))
                        .foregroundStyle(SD.primaryText)
                        .contentTransition(.numericText())
                }
            }
        }
    }

    /// Readout under the finger while scrubbing; nil when not scrubbing.
    /// The change is measured like the hero's: buys made before the touched
    /// instant count on their cost, not as profit.
    private var scrub: ChartScrub.Readout? {
        guard let selectedDate, let hit = ChartScrub.readout(livePoints, at: selectedDate) else { return nil }
        let atEnd = hit.date == livePoints.last?.date
        guard let net = PortfolioPeriodReturn.compute(lots: periodLots, since: periodStart,
                                                     until: atEnd ? nil : hit.date) else { return hit }
        return ChartScrub.Readout(date: hit.date, value: hit.value, change: net.value, percent: net.percent)
    }

    /// Sample under the finger, for the crosshair dot.
    private var selectedPoint: ValuePoint? {
        scrub.map { ValuePoint(date: $0.date, value: $0.value + cashInTotal) }
    }

    // The hero row: the live totals normally, the scrubbed instant while a
    // finger is down on the chart.
    private var headerValue: Double { scrub.map { $0.value + cashInTotal } ?? totalValue }
    private var headerChange: Double { scrub?.change ?? periodValue }
    private var headerPercent: Double { scrub?.percent ?? periodPercent }
    private var headerLabel: String {
        guard let scrub else { return periodLabel }
        return range == .day || range == .week
            ? scrub.date.formatted(.dateTime.month().day().hour().minute())
            : scrub.date.formatted(.dateTime.year().month().day())
    }


    private var chart: some View {
        // Read once per render and handed to the marks: each read of
        // `livePlotPoints` rebuilds the series and values every holding, and
        // the marks below run once per point.
        let points = livePlotPoints
        let yDomain = ChartDomain.padded(points.map(\.value)) ?? 0...1
        // The period's gain, not the curve's ends: the curve rises on every buy.
        let lineColor = periodValue >= 0 ? SD.gain : SD.loss
        return Chart {
            ForEach(points) { p in
                // The area is anchored to the bottom of the *visible* domain, not
                // to zero: a zero-baselined AreaMark under a domain that excludes
                // zero is drawn far below the plot and its fill bleeds out of the
                // card (most visible in the loss red).
                AreaMark(x: .value("Date", p.date),
                         yStart: .value("Base", yDomain.lowerBound),
                         yEnd: .value("Value", p.value))
                    .foregroundStyle(.linearGradient(colors: [lineColor.opacity(0.25), lineColor.opacity(0.02)],
                                                     startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Date", p.date), y: .value("Value", p.value))
                    .foregroundStyle(lineColor)
                    .interpolationMethod(.monotone)
            }
            if let sel = selectedPoint {
                // No value bubble here: the header above already reads out the
                // scrubbed value and date, and at 30pt it's the readable one.
                RuleMark(x: .value("Date", sel.date))
                    .foregroundStyle(SD.border)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                PointMark(x: .value("Date", sel.date), y: .value("Value", sel.value))
                    .foregroundStyle(lineColor)
                    .symbolSize(70)
            }
        }
        // Scale to the values, like the macOS PortfolioOverview: the AreaMark's
        // zero baseline would otherwise flatten the whole curve.
        .chartYScale(domain: yDomain)
        .chartXSelection(value: $selectedDate)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(SD.border.opacity(0.5))
                AxisValueLabel().font(.appFootnote).foregroundStyle(SD.secondaryText)
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine().foregroundStyle(SD.border)
                if !hideBalances {
                    AxisValueLabel().font(.appFootnote).foregroundStyle(SD.secondaryText)
                }
            }
        }
        .frame(height: 190)
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Value chart"))
        .accessibilityValue(Text(chartAccessibilitySummary))
    }

    /// A line is unreadable to VoiceOver; describe its span and its ends.
    private var chartAccessibilitySummary: String {
        guard let first = livePlotPoints.first, let last = livePlotPoints.last else {
            return String(localized: "No data")
        }
        let from = money(first.value, symbol: currencySymbol, decimals: storage.amountDecimals)
        let to = money(last.value, symbol: currencySymbol, decimals: storage.amountDecimals)
        return String(localized: "From \(from) on \(first.date.formatted(date: .abbreviated, time: .omitted)) to \(to) on \(last.date.formatted(date: .abbreviated, time: .omitted)).")
    }

    private func money(_ value: Double, symbol: String, decimals: Int) -> String {
        BalancePrivacy.masked(StorageService.formatAmount(value, symbol: symbol, decimals: decimals), hidden: hideBalances)
    }

    private var rangePicker: some View {
        Picker("Range", selection: $range) {
            ForEach(ChartRange.allCases) { r in Text(r.rawValue).tag(r) }
        }
        .pickerStyle(.segmented)
    }

    /// Loads the history series the current range needs, for every held symbol.
    ///
    /// This used to `await` one symbol at a time: a 20-position portfolio meant
    /// 20 serial round-trips before the chart could draw anything. The fetches
    /// are independent, so they go out together.
    private func loadHistory() async {
        let symbols = Array(Set(allHoldings.map(\.symbol)))
        let range = self.range
        let useDaily = allFitsDailyHistory
        let extended = storage.showExtendedHours
        let allHours = storage.allHoursActive
        await withTaskGroup(of: Void.self) { group in
            group.addTask { @MainActor in await stocks.ensureFXHistory(for: symbols) }
            for s in symbols {
                group.addTask { @MainActor in
                    switch range {
                    case .day where extended: await stocks.ensureIntradayExtended(for: s, allHours: allHours)
                    case .day: await stocks.ensureIntraday(for: s)
                    case .week: await stocks.ensureIntradayWeek(for: s)
                    // Fetch whichever series "All" will actually draw (see computeSeries).
                    case .all where useDaily: await stocks.ensurePriceHistory(for: s)
                    case .all: await stocks.ensurePriceHistoryMax(for: s)
                    default: await stocks.ensurePriceHistory(for: s)
                    }
                }
            }
        }
    }
}
