import SwiftUI
import StockDockCore

enum AppTab: Int { case news, watchlist, portfolios, settings }

struct RootView: View {
    @EnvironmentObject private var storage: StorageService
    /// Reopen on the tab the user last used.
    @AppStorage("selectedTab") private var selectedTab = AppTab.watchlist.rawValue

    /// Guards against a selection that no longer matches any tab: with News
    /// hidden, a stored `selectedTab == news` leaves `TabView` with nothing to
    /// show — a blank screen with no way back. Falls back to the watchlist.
    private var tabSelection: Binding<Int> {
        Binding(
            get: {
                (selectedTab == AppTab.news.rawValue && !storage.showNewsTab)
                    ? AppTab.watchlist.rawValue
                    : selectedTab
            },
            set: { selectedTab = $0 }
        )
    }

    var body: some View {
        TabView(selection: tabSelection) {
            if storage.showNewsTab {
                NewsView()
                    .tabItem { Label("News", systemImage: "newspaper") }
                    .tag(AppTab.news.rawValue)
            }
            WatchlistView()
                .tabItem { Label("Watchlist", systemImage: "list.star") }
                .tag(AppTab.watchlist.rawValue)
            PortfoliosView()
                .tabItem { Label("Portfolios", systemImage: "chart.pie") }
                .tag(AppTab.portfolios.rawValue)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(AppTab.settings.rawValue)
        }
        .tint(SD.accent)
        .preferredColorScheme(storage.appearanceMode.colorScheme)
        .ratingGate(appName: "StockDock") {
            SupportMailer.open(appDisplayName: "StockDock", subject: "StockDock Feedback", isPro: false)
        }
    }
}
