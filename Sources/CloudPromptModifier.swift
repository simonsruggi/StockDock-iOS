import StockDockCore
import SwiftUI

/// Asks before changes made on another device replace what is on this iPhone.
struct CloudPromptModifier: ViewModifier {
    @EnvironmentObject var storage: StorageService

    func body(content: Content) -> some View {
        content.alert(
            "New data from iCloud",
            isPresented: Binding(get: { storage.cloudPrompt != nil }, set: { _ in }),
            presenting: storage.cloudPrompt
        ) { _ in
            Button("Yes, sync") { storage.answerCloudPrompt(accept: true) }
            Button("No, keep mine", role: .cancel) { storage.answerCloudPrompt(accept: false) }
        } message: { prompt in
            Text(message(for: prompt))
        }
    }

    private func message(for prompt: CloudPrompt) -> String {
        let question: String
        switch prompt {
        case .changes(1):
            question = String(localized: "A change made on another device has arrived. Do you want to sync it?")
        case .changes(let count):
            question = String(localized: "\(count) changes made on another device have arrived. Do you want to sync them?")
        case .replaced:
            question = String(localized: "Another device replaced the data in iCloud. Do you want to use it on this iPhone?")
        }
        let changes = storage.cloudChangeSummary().lines { Bundle.main.localizedString(forKey: $0, value: $0, table: nil) }
        let details = changes.isEmpty ? "" : "\n\n" + changes.joined(separator: "\n")
        return question + details + "\n\n" + String(localized: "If you answer No, this iPhone keeps its data and sends it to your other devices.")
    }
}
