import Foundation

/// A daily closing price for the detail chart.
public struct PricePoint: Identifiable, Equatable {
    public let date: Date
    public let close: Double
    public var id: Date { date }

    public init(date: Date, close: Double) {
        self.date = date
        self.close = close
    }
}

/// Y-axis domain for the price/value charts.
///
/// Charts derives the domain from the marks, and an `AreaMark` anchors its
/// baseline at zero — so an unconstrained chart of a 200-dollar stock is drawn
/// over 0…205 and every real move flattens into a straight line. Every chart
/// therefore sets its Y scale from this helper.
public enum ChartDomain {
    /// A range hugging `values`, padded by `fraction` of the span on each side.
    /// Flat series (zero span) get a symmetric band around the value so the
    /// scale stays non-degenerate. Returns nil for an empty series.
    public static func padded(_ values: [Double], fraction: Double = 0.12) -> ClosedRange<Double>? {
        guard let min = values.min(), let max = values.max() else { return nil }
        let span = max - min
        guard span > 0 else {
            // Flat line: fall back to a band relative to the level itself, or a
            // fixed one at zero where a relative band would also be degenerate.
            let pad = Swift.max(abs(min) * fraction, 0.5)
            return (min - pad)...(max + pad)
        }
        let pad = span * fraction
        return (min - pad)...(max + pad)
    }
}

/// Maps a scrub position to the sampled point under the finger.
///
/// `chartXSelection` reports the raw X value the finger is over, which almost
/// never coincides with a sample: the tooltip has to snap to the closest one,
/// and stay pinned to an end when the drag runs past the series.
public enum ChartScrub {
    public static func nearest(_ points: [ValuePoint], to date: Date) -> ValuePoint? {
        points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
    }

    /// What the header shows while the finger is down: the portfolio value at
    /// that instant, and how far it had moved since the start of the drawn range.
    public struct Readout: Equatable {
        public let date: Date
        public let value: Double
        public let change: Double
        public let percent: Double
        public init(date: Date, value: Double, change: Double, percent: Double) {
            self.date = date; self.value = value; self.change = change; self.percent = percent
        }
    }

    public static func readout(_ points: [ValuePoint], at date: Date) -> Readout? {
        guard let hit = nearest(points, to: date), let start = points.first?.value else { return nil }
        let change = hit.value - start
        // A range opening at (near) zero would divide into a meaningless percent.
        let percent = abs(start) >= 0.01 ? change / abs(start) * 100 : 0
        return Readout(date: hit.date, value: hit.value, change: change, percent: percent)
    }
}

/// Pure transforms over Yahoo v8 chart arrays.
public enum PriceHistory {
    /// Pairs the v8 chart `timestamp` array with the `close` array into
    /// chronological price points, skipping nil holes (holidays/halts) and
    /// defensively truncating to the shortest array.
    public static func points(timestamps: [Int], closes: [Double?]) -> [PricePoint] {
        zip(timestamps, closes)
            .compactMap { ts, close in
                close.map { PricePoint(date: Date(timeIntervalSince1970: TimeInterval(ts)), close: $0) }
            }
            .sorted { $0.date < $1.date }
    }

    /// The bars belonging to the most recent trading session in `points`.
    ///
    /// Yahoo's `range=1d` returns nothing until today's session actually prints
    /// — before the open, at weekends and on holidays — which left the 24H chart
    /// empty for a good part of the week. The app asks for two days instead and
    /// keeps the last session that has data, so the range always draws the most
    /// recent one (the same thing Stocks.app shows outside market hours).
    ///
    /// Sessions are split on the time gap rather than the calendar day: a US
    /// session straddles midnight for anyone east of London, and a day boundary
    /// would cut it in half.
    public static func lastSession(_ points: [PricePoint], gap: TimeInterval = 3600) -> [PricePoint] {
        guard points.count > 1 else { return points }
        for i in stride(from: points.count - 1, to: 0, by: -1)
        where points[i].date.timeIntervalSince(points[i - 1].date) > gap {
            return Array(points[i...])
        }
        return points
    }

    /// The bars for a 24H range that includes pre/post-market: the most recent
    /// trading block (pre + regular + post, split on the overnight gap), plus the
    /// block before it while the latest one is still too short to hold a regular
    /// session — i.e. during pre-market, when it would otherwise show only a few
    /// minutes. Symbols with no gap at all (crypto) are cut to the last `maxSpan`.
    public static func recentSessions(_ points: [PricePoint], gap: TimeInterval = 3600,
                               minSpan: TimeInterval = 6 * 3600, maxSpan: TimeInterval = 24 * 3600) -> [PricePoint] {
        guard let lastDate = points.last?.date else { return points }
        let last = lastSession(points, gap: gap)
        var result = last
        if let first = last.first, lastDate.timeIntervalSince(first.date) < minSpan, last.count < points.count {
            let previous = lastSession(Array(points[..<(points.count - last.count)]), gap: gap)
            result = previous + last
        }
        if let first = result.first, lastDate.timeIntervalSince(first.date) > maxSpan, last.count == points.count {
            result = result.filter { lastDate.timeIntervalSince($0.date) <= maxSpan }
        }
        return result
    }
}
