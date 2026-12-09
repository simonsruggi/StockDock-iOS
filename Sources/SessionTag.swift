import SwiftUI

/// "Pre" / "Post" / "24/7" next to a price or value that doesn't come from the
/// regular session. Nothing during regular hours.
struct SessionTag: View {
    let source: PriceSource
    var size: CGFloat = 10

    var body: some View {
        switch source {
        case .regular:
            EmptyView()
        case .allHours:
            AllHoursBadge(size: size)
        case .pre, .post:
            Text(verbatim: source == .pre ? "Pre" : "Post")
                .font(.inter(size, weight: .bold, relativeTo: .caption2))
                .foregroundStyle(SD.secondaryText)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(SD.fill, in: RoundedRectangle(cornerRadius: 4))
        }
    }
}
