import SwiftUI
import UIKit

/// Primary pill button label (adaptive black/white).
struct PremiumButtonLabel: View {
    let title: LocalizedStringKey
    var body: some View {
        Text(title)
            .font(.inter(16, weight: .semibold))
            .foregroundStyle(Color(uiColor: .systemBackground))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(Color(uiColor: .label), in: Capsule())
    }
}
