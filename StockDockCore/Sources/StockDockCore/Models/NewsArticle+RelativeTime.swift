import Foundation

extension NewsArticle {
    // One formatter per locale: creating one is far slower than using it, and every news row
    // goes through here on each redraw.
    @MainActor private static var relativeFormatters: [String: RelativeDateTimeFormatter] = [:]

    /// "3 hr. ago" in the given locale, empty when Yahoo sent no date.
    @MainActor
    public func relativeTime(locale: Locale) -> String {
        guard publishTime > 0 else { return "" }
        let formatter = Self.relativeFormatters[locale.identifier] ?? {
            let formatter = RelativeDateTimeFormatter()
            formatter.locale = locale
            formatter.unitsStyle = .abbreviated
            Self.relativeFormatters[locale.identifier] = formatter
            return formatter
        }()
        return formatter.localizedString(for: publishedAt, relativeTo: Date())
    }
}
