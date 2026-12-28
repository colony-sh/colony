import SwiftUI

@main
struct ColonyApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("Colony", id: "main") {
            ContentView(store: delegate.store)
                .frame(minWidth: 900, minHeight: 560)
                .preferredColorScheme(.dark)
        }
        .commands {
            CommandMenu("Go") {
                Button("Go to…") { delegate.store.paletteRequest += 1 }
                    .keyboardShortcut("k")
                Button("Mirror…") { delegate.store.showMirror() }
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
    @State private var terminalFocusRequest = 0
    @FocusState private var asksFocused: Bool
    @FocusState private var openFocused: Bool
    @State private var showPalette = false

    var body: some View {
        VStack(spacing: 0) {
            Header(link: store.link, waiting: store.waiting, hasData: !store.agents.isEmpty)
            Divider()
            HStack(spacing: 0) {
                AgentsView(store: store).frame(width: 220)
                Divider()
                // The split appears at once, so the terminal reflows a single time.
                VStack(spacing: 0) {
                    TerminalPane(focusRequest: terminalFocusRequest)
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
                    } else if let work = store.work?.first(where: { $0.id == store.selectedWork }) {
                        WorkView(work: work, store: store)
                    } else {
                        FeedView(store: store, focused: $asksFocused) {
                            asksFocused = false
                            terminalFocusRequest += 1
                        }
                    }
                }
                .frame(width: 340)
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
                    store.select(agent: nil)
                    store.selectedAsk = ask
                    asksFocused = true
                }
                .padding(.top, 72)
            }
        }
        .onChange(of: store.focusAsksRequest) {
            store.select(agent: nil)
            asksFocused = true
        }
        .onChange(of: store.paletteRequest) { showPalette = true }
        .onChange(of: store.opened) { _, opened in if opened != nil { openFocused = true } }
        .sheet(isPresented: Bindable(store.mirror).showSetup) {
            MirrorSetup(mirror: store.mirror, isOn: store.mirrorIsOn)
        }
    }

    private func closeOpened() {
        store.opened = nil
        terminalFocusRequest += 1
    }
}

struct Header: View {
    let link: Store.Link
    let waiting: Int
    let hasData: Bool

    var body: some View {
        HStack(spacing: 12) {
            Text("colony").bold()
            status
            Spacer()
            if waiting > 0 {
                Text(waiting == 1 ? "1 ask waiting" : "\(waiting) asks waiting").foregroundStyle(.orange)
            }
            Text("⌘K").foregroundStyle(.secondary)
        }
        .font(.system(size: 12))
        .padding(.horizontal, 12)
        .frame(height: 32)
    }

    @ViewBuilder private var status: some View {
        switch link {
        case .connecting:
            Label("colonyd", systemImage: "circle.dotted").foregroundStyle(.secondary)
        case .connected(let hello):
            Label("colonyd  pid \(hello.pid)", systemImage: "circle.fill").foregroundStyle(.green)
        case .down(let why):
            Label(hasData ? "colonyd not reachable, showing the last state: \(why)" : "colonyd not reachable: \(why)", systemImage: "circle")
                .foregroundStyle(.orange)
        }
    }
}
