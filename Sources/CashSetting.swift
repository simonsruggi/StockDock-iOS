import Foundation

/// Whether portfolio cash counts in the total value. Kept on this device, like
/// the cash itself.
enum CashSetting {
    static let key = "includeCashInTotal"

    static var includeInTotal: Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }
}
