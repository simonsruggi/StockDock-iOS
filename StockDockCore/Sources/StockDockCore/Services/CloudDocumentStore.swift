import Foundation

/// Decides whether an incoming remote document read should overwrite the
/// in-memory state. Pure + testable — this is the guard that fixes edits being
/// reverted by iCloud echoing our own (debounced) write back at us.
enum CloudReloadPolicy {
    /// - Parameters:
    ///   - remote: bytes just read from the iCloud file.
    ///   - remoteDate: modification date of the iCloud file (nil if unknown).
    ///   - lastSaved: the last bytes WE wrote (nil if we never wrote).
    ///   - lastSaveDate: when we last wrote (nil if we never wrote).
    ///   - pendingLocalEdit: a local change is still waiting to be flushed.
    /// - Returns: true only for a genuine remote change worth applying.
    static func shouldApply(remote: Data,
                            remoteDate: Date? = nil,
                            lastSaved: Data?,
                            lastSaveDate: Date? = nil,
                            pendingLocalEdit: Bool) -> Bool {
        if pendingLocalEdit { return false }                    // don't clobber unsaved local edits
        if let lastSaved, remote == lastSaved { return false }  // our own echo (exact bytes)
        // A version that isn't strictly newer than our last write is either our
        // own echo re-surfacing or a stale copy iCloud is downloading — ignore it
        // so it can't revert a just-saved edit.
        if let lastSaveDate, let remoteDate, remoteDate <= lastSaveDate { return false }
        return true
    }
}

/// Coordinates a single JSON document inside the app's iCloud ubiquity
/// container and reports when the file changes on another device.
///
/// Designed to be *silently optional*: if iCloud is unavailable (no account,
/// entitlement absent, container not provisioned) `resolve` yields `nil` and the
/// caller keeps using its local store. Available on both iOS and macOS.
final class CloudDocumentStore: NSObject {
    private let containerID: String
    private let filename: String
    private let onRemoteChange: () -> Void
    private var query: NSMetadataQuery?

    /// The resolved iCloud file URL (`…/Documents/<filename>`), once available.
    private(set) var iCloudURL: URL?

    init(containerID: String, filename: String, onRemoteChange: @escaping () -> Void) {
        self.containerID = containerID
        self.filename = filename
        self.onRemoteChange = onRemoteChange
        super.init()
    }

    /// Resolves the ubiquity container off the main thread (the call can block on
    /// first use) and, if present, starts observing for remote changes. The
    /// completion is delivered on the main queue with the iCloud URL or `nil`.
    func resolve(completion: @escaping (URL?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let fm = FileManager.default
            guard let container = fm.url(forUbiquityContainerIdentifier: self.containerID) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let docs = container.appendingPathComponent("Documents", isDirectory: true)
            try? fm.createDirectory(at: docs, withIntermediateDirectories: true)
            let url = docs.appendingPathComponent(self.filename)
            self.iCloudURL = url
            DispatchQueue.main.async {
                self.startObserving()
                completion(url)
            }
        }
    }

    private func startObserving() {
        let q = NSMetadataQuery()
        q.searchScopes = [NSMetadataQueryUbiquitousDocumentsScope]
        q.predicate = NSPredicate(format: "%K == %@", NSMetadataItemFSNameKey, filename)
        NotificationCenter.default.addObserver(
            self, selector: #selector(queryUpdated),
            name: .NSMetadataQueryDidFinishGathering, object: q)
        NotificationCenter.default.addObserver(
            self, selector: #selector(queryUpdated),
            name: .NSMetadataQueryDidUpdate, object: q)
        query = q
        q.start()
    }

    @objc private func queryUpdated(_ note: Notification) {
        query?.disableUpdates()
        // Make sure the newest bytes are pulled down before we read.
        if let url = iCloudURL {
            try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        }
        onRemoteChange()
        query?.enableUpdates()
    }

    /// Coordinated read — safe against the iCloud daemon writing concurrently.
    static func read(_ url: URL) -> Data? {
        var data: Data?
        var err: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &err) { readURL in
            data = try? Data(contentsOf: readURL)
        }
        return data
    }

    /// Coordinated atomic write.
    @discardableResult
    static func write(_ data: Data, to url: URL) -> Bool {
        var ok = false
        var err: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &err) { writeURL in
            ok = (try? data.write(to: writeURL, options: .atomic)) != nil
        }
        return ok
    }

    /// Modification date of a coordinated file, for last-writer-wins reconcile.
    static func modificationDate(_ url: URL) -> Date? {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }
}
