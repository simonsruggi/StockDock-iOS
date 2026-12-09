import UIKit
import UserNotifications

/// Presents notifications while the app is in the foreground. StockDock only
/// evaluates price alerts and portfolio notifications while it's open (no
/// backend / APNs), so every notification fires in the foreground — and iOS
/// suppresses those by default unless this delegate opts into showing them.
final class NotificationPresenter: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        // Must happen before launch finishes — BGTaskScheduler throws on a
        // later registration.
        BackgroundRefresh.register()
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }
}
