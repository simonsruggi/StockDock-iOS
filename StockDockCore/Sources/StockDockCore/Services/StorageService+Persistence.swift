import Foundation
#if canImport(UIKit)
import UIKit
#endif

extension StorageService {
    // MARK: - iCloud sync

    /// If a container id is configured, start record-level CloudKit sync. The
    /// local `data.json` remains the offline cache/source of truth; CloudKit
    /// merges per-entity changes across the user's devices. No-op (local only)
    /// when not configured or the user isn't signed into iCloud.
    func activateCloudIfConfigured() {
        guard let containerID = Self.iCloudContainerIdentifier,
              UserDefaults.standard.bool(forKey: Self.cloudSyncDefaultsKey) else { return }
        startCloudKit(containerID: containerID)
    }

    func startCloudKit(containerID: String) {
        let dir = localURL.deletingLastPathComponent()
        let service = CloudKitSyncService(containerID: containerID, store: self, stateDirectory: dir)
        cloudKit = service
        cloudSyncOn = true
        // CKSyncEngine fetches on its own only when a push says the database
        // changed; silent pushes need no permission prompt. Deferred because this
        // can run inside `App.init()`, before `UIApplication.shared` exists, where
        // the call would be lost without an error.
        #if canImport(UIKit)
        Task { @MainActor in UIApplication.shared.registerForRemoteNotifications() }
        #endif
        service.start()
        // Push whatever we already have locally (first run / re-enable). Remote
        // changes flow back in via applyRemote and merge per record.
        loadSyncedSignatures()
        pushCloudDiff()
    }

    /// First-time merge between the local file and the iCloud file: newest wins.
    /// After this, `activeURL` points at iCloud so all future saves sync.
    private func reconcileWithCloud(_ iCloudURL: URL) {
        let fm = FileManager.default
        let cloudExists = fm.fileExists(atPath: iCloudURL.path)
        let localExists = fm.fileExists(atPath: localURL.path)

        if cloudExists {
            let cloudDate = CloudDocumentStore.modificationDate(iCloudURL) ?? .distantPast
            let localDate = localExists ? (CloudDocumentStore.modificationDate(localURL) ?? .distantPast) : .distantPast
            activeURL = iCloudURL
            if localDate > cloudDate, let data = snapshotData() {
                // Local is newer (edited before iCloud resolved) → push it up.
                CloudDocumentStore.write(data, to: iCloudURL)
                lastSavedData = data
            } else if let data = CloudDocumentStore.read(iCloudURL) {
                lastSavedData = data
                isLoading = true; applyData(data); isLoading = false
            }
        } else {
            // No iCloud copy yet → seed it from current state.
            activeURL = iCloudURL
            performSave()
        }
    }

    /// A remote device changed the document — pull it in without re-saving.
    /// Skips our own write echo and never overwrites a pending local edit.
    private func reloadFromCloud() {
        guard let url = cloud?.iCloudURL, let data = CloudDocumentStore.read(url) else { return }
        let remoteDate = CloudDocumentStore.modificationDate(url)
        guard CloudReloadPolicy.shouldApply(remote: data, remoteDate: remoteDate,
                                            lastSaved: lastSavedData, lastSaveDate: lastSaveDate,
                                            pendingLocalEdit: pendingLocalEdit) else { return }
        lastSavedData = data          // adopt the remote as our new baseline
        lastSaveDate = remoteDate ?? lastSaveDate
        isLoading = true
        applyData(data)
        isLoading = false
    }

    // MARK: - Persistence

    private struct AppData: Codable {
        var watchlist: [String]
        var portfolios: [Portfolio]
        var preferredCurrency: String?
        var stockPriceCurrency: String?
        var showExtendedHours: Bool?
        var menuBarDisplay: String?
        var isinMap: [String: String]?
        var fontSizeLevel: Int?
        var fontFamily: String?
        var alerts: [PriceAlert]?
        var showCompanyName: Bool?
        var showDayRange: Bool?
        var show52WeekBar: Bool?
        var showAbsoluteChange: Bool?
        var portfolioNotifications: [String: [PortfolioNotification]]?
        var portfolioSnapshots: [String: [PortfolioSnapshot]]?
        var discordWebhookURL: String?
        var discordEnabled: Bool?
        var gainColorHex: String?
        var lossColorHex: String?
        var menuBarUseSystemColor: Bool?
        var percentTwoDecimals: Bool?   // legacy (pre-#10) — migrated on decode
        var percentDecimals: Int?
        var valueDecimals: Int?
        var menuBarHidePercent: Bool?
        var tickerShowName: Bool?
        var watchlistSort: String?
        var symbolType: [String: String]?
        var appLanguage: String?
        var advancedPositions: Bool?
        var appearanceRaw: String?
        var showNewsTab: Bool?
        var showAllHoursPrices: Bool?
        var watchlistOrder: [String: Int64]?
    }

    func scheduleSave() {
        guard !isLoading else { return }
        pendingLocalEdit = true   // an edit is in flight until performSave flushes it
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(nanoseconds: 100_000_000)
            guard !Task.isCancelled else { return }
            self.performSave()
        }
    }

    /// Encodes the full current state to JSON (the same payload written to disk
    /// and synced via iCloud). Every field round-trips so no consumer drops data.
    func snapshotData(pretty: Bool = false) -> Data? {
        let data = AppData(watchlist: watchlist, portfolios: portfolios, preferredCurrency: preferredCurrency, stockPriceCurrency: stockPriceCurrency, showExtendedHours: showExtendedHours, menuBarDisplay: menuBarDisplay, isinMap: isinMap, fontSizeLevel: fontSizeLevel, fontFamily: fontFamily, alerts: alerts, showCompanyName: showCompanyName, showDayRange: showDayRange, show52WeekBar: show52WeekBar, showAbsoluteChange: showAbsoluteChange, portfolioNotifications: portfolioNotifications, portfolioSnapshots: portfolioSnapshots, discordWebhookURL: discordWebhookURL, discordEnabled: discordEnabled, gainColorHex: gainColorHex, lossColorHex: lossColorHex, menuBarUseSystemColor: menuBarUseSystemColor, percentTwoDecimals: nil, percentDecimals: percentDecimals, valueDecimals: valueDecimals, menuBarHidePercent: menuBarHidePercent, tickerShowName: tickerShowName, watchlistSort: watchlistSort, symbolType: symbolType, appLanguage: appLanguage, advancedPositions: advancedPositions, appearanceRaw: appearanceRaw, showNewsTab: showNewsTab, showAllHoursPrices: showAllHoursPrices, watchlistOrder: watchlistOrder.isEmpty ? nil : watchlistOrder)
        let encoder = JSONEncoder()
        // Only the shareable backup is pretty-printed; the on-disk document
        // stays compact (it's rewritten on every debounced save).
        if pretty { encoder.outputFormatting = [.prettyPrinted, .sortedKeys] }
        return try? encoder.encode(data)
    }

    func performSave() {
        completeWatchlistOrder()
        guard let encoded = snapshotData() else { return }
        // Coordinated write works for both the local file and the iCloud
        // container; on the local-only path it behaves like an atomic write.
        CloudDocumentStore.write(encoded, to: activeURL)
        lastSavedData = encoded    // remember our own bytes to ignore the echo
        lastSaveDate = CloudDocumentStore.modificationDate(activeURL) ?? Date()
        pendingLocalEdit = false   // flushed
        // Mirror the change set to CloudKit (unless we're mid-applying a remote
        // change, which would just echo it straight back).
        if !applyingRemote { pushCloudDiff() }
    }

    public func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        performSave()
    }

    func load() {
        guard FileManager.default.fileExists(atPath: activeURL.path) else { return }
        guard let data = CloudDocumentStore.read(activeURL) else { return }
        if !applyData(data) {
            // The document is on disk but unreadable. Previously this was a
            // silent `catch {}`: the app started on defaults and the very next
            // edit overwrote the file, destroying every portfolio with no
            // warning and no copy. Keep the bytes and tell the UI.
            quarantineCorruptDocument(data)
        }
    }


    /// Moves an undecodable document aside instead of letting the next save
    /// clobber it.
    private func quarantineCorruptDocument(_ data: Data) {
        let stamp = Int(Date().timeIntervalSince1970)
        let url = localURL
            .deletingLastPathComponent()
            .appendingPathComponent("data-corrupt-\(stamp).json")
        guard (try? data.write(to: url, options: .atomic)) != nil else { return }
        corruptDocumentBackupURL = url
    }

    /// Decodes a JSON payload into the published state. Wrapped in `isLoading` by
    /// callers so the resulting `didSet`s don't trigger a save loop.
    /// Returns false when the payload can't be decoded (state left untouched).
    @discardableResult
    func applyData(_ data: Data) -> Bool {
        do {
            let decoded = try JSONDecoder().decode(AppData.self, from: data)
            watchlist = decoded.watchlist
            watchlistOrder = decoded.watchlistOrder ?? [:]
            portfolios = decoded.portfolios
            preferredCurrency = decoded.preferredCurrency ?? "EUR"
            stockPriceCurrency = decoded.stockPriceCurrency ?? ""
            showExtendedHours = decoded.showExtendedHours ?? true
            showAllHoursPrices = decoded.showAllHoursPrices ?? false
            menuBarDisplay = decoded.menuBarDisplay ?? "pnl"
            isinMap = decoded.isinMap ?? [:]
            alerts = decoded.alerts ?? []
            portfolioNotifications = decoded.portfolioNotifications ?? [:]
            portfolioSnapshots = decoded.portfolioSnapshots ?? [:]
            discordWebhookURL = decoded.discordWebhookURL ?? ""
            discordEnabled = decoded.discordEnabled ?? false
            gainColorHex = decoded.gainColorHex ?? ""
            lossColorHex = decoded.lossColorHex ?? ""
            menuBarUseSystemColor = decoded.menuBarUseSystemColor ?? false
            // #10: migrate the old on/off toggle (2 vs 1) to the free decimal count.
            percentDecimals = decoded.percentDecimals ?? (decoded.percentTwoDecimals == true ? 2 : 1)
            valueDecimals = decoded.valueDecimals ?? -1
            menuBarHidePercent = decoded.menuBarHidePercent ?? false
            tickerShowName = decoded.tickerShowName ?? false
            advancedPositions = decoded.advancedPositions ?? false
            watchlistSort = decoded.watchlistSort ?? "manual"
            symbolType = decoded.symbolType ?? [:]
            appLanguage = decoded.appLanguage ?? "en"
            showCompanyName = decoded.showCompanyName ?? true
            showDayRange = decoded.showDayRange ?? true
            show52WeekBar = decoded.show52WeekBar ?? true
            showAbsoluteChange = decoded.showAbsoluteChange ?? true
            fontSizeLevel = decoded.fontSizeLevel ?? 9
            fontFamily = decoded.fontFamily ?? "Inter Variable"
            appearanceRaw = decoded.appearanceRaw ?? AppearanceMode.default.rawValue
            showNewsTab = decoded.showNewsTab ?? true
            FontRegistration.familyName = fontFamily
            FontRegistration.sizeOffset = CGFloat(fontSizeLevel - 9)
            return true
        } catch {
            return false
        }
    }
}
