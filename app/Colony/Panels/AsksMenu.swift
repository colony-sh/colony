import SwiftUI

/// The menu bar item: how many asks wait, and the asks themselves, answerable from there.
struct AsksMenu: View {
    let store: Store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if store.openAsks.isEmpty {
                Text("Nothing is waiting for you.").foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(store.openAsks) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(item.report.agent) · run \(item.report.run)")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            AskLine(ask: item.ask, selected: false, store: store)
                        }
                    }
                }
            }
            .frame(maxHeight: 420)
            Divider()
            Button("Open Colony") {
                openWindow(id: "main")
                NSApp.activate()
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .frame(width: 320)
    }
}

struct MenuBarLabel: View {
    let waiting: Int

    var body: some View {
        if waiting > 0 {
            Label("\(waiting)", systemImage: "diamond.fill").labelStyle(.titleAndIcon)
        } else {
            Image(systemName: "diamond")
        }
    }
}
