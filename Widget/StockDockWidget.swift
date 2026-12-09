import WidgetKit
import SwiftUI

@main
struct StockDockWidgetBundle: WidgetBundle {
    var body: some Widget {
        PortfolioWidget()
        WatchlistWidget()
    }
}

// MARK: - Timeline

struct WatchlistEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct WatchlistProvider: TimelineProvider {
    func placeholder(in context: Context) -> WatchlistEntry {
        WatchlistEntry(date: .now, snapshot: .preview)
    }

    func getSnapshot(in context: Context, completion: @escaping (WatchlistEntry) -> Void) {
        completion(WatchlistEntry(date: .now, snapshot: WidgetSnapshot.load() ?? .preview))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchlistEntry>) -> Void) {
        let entry = WatchlistEntry(date: .now, snapshot: WidgetSnapshot.load())
        // Data refreshes when the app runs; ask WidgetKit to re-read periodically
        // so the "as of" freshness stays honest.
        completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(30 * 60))))
    }
}

extension WidgetSnapshot {
    static let preview = WidgetSnapshot(entries: [
        .init(symbol: "AAPL", name: "Apple Inc.", price: 333.66, changePercent: 0.4, decimals: 2),
        .init(symbol: "BTC-USD", name: "Bitcoin", price: 65025, changePercent: 1.2, decimals: 0),
        .init(symbol: "^GSPC", name: "S&P 500", price: 7457.69, changePercent: -0.6, decimals: 2),
        .init(symbol: "ENI.MI", name: "Eni S.p.A.", price: 21.64, changePercent: 2.5, decimals: 2),
    ], updatedAt: .now)
}

// MARK: - Views (brand navy, Inter, green/red pills)

private enum WSD {
    static let navy = Color(red: 0.086, green: 0.086, blue: 0.161)
    static let gain = Color(red: 0.18, green: 0.85, blue: 0.55)
    static let loss = Color(red: 0.98, green: 0.36, blue: 0.42)
    static let secondary = Color(red: 0.6, green: 0.62, blue: 0.72)
}

struct WatchlistWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "StockDockWatchlist", provider: WatchlistProvider()) { entry in
            WatchlistWidgetView(entry: entry)
                .containerBackground(for: .widget) { WSD.navy }
        }
        .configurationDisplayName("Watchlist")
        .description("Your top symbols at a glance.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct WatchlistWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WatchlistEntry

    private var rows: [WidgetSnapshot.Entry] {
        let all = entry.snapshot?.entries ?? []
        return Array(all.prefix(family == .systemSmall ? 1 : 4))
    }

    var body: some View {
        if rows.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .font(.system(size: 22))
                    .foregroundStyle(WSD.secondary)
                Text("Open StockDock to load quotes")
                    .font(.custom("Inter Variable", size: 11))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(WSD.secondary)
            }
        } else if family == .systemSmall, let top = rows.first {
            smallView(top)
        } else {
            mediumView
        }
    }

    private func smallView(_ e: WidgetSnapshot.Entry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(e.symbol)
                .font(.custom("Inter Variable", size: 15).weight(.bold))
                .foregroundStyle(.white)
            Text(e.name)
                .font(.custom("Inter Variable", size: 10))
                .foregroundStyle(WSD.secondary)
                .lineLimit(1)
            Spacer(minLength: 2)
            Text(price(e))
                .font(.custom("Inter Variable", size: 22).weight(.semibold).monospacedDigit())
                .foregroundStyle(.white)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            changePill(e.changePercent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var mediumView: some View {
        VStack(spacing: 7) {
            ForEach(rows) { e in
                HStack(spacing: 8) {
                    Text(e.symbol)
                        .font(.custom("Inter Variable", size: 13).weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(price(e))
                        .font(.custom("Inter Variable", size: 13).weight(.medium).monospacedDigit())
                        .foregroundStyle(.white)
                    changePill(e.changePercent)
                        .frame(width: 64, alignment: .trailing)
                }
            }
            staleness
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The snapshot only moves when the app runs (foreground or a background
    /// refresh), so it can legitimately be hours old. Showing the prices
    /// unqualified made a Friday close look like a live Sunday quote.
    @ViewBuilder
    private var staleness: some View {
        if let snapshot = entry.snapshot, snapshot.isStale {
            HStack(spacing: 3) {
                Image(systemName: "clock")
                Text(snapshot.freshnessLabel)
            }
            .font(.custom("Inter Variable", size: 9))
            .foregroundStyle(WSD.secondary)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    /// Locale-aware: `String(format:)` always emits a dot and no grouping, so an
    /// Italian user saw `65025.00` where the app itself showed `65.025,00`.
    private func price(_ e: WidgetSnapshot.Entry) -> String {
        Self.number(e.price, decimals: e.decimals)
    }

    static func number(_ value: Double, decimals: Int) -> String {
        let formatter = NumberFormatter()
        formatter.locale = .autoupdatingCurrent
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.minimumFractionDigits = decimals
        formatter.maximumFractionDigits = decimals
        return formatter.string(from: NSNumber(value: value))
            ?? String(format: "%.\(decimals)f", value)
    }

    private func changePill(_ value: Double) -> some View {
        let color = value >= 0 ? WSD.gain : WSD.loss
        let sign = value >= 0 ? "+" : "-"
        return Text("\(sign)\(Self.number(abs(value), decimals: 1))%")
            .font(.custom("Inter Variable", size: 11).weight(.semibold).monospacedDigit())
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }
}

// MARK: - Portfolio total widget (square)

struct PortfolioEntry: TimelineEntry {
    let date: Date
    /// The whole snapshot, not just the summary — the view needs `updatedAt`
    /// to say how old the figures are.
    let snapshot: WidgetSnapshot?
    var summary: WidgetSnapshot.PortfolioSummary? { snapshot?.portfolio }
}

struct PortfolioProvider: TimelineProvider {
    func placeholder(in context: Context) -> PortfolioEntry {
        PortfolioEntry(date: .now, snapshot: .previewPortfolio)
    }

    func getSnapshot(in context: Context, completion: @escaping (PortfolioEntry) -> Void) {
        completion(PortfolioEntry(date: .now, snapshot: WidgetSnapshot.load() ?? .previewPortfolio))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PortfolioEntry>) -> Void) {
        let entry = PortfolioEntry(date: .now, snapshot: WidgetSnapshot.load())
        completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(30 * 60))))
    }
}

extension WidgetSnapshot {
    static let previewPortfolio = WidgetSnapshot(
        entries: [],
        portfolio: .init(totalValue: 48250.42, dayChangeValue: 612.18, dayChangePercent: 1.29,
                         totalPnlValue: 8250.42, totalPnlPercent: 20.63,
                         currencySymbol: "€", amountDecimals: 2),
        updatedAt: .now)
}

struct PortfolioWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "StockDockPortfolio", provider: PortfolioProvider()) { entry in
            PortfolioWidgetView(entry: entry)
                .containerBackground(for: .widget) { WSD.navy }
        }
        .configurationDisplayName("Portfolio")
        .description("Your total value and today's change.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct PortfolioWidgetView: View {
    let entry: PortfolioEntry

    var body: some View {
        if let s = entry.summary {
            VStack(alignment: .leading, spacing: 6) {
                Text("Portfolio")
                    .font(.custom("Inter Variable", size: 11).weight(.semibold))
                    .foregroundStyle(WSD.secondary)
                Text(s.hidesBalances == true ? "••••••" : formatAmount(s.totalValue, symbol: s.currencySymbol, decimals: s.amountDecimals))
                    .font(.custom("Inter Variable", size: 24).weight(.bold).monospacedDigit())
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                Spacer(minLength: 2)
                percentRow(label: "24h", percent: s.dayChangePercent)
                percentRow(label: "Total", percent: s.totalPnlPercent)
                if let snapshot = entry.snapshot, snapshot.isStale {
                    HStack(spacing: 3) {
                        Image(systemName: "clock")
                        Text(snapshot.freshnessLabel)
                    }
                    .font(.custom("Inter Variable", size: 9))
                    .foregroundStyle(WSD.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else {
            VStack(spacing: 6) {
                Image(systemName: "briefcase")
                    .font(.system(size: 22))
                    .foregroundStyle(WSD.secondary)
                Text("Open StockDock to load your portfolio")
                    .font(.custom("Inter Variable", size: 11))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(WSD.secondary)
            }
        }
    }

    private func percentRow(label: LocalizedStringKey, percent: Double) -> some View {
        let color = percent >= 0 ? WSD.gain : WSD.loss
        let sign = percent >= 0 ? "+" : "-"
        let pct = "\(sign)\(WatchlistWidgetView.number(abs(percent), decimals: 2))%"
        return HStack(spacing: 6) {
            Text(label)
                .font(.custom("Inter Variable", size: 12).weight(.medium))
                .foregroundStyle(WSD.secondary)
            Spacer(minLength: 4)
            Text(pct)
                .font(.custom("Inter Variable", size: 13).weight(.semibold).monospacedDigit())
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(color.opacity(0.18), in: Capsule())
                .foregroundStyle(color)
        }
    }

    /// Grouping used to be hardcoded to "," — wrong in every locale that groups
    /// with a dot or a space.
    private func formatAmount(_ value: Double, symbol: String, decimals: Int) -> String {
        "\(symbol)\(WatchlistWidgetView.number(value, decimals: decimals))"
    }
}
