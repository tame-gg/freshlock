import AppKit
import SwiftUI

enum Theme {
    static let accent = dynamic(
        light: NSColor(srgbRed: 0.0, green: 0.46, blue: 0.40, alpha: 1),
        dark: NSColor(srgbRed: 0.32, green: 0.89, blue: 0.76, alpha: 1)
    )
    static let brand = accent
    static let protected = accent
    static let windowBackground = dynamic(
        light: NSColor(srgbRed: 0.965, green: 0.973, blue: 0.978, alpha: 1),
        dark: NSColor(srgbRed: 0.10, green: 0.11, blue: 0.12, alpha: 1)
    )
    static let cornerRadius: CGFloat = 10
    static let sidebarWidth: CGFloat = 212
    static let sidebarSelection = accent.opacity(0.13)
    static let cardCornerRadius: CGFloat = 16
    static let cardFill = dynamic(light: .white, dark: NSColor(white: 1, alpha: 0.06))
    static let cardStroke = dynamic(
        light: NSColor(white: 0, alpha: 0.07),
        dark: NSColor(white: 1, alpha: 0.09)
    )

    /// Point size for app icons in the menu-bar menu (matches the menu text).
    static let menuAppIconSize: CGFloat = 16

    /// Point size for SF Symbols used as menu-item images.
    static let menuSymbolSize: CGFloat = 13

    /// A colour that resolves per appearance, so one constant covers both modes.
    private static func dynamic(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }
}

private enum PreferLiquidGlassKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var preferLiquidGlass: Bool {
        get { self[PreferLiquidGlassKey.self] }
        set { self[PreferLiquidGlassKey.self] = newValue }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}
