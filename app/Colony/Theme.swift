import AppKit
import SwiftUI

/// The six colours you choose. Everything else on screen is worked out from them, in `Theme`.
struct Scheme: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var background: String
    var text: String
    var accent: String
    var needsYou: String
    var running: String
    var stuck: String

    static let mineID = "mine"
    static let builtIn = [
        Scheme(
            id: "colony-dark", name: "Colony Dark", background: "#1e1e1e", text: "#f0f0f0",
            accent: "#0a84ff", needsYou: "#ff9f0a", running: "#32d74b", stuck: "#ff6961"),
        Scheme(
            id: "colony-light", name: "Colony Light", background: "#fafafa", text: "#1d1d1f",
            accent: "#007aff", needsYou: "#ff9500", running: "#28a745", stuck: "#e0352b"),
        Scheme(
            id: "catppuccin-mocha", name: "Catppuccin Mocha", background: "#1e1e2e", text: "#cdd6f4",
            accent: "#89b4fa", needsYou: "#fab387", running: "#a6e3a1", stuck: "#f38ba8"),
        Scheme(
            id: "catppuccin-latte", name: "Catppuccin Latte", background: "#eff1f5", text: "#4c4f69",
            accent: "#1e66f5", needsYou: "#df8e1d", running: "#40a02b", stuck: "#d20f39"),
        Scheme(
            id: "gruvbox-dark", name: "Gruvbox Dark", background: "#282828", text: "#ebdbb2",
            accent: "#83a598", needsYou: "#fabd2f", running: "#b8bb26", stuck: "#fb4934"),
        Scheme(
            id: "gruvbox-light", name: "Gruvbox Light", background: "#fbf1c7", text: "#3c3836",
            accent: "#076678", needsYou: "#b57614", running: "#79740e", stuck: "#9d0006"),
        Scheme(
            id: "solarized-dark", name: "Solarized Dark", background: "#002b36", text: "#93a1a1",
            accent: "#268bd2", needsYou: "#b58900", running: "#859900", stuck: "#dc322f"),
        Scheme(
            id: "solarized-light", name: "Solarized Light", background: "#fdf6e3", text: "#586e75",
            accent: "#268bd2", needsYou: "#b58900", running: "#859900", stuck: "#dc322f"),
        Scheme(
            id: "dracula", name: "Dracula", background: "#282a36", text: "#f8f8f2",
            accent: "#bd93f9", needsYou: "#f1fa8c", running: "#50fa7b", stuck: "#ff5555"),
        Scheme(
            id: "nord", name: "Nord", background: "#2e3440", text: "#d8dee9",
            accent: "#88c0d0", needsYou: "#ebcb8b", running: "#a3be8c", stuck: "#bf616a"),
        Scheme(
            id: "tokyo-night", name: "Tokyo Night", background: "#1a1b26", text: "#c0caf5",
            accent: "#7aa2f7", needsYou: "#e0af68", running: "#9ece6a", stuck: "#f7768e"),
        Scheme(
            id: "high-contrast", name: "High Contrast", background: "#000000", text: "#ffffff",
            accent: "#4db2ff", needsYou: "#ffb000", running: "#00e05a", stuck: "#ff7b7b"),
    ]

    var isDark: Bool { RGB(hex: background).luminance < 0.18 }
}

/// Which scheme to draw with, as saved.
struct Look: Codable, Equatable {
    var scheme = "colony-dark"
    /// Use `light` or `dark`, whichever the Mac is set to, instead of `scheme`.
    var followsMac = false
    var light = "colony-light"
    var dark = "colony-dark"
    /// "My colors": there once you have changed one.
    var mine: Scheme?

    init() {}

    /// The default when nothing is saved, or it cannot be read.
    init(_ data: Data) {
        self = (try? JSONDecoder().decode(Look.self, from: data)) ?? Look()
    }

    var data: Data { (try? JSONEncoder().encode(self)) ?? Data() }
    var schemes: [Scheme] { Scheme.builtIn + (mine.map { [$0] } ?? []) }

    func current(macIsDark: Bool) -> Scheme {
        let id = followsMac ? (macIsDark ? dark : light) : scheme
        return schemes.first { $0.id == id } ?? Scheme.builtIn[0]
    }

    /// Changes one colour of what is on screen, which makes it yours.
    mutating func set(_ role: WritableKeyPath<Scheme, String>, to hex: String, macIsDark: Bool) {
        var scheme = current(macIsDark: macIsDark)
        scheme[keyPath: role] = hex
        scheme.id = Scheme.mineID
        scheme.name = "My colors"
        mine = scheme
        if !followsMac { self.scheme = scheme.id } else if macIsDark { dark = scheme.id } else { light = scheme.id }
    }
}

/// Every colour the app uses, by what it means. Views read it from the environment and never
/// name a colour themselves. Colours that carry text are moved towards white or black until
/// they read at 4.5:1 on every surface they sit on.
struct Theme: Sendable {
    let scheme: Scheme
    let isDark: Bool
    let background: Color
    /// Behind details and dashboards.
    let panel: Color
    let ink: Color
    /// Quieter text: `.dim` in a view.
    let dim: Color
    /// Selection and focus, and the same as text.
    let accent: Color
    let link: Color
    /// Waiting for you, as text and dots; then as a button or a tint, and the text on it.
    let needsYou: Color
    let needsYouFill: Color
    let onNeedsYou: Color
    let running: Color
    let failed: Color
    let idle: Color
    /// Your own messages.
    let bubble: Color
    let onBubble: Color
    /// The bars in a chart.
    let chart: Color

    init(_ scheme: Scheme) {
        let bg = RGB(hex: scheme.background), text = RGB(hex: scheme.text)
        let accent = RGB(hex: scheme.accent), wait = RGB(hex: scheme.needsYou)
        let card = bg.mixed(text, 0.1)
        let surfaces = [
            bg, card, card.mixed(wait, 0.06), bg.mixed(text, 0.03).mixed(wait, 0.11), bg.mixed(accent, 0.2),
        ]
        let ink = text.readable(on: surfaces + [bg.mixed(text, 0.13)])
        // White on a slightly deeper accent where that works, else dark on the accent itself.
        var bubble = accent
        if RGB.white.contrast(accent) >= 3 { bubble = accent.readable(on: [.white]) }

        self.scheme = scheme
        isDark = scheme.isDark
        background = bg.color
        panel = bg.mixed(text, 0.03).color
        self.ink = ink.color
        dim = ink.mixed(bg, 0.32).readable(on: surfaces).color
        self.accent = accent.color
        link = accent.readable(on: surfaces).color
        needsYou = wait.readable(on: surfaces).color
        needsYouFill = wait.color
        onNeedsYou = wait.inkOnTop.color
        running = RGB(hex: scheme.running).readable(on: surfaces).color
        failed = RGB(hex: scheme.stuck).readable(on: surfaces).color
        idle = bg.mixed(ink, 0.5).color
        self.bubble = bubble.color
        onBubble = bubble.inkOnTop.color
        chart = accent.readable(on: [bg.mixed(text, 0.07)], atLeast: 3).color
    }

    /// The surface of a card, a chip or a quiet button.
    func fill(_ strength: Double = 0.05) -> Color { ink.opacity(strength) }

    /// One colour per state, shared by agents, reports and work.
    func color(_ state: String) -> Color {
        switch state {
        case "running", "acted": running
        case "parked", "needs_you", "needsyou": needsYou
        case "blocked", "missed": failed
        default: idle
        }
    }
}

/// An sRGB colour as red, green and blue from 0 to 1.
typealias RGB = SIMD3<Double>

extension RGB {
    static let white = RGB(repeating: 1), black = RGB(repeating: 0)

    /// "#1e1e1e". Anything else is black.
    init(hex: String) {
        let rgb = UInt32(hex.dropFirst(), radix: 16) ?? 0
        self.init(Double(rgb >> 16 & 0xFF) / 255, Double(rgb >> 8 & 0xFF) / 255, Double(rgb & 0xFF) / 255)
    }

    var color: Color { Color(red: x, green: y, blue: z) }

    func mixed(_ other: RGB, _ amount: Double) -> RGB { self + (other - self) * amount }

    /// WCAG relative luminance, and the contrast ratio built on it.
    var luminance: Double {
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(x) + 0.7152 * linear(y) + 0.0722 * linear(z)
    }

    func contrast(_ other: RGB) -> Double {
        let (a, b) = (luminance, other.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// Moved towards white or black, only as far as it takes to read on every surface.
    func readable(on surfaces: [RGB], atLeast ratio: Double = 4.5) -> RGB {
        let pole: RGB = surfaces[0].luminance < 0.18 ? .white : .black
        let steps = stride(from: 0, through: 1, by: 0.04).lazy.map { self.mixed(pole, $0) }
        return steps.first { step in surfaces.allSatisfy { step.contrast($0) >= ratio } } ?? pole
    }

    var inkOnTop: RGB {
        let dark = RGB(repeating: 0x11 / 255.0), light = contrast(.white)
        return light >= 4.5 || light > contrast(dark) ? .white : dark
    }
}

extension EnvironmentValues {
    @Entry var theme = Theme(Scheme.builtIn[0])
}

/// The theme's quieter text, for `.foregroundStyle(.dim)`.
struct DimStyle: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color { environment.theme.dim }
}

extension ShapeStyle where Self == DimStyle {
    static var dim: DimStyle { DimStyle() }
}

extension View {
    /// Draws everything inside in this theme.
    func themed(_ theme: Theme) -> some View {
        foregroundStyle(theme.ink)
            .tint(theme.accent)
            .background(theme.background)
            .environment(\.theme, theme)
            .preferredColorScheme(theme.isDark ? .dark : .light)
    }

    /// Draws everything inside in the scheme you chose.
    func inYourColors() -> some View { modifier(YourColors()) }
}

private struct YourColors: ViewModifier {
    @AppStorage("look") private var look = Data()
    @State private var macIsDark = NSApp.macIsDark

    func body(content: Content) -> some View {
        content
            .themed(Theme(Look(look).current(macIsDark: macIsDark)))
            .onReceive(NSApp.publisher(for: \.effectiveAppearance)) { _ in macIsDark = NSApp.macIsDark }
    }
}

extension NSApplication {
    /// The Mac's own setting: a window in a scheme of the other kind does not change it.
    var macIsDark: Bool { effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}
