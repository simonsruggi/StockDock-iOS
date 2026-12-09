import Foundation

extension Bundle {
    /// `CFBundleShortVersionString`, e.g. "1.4".
    var shortVersion: String {
        infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    /// `CFBundleVersion`, e.g. "42".
    var buildNumber: String {
        infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }
}
