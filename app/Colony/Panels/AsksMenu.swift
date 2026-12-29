import SwiftUI

/// The menu bar item: how many asks wait, and the asks themselves, answerable from there.
struct AsksMenu: View {
    let store: Store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if store.openAsks.isEmpty {
                Text("Nothing is waiting for you.").foregroundStyle(.dim)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(store.openAsks) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            Text([item.report.source, store.projects.isEmpty ? nil : store.projectName(store.home(item.report))]
                                .compactMap { $0 }.joined(separator: " · "))
                                .font(.system(size: 11))
                                .foregroundStyle(.dim)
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

/// Colony's mark, with a filled diamond and the count while asks wait: a diamond is what you decide.
struct MenuBarLabel: View {
    let waiting: Int

    var body: some View {
        if waiting > 0 {
            Label { Text("◆ \(waiting)") } icon: { mark }.labelStyle(.titleAndIcon)
        } else {
            mark
        }
    }

    private var mark: Image { Image("ColonyTemplate", label: Text("Colony")) }
}
