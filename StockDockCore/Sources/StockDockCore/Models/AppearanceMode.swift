import Foundation

/// User-facing appearance control (issue #11). Persisted as its `rawValue` in
/// `StorageService`. The SwiftUI `colorScheme` bridge lives in the app layer so
/// this stays platform-free and shareable between macOS and iOS.
public enum AppearanceMode: String, CaseIterable {
    case system
    case light
    case dark

    /// Shipped default. Kept `light` so existing macOS users see no change
    /// unless they opt in.
    public static let `default`: AppearanceMode = .light

    /// Settings label.
    public var label: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}
