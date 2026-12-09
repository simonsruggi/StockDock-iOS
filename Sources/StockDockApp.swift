import SwiftUI
import UIKit
import UserNotifications
import StockDockCore

@main
struct StockDockApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @UIApplicationDelegateAdaptor(NotificationPresenter.self) private var notificationPresenter

    init() {
        // Shared with StockDock for Mac. Sync itself stays off until the user
        // turns it on in Settings.
        StorageService.iCloudContainerIdentifier = "iCloud.com.stockdock.app"
        Self.configureAppearance()
        MilestoneThresholdRepair.runOnce()
    }

    /// Resolves the Inter Variable font at a given size/weight (via the weight
    /// trait, since it's a single variable-font family rather than per-weight
    /// PostScript names), falling back to the system font if unregistered.
    private static func interFont(size: CGFloat, weight: UIFont.Weight) -> UIFont {
        guard let base = UIFont(name: "Inter Variable", size: size) else {
            return .systemFont(ofSize: size, weight: weight)
        }
        let traits: [UIFontDescriptor.TraitKey: Any] = [.weight: weight]
        let descriptor = base.fontDescriptor.addingAttributes([.traits: traits])
        return UIFont(descriptor: descriptor, size: size)
    }

    /// Applies the Inter brand font to navigation bar titles system-wide.
    private static func configureAppearance() {
        let largeTitleFont = interFont(size: 30, weight: .bold)
        let inlineTitleFont = interFont(size: 17, weight: .semibold)

        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithOpaqueBackground()
        navAppearance.backgroundColor = SD.backgroundUIColor  // bars blend with the navy body
        navAppearance.shadowColor = .clear
        navAppearance.largeTitleTextAttributes = [.font: largeTitleFont]
        navAppearance.titleTextAttributes = [.font: inlineTitleFont]
        UINavigationBar.appearance().standardAppearance = navAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = navAppearance
        UINavigationBar.appearance().compactAppearance = navAppearance

        let tabAppearance = UITabBarAppearance()
        tabAppearance.configureWithOpaqueBackground()
        tabAppearance.backgroundColor = SD.backgroundUIColor
        UITabBar.appearance().standardAppearance = tabAppearance
        UITabBar.appearance().scrollEdgeAppearance = tabAppearance
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .modifier(CloudPromptModifier())
                .environmentObject(StorageService.shared)
                .environmentObject(StockService.shared)
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                LiveFeed.shared.start()
                Task { await StorageService.shared.fetchCloudChanges() }
            case .background:
                // iOS will kill the socket anyway; close it cleanly and flush.
                LiveFeed.shared.stop()
                StorageService.shared.saveNow()
                // Queue the next background wake-up so alerts keep being
                // evaluated while the app is closed.
                BackgroundRefresh.schedule()
            default:
                break
            }
        }
    }
}
