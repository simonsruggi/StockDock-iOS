import BackgroundTasks
import Foundation
import StockDockCore

/// Keeps StockDock useful while it is *not* on screen.
///
/// Until now every alert, every portfolio notification and every widget update
/// depended on the app being in the foreground: `LiveFeed`'s 60-second poll was
/// the only thing that evaluated them. A price alert therefore fired when you
/// opened the app — which is exactly when you don't need it — and a "daily
/// summary at 18:00" simply never arrived unless you happened to launch the app
/// after 18:00 that same day.
///
/// A `BGAppRefreshTask` gives the app short, system-scheduled wake-ups. It's
/// best-effort by design (iOS decides when, based on usage and battery), so the
/// foreground path stays exactly as it was — this only adds chances to run.
@MainActor
enum BackgroundRefresh {
    /// Must match `BGTaskSchedulerPermittedIdentifiers` in Info.plist.
    static let taskIdentifier = "com.stockdock.app.refresh"

    /// Earliest wake-up we ask for. iOS treats it as a floor, not a promise.
    private static let interval: TimeInterval = 15 * 60

    /// Registered once, before the app finishes launching (a later
    /// registration throws).
    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskIdentifier, using: nil) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            Task { @MainActor in await handle(refreshTask) }
        }
    }

    /// Queues the next wake-up. Called when the app leaves the foreground and
    /// again at the end of every background run, since a task is one-shot.
    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: interval)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            // Simulator and "Background App Refresh: off" both land here. Not
            // an error the user can act on — the foreground path still works.
            NSLog("[BackgroundRefresh] submit failed: %@", error.localizedDescription)
        }
    }

    private static func handle(_ task: BGAppRefreshTask) async {
        // Always leave a successor queued, even if this run is cut short.
        schedule()

        let work = Task { @MainActor () -> Bool in
            let storage = StorageService.shared
            let stocks = StockService.shared
            // REST only: opening a WebSocket in a background window that may be
            // measured in seconds would spend the whole budget on a handshake.
            await stocks.refreshAll(storageService: storage)
            guard !Task.isCancelled else { return false }
            LiveFeed.shared.runBackgroundChecks()
            storage.saveNow()
            return true
        }

        task.expirationHandler = { work.cancel() }
        let success = await work.value
        task.setTaskCompleted(success: success)
    }
}
