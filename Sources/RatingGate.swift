import SwiftUI

/// Drop-in "rating gate" shared across all apps.
///
/// After a genuine moment of success we ask how the user feels. Happy users get
/// Apple's native star prompt (`requestReview`); unhappy users are routed to the
/// Contact/feedback flow, so criticism arrives as an actionable email rather than
/// a public 1-star review. Shown at most once per app version.
@MainActor
final class RatingGate: ObservableObject {
    static let shared = RatingGate()

    /// Positive events required before the prompt may appear, so a brand-new
    /// user who just tried the app once isn't asked immediately.
    private let threshold = 2

    @AppStorage("ratingGate.positiveEventCount") private var eventCount = 0
    @AppStorage("ratingGate.lastPromptedVersion") private var lastPromptedVersion = ""

    /// Observed by the root `.ratingGate` modifier to present the prompt.
    @Published var isPresented = false

    private var currentVersion: String {
        Bundle.main.shortVersion
    }

    private init() {}

    func registerPositiveEvent() {
        guard lastPromptedVersion != currentVersion else { return }
        eventCount += 1
        guard eventCount >= threshold else { return }
        isPresented = true
    }

    func markAsked() {
        lastPromptedVersion = currentVersion
        eventCount = 0
        isPresented = false
    }
}
