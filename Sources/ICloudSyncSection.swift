import SwiftUI
import StockDockCore

/// Settings → iCloud. Off by default; turning it on first looks at what is
/// already in iCloud so nothing is overwritten without asking.
struct ICloudSyncSection: View {
    @EnvironmentObject private var storage: StorageService
    @State private var working = false
    @State private var pendingProbe: CloudSyncProbe?
    @State private var errorMessage: String?

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { storage.cloudSyncOn }, set: toggle)) {
                HStack {
                    Text("Sync with iCloud")
                    if working { Spacer(); ProgressView() }
                }
            }
            .disabled(working)
        } header: {
            Text("iCloud").sectionLabelStyle()
        } footer: {
            Text(storage.cloudSyncOn
                 ? "Watchlist, portfolios and settings stay in sync with StockDock on your Mac through your iCloud."
                 : "Your data stays on this iPhone. Turn this on to keep it in sync with StockDock on your Mac.")
                .font(.appFootnote)
                .foregroundStyle(SD.secondaryText)
        }
        .listRowBackground(SD.card)
        .confirmationDialog("iCloud already has StockDock data",
                            isPresented: Binding(get: { pendingProbe != nil }, set: { if !$0 { pendingProbe = nil } }),
                            titleVisibility: .visible) {
            Button("Use the data in iCloud") { enable(.useCloud) }
            Button("Use the data on this iPhone", role: .destructive) { enable(.useThisDevice) }
            Button("Cancel", role: .cancel) { pendingProbe = nil }
        } message: {
            Text("Choose which copy to keep. The other one is replaced.")
        }
        .alert("iCloud", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func toggle(_ on: Bool) {
        guard on else { storage.disableCloudSync(); return }
        working = true
        Task {
            let probe = await storage.probeCloudSync()
            switch probe {
            case .accountUnavailable:
                working = false
                errorMessage = String(localized: "Sign in to iCloud in the iPhone Settings, then try again.")
            case .bothHaveData:
                working = false
                pendingProbe = probe
            case .cloudEmpty, .deviceEmpty:
                await run(probe, nil)
            }
        }
    }

    private func enable(_ start: CloudSyncStart) {
        guard let probe = pendingProbe else { return }
        pendingProbe = nil
        working = true
        Task { await run(probe, start) }
    }

    private func run(_ probe: CloudSyncProbe, _ start: CloudSyncStart?) async {
        do {
            try await storage.enableCloudSync(probe, start: start)
        } catch {
            errorMessage = error.localizedDescription
        }
        working = false
    }
}
