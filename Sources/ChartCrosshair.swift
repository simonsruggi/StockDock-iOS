import SwiftUI
import Charts
import StockDockCore

/// The sample under the finger while scrubbing a chart. The charts own it but never read it
/// while drawing: only `ChartCrosshair` does, so sliding the finger redraws a line and a dot
/// instead of the hundreds of marks of the curve.
@MainActor @Observable
final class ChartCursor {
    private(set) var point: ValuePoint?

    /// The finger moves far more often than the sample under it changes.
    func move(to new: ValuePoint?) {
        if new != point { point = new }
    }
}

/// Line, dot and optional bubble drawn over a chart, inside its plot area.
struct ChartCrosshair<Bubble: View>: View {
    let cursor: ChartCursor
    let proxy: ChartProxy
    let color: Color
    @ViewBuilder let bubble: (ValuePoint) -> Bubble

    @State private var bubbleWidth: CGFloat = 0

    var body: some View {
        GeometryReader { geometry in
            if let point = cursor.point, let frame = proxy.plotFrame,
               let x = proxy.position(forX: point.date), let y = proxy.position(forY: point.value) {
                let plot = geometry[frame]
                let half = bubbleWidth / 2
                Path { path in
                    path.move(to: CGPoint(x: plot.minX + x, y: plot.minY))
                    path.addLine(to: CGPoint(x: plot.minX + x, y: plot.maxY))
                }
                .stroke(SD.border, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                Circle()
                    .fill(color)
                    .frame(width: 9, height: 9)
                    .position(x: plot.minX + x, y: plot.minY + y)
                bubble(point)
                    .fixedSize()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { bubbleWidth = $0 }
                    // Centred on the line, but never past the edges of the plot.
                    .offset(x: min(max(plot.minX + x - half, plot.minX), max(plot.maxX - bubbleWidth, plot.minX)), y: plot.minY)
            }
        }
        .allowsHitTesting(false)
    }
}
