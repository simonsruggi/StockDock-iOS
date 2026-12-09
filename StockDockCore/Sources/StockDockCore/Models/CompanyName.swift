import Foundation

/// Display form of a company name without its legal-entity suffix
/// ("Micron Technology, Inc." → "Micron Technology"), for compact rows.
public enum CompanyName {
    private static let suffixes = [
        "Incorporated", "Inc.", "Inc", "Corporation", "Corp.", "Corp", "Limited", "Ltd.", "Ltd",
        "plc", "PLC", "N.V.", "NV", "S.p.A.", "SpA", "S.A.", "SA", "AG", "SE", "Co.", "LLC", "L.P.",
    ]

    public static func short(_ name: String) -> String {
        var result = name.trimmingCharacters(in: .whitespaces)
        var changed = true
        while changed {
            changed = false
            for suffix in suffixes where result.hasSuffix(" " + suffix) {
                result = String(result.dropLast(suffix.count + 1))
                    .trimmingCharacters(in: CharacterSet(charactersIn: ", "))
                changed = true
            }
        }
        return result.isEmpty ? name : result
    }
}
