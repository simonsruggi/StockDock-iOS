import Foundation

/// The holdings of one portfolio on the same ticker, direction and leverage —
/// several lots of the same position — shown as one row.
public struct HoldingGroup: Identifiable {
    public let holdings: [Holding]
    /// The group as one holding, for display: summed shares, share-weighted
    /// average price, oldest date. Value the group lot by lot, not from this:
    /// each lot keeps its own cost rate.
    public let combined: Holding

    public var id: UUID { combined.id }
    public var isGroup: Bool { holdings.count > 1 }
}

public enum HoldingGroups {
    /// Groups in the order their first holding appears.
    public static func grouped(_ holdings: [Holding]) -> [HoldingGroup] {
        var byKey: [String: [Holding]] = [:]
        var order: [String] = []
        for holding in holdings {
            let key = "\(holding.symbol.uppercased())|\(holding.isShort)|\(holding.effectiveLeverage)"
            if byKey[key] == nil { order.append(key) }
            byKey[key, default: []].append(holding)
        }
        return order.compactMap { key in
            guard let lots = byKey[key], let first = lots.first else { return nil }
            return HoldingGroup(holdings: lots, combined: lots.count == 1 ? first : combine(lots))
        }
    }

    static func combine(_ lots: [Holding]) -> Holding {
        let first = lots[0]
        let shares = lots.reduce(0) { $0 + $1.quantity }
        let paid = lots.reduce(0) { $0 + $1.quantity * $1.avgPrice }
        let currencies = Set(lots.map(\.costRateCurrency))
        var costRate: Double?
        if currencies.count == 1, let currency = first.costRateCurrency, !currency.isEmpty,
           lots.allSatisfy({ ($0.costRate ?? 0) > 0 }), paid != 0 {
            costRate = lots.reduce(0) { $0 + $1.quantity * $1.avgPrice * ($1.costRate ?? 0) } / paid
        }
        return Holding(id: first.id, symbol: first.symbol, quantity: shares,
                       avgPrice: shares != 0 ? paid / shares : first.avgPrice,
                       purchaseDate: lots.compactMap(\.purchaseDate).min(), leverage: first.leverage,
                       costRate: costRate, costRateCurrency: costRate == nil ? nil : first.costRateCurrency,
                       fees: lots.reduce(0) { $0 + $1.feesLocal } > 0 ? lots.reduce(0) { $0 + $1.feesLocal } : nil)
    }
}
