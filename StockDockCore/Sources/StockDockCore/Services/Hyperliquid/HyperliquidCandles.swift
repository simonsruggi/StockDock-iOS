import Foundation

/// 5-minute closes of a trade.xyz perpetual, for the hours Yahoo has no bars
/// (overnight 20:00–04:00 New York, weekends, holidays). Public API, no key.
public enum HyperliquidCandles {
    private static let infoURL = URL(string: "https://api.hyperliquid.xyz/info")!

    private struct Candle: Decodable {
        let t: Double
        let c: String
    }

    /// Closes between `start` and `end`, or [] when the coin isn't listed or the
    /// request fails.
    public static func closes(coin: String, from start: Date, to end: Date = Date(),
                              session: URLSession = .shared) async -> [PricePoint] {
        var request = URLRequest(url: infoURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let req: [String: Any] = [
            "coin": coin, "interval": "5m",
            "startTime": Int(start.timeIntervalSince1970 * 1000),
            "endTime": Int(end.timeIntervalSince1970 * 1000),
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["type": "candleSnapshot", "req": req])
        guard let (data, _) = try? await session.data(for: request),
              let candles = try? JSONDecoder().decode([Candle].self, from: data) else { return [] }
        return candles.compactMap { candle in
            // `t` is the candle's open: its close belongs to the end of the bar,
            // like Yahoo's 5-minute timestamps.
            Double(candle.c).map { PricePoint(date: Date(timeIntervalSince1970: candle.t / 1000 + 300), close: $0) }
        }
    }
}

extension PriceHistory {
    /// `base` with the points of `fill` that fall where it has no bars: inside a
    /// gap longer than `gap`, or after its last bar (by more than `tail`).
    /// Fill points far from the price next to them are dropped (a coin sharing
    /// the ticker but tracking something else).
    public static func fillingGaps(_ base: [PricePoint], with fill: [PricePoint],
                                   gap: TimeInterval = 3600, tail: TimeInterval = 600) -> [PricePoint] {
        guard let last = base.last else { return base }
        var windows: [(from: Date, to: Date, reference: Double)] = []
        for (a, b) in zip(base, base.dropFirst()) where b.date.timeIntervalSince(a.date) > gap {
            windows.append((a.date, b.date, a.close))
        }
        windows.append((last.date.addingTimeInterval(tail), .distantFuture, last.close))
        let extra = fill.filter { p in
            windows.contains { p.date > $0.from && p.date < $0.to
                && HyperliquidSymbols.isPlausible(p.close, reference: $0.reference) }
        }
        guard !extra.isEmpty else { return base }
        return (base + extra).sorted { $0.date < $1.date }
    }
}
