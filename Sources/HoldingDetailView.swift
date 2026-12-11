import SwiftUI
import StockDockCore

/// Per-position detail, mirroring the macOS `HoldingDetailView`: a live price
/// chart with range picker, a stat strip (position / avg / value / P&L /
/// weight), a 52-week range with the average-purchase-price tick, and a
/// position-facts card. Reached by tapping a row in the portfolio's positions
/// list; Edit and price alerts hang off the toolbar.
struct HoldingDetailView: View {
    let portfolioID: UUID
    let holdingID: UUID
    @EnvironmentObject private var storage: StorageService
    @EnvironmentObject private var stocks: StockService
    @ObservedObject private var allHoursService = HyperliquidService.shared

    @State private var range: HoldingChartRange = .day
    /// One enum-driven sheet, not two `.sheet(isPresented:)` on the same view —
    /// the same stacking that silently broke the edit sheet in PortfoliosView.
    @State private var activeSheet: HoldingSheet?
    @Environment(\.openURL) private var openURL

    /// Live lookup so edits/price ticks reflect immediately.
    private var holding: Holding? {
        storage.portfolios.first { $0.id == portfolioID }?
            .holdings.first { $0.id == holdingID }
    }
    private var quote: StockQuote? { holding.flatMap { stocks.quotes[$0.symbol] } }

    /// Symbol of the *portfolio* currency (values, cost, P&L) — this used to
    /// hold the currency **code**, so the screen read "1234.56 EUR" while every
    /// other screen read "€1.234,56".
    private var portfolioSymbol: String {
        storage.preferredCurrencySymbol
    }

    /// Market-price presentation (honors "Stock price currency").
    private var display: PriceDisplay {
        PriceDisplay(symbol: holding?.symbol ?? "", quote: quote, storage: storage, stocks: stocks)
    }

    /// Portfolio-currency amount: "€1.234,56", locale-aware and grouped.
    private func amount(_ value: Double, signed: Bool = false) -> String {
        StorageService.formatAmount(value, symbol: portfolioSymbol,
                                    decimals: storage.amountDecimals, signed: signed)
    }

    // MARK: Derived position figures (preferred currency)

    /// Value at the current FX rate, cost at the purchase-date rate, P&L and
    /// P&L% — the shared, macOS-matching rule (see `PortfolioValuation`).
    private var valuation: HoldingValuation? {
        guard let h = holding else { return nil }
        return PortfolioMath.value(of: h, stocks: stocks, extendedHours: storage.showExtendedHours)
    }
    private var value: Double { valuation?.value ?? 0 }
    private var cost: Double { valuation.map { abs($0.cost) } ?? 0 }
    private var pnl: Double { valuation?.pnl ?? 0 }
    private var pnlPercent: Double { valuation?.pnlPercent ?? 0 }
    /// Share of the whole portfolio's market value.
    private var weight: Double {
        guard let p = storage.portfolios.first(where: { $0.id == portfolioID }) else { return 0 }
        let total = PortfolioMath.totals(of: p, stocks: stocks, extendedHours: storage.showExtendedHours).value
        return abs(total) >= 0.01 ? value / total * 100 : 0
    }

    var body: some View {
        Group {
            if let h = holding {
                ScrollView {
                    VStack(spacing: 16) {
                        headerCard(h)
                        chartCard(h)
                        statStrip(h)
                        fiftyTwoWeekCard(h)
                        factsCard(h)
                        relatedNewsCard(h)
                    }
                    .padding(16)
                }
                .background(SD.background.ignoresSafeArea())
                .navigationTitle(h.symbol)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { activeSheet = .alerts } label: { Image(systemName: "bell") }
                            .accessibilityLabel("Price alerts")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { activeSheet = .edit } label: { Image(systemName: "pencil") }
                            .accessibilityLabel("Edit position")
                    }
                }
                .sheet(item: $activeSheet) { sheet in
                    switch sheet {
                    case .alerts:
                        AlertsView(symbol: h.symbol)
                    case .edit:
                        AddHoldingView(editing: h) { updated in
                            storage.updateHolding(updated, in: portfolioID)
                        }
                    }
                }
                .task(id: h.symbol) { await stocks.ensurePriceHistory(for: h.symbol) }
                .task(id: "\(h.symbol)|\(range.rawValue)") { await loadRange(h.symbol) }
            } else {
                // Position was deleted while open.
                ContentUnavailableView("Position removed", systemImage: "trash")
                    .background(SD.background.ignoresSafeArea())
            }
        }
    }

    // MARK: - Header

    private func headerCard(_ h: Holding) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(h.symbol).font(.appTitle).foregroundStyle(SD.primaryText)
                        if h.isShort { tag("SHORT", .orange) }
                        if h.effectiveLeverage != 1 {
                            tag("\(StorageService.formatNumber(h.effectiveLeverage, decimals: h.effectiveLeverage == h.effectiveLeverage.rounded() ? 0 : 1))x", .blue)
                        }
                    }
                    if let name = quote?.name, !name.isEmpty {
                        Text(name).font(.appCaption).foregroundStyle(SD.secondaryText)
                    }
                }
                Spacer()
                if let q = quote, allHoursService.quote(for: q) != nil {
                    AllHoursBadge(size: 11)
                } else if let state = quote?.marketStateLabel(), !state.isEmpty {
                    Text(state)
                        .font(.appFootnote).foregroundStyle(SD.secondaryText)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(SD.fill, in: Capsule())
                }
            }
            if let q = quote {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(display.price(allHoursService.livePrice(for: q, extendedHours: storage.showExtendedHours)))
                        .font(.appNumber(32, weight: .bold)).foregroundStyle(allHoursService.quote(for: q) != nil ? SD.allHours : SD.primaryText)
                    ChangePill(value: q.changePercent)
                }
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .premiumCard()
    }

    private func tag(_ text: String, _ color: Color) -> some View {
        Text(text).font(.inter(10, weight: .bold))
            .padding(.horizontal, 4).padding(.vertical, 1)
            .background(color.opacity(0.2), in: Capsule())
            .foregroundStyle(color)
    }

    // MARK: - Chart

    private func chartCard(_ h: Holding) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            let hist = history(h.symbol)
            HStack {
                Text("Price history").sectionLabelStyle()
                Spacer()
                if range != .day, let q = quote, !hist.isEmpty {
                    PeriodChangeLabel(points: hist,
                                      livePrice: allHoursService.livePrice(for: q, extendedHours: storage.showExtendedHours),
                                      display: display)
                }
            }
            Picker("Range", selection: $range) {
                ForEach(HoldingChartRange.allCases) { r in Text(r.rawValue).tag(r) }
            }
            .pickerStyle(.segmented)
            if hist.isEmpty {
                HStack { Spacer(); ProgressView(); Spacer() }.frame(height: 220)
            } else {
                PriceChartView(rawPoints: hist,
                               color: periodChange(hist) >= 0 ? SD.gain : SD.loss,
                               decimals: display.decimals(for: hist.last?.close ?? 0),
                               isIntraday: range == .day || range == .week,
                               rate: display.rate)
                .id(range)
            }
        }
        .premiumCard()
    }

    // MARK: - Stat strip

    private func statStrip(_ h: Holding) -> some View {
        HStack(spacing: 10) {
            statTile("Position", Self.shares(h.quantity))
            statTile("Avg price", display.price(h.avgPrice))
            statTile("Value", amount(value))
            statTile("P&L", amount(pnl, signed: true),
                     caption: percent(pnlPercent, decimals: storage.percentDecimals),
                     tint: pnl >= 0 ? SD.gain : SD.loss)
            statTile("Weight", percent(weight, decimals: 1, signed: false))
        }
    }

    /// Share count: whole lots stay integers, fractional ones keep 4 decimals.
    private static func shares(_ quantity: Double) -> String {
        let isWhole = quantity == quantity.rounded()
        return StorageService.formatNumber(abs(quantity), decimals: isWhole ? 0 : 4)
    }

    private func percent(_ value: Double, decimals: Int, signed: Bool = true) -> String {
        let sign = signed ? (value >= 0 ? "+" : "-") : ""
        return "\(sign)\(StorageService.formatNumber(signed ? abs(value) : value, decimals: decimals))%"
    }

    private func statTile(_ label: LocalizedStringKey, _ value: String, caption: String? = nil, tint: Color = SD.primaryText) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.appFootnote).foregroundStyle(SD.secondaryText)
            Text(value).font(.appNumber(14)).foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.6)
            if let caption { Text(caption).font(.appFootnote).foregroundStyle(tint) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 10).padding(.horizontal, 10)
        .background(SD.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - 52-week range with purchase tick

    @ViewBuilder
    private func fiftyTwoWeekCard(_ h: Holding) -> some View {
        if let q = quote, let low = q.fiftyTwoWeekLow, let high = q.fiftyTwoWeekHigh, high > low {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("52-week range").sectionLabelStyle()
                    Spacer()
                    Text(display.range(low, high))
                        .font(.appNumber(13)).foregroundStyle(SD.primaryText)
                }
                GeometryReader { geo in
                    let w = geo.size.width - 7
                    let pos = min(max((q.price - low) / (high - low), 0), 1)
                    let buyPos = min(max((h.avgPrice - low) / (high - low), 0), 1)
                    ZStack(alignment: .leading) {
                        Capsule().fill(SD.secondaryText.opacity(0.22)).frame(height: 3)
                        // "You bought here" tick.
                        Rectangle().fill(SD.secondaryText)
                            .frame(width: 1.5, height: 12)
                            .offset(x: CGFloat(buyPos) * w + 3)
                        Circle().fill(SD.accent).frame(width: 7, height: 7)
                            .offset(x: CGFloat(pos) * w)
                    }
                    .frame(maxHeight: .infinity, alignment: .center)
                }
                .frame(height: 14)
                Text("Tick marks your average purchase price").font(.appFootnote).foregroundStyle(SD.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .premiumCard()
        }
    }

    // MARK: - Facts

    private func factsCard(_ h: Holding) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Position facts").sectionLabelStyle().padding(.bottom, 4)
            factRow("Purchase date", h.purchaseDate.map { Self.dateFormatter.string(from: $0) } ?? "—")
            divider
            factRow("Cost basis", amount(cost))
            if let q = quote {
                divider
                factRow("Quote currency", q.currency)
                if let lowD = q.dayLow, let highD = q.dayHigh {
                    divider
                    factRow("Day range", display.range(lowD, highD))
                }
            }
        }
        .premiumCard()
    }

    // MARK: - Related news

    private func relatedNews(_ symbol: String) -> [NewsArticle] {
        stocks.news.filter { $0.sourceSymbol == symbol || $0.relatedTickers.contains(symbol) }
    }

    @ViewBuilder
    private func relatedNewsCard(_ h: Holding) -> some View {
        let items = Array(relatedNews(h.symbol).prefix(5))
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text("Related news").sectionLabelStyle().padding(.bottom, 4)
                ForEach(items) { article in
                    Button { if let url = article.url { openURL(url) } } label: {
                        HStack(spacing: 10) {
                            Text(article.title).font(.appBody).foregroundStyle(SD.primaryText)
                                .lineLimit(2).multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            if !article.publisher.isEmpty {
                                Text(article.publisher).font(.appFootnote)
                                    .foregroundStyle(SD.secondaryText).lineLimit(1)
                            }
                            Image(systemName: "arrow.up.right").font(.caption2).foregroundStyle(SD.secondaryText)
                        }
                        .padding(.vertical, 8).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if article.id != items.last?.id { divider }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .premiumCard()
        }
    }

    private var divider: some View { Divider().overlay(SD.border) }

    private func factRow(_ label: LocalizedStringKey, _ value: String) -> some View {
        HStack {
            Text(label).font(.appBody).foregroundStyle(SD.secondaryText)
            Spacer()
            Text(value).font(.appNumber(15)).foregroundStyle(SD.primaryText)
        }
        .padding(.vertical, 8)
    }

    // MARK: - Helpers

    private func history(_ symbol: String) -> [PricePoint] {
        switch range {
        case .day: return stocks.intradayHistory[symbol] ?? []
        // Hourly closes: the daily series would draw 7D as ~5 points.
        case .week: return stocks.intradayWeek[symbol] ?? dailySlice(symbol, days: 7)
        case .month: return dailySlice(symbol, days: 30)
        case .year: return dailySlice(symbol, days: 365)
        case .all: return stocks.priceHistoryMax[symbol] ?? []
        }
    }

    private func dailySlice(_ symbol: String, days: Int) -> [PricePoint] {
        let all = stocks.priceHistory[symbol] ?? []
        guard let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: Date()) else { return all }
        return all.filter { $0.date >= cutoff }
    }

    private func periodChange(_ hist: [PricePoint]) -> Double {
        guard let first = hist.first?.close, let last = hist.last?.close, first != 0 else {
            return quote?.changePercent ?? 0
        }
        return (last - first) / first * 100
    }

    private func loadRange(_ symbol: String) async {
        switch range {
        case .day: await stocks.ensureIntraday(for: symbol)
        case .week: await stocks.ensureIntradayWeek(for: symbol)
        case .month, .year: await stocks.ensurePriceHistory(for: symbol)
        case .all: await stocks.ensurePriceHistoryMax(for: symbol)
        }
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateStyle = .medium; return f
    }()
}

/// Route pushed onto the portfolios navigation stack to open a position.
struct HoldingRoute: Hashable {
    let portfolioID: UUID
    let holdingID: UUID
}

/// The single sheet the holding detail can present.
private enum HoldingSheet: String, Identifiable {
    case alerts, edit
    var id: String { rawValue }
}

private enum HoldingChartRange: String, CaseIterable, Identifiable {
    case day = "24H", week = "7D", month = "1M", year = "1Y", all = "All"
    var id: String { rawValue }
}
