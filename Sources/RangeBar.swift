import SwiftUI

/// Thin horizontal bar showing where the current price sits within a low…high
/// range (day or 52-week). `position` is 0 (low) … 1 (high). Mirrors the macOS
/// component, styled with the brand palette.
struct RangeBar: View {
    let position: Double
    var tint: Color = SD.accent

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(SD.secondaryText.opacity(0.22))
                    .frame(height: 3)
                Circle()
                    .fill(tint)
                    .frame(width: 7, height: 7)
                    .offset(x: CGFloat(min(max(position, 0), 1)) * (geo.size.width - 7))
            }
            .frame(maxHeight: .infinity, alignment: .center)
        }
        .frame(height: 7)
    }
}
