import Foundation
import GhosttyTerminal
import GhosttyTheme
import SwiftUI

/// The centre pane: one Ghostty surface running `colony`.
/// The only file that imports Ghostty, so a libghostty upgrade touches only this file.
struct TerminalPane: View {
    /// Bumped to give the terminal keyboard focus back.
    let focusRequest: Int
    @Environment(\.theme) private var theme
    /// Ghostty binds ⌘K to clear the screen; unbinding it lets the app's ⌘K command bar have it.
    @StateObject private var terminal = TerminalViewState(controller: TerminalController { config in
        config.withCustom("keybind", "super+k=unbind")
    })

    var body: some View {
        TerminalSurfaceView(context: terminal)
            .onAppear {
                terminal.controller.setTheme(Self.colors(theme.scheme))
                terminal.configuration = TerminalSurfaceOptions(
                    backend: .exec,
                    workingDirectory: NSHomeDirectory(),
                    envVars: Self.environment,
                    command: Self.command
                )
                terminal.requestFocus()
            }
            .onChange(of: focusRequest) { terminal.requestFocus() }
            .onChange(of: theme.scheme) { _, scheme in terminal.controller.setTheme(Self.colors(scheme)) }
    }

    /// The scheme's background and text, with the 16 terminal colours its own authors chose.
    /// A dark scheme without any keeps Ghostty's; those do not read on a light background.
    static func colors(_ scheme: Scheme) -> TerminalTheme {
        let names = [
            "catppuccin-mocha": "Catppuccin Mocha", "catppuccin-latte": "Catppuccin Latte",
            "gruvbox-dark": "Gruvbox Dark", "gruvbox-light": "Gruvbox Light",
            "solarized-dark": "iTerm2 Solarized Dark", "solarized-light": "iTerm2 Solarized Light",
            "dracula": "Dracula", "nord": "Nord", "tokyo-night": "TokyoNight Night",
        ]
        let name = names[scheme.id] ?? (scheme.isDark ? nil : "GitHub Light High Contrast")
        let palette = name.flatMap(GhosttyThemeCatalog.theme(named:))?.palette ?? [:]
        let colors = TerminalConfiguration { config in
            config.withBackground(scheme.background)
            config.withForeground(scheme.text)
            config.withCursorColor(scheme.text)
            for (index, color) in palette.sorted(by: { $0.key < $1.key }) {
                config.withPalette(index, color: "#\(color)")
            }
        }
        return TerminalTheme(light: colors, dark: colors)
    }

    /// xterm-256color, not Ghostty's own xterm-ghostty: restricted system binaries such as
    /// /usr/bin/top ignore TERMINFO and fail with "Error opening terminal", and ssh hosts lack
    /// the entry too. Costs a few Ghostty-only extras, such as styled underlines.
    /// The first access may wait on the login shell once; see LoginPath.
    static let environment = ["TERM": "xterm-256color", "PATH": LoginPath.resolve()]

    static var command: String {
        #if DEBUG
        // Lets a check run a known command in the real surface.
        if let override = ProcessInfo.processInfo.environment["COLONY_ADE_COMMAND"] { return override }
        #endif
        return shell
    }

    /// `colony` if it is on the login PATH, else the login shell.
    static let shell: String = {
        let dirs = environment["PATH", default: ""].split(separator: ":")
        for dir in dirs where FileManager.default.isExecutableFile(atPath: "\(dir)/colony") {
            return "\(dir)/colony"
        }
        return ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
    }()
}
