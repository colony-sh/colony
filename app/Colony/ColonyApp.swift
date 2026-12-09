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
            Header(link: store.link)
            Divider()
            HStack(spacing: 0) {
                Placeholder(title: "AGENTS").frame(width: 220)
                Divider()
                Placeholder(title: "TERMINAL").frame(maxWidth: .infinity)
                Divider()
                Placeholder(title: "FEED").frame(width: 300)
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

    var body: some View {
        HStack(spacing: 12) {
            Text("colony").bold()
            status
            Spacer()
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
            Label("colonyd not reachable: \(why)", systemImage: "circle").foregroundStyle(.orange)
        }
    }
}

struct Placeholder: View {
    let title: String

    var body: some View {
        VStack(alignment: .leading) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            Spacer()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
