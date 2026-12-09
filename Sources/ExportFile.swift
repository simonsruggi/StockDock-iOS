import Foundation

/// Identifiable wrapper so an exported file URL can drive `.sheet(item:)`.
struct ExportFile: Identifiable {
    let id = UUID()
    let url: URL
}
