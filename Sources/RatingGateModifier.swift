import SwiftUI
import StoreKit

struct RatingGateModifier: ViewModifier {
    let appName: String
    let onContact: () -> Void

    @ObservedObject private var gate = RatingGate.shared
    @Environment(\.requestReview) private var requestReview

    func body(content: Content) -> some View {
        content.confirmationDialog(
            Text("Enjoying \(appName)?"),
            isPresented: $gate.isPresented,
            titleVisibility: .visible
        ) {
            Button("I love it! ⭐️") {
                gate.markAsked()
                Task {
                    try? await Task.sleep(for: .milliseconds(400))
                    requestReview()
                }
            }
            Button("Not really") {
                gate.markAsked()
                onContact()
            }
            Button("Maybe later", role: .cancel) {
                gate.isPresented = false
            }
        } message: {
            Text("Your feedback helps us make the app better.")
        }
    }
}

extension View {
    func ratingGate(appName: String, onContact: @escaping () -> Void) -> some View {
        modifier(RatingGateModifier(appName: appName, onContact: onContact))
    }
}
