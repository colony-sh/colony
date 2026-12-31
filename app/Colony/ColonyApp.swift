import SwiftUI

@main
struct ColonyApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("Colony", id: "main") {
            ContentView(store: delegate.store)
                .frame(minWidth: 900, minHeight: 560)
                .inYourColors()
        }
        .commands {
            CommandMenu("Go") {
                Button("Go to…") { delegate.store.paletteRequest += 1 }
                    .keyboardShortcut("k")
                Button("Mirror…") { delegate.store.showMirror() }
                if delegate.store.screens.count > 1 {
                    Divider()
                    ForEach(Array(delegate.store.screens.enumerated()), id: \.element) { index, screen in
                        Button(screen.rawValue) { delegate.store.show(screen) }
                            .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
                    }
                }
            }
            CommandMenu("Asks") {
                Button("Answer Asks") { delegate.store.focusAsksRequest += 1 }
                    .keyboardShortcut("a", modifiers: [.command, .shift])
            }
        }
        MenuBarExtra {
            AsksMenu(store: delegate.store)
        } label: {
            MenuBarLabel(waiting: delegate.store.waiting)
        }
        .menuBarExtraStyle(.window)
    }
}

struct ContentView: View {
    let store: Store
    @Environment(\.theme) private var theme
    @State private var showAppearance = false
    @FocusState private var asksFocused: Bool
    @FocusState private var openFocused: Bool
    @State private var showPalette = false

    var body: some View {
        VStack(spacing: 0) {
            Header(store: store, showAppearance: $showAppearance)
            Divider()
            HStack(spacing: 0) {
                AgentsView(store: store).frame(width: 220)
                Divider()
                VStack(spacing: 0) {
                    // Mail is yours, not a project's.
                    if store.scope != nil, store.screen != .mail || store.showsProject {
                        ProjectBar(store: store)
                        Divider()
                    }
                    screens
                }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            #if DEBUG
            FrameMeter().padding(8)
            #endif
        }
        .overlay(alignment: .top) {
            if showPalette {
                Palette(store: store) {
                    showPalette = false
                } answer: { ask in
                    if let report = store.openAsks.first(where: { $0.id == ask })?.report { store.show(project: store.home(report)) }
                    showAsks()
                    store.selectedAsk = ask
                }
                .padding(.top, 72)
            }
        }
        .overlay(alignment: .topTrailing) {
            if showAppearance { AppearanceView { showAppearance = false }.padding(.top, 44).padding(.trailing, 10) }
        }
        .onChange(of: store.focusAsksRequest) { showAsks() }
        .onChange(of: store.paletteRequest) { showPalette = true }
        .onChange(of: store.opened) { _, opened in if opened != nil { openFocused = true } }
        .sheet(isPresented: Bindable(store.mirror).showSetup) {
            MirrorSetup(mirror: store.mirror, isOn: store.mirrorIsOn).inYourColors()
        }
    }

    /// The terminal keeps its shell behind the other screens.
    private var screens: some View {
        let details = store.showsProject ? store.project : nil
        let atTerminal = store.screen == .terminal && details == nil && store.session == nil
        return ZStack {
            terminal
                .opacity(atTerminal ? 1 : 0)
                .allowsHitTesting(atTerminal)
                .accessibilityHidden(!atTerminal)
            if let details {
                ProjectDetails(project: details, store: store).id(details.id).background(theme.background)
            } else if store.screen == .board {
                BoardView(store: store).background(theme.background)
            } else if store.screen == .coordinator {
                CoordinatorView(store: store).background(theme.background)
            } else if store.screen == .mail {
                MailView(mail: store.mail).background(theme.background)
            }
            if let session = store.session { SessionView(address: session, store: store).id(session) }
        }
        .overlay(alignment: .bottom) { if let undo = store.undo ?? store.mail.undo { UndoBar(undo: undo) } }
    }

    private var terminal: some View {
        HStack(spacing: 0) {
            // The split appears at once, so the terminal reflows a single time.
            VStack(spacing: 0) {
                TerminalPane(focusRequest: store.focusTerminalRequest)
                if let opened = store.opened {
                    Divider()
                    OpenView(opened: opened, close: closeOpened)
                        .frame(height: 280)
                        .focusable()
                        .focused($openFocused)
                        .focusEffectDisabled()
                        .onKeyPress(.escape) { closeOpened(); return .handled }
                }
            }
            .frame(maxWidth: .infinity)
            Divider()
            Group {
                if let agent = store.agents.first(where: { $0.name == store.selectedAgent }) {
                    WorkstreamView(agent: agent, store: store)
                } else {
                    FeedView(store: store, focused: $asksFocused) {
                        asksFocused = false
                        store.focusTerminalRequest += 1
                    }
                }
            }
            .frame(width: 340)
        }
    }

    private func showAsks() {
        store.screen = .terminal
        store.select(agent: nil)
        asksFocused = true
    }

    private func closeOpened() {
        store.opened = nil
        store.focusTerminalRequest += 1
    }
}

struct Header: View {
    let store: Store
    @Binding var showAppearance: Bool
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 12) {
                Text("colony").bold()
                status.lineLimit(1)
                Spacer(minLength: 0)
            }
            if store.screens.count > 1 {
                Picker("View", selection: Binding<Store.Screen?>(
                    get: { store.showsProject ? nil : store.screen }, set: { if let screen = $0 { store.show(screen) } }
                )) {
                    ForEach(store.screens, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            HStack(spacing: 12) {
                Spacer(minLength: 0)
                if store.waiting > 0 {
                    Text((store.waiting == 1 ? "1 ask waiting" : "\(store.waiting) asks waiting")
                        + (store.scope == nil ? "" : ", \(store.asksHere.count) here"))
                        .foregroundStyle(theme.needsYou)
                }
                Text("⌘K").foregroundStyle(.dim)
                Button { showAppearance.toggle() } label: {
                    Image(systemName: "circle.lefthalf.filled").frame(width: 24, height: 24).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .background(showAppearance ? theme.fill(0.13) : .clear, in: .rect(cornerRadius: 6))
                .help("Appearance")
                .accessibilityLabel("Appearance")
            }
        }
        .font(.system(size: 12))
        .padding(.horizontal, 12)
        .frame(height: 36)
    }

    @ViewBuilder private var status: some View {
        switch store.link {
        case .connecting:
            Label("colonyd", systemImage: "circle.dotted").foregroundStyle(.dim)
        case .connected(let hello):
            Label("colonyd  pid \(String(hello.pid))", systemImage: "circle.fill").foregroundStyle(theme.running)
        case .down(let why):
            Label(!store.agents.isEmpty ? "colonyd not reachable, showing the last state: \(why)" : "colonyd not reachable: \(why)", systemImage: "circle")
                .foregroundStyle(theme.needsYou)
        }
    }
}
