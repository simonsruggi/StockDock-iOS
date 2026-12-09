import SwiftUI
import StockDockCore

/// Green/red pill showing a percent change, honoring custom gain/loss colors.
/// Thin wrapper over the design system's `SDChangePill` so call sites don't
/// need to plumb the storage colors/decimals through by hand.
struct ChangePill: View {
    let value: Double
    @EnvironmentObject private var storage: StorageService

    var body: some View {
        SDChangePill(value: value,
                     decimals: storage.percentDecimals,
                     customGainHex: storage.gainColorHex,
                     customLossHex: storage.lossColorHex)
    }
}
