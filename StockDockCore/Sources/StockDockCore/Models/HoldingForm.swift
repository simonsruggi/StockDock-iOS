import Foundation

/// What's wrong with the add/edit-position form, in a form the UI can localise.
public enum HoldingFormProblem: Equatable {
    case quantityNotANumber
    case quantityNotPositive
    case priceNotANumber
    case priceNotPositive
    case leverageNotANumber
    case leverageNotPositive
}

/// Where the form stands. `incomplete` is deliberately distinct from `problem`:
/// a half-typed form shows no red warning, but it must not offer a Save either.
public enum HoldingFormState: Equatable {
    /// Required fields not filled in yet — no complaint, no saving.
    case incomplete
    case problem(HoldingFormProblem)
    case ready

    public var canSave: Bool { self == .ready }

    public var problem: HoldingFormProblem? {
        if case .problem(let p) = self { return p }
        return nil
    }
}

/// Pure rules behind the add/edit-position form.
public enum HoldingForm {

    /// Validates the typed values. Quantity is always positive here — the short
    /// toggle applies the sign at save time.
    public static func state(quantity: String, price: String, leverage: String, advanced: Bool) -> HoldingFormState {
        let q = quantity.trimmingCharacters(in: .whitespaces)
        let p = price.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty, !p.isEmpty else { return .incomplete }

        guard let qty = NumberEntry.parse(q) else { return .problem(.quantityNotANumber) }
        guard qty > 0 else { return .problem(.quantityNotPositive) }
        guard let value = NumberEntry.parse(p) else { return .problem(.priceNotANumber) }
        guard value > 0 else { return .problem(.priceNotPositive) }

        // The leverage field only exists when advanced positions are on.
        if advanced, !leverage.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let lev = NumberEntry.parse(leverage) else { return .problem(.leverageNotANumber) }
            guard lev > 0 else { return .problem(.leverageNotPositive) }
        }
        return .ready
    }

    /// The leverage to save. With advanced positions off the field is hidden, so
    /// an empty box means "wasn't asked", not "clear it" — editing a 2x position
    /// with the setting off used to silently reset it to 1x.
    public static func resolvedLeverage(typed: String, advanced: Bool, existing: Double?) -> Double? {
        guard advanced else { return existing }
        return NumberEntry.parse(typed)
    }
}
