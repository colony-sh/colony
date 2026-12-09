import SwiftUI

@main
struct ColonyApp: App {
    var body: some Scene {
        Window("Colony", id: "main") {
            ContentView()
                .frame(minWidth: 900, minHeight: 560)
                .preferredColorScheme(.dark)
        }
    }
}

struct ContentView: View {
    @State private var store = Store()

    var body: some View {
        VStack(spacing: 0) {
            Header(link: store.link, waiting: store.waiting, hasData: !store.agents.isEmpty)
            Divider()
            HStack(spacing: 0) {
                AgentsView(agents: store.agents).frame(width: 220)
                Divider()
                TerminalPane().frame(maxWidth: .infinity)
                Divider()
                FeedView(needsYou: store.needsYou, feed: store.feed).frame(width: 320)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            #if DEBUG
            FrameMeter().padding(8)
            #endif
        }
        .task { await store.connect() }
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
