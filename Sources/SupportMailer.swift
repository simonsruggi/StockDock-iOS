import SwiftUI
import UIKit

// ============================================================================
// Rating gate — shared pattern (SupportMailer + RatingGate + modifier).
// StockDock is free/open source (no RevenueCat, no Pro), so SupportMailer is
// always called with isPro: false.
// ============================================================================

/// Centralized diagnostic email so the Settings "Contact" row and the rating
/// gate's "Not really" path open the exact same pre-filled feedback message.
enum SupportMailer {
    @MainActor
    static func open(appDisplayName: String, subject: String, isPro: Bool) {
        let device = UIDevice.current
        let version = Bundle.main.shortVersion
        let build = Bundle.main.buildNumber

        let body = """


        ---
        App: \(appDisplayName)
        Version: \(version) (\(build))
        Device: \(device.model)
        iOS: \(device.systemVersion)
        Pro: \(isPro ? String(localized: "Yes") : String(localized: "No"))
        """.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""

        let subj = subject.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""

        if let url = URL(string: "mailto:simone.ruggiero97@gmail.com?subject=\(subj)&body=\(body)") {
            UIApplication.shared.open(url)
        }
    }
}
