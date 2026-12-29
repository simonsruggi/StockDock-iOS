import SwiftUI
import StockDockCore

/// Chart range selector, mirroring the macOS app's segmented picker.
private enum ChartRange: String, CaseIterable, Identifiable {
    case day = "24H"
    case week = "7D"
    case month = "1M"
    case year = "1Y"
    case all = "All"

    var id: String { rawValue }
}

struct StockDetailView: View {
    let symbol: String
    @EnvironmentObject private var storage: StorageService
    @EnvironmentObject private var stocks: StockService
    @ObservedObject private var allHoursService = HyperliquidService.shared

    @State private var range: ChartRange = .day
    @State private var showingAlerts = false

    private var quote: StockQuote? { stocks.quotes[symbol] }

    private var display: PriceDisplay {
        PriceDisplay(symbol: symbol, quote: quote, storage: storage, stocks: stocks)
    }

    /// Daily series (`priceHistory`), sliced by the number of trailing days.
    private func dailySlice(days: Int) -> [PricePoint] {
        let all = stocks.priceHistory[symbol] ?? []
        guard let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: Date()) else { return all }
        return all.filter { $0.date >= cutoff }
    }

    private var history: [PricePoint] {
        switch range {
        case .day: return stocks.intradayHistory[symbol] ?? []
        // Hourly closes: the daily series would draw 7D as ~5 points.
        case .week: return stocks.intradayWeek[symbol] ?? dailySlice(days: 7)
        case .month: return dailySlice(days: 30)
        case .year: return dailySlice(days: 365)
        case .all: return stocks.priceHistoryMax[symbol] ?? []
        }
    }

    private var periodChange: Double {
        guard let first = history.first?.close, let last = history.last?.close, first != 0 else {
            return quote?.changePercent ?? 0
        }
        return (last - first) / first * 100
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                headerCard
                chartCard
                statsCard
                RelatedNewsCard(symbol: symbol)
            }
            .padding(16)
        }
        .background(SD.background.ignoresSafeArea())
        .navigationTitle(symbol)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingAlerts = true
                } label: {
                    Image(systemName: "bell")
                }
            }
        }
        .sheet(isPresented: $showingAlerts) {
            AlertsView(symbol: symbol)
        }
        .task(id: symbol) { await stocks.ensurePriceHistory(for: symbol) }
        .task(id: quote?.name) {
            if storage.showNewsTab { await stocks.ensureNews(for: symbol, name: quote?.name) }
        }
        .task(id: range) { await loadRangeIfNeeded(range) }
    }

    private func loadRangeIfNeeded(_ range: ChartRange) async {
        switch range {
        case .day: await stocks.ensureIntraday(for: symbol)
        case .week: await stocks.ensureIntradayWeek(for: symbol)
        case .month, .year: await stocks.ensurePriceHistory(for: symbol)
        case .all: await stocks.ensurePriceHistoryMax(for: symbol)
        }
    }

    // MARK: - Header

    @ViewBuilder
    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(symbol).font(.appTitle).foregroundStyle(SD.primaryText)
                    if let name = quote?.name, !name.isEmpty {
                        Text(name).font(.appCaption).foregroundStyle(SD.secondaryText)
                    }
                }
                Spacer()
                if let q = quote, allHoursService.quote(for: q) != nil {
                    AllHoursBadge(size: 11)
                } else if let state = quote?.marketStateLabel(), !state.isEmpty {
                    Text(state)
                        .font(.appFootnote)
                        .foregroundStyle(SD.secondaryText)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(SD.fill, in: Capsule())
                }
            }

            if let q = quote {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(display.price(allHoursService.livePrice(for: q, extendedHours: storage.showExtendedHours)))
                        .font(.appNumber(32, weight: .bold))
                        .foregroundStyle(allHoursService.quote(for: q) != nil ? SD.allHours : SD.primaryText)
                    ChangePill(value: q.changePercent)
                }
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .premiumCard()
    }

    // MARK: - Chart

    @ViewBuilder
    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Price history").sectionLabelStyle()
                Spacer()
                if range != .day, let q = quote, !history.isEmpty {
                    PeriodChangeLabel(points: history,
                                      livePrice: allHoursService.livePrice(for: q, extendedHours: storage.showExtendedHours),
                                      display: display)
                }
            }

            rangePicker

            if history.isEmpty {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .frame(height: 220)
            } else {
                PriceChartView(rawPoints: history,
                               color: lineColor,
                               decimals: display.decimals(for: history.last?.close ?? 0),
                               isIntraday: range == .day || range == .week,
                               rate: display.rate)
                .id(range)
            }
        }
        .premiumCard()
    }

    @ViewBuilder
    private var rangePicker: some View {
        Picker("Range", selection: $range) {
            ForEach(ChartRange.allCases) { r in
                Text(r.rawValue).tag(r)
            }
        }
        .pickerStyle(.segmented)
    }

    private var lineColor: Color { periodChange >= 0 ? SD.gain : SD.loss }

    // MARK: - Stats

    @ViewBuilder
    private var statsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Details").sectionLabelStyle().padding(.bottom, 10)

            if let q = quote {
                if let low = q.dayLow, let high = q.dayHigh {
                    statRow("Day range", display.range(low, high))
                }
                if let low = q.fiftyTwoWeekLow, let high = q.fiftyTwoWeekHigh {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("52W range").font(.appBody).foregroundStyle(SD.secondaryText)
                            Spacer()
                            Text(display.range(low, high))
                                .font(.appNumber(15)).foregroundStyle(SD.primaryText)
                        }
                        LabeledRangeBar(low: low, high: high, current: q.price, display: display)
                    }
                    .padding(.vertical, 8)
                    Divider().overlay(SD.border)
                }
                statRow("Currency", q.currency, isLast: q.marketState.isEmpty)
                if !q.marketState.isEmpty {
                    statRow("Exchange state", q.marketState.capitalized, isLast: true)
                }
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .premiumCard()
    }

    @ViewBuilder
    private func statRow(_ label: LocalizedStringKey, _ value: String, isLast: Bool = false) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(label).font(.appBody).foregroundStyle(SD.secondaryText)
                Spacer()
                Text(value).font(.appNumber(15)).foregroundStyle(SD.primaryText)
            }
            .padding(.vertical, 8)
            if !isLast {
                Divider().overlay(SD.border)
            }
        }
    }
}
