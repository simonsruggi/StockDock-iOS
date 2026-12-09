import SwiftUI

/// "Hide balances": the total value (overview card and portfolio widget)
/// becomes dots, with the chart's value axis. Everything else stays visible.
enum BalancePrivacy {
    static let key = "hideBalances"
    static let mask = "••••••"

    static var isHidden: Bool { UserDefaults.standard.bool(forKey: key) }

    static func masked(_ text: String, hidden: Bool) -> String {
        hidden ? mask : text
    }
}

/// Eye toggle for `BalancePrivacy`; also refreshes the widget.
struct BalancePrivacyButton: View {
    @AppStorage(BalancePrivacy.key) private var hidden = false

    var body: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { hidden.toggle() }
            LiveFeed.publishWidgetSnapshot()
        } label: {
            Image(systemName: hidden ? "eye.slash" : "eye")
                .contentTransition(.symbolEffect(.replace))
                .frame(minWidth: 32, minHeight: 32)
                .contentShape(Rectangle())
        }
        // Inside a List row a default-style Button takes taps on the whole row.
        .buttonStyle(.borderless)
        .accessibilityLabel(Text(hidden ? "Show balances" : "Hide balances"))
    }
}
