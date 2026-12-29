import Foundation

extension StorageService {
    // MARK: - Export / Import

    struct PortfolioExport: Codable {
        var version: Int = 1
        var exportDate: Date
        var portfolios: [Portfolio]
    }

    public func exportPortfolios(_ portfoliosToExport: [Portfolio]) -> Data? {
        let export = PortfolioExport(exportDate: Date(), portfolios: portfoliosToExport)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(export)
    }

    public func importPortfolios(from data: Data) -> [Portfolio]? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let export = try? decoder.decode(PortfolioExport.self, from: data) else { return nil }
        return export.portfolios
    }

    // MARK: Full backup

    /// Everything the app persists — watchlist, portfolios, settings, alerts,
    /// notification rules and snapshot history — as one JSON document.
    ///
    /// `exportPortfolios` only ever carried `portfolios`, so a user moving to a
    /// new iPhone silently lost their watchlist, their alerts and every
    /// preference. With no iCloud sync in this build, this file *is* the
    /// migration path, so it has to carry the whole document.
    public func exportBackup() -> Data? {
        snapshotData(pretty: true)
    }

    /// True when `data` is a full backup rather than a portfolios-only export.
    /// A full backup always carries `watchlist`; the portfolio export never does.
    public static func isBackup(_ data: Data) -> Bool {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return object["watchlist"] != nil
    }

    /// Replaces the entire local document with a previously exported backup.
    /// Destructive by design (it's a restore, not a merge) — callers confirm
    /// first. Returns false and changes nothing if the payload doesn't decode.
    @discardableResult
    public func importBackup(from data: Data) -> Bool {
        isLoading = true
        let applied = applyData(data)
        isLoading = false
        guard applied else { return false }
        // The restored order also wins over the one on the other devices.
        arrangeWatchlist()
        saveNow()
        return true
    }

    public func mergeImportedPortfolios(_ imported: [Portfolio]) {
        for var portfolio in imported {
            portfolio.id = UUID()
            for i in portfolio.holdings.indices {
                portfolio.holdings[i].id = UUID()
            }
            let baseName = portfolio.name
            var name = baseName
            var counter = 2
            while portfolios.contains(where: { $0.name == name }) {
                name = "\(baseName) (\(counter))"
                counter += 1
            }
            portfolio.name = name
            portfolios.append(portfolio)
        }
    }
}
