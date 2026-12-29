#if canImport(CloudKit)
import CloudKit
#endif
import Foundation
import SwiftUI  // for Array.move(fromOffsets:toOffset:) / remove(atOffsets:) — cross-platform

@MainActor
public class StorageService: ObservableObject {
    public static let shared = StorageService()

    @Published public var watchlist: [String] = [] {
        didSet { scheduleSave() }
    }

    @Published public var portfolios: [Portfolio] = [] {
        didSet { scheduleSave() }
    }

    @Published public var preferredCurrency: String = "EUR" {
        didSet { scheduleSave() }
    }

    @Published public var stockPriceCurrency: String = "" {
        didSet { scheduleSave() }
    }

    @Published public var showExtendedHours: Bool = true {
        didSet { scheduleSave() }
    }

    /// Sub-option of extended hours: Hyperliquid prices overnight and on weekends.
    @Published public var showAllHoursPrices: Bool = false {
        didSet { scheduleSave() }
    }
    public var allHoursActive: Bool { showExtendedHours && showAllHoursPrices }

    // MARK: - Watchlist row display toggles
    @Published public var showCompanyName: Bool = true {
        didSet { scheduleSave() }
    }
    @Published public var showDayRange: Bool = true {
        didSet { scheduleSave() }
    }
    @Published public var show52WeekBar: Bool = true {
        didSet { scheduleSave() }
    }
    @Published public var showAbsoluteChange: Bool = true {
        didSet { scheduleSave() }
    }

    // MARK: - Appearance & tabs (issue #11)
    /// "system" | "light" | "dark". The 1.9.0 redesign forced light; this restores
    /// the choice. Read through `appearanceMode` for the typed value.
    @Published public var appearanceRaw: String = AppearanceMode.default.rawValue {
        didSet { scheduleSave() }
    }
    /// Show the Home/News tab. Off = the tab is hidden entirely (no fetching, no
    /// tab), for users who want just their watchlist and portfolio.
    @Published public var showNewsTab: Bool = true {
        didSet { scheduleSave() }
    }

    /// Typed appearance preference, tolerant of unknown persisted values.
    public var appearanceMode: AppearanceMode {
        get { AppearanceMode(rawValue: appearanceRaw) ?? .default }
        set { appearanceRaw = newValue.rawValue }
    }

    /// What to display in the menu bar: "pnl", "totalValue", "icon"
    @Published public var menuBarDisplay: String = "pnl" {
        didSet { scheduleSave() }
    }

    // MARK: - Menu bar colors (issue #7.1)
    /// Hex color for gains/up moves. Empty = use the system green (dynamic).
    @Published public var gainColorHex: String = "" {
        didSet { scheduleSave() }
    }
    /// Hex color for losses/down moves. Empty = use the system red (dynamic).
    @Published public var lossColorHex: String = "" {
        didSet { scheduleSave() }
    }
    /// When true, the menu bar ignores gain/loss colors and uses the system label
    /// color (always readable on any background; direction stays in the +/- and ▲▼).
    @Published public var menuBarUseSystemColor: Bool = false {
        didSet { scheduleSave() }
    }

    /// Issue #7.4 / #10: number of decimal places shown for percentages (0–4),
    /// everywhere a % appears (menu bar, watchlist, portfolios). Clamped on set.
    @Published public var percentDecimals: Int = 1 {
        didSet {
            let clamped = min(max(percentDecimals, 0), 4)
            if clamped != percentDecimals { percentDecimals = clamped; return }
            scheduleSave()
        }
    }

    /// Issue #10: decimal places for *values* — prices and currency amounts.
    /// -1 = Auto (smart per #10: forex/sub-dollar get more precision, amounts use 2);
    /// 0–4 = force that many decimals everywhere (prices AND amounts).
    @Published public var valueDecimals: Int = -1 {
        didSet {
            let clamped = min(max(valueDecimals, -1), 4)
            if clamped != valueDecimals { valueDecimals = clamped; return }
            scheduleSave()
        }
    }

    /// Price decimals honoring the manual override; Auto (-1) falls back to the
    /// smart per-symbol logic.
    public func resolvedPriceDecimals(symbol: String, price: Double) -> Int {
        valueDecimals >= 0 ? valueDecimals : StorageService.priceDecimals(symbol: symbol, price: price)
    }

    /// Decimals for currency amounts (totals, P&L, position values); Auto (-1) = 2.
    public var amountDecimals: Int { valueDecimals >= 0 ? valueDecimals : 2 }

    /// Issue #10: hide the percentage change in the menu bar (ticker/recap modes
    /// show just price / value). Off by default.
    @Published public var menuBarHidePercent: Bool = false {
        didSet { scheduleSave() }
    }

    /// Unlocks short positions (negative quantity) and per-holding leverage in
    /// the add/edit holding sheets. Off by default to keep the common long-only
    /// flow simple.
    @Published public var advancedPositions: Bool = false {
        didSet { scheduleSave() }
    }

    /// Issue #8.2: show the human-readable name (e.g. "S&P 500") instead of the
    /// raw symbol ("^GSPC") in the menu bar ticker. Off keeps the bar compact.
    @Published public var tickerShowName: Bool = false {
        didSet { scheduleSave() }
    }

    /// Issue #8.1: order of the watchlist entries cycled in the menu bar ticker.
    /// "manual" = as added, "type" = grouped by asset class, "alpha" = alphabetical.
    @Published public var watchlistSort: String = "manual" {
        didSet { scheduleSave() }
    }

    /// In-app UI language override (ISO code). Defaults to English.
    @Published public var appLanguage: String = "en" {
        didSet { scheduleSave() }
    }

    /// Supported UI languages: (ISO code, native display name).
    public static let supportedLanguages: [(code: String, name: String)] = [
        ("en", "English"),
        ("de", "Deutsch"),
        ("fr", "Français"),
        ("es", "Español"),
        ("it", "Italiano"),
        ("pt", "Português"),
    ]

    /// Maps symbol → ISIN for watchlist filtering
    @Published public var isinMap: [String: String] = [:] {
        didSet { scheduleSave() }
    }

    /// Issue #8: maps symbol → Yahoo asset class ("EQUITY", "ETF", "INDEX",
    /// "FUTURE", …), uppercased. A symbol's type is stable, so it's resolved once
    /// (from search on add, or from the quote/chart feeds) and cached/persisted.
    @Published public var symbolType: [String: String] = [:] {
        didSet { scheduleSave() }
    }

    /// Records a symbol's asset class. Ignores empty values and no-ops when
    /// unchanged so it doesn't churn the save loop on every price refresh.
    public func setType(_ type: String, for symbol: String) {
        let normalized = type.uppercased()
        guard !normalized.isEmpty, symbolType[symbol] != normalized else { return }
        symbolType[symbol] = normalized
    }

    /// Asset class for a symbol, or "" if not yet known.
    public func type(for symbol: String) -> String { symbolType[symbol] ?? "" }

    /// One-shot price alerts.
    @Published public var alerts: [PriceAlert] = [] {
        didSet { scheduleSave() }
    }

    /// Recurring portfolio notifications, keyed by portfolio id (uuidString).
    @Published public var portfolioNotifications: [String: [PortfolioNotification]] = [:] {
        didSet { scheduleSave() }
    }

    /// Daily value/P&L snapshots for the Portfolio window's history chart, keyed
    /// by portfolio id (uuidString). Accumulates forward — see `PortfolioSnapshot`.
    @Published public var portfolioSnapshots: [String: [PortfolioSnapshot]] = [:] {
        didSet { scheduleSave() }
    }

    /// Discord/Slack incoming webhook for mirroring notifications.
    @Published public var discordWebhookURL: String = "" {
        didSet { scheduleSave() }
    }
    @Published public var discordEnabled: Bool = false {
        didSet { scheduleSave() }
    }

    @Published public var fontSizeLevel: Int = 9 {
        didSet {
            FontRegistration.sizeOffset = CGFloat(fontSizeLevel - 9)
            scheduleSave()
        }
    }

    @Published public var fontFamily: String = "Inter Variable" {
        didSet {
            FontRegistration.familyName = fontFamily
            scheduleSave()
        }
    }

    public func setISIN(_ isin: String, for symbol: String) {
        isinMap[symbol] = isin
    }

    public var lastSelectedTab: String = "Watchlist"

    public static let supportedCurrencies = [
        "EUR", "USD", "GBP", "CHF", "JPY", "CAD", "AUD",
        "BRL", "CNY", "CZK", "DKK", "HKD", "HUF", "IDR", "ILS", "INR", "KRW", "MXN", "MYR",
        "NOK", "NZD", "PLN", "SEK", "SGD", "THB", "TRY", "TWD", "ZAR",
    ]

    /// Set by the app *before* first access to enable iCloud sync of the whole
    /// document (watchlist, portfolios, settings, history) across devices. When
    /// `nil`, storage stays purely local — the current macOS behaviour and the
    /// default under tests.
    public static var iCloudContainerIdentifier: String?

    /// Always-available local store (Application Support). Also the fallback when
    /// iCloud is signed out or unavailable.
    let localURL: URL
    /// Canonical file currently written/read: `localURL`, or the iCloud container
    /// file once resolved.
    var activeURL: URL
    var cloud: CloudDocumentStore?
    var isLoading = false
    var saveTask: Task<Void, Never>?
    /// Last bytes we wrote to disk — used to ignore iCloud echoing our own write.
    var lastSavedData: Data?
    /// When we last wrote — a remote version no newer than this is stale/echo.
    var lastSaveDate: Date?
    /// True between a local change and its debounced flush — a remote reload in
    /// this window must not clobber the not-yet-saved edit.
    var pendingLocalEdit = false

    // MARK: CloudKit (record-level sync)
    var cloudKit: CloudKitSyncService?
    var dataFileURL: URL { localURL }
    /// iCloud sync is on for this device. Kept in UserDefaults, never synced.
    @Published public internal(set) var cloudSyncOn = false
    #if canImport(CloudKit)
    /// Changes from other devices waiting for the user's yes or no.
    var pendingRemoteSaved: [String: CKRecord] = [:]
    var pendingRemoteDeleted: Set<String> = []
    /// Symbol → its place in the last arrangement made on any device (StorageService+WatchlistOrder).
    var watchlistOrder: [String: Int64] = [:]
    /// Holdings from iCloud whose portfolio hasn't arrived yet.
    var waitingHoldings: [CKRecord] = []
    /// Another device replaced the iCloud copy; waiting for the user.
    var pendingZoneReplace = false
    /// The iCloud copy against this device, read when the copy was replaced.
    var pendingReplaceSummary: CloudChangeSummary?
    #endif
    @Published public internal(set) var cloudPrompt: CloudPrompt?
    /// recordName → content hash of what CloudKit last knew, for diffing.
    var lastSyncedRecordHashes: [String: String] = [:]
    /// True while applying a remote CloudKit change, so the resulting local save
    /// doesn't re-upload the very records we just received.
    var applyingRemote = false

    private init() {
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            let fallback = FileManager.default.temporaryDirectory
            self.localURL = fallback.appendingPathComponent("StockDock_data.json")
            self.activeURL = self.localURL
            return
        }
        let dirName = "StockDock"
        let dir = appSupport.appendingPathComponent(dirName, isDirectory: true)
        let oldDir = appSupport.appendingPathComponent("StockBar", isDirectory: true)
        if FileManager.default.fileExists(atPath: oldDir.path) && !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.moveItem(at: oldDir, to: dir)
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        localURL = dir.appendingPathComponent("data.json")
        activeURL = localURL
        isLoading = true
        load()
        isLoading = false
        activateCloudIfConfigured()
    }

    /// Path of the preserved copy when the document failed to decode at launch,
    /// so the UI can tell the user their data is not lost. Nil in the normal case.
    @Published public internal(set) var corruptDocumentBackupURL: URL?

    public func resetToDefaults() {
        preferredCurrency = "EUR"
        stockPriceCurrency = ""
        showExtendedHours = true
        showAllHoursPrices = false
        showCompanyName = true
        showDayRange = true
        show52WeekBar = true
        showAbsoluteChange = true
        menuBarDisplay = "pnl"
        gainColorHex = ""
        lossColorHex = ""
        menuBarUseSystemColor = false
        percentDecimals = 1
        valueDecimals = -1
        menuBarHidePercent = false
        tickerShowName = false
        advancedPositions = false
        watchlistSort = "manual"
        appLanguage = "en"
        fontSizeLevel = 9
        fontFamily = "Inter Variable"
        appearanceRaw = AppearanceMode.default.rawValue
        showNewsTab = true
        lastSelectedTab = "Watchlist"
        // "Reset all settings" used to leave the Discord/Slack webhook behind —
        // the one setting a user most plausibly wants gone.
        discordEnabled = false
        discordWebhookURL = ""
    }
}
