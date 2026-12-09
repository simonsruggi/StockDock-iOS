import Foundation

/// Lightweight quote snapshot the app writes to the shared App Group after each
/// refresh, and the widget reads in its timeline provider. Keeps the widget
/// fully offline — no networking, no core dependency.
struct WidgetSnapshot: Codable {
    struct Entry: Codable, Identifiable {
        let symbol: String
        let name: String
        let price: Double
        let changePercent: Double
        let decimals: Int
        var id: String { symbol }
    }

    /// Aggregate portfolio figures for the square total-value widget. Optional so
    /// snapshots written before this field existed still decode.
    struct PortfolioSummary: Codable {
        let totalValue: Double
        let dayChangeValue: Double
        let dayChangePercent: Double
        let totalPnlValue: Double
        let totalPnlPercent: Double
        let currencySymbol: String
        let amountDecimals: Int
        /// "Hide balances" in the app; nil in snapshots written before it.
        var hidesBalances: Bool?
    }

    var entries: [Entry]
    var portfolio: PortfolioSummary?
    var updatedAt: Date

    static let appGroupID = "group.com.stockdock.app"
    private static let key = "widgetSnapshot"

    /// Beyond this age the numbers stop being "the price" and become "the price
    /// as of a while ago" — the widget says so rather than passing off a stale
    /// figure as live. Generous enough to stay quiet over a normal weekend gap.
    static let stalenessThreshold: TimeInterval = 2 * 60 * 60

    var isStale: Bool { Date().timeIntervalSince(updatedAt) > Self.stalenessThreshold }

    /// "12:41" today, "Mon 12:41" earlier this week, "3 Feb" beyond that.
    var freshnessLabel: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(updatedAt) {
            return updatedAt.formatted(.dateTime.hour().minute())
        }
        if let weekAgo = calendar.date(byAdding: .day, value: -6, to: Date()), updatedAt >= weekAgo {
            return updatedAt.formatted(.dateTime.weekday(.abbreviated).hour().minute())
        }
        return updatedAt.formatted(.dateTime.day().month(.abbreviated))
    }

    static func load() -> WidgetSnapshot? {
        guard let defaults = UserDefaults(suiteName: appGroupID),
              let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    func save() {
        guard let defaults = UserDefaults(suiteName: Self.appGroupID),
              let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
