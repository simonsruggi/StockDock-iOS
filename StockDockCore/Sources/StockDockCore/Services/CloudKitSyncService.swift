#if canImport(CloudKit)
import CloudKit
import Foundation
import os

/// What the sync engine needs from the data store. StorageService implements it
/// (it owns the model and the model↔CKRecord mapping).
@available(iOS 17.0, macOS 14.0, *)
@MainActor
protocol CloudKitSyncStore: AnyObject {
    /// All record IDs the model currently wants in the cloud (for full re-sync).
    func allRecordIDs() -> [CKRecord.ID]
    /// Build a CKRecord for the given id from the current model, or nil if the
    /// entity no longer exists (→ the engine treats it as a delete).
    func record(for id: CKRecord.ID, zoneID: CKRecordZone.ID, base: CKRecord?) -> CKRecord?
    /// Apply fetched remote changes to the model + save locally.
    func applyRemote(saved: [CKRecord], deleted: [CKRecord.ID])
}

/// Record-level iCloud sync via CKSyncEngine on the user's PRIVATE database.
/// Each entity (portfolio, holding, watchlist item, settings) is its own record
/// so edits to different entities on different devices merge instead of
/// clobbering the whole document. Same-entity conflicts fall back to the server
/// version (CloudKit's change-tag mechanism).
@available(iOS 17.0, macOS 14.0, *)
@MainActor
final class CloudKitSyncService {
    static let zoneName = "StockDock"

    private let container: CKContainer
    private let database: CKDatabase
    private let zoneID: CKRecordZone.ID
    private weak var store: CloudKitSyncStore?
    private var engine: CKSyncEngine?
    private let stateURL: URL
    private let log = Logger(subsystem: "com.stockdock", category: "CloudKitSync")

    /// Cached CKRecord system fields per record id, so re-uploads carry the
    /// server change tag (avoids spurious conflicts). Persisted alongside state.
    private var systemFields: [CKRecord.ID: Data] = [:]
    private let systemFieldsURL: URL

    init(containerID: String, store: CloudKitSyncStore, stateDirectory: URL) {
        self.container = CKContainer(identifier: containerID)
        self.database = container.privateCloudDatabase
        self.zoneID = CKRecordZone.ID(zoneName: Self.zoneName, ownerName: CKCurrentUserDefaultName)
        self.store = store
        self.stateURL = stateDirectory.appendingPathComponent("cksync.state")
        self.systemFieldsURL = stateDirectory.appendingPathComponent("cksync.sysfields")
        loadSystemFields()
    }

    /// Start syncing. Safe to call once; creates the zone on first run.
    func start() {
        guard engine == nil else { return }
        let state = loadState()
        var config = CKSyncEngine.Configuration(
            database: database,
            stateSerialization: state,
            delegate: self
        )
        config.automaticallySync = true
        engine = CKSyncEngine(config)
        // Ensure our custom zone exists (idempotent; the engine will create it
        // when it sends the first change if we enqueue a zone save).
        if state == nil {
            engine?.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zoneID))])
        }
    }

    /// A local change happened — enqueue the given records for upload and the
    /// given ids for deletion.
    func enqueue(save ids: [CKRecord.ID], delete deletes: [CKRecord.ID]) {
        guard let engine else { return }
        let changes: [CKSyncEngine.PendingRecordZoneChange] =
            ids.map { .saveRecord($0) } + deletes.map { .deleteRecord($0) }
        guard !changes.isEmpty else { return }
        engine.state.add(pendingRecordZoneChanges: changes)
    }

    /// Push everything the model currently has (used on first enable / sign-in).
    func uploadAll() {
        guard let store else { return }
        enqueue(save: store.allRecordIDs(), delete: [])
    }

    // MARK: - State persistence

    private func loadState() -> CKSyncEngine.State.Serialization? {
        guard let data = try? Data(contentsOf: stateURL) else { return nil }
        return try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: data)
    }

    private func persist(_ state: CKSyncEngine.State.Serialization) {
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: stateURL, options: .atomic)
            Self.excludeFromBackup(stateURL)
        }
    }

    /// Marca il file come escluso dal backup iCloud/Finder. Il contenuto (stato
    /// CKSyncEngine + system fields dei CKRecord) è interamente rigenerabile via
    /// re-sync CloudKit, quindi non ha senso occupare spazio nel backup dell'utente.
    /// Va ri-applicato dopo OGNI write: `.atomic` scrive su un temp e fa rename,
    /// creando un nuovo inode che perde l'attributo esteso del file precedente.
    private static func excludeFromBackup(_ url: URL) {
        var url = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    private func loadSystemFields() {
        guard let data = try? Data(contentsOf: systemFieldsURL),
              let raw = try? JSONDecoder().decode([String: Data].self, from: data) else { return }
        systemFields = raw.reduce(into: [:]) { acc, kv in
            acc[CKRecord.ID(recordName: kv.key, zoneID: zoneID)] = kv.value
        }
    }

    private func persistSystemFields() {
        let raw = systemFields.reduce(into: [String: Data]()) { acc, kv in
            acc[kv.key.recordName] = kv.value
        }
        if let data = try? JSONEncoder().encode(raw) {
            try? data.write(to: systemFieldsURL, options: .atomic)
            Self.excludeFromBackup(systemFieldsURL)
        }
    }

    fileprivate func baseRecord(for id: CKRecord.ID) -> CKRecord? {
        guard let data = systemFields[id],
              let coder = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        coder.requiresSecureCoding = true
        let rec = CKRecord(coder: coder)
        coder.finishDecoding()
        return rec
    }

    fileprivate func rememberSystemFields(_ record: CKRecord) {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder)
        systemFields[record.recordID] = coder.encodedData
        persistSystemFields()
    }

    fileprivate func forgetSystemFields(_ id: CKRecord.ID) {
        systemFields[id] = nil
        persistSystemFields()
    }
}

// MARK: - CKSyncEngineDelegate

@available(iOS 17.0, macOS 14.0, *)
extension CloudKitSyncService: CKSyncEngineDelegate {

    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        switch event {
        case .stateUpdate(let e):
            persist(e.stateSerialization)

        case .accountChange(let e):
            handleAccountChange(e)

        case .fetchedRecordZoneChanges(let e):
            var saved: [CKRecord] = []
            for mod in e.modifications {
                saved.append(mod.record)
                rememberSystemFields(mod.record)
            }
            let deleted = e.deletions.map { $0.recordID }
            deleted.forEach { forgetSystemFields($0) }
            store?.applyRemote(saved: saved, deleted: deleted)

        case .sentRecordZoneChanges(let e):
            // Remember change tags for successful saves; on conflict, take the
            // server record and re-apply it locally.
            for saved in e.savedRecords { rememberSystemFields(saved) }
            for failed in e.failedRecordSaves {
                let rec = failed.record
                switch failed.error.code {
                case .serverRecordChanged:
                    if let server = failed.error.serverRecord {
                        rememberSystemFields(server)
                        store?.applyRemote(saved: [server], deleted: [])
                    }
                case .zoneNotFound:
                    engine?.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zoneID))])
                    engine?.state.add(pendingRecordZoneChanges: [.saveRecord(rec.recordID)])
                default:
                    log.error("save failed \(rec.recordID.recordName): \(failed.error.localizedDescription)")
                }
            }

        case .fetchedDatabaseChanges, .sentDatabaseChanges, .willFetchChanges,
             .didFetchChanges, .willSendChanges, .didSendChanges, .willFetchRecordZoneChanges,
             .didFetchRecordZoneChanges:
            break

        @unknown default:
            break
        }
    }

    func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext,
                                   syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let scope = context.options.scope
        let pending = syncEngine.state.pendingRecordZoneChanges.filter { scope.contains($0) }
        guard let store else { return nil }

        // Materialise every save-pending record up front on the main actor, so the
        // (synchronous, Sendable) record provider just does a dictionary lookup.
        var built: [CKRecord.ID: CKRecord] = [:]
        for change in pending {
            if case .saveRecord(let id) = change {
                built[id] = store.record(for: id, zoneID: zoneID, base: baseRecord(for: id))
            }
        }
        let records = built
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: pending) { recordID in
            records[recordID]   // nil → the engine converts it to a delete
        }
    }

    private func handleAccountChange(_ event: CKSyncEngine.Event.AccountChange) {
        switch event.changeType {
        case .signIn:
            uploadAll()
        case .signOut, .switchAccounts:
            systemFields.removeAll(); persistSystemFields()
            try? FileManager.default.removeItem(at: stateURL)
        @unknown default:
            break
        }
    }
}
#endif
