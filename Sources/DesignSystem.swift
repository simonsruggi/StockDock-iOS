import SwiftUI
import UIKit
import StockDockCore

// MARK: - Inter font (same variable TTF as the macOS app, via UIAppFonts)

extension Font {
    /// Brand font. Honors the user's Settings font family + size offset
    /// (`FontRegistration`, shared with macOS); defaults to the bundled Inter.
    ///
    /// `relativeTo:` is what makes the app answer to Dynamic Type. Without it
    /// `Font.custom(_:size:)` pins an absolute point size, so the whole UI used
    /// to ignore the system text size — including the Larger Accessibility
    /// Sizes — no matter what the user set in iOS Settings.
    static func inter(_ size: CGFloat, weight: Weight? = nil, relativeTo style: TextStyle = .body) -> Font {
        let scaled = max(size + FontRegistration.sizeOffset, 6)
        let font = Font.custom(FontRegistration.familyName, size: scaled, relativeTo: style)
        if let weight { return font.weight(weight) }
        return font
    }

    // Semantic scale (per the premium recipe). Computed — not `static let` — so
    // they re-read `FontRegistration` when the user changes font family/size.
    // Each one is anchored to the matching system text style so Dynamic Type
    // scales it at the right rate (titles grow less than body copy).
    static var appLargeTitle: Font { .inter(30, weight: .bold, relativeTo: .largeTitle) }
    static var appTitle: Font { .inter(22, weight: .bold, relativeTo: .title) }
    static var appHeadline: Font { .inter(17, weight: .semibold, relativeTo: .headline) }
    static var appBody: Font { .inter(15, relativeTo: .body) }
    static var appSubheadline: Font { .inter(14, weight: .medium, relativeTo: .subheadline) }
    static var appCaption: Font { .inter(13, relativeTo: .caption) }
    static var appFootnote: Font { .inter(11, relativeTo: .caption2) }

    /// Numbers: bold + monospaced digits so prices don't jiggle on ticks.
    static func appNumber(_ size: CGFloat, weight: Weight = .semibold, relativeTo style: TextStyle = .body) -> Font {
        Font.inter(size, weight: weight, relativeTo: style).monospacedDigit()
    }
}

// MARK: - StockDock palette (dark = brand navy from the app icon, light = clean)

enum SD {
    /// Animation for numbers that follow live prices: it must settle well
    /// before the next update (one a second). A half-second spring never
    /// settled, so the screen redrew at full frame rate — and with it the
    /// glass of the bars above and below — for as long as it was open.
    static let tick = Animation.easeOut(duration: 0.2)

    /// Window background — icon navy (#161629) in dark, soft paper in light.
    /// UIKit twin exposed for appearance proxies (nav/tab bars must match).
    static let backgroundUIColor = UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.086, green: 0.086, blue: 0.161, alpha: 1)
        : UIColor(red: 0.965, green: 0.968, blue: 0.98, alpha: 1) }
    static let background = Color(uiColor: backgroundUIColor)
    /// Elevated card surface.
    static let card = dynamic(light: .white,
                              dark: UIColor(red: 0.125, green: 0.129, blue: 0.216, alpha: 1))
    /// Subtle fill for chips/controls.
    static let fill = dynamic(light: UIColor(red: 0.92, green: 0.925, blue: 0.945, alpha: 1),
                              dark: UIColor(red: 0.17, green: 0.176, blue: 0.27, alpha: 1))
    /// Hairline borders on cards.
    static let border = dynamic(light: UIColor(red: 0.88, green: 0.885, blue: 0.91, alpha: 1),
                                dark: UIColor(red: 0.2, green: 0.21, blue: 0.3, alpha: 1))
    static let primaryText = dynamic(light: UIColor(red: 0.09, green: 0.1, blue: 0.14, alpha: 1),
                                     dark: UIColor(red: 0.94, green: 0.95, blue: 0.97, alpha: 1))
    static let secondaryText = dynamic(light: UIColor(red: 0.42, green: 0.44, blue: 0.5, alpha: 1),
                                       dark: UIColor(red: 0.6, green: 0.62, blue: 0.72, alpha: 1))
    /// Brand green — the chart line in the icon.
    static let gain = Color(red: 0.18, green: 0.85, blue: 0.55)
    static let loss = Color(red: 0.98, green: 0.36, blue: 0.42)
    /// Accent for interactive elements (matches gain green, reads on navy).
    static let accent = gain
    /// 24/7 prices from Hyperliquid: a separate market, so its own hue rather
    /// than the Pre/Post colours.
    static let allHours = dynamic(light: UIColor(red: 0.42, green: 0.36, blue: 0.78, alpha: 1),
                                  dark: UIColor(red: 0.62, green: 0.56, blue: 0.98, alpha: 1))

    private static func dynamic(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
}

// MARK: - Building blocks

extension View {
    /// Soft-cornered elevated card (radius 22 continuous, hairline border).
    func premiumCard(padding: CGFloat = 16) -> some View {
        self.padding(padding)
            .background(SD.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(SD.border, lineWidth: 1))
    }

    /// Adds a "Done" button above the keyboard. `.decimalPad` has no return
    /// key, so without this a numeric field can only be dismissed by tapping
    /// somewhere else — and inside a `Form` there often isn't a somewhere else.
    func decimalKeyboardToolbar() -> some View {
        self.toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                                    to: nil, from: nil, for: nil)
                }
            }
        }
    }

    /// Uppercase tracked section label.
    func sectionLabelStyle() -> some View {
        self.font(.inter(12, weight: .semibold))
            .textCase(.uppercase)
            .kerning(1.1)
            .foregroundStyle(SD.secondaryText)
    }
}
