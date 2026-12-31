import Foundation
import StockDockCore

/// The numbers of the portfolio card, worked out once per redraw. Each of them walks every
/// holding or the whole curve, and the header and the chart need the same ones several times:
/// read one by one, a finger sliding on the chart recomputed the portfolio a dozen times per step.
struct PortfolioFigures {
    /// Value of the shares alone: P&L and the curve are measured on this.
    let holdingsValue: Double
    let totalCost: Double
    let cash: Double
    /// The cash counted in the total: 0 when the setting leaves it out.
    let cashInTotal: Double
    let hero: PortfolioHeroChange.Result
    /// Readout under the finger while scrubbing; nil when not scrubbing.
    let scrub: ChartScrub.Readout?

    var totalPnl: Double { holdingsValue - totalCost }

    // The hero row: the live totals normally, the scrubbed instant while a
    // finger is down on the chart.
    var headerValue: Double { (scrub?.value ?? holdingsValue) + cashInTotal }
    var headerChange: Double { scrub?.change ?? hero.value }
    var headerPercent: Double { scrub?.percent ?? hero.percent }
}
