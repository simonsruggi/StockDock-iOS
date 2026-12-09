import Foundation
import StockDockCore

/// Up to build 72 the "Value milestone" field was pre-filled with a grouping
/// separator ("10.000" / "10,000"), which parsed back as 10: accepting the
/// suggested value saved a step a thousand times too small. No one picks a
/// milestone step under 100 on purpose, so those rules are scaled back by
/// 1000 once, and their high/low marks cleared so they restart without a burst
/// of notifications.
enum MilestoneThresholdRepair {
    private static let doneKey = "milestoneThresholdRepair.v1"

    @MainActor
    static func runOnce(storage: StorageService = .shared, defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: doneKey) else { return }
        defer { defaults.set(true, forKey: doneKey) }

        var repaired = storage.portfolioNotifications
        var changed = false
        for (portfolioID, rules) in repaired {
            repaired[portfolioID] = rules.map { rule in
                guard rule.mode == .milestone, rule.threshold > 0, rule.threshold < 100 else { return rule }
                var fixed = rule
                fixed.threshold = rule.threshold * 1000
                fixed.lastStepUp = nil
                fixed.lastStepDown = nil
                fixed.lastDay = nil
                changed = true
                return fixed
            }
        }
        guard changed else { return }
        storage.portfolioNotifications = repaired
        storage.saveNow()
    }
}
