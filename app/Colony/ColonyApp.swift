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

    var body: some View {
        VStack(spacing: 0) {
            Header(link: store.link, waiting: store.waiting, hasData: !store.agents.isEmpty)
            Divider()
            HStack(spacing: 0) {
                AgentsView(agents: store.agents).frame(width: 220)
                Divider()
                TerminalPane(focusRequest: terminalFocusRequest).frame(maxWidth: .infinity)
                Divider()
                FeedView(store: store, focused: $asksFocused) {
                    asksFocused = false
                    terminalFocusRequest += 1
                }
                .frame(width: 320)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            #if DEBUG
            FrameMeter().padding(8)
            #endif
        }
        .onChange(of: store.focusAsksRequest) { asksFocused = true }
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
