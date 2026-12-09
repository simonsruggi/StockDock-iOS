import SwiftUI
import Charts
import StockDockCore

/// The price chart shared by the stock and holding detail screens.
///
/// Three things it does that the previous inline charts did not:
///  - **Scales Y to the data** (`ChartDomain.padded`). An `AreaMark` anchors its
///    baseline at zero, so an unconstrained chart of a 200-dollar stock spanned
///    0…205 and every real move looked flat.
///  - **Draws the real points** (`.monotone`, no `catmullRom` overshoot between
///    samples) with a visible time axis.
///  - **Zooms**: pinch to narrow the visible window, drag to pan through it,
///    double-tap to fit the whole range again. While zoomed the Y scale follows
///    the visible slice, so a zoomed-in detail actually fills the plot.
struct PriceChartView: View {
    /// Raw history in the quote's own currency.
    let rawPoints: [PricePoint]
    let color: Color
    /// Decimals for the scrub bubble and the Y labels.
    let decimals: Int
    /// Intraday ranges label the axis with times, longer ones with dates.
    let isIntraday: Bool
    /// Conversion into the user's "Stock price currency" (1 when showing the
    /// original). Applied to the *series*, not just the labels — scaling only
    /// the axis text would leave the numbers disagreeing with the marks.
    var rate: Double = 1
    var height: CGFloat = 220

    /// The series actually plotted, in display currency. A rate of exactly 1
    /// skips the copy entirely (the common "Original" case).
    private var points: [PricePoint] {
        guard rate != 1 else { return rawPoints }
        return rawPoints.map { PricePoint(date: $0.date, close: $0.close * rate) }
    }

    /// Date under the finger while scrubbing; nil when not scrubbing.
    @State private var selectedDate: Date?
    /// Committed zoom factor: 1 = whole range visible, 8 = one eighth of it.
    @State private var zoom: Double = 1
    /// Live pinch multiplier, folded into `zoom` when the gesture ends.
    @GestureState private var pinch: Double = 1
    /// Leading edge of the visible window while zoomed.
    @State private var scrollDate: Date = .distantPast

    private static let maxZoom: Double = 40

    // MARK: - Windowing

    private var fullSpan: TimeInterval {
        guard let first = points.first?.date, let last = points.last?.date else { return 0 }
        return max(last.timeIntervalSince(first), 60)
    }

    private var effectiveZoom: Double {
        min(max(zoom * pinch, 1), Self.maxZoom)
    }

    private var isZoomed: Bool { effectiveZoom > 1.01 }

    private var visibleSpan: TimeInterval { fullSpan / effectiveZoom }

    /// Points inside the visible window — drives the Y scale so a zoomed slice
    /// fills the plot instead of sitting flat inside the full-range scale.
    private var visiblePoints: [PricePoint] {
        guard isZoomed, scrollDate > .distantPast else { return points }
        let end = scrollDate.addingTimeInterval(visibleSpan)
        let start = scrollDate
        let slice = points.filter { $0.date >= start && $0.date <= end }
        return slice.count >= 2 ? slice : points
    }

    private var yDomain: ClosedRange<Double> {
        ChartDomain.padded(visiblePoints.map(\.close)) ?? 0...1
    }

    /// The point nearest the scrub position.
    private var selectedPoint: PricePoint? {
        guard let selectedDate, !points.isEmpty else { return nil }
        return points.min {
            abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate))
        }
    }

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            chart
                .frame(height: height)
            hint
        }
        .onAppear { if scrollDate == .distantPast { resetZoom() } }
        .onChange(of: rawPoints.count) { _, _ in resetZoom() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Price chart"))
        .accessibilityValue(Text(accessibilitySummary))
    }

    @ViewBuilder
    private var chart: some View {
        Chart {
            ForEach(points) { point in
                // Anchored to the bottom of the visible domain rather than to
                // zero: a zero baseline puts most of the mark below the plot, so
                // the fill spills out of the card and only the flat top of the
                // gradient ever shows.
                AreaMark(x: .value("Date", point.date),
                         yStart: .value("Base", yDomain.lowerBound),
                         yEnd: .value("Price", point.close))
                    .foregroundStyle(
                        LinearGradient(colors: [color.opacity(0.25), color.opacity(0)],
                                       startPoint: .top, endPoint: .bottom)
                    )
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Date", point.date), y: .value("Price", point.close))
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }
            if let sel = selectedPoint {
                RuleMark(x: .value("Date", sel.date))
                    .foregroundStyle(SD.border)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .annotation(position: .top, spacing: 4,
                                overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        scrubTooltip(sel)
                    }
                PointMark(x: .value("Date", sel.date), y: .value("Price", sel.close))
                    .foregroundStyle(color)
                    .symbolSize(70)
            }
        }
        .chartYScale(domain: yDomain)
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(SD.border)
                AxisValueLabel {
                    if let d = value.as(Double.self) {
                        Text(StorageService.formatNumber(d, decimals: decimals))
                            .font(.appFootnote).foregroundStyle(SD.secondaryText)
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(SD.border.opacity(0.5))
                AxisValueLabel {
                    if let d = value.as(Date.self) {
                        Text(axisLabel(d)).font(.appFootnote).foregroundStyle(SD.secondaryText)
                    }
                }
            }
        }
        .chartXSelection(value: $selectedDate)
        // Only while zoomed: a visible domain equal to the full span still puts
        // the chart in its scrollable layout, which draws past the plot bounds
        // and spills outside the card.
        .modifier(ZoomWindow(active: isZoomed, length: visibleSpan, position: $scrollDate))
        .clipped()
        .simultaneousGesture(magnification)
        .onTapGesture(count: 2) { withAnimation(.easeOut(duration: 0.2)) { resetZoom() } }
    }

    /// Applies the scrollable visible window only when zoomed in, leaving the
    /// chart in its plain (non-scrolling) layout at 1x.
    private struct ZoomWindow: ViewModifier {
        let active: Bool
        let length: TimeInterval
        @Binding var position: Date

        func body(content: Content) -> some View {
            if active {
                content
                    .chartXVisibleDomain(length: length)
                    .chartScrollableAxes(.horizontal)
                    .chartScrollPosition(x: $position)
            } else {
                content
            }
        }
    }

    /// Pinch narrows/widens the visible window; the live value is folded into
    /// `zoom` on release so successive pinches compound.
    private var magnification: some Gesture {
        MagnifyGesture()
            .updating($pinch) { value, state, _ in state = value.magnification }
            .onEnded { value in
                zoom = min(max(zoom * value.magnification, 1), Self.maxZoom)
                if zoom <= 1.01 { resetZoom() }
            }
    }

    private func resetZoom() {
        zoom = 1
        scrollDate = points.first?.date ?? .distantPast
        selectedDate = nil
    }

    @ViewBuilder
    private var hint: some View {
        HStack {
            Spacer()
            Text(isZoomed
                 ? String(localized: "\(StorageService.formatNumber(effectiveZoom, decimals: 1))× — double-tap to fit")
                 : String(localized: "Pinch to zoom · touch and hold to inspect"))
                .font(.appFootnote)
                .foregroundStyle(SD.secondaryText.opacity(0.8))
        }
    }

    /// VoiceOver can't trace a line, so it gets the shape in words: span, ends
    /// and extremes.
    private var accessibilitySummary: String {
        guard let first = points.first, let last = points.last else {
            return String(localized: "No data")
        }
        let closes = points.map(\.close)
        let low = closes.min() ?? first.close
        let high = closes.max() ?? last.close
        let change = first.close != 0 ? (last.close - first.close) / first.close * 100 : 0
        let direction = change >= 0 ? String(localized: "up") : String(localized: "down")
        let pct = StorageService.formatNumber(abs(change), decimals: 1)
        return String(localized: """
            \(points.count) points from \(first.date.formatted(date: .abbreviated, time: .omitted)) \
            to \(last.date.formatted(date: .abbreviated, time: .omitted)). \
            \(direction) \(pct)%. Low \(StorageService.formatNumber(low, decimals: decimals)), \
            high \(StorageService.formatNumber(high, decimals: decimals)).
            """)
    }

    private func axisLabel(_ date: Date) -> String {
        // Zoomed intraday windows need the time even on multi-day ranges.
        if isIntraday || (isZoomed && visibleSpan < 3 * 86400) {
            return date.formatted(.dateTime.hour().minute())
        }
        if visibleSpan < 400 * 86400 {
            return date.formatted(.dateTime.month(.abbreviated).day())
        }
        return date.formatted(.dateTime.year())
    }

    @ViewBuilder
    private func scrubTooltip(_ p: PricePoint) -> some View {
        VStack(spacing: 1) {
            Text(StorageService.formatNumber(p.close, decimals: decimals))
                .font(.appNumber(12))
                .foregroundStyle(SD.primaryText)
            Text(isIntraday
                 ? p.date.formatted(.dateTime.month().day().hour().minute())
                 : p.date.formatted(.dateTime.year().month().day()))
                .font(.appFootnote)
                .foregroundStyle(SD.secondaryText)
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(SD.card, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(SD.border, lineWidth: 1))
    }
}
