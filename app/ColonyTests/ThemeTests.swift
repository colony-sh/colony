import SwiftUI
import Testing
@testable import Colony

/// Text reads at 4.5:1 on the background and on cards in every built-in scheme, and in one
/// whose colours are all alike.
@MainActor
@Test func textReadsInEveryScheme() {
    let flat = Scheme(
        id: "mine", name: "", background: "#777777", text: "#777777", accent: "#777777", needsYou: "#777777",
        running: "#777777", stuck: "#777777")
    func rgb(_ color: Color) -> RGB {
        let c = color.resolve(in: EnvironmentValues())
        return RGB(Double(c.red), Double(c.green), Double(c.blue))
    }
    #expect(Scheme.builtIn.count == 12)
    for scheme in Scheme.builtIn + [flat] {
        let theme = Theme(scheme)
        let background = RGB(hex: scheme.background)
        let texts = [theme.ink, theme.dim, theme.link, theme.needsYou, theme.running, theme.failed]
        for surface in [background, background.mixed(RGB(hex: scheme.text), 0.1)] {
            // The flat scheme cannot reach 4.5 on mid grey, only its best: black or white.
            let best = min(4.45, max(surface.contrast(.white), surface.contrast(.black)) - 0.05)
            for text in texts { #expect(rgb(text).contrast(surface) >= best, "\(scheme.name)") }
        }
        #expect(rgb(theme.onNeedsYou).contrast(rgb(theme.needsYouFill)) >= 4)
        #expect(rgb(theme.onBubble).contrast(rgb(theme.bubble)) >= 4)
    }
}

/// A changed colour becomes yours, in the slot that is on screen, and survives a save.
@Test func aChangedColorBecomesYours() {
    var look = Look(Data("not json".utf8))
    #expect(look.current(macIsDark: false).id == "colony-dark")

    look.followsMac = true
    #expect(look.current(macIsDark: false).id == "colony-light")
    look.set(\.accent, to: "#ff0000", macIsDark: false)
    look = Look(look.data)
    let light = look.current(macIsDark: false)
    #expect(light.name == "My colors" && light.accent == "#ff0000" && light.background == "#fafafa")
    #expect(look.current(macIsDark: true).id == "colony-dark")
}
