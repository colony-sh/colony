import SwiftUI

/// ⌘K: go to a project, an agent, a piece of work, an ask, a piece of evidence, or any colony:// address you type.
/// ↑↓ pick, Return runs, Esc closes.
struct Palette: View {
    @Environment(\.theme) private var theme
    let store: Store
    let close: () -> Void
    /// Select this ask and move keyboard focus to the asks.
    let answer: (String) -> Void

    @State private var query = ""
    @State private var index = 0
    @FocusState private var fieldFocused: Bool

    private struct Item: Identifiable {
        let id: String
        let title: String
        let detail: String
        let run: () -> Void
    }

    private var items: [Item] {
        var all: [Item] = []
        let typed = query.trimmingCharacters(in: .whitespaces)
        if typed.hasPrefix("colony://") {
            all.append(Item(id: "typed", title: typed, detail: "open address") { store.open(typed) })
        }
        all += store.openAsks.map { item in
            Item(id: "ask " + item.id, title: item.ask.question, detail: "answer · \(item.report.agent)") { answer(item.id) }
        }
        if !store.projects.isEmpty {
            all += store.projects.map { project in
                Item(id: "project \(project.id)", title: project.name, detail: "project") { store.pick(project.id) }
            }
            all.append(Item(id: "project all", title: "All projects", detail: "project") { store.pick(nil) })
        }
        all += store.agents.map { agent in
            Item(id: agent.address, title: agent.name, detail: "agent · \(agent.state)") { store.select(agent: agent.name) }
        }
        all += WorkItem.board(store.work ?? [], finished: .max).map { work in
            Item(id: work.address, title: work.title, detail: "work \(work.id) · \(work.detail)") { store.select(work: work.id) }
        }
        all += (store.needsYou + store.feed).flatMap { report in
            report.evidence.map { address in
                Item(id: address, title: "\(report.source) · \(evidenceLabel(address))", detail: "evidence") {
                    store.open(address)
                }
            }
        }
        let needle = typed.lowercased()
        guard !needle.isEmpty, !typed.hasPrefix("colony://") else { return all }
        return all.filter { matches(needle, in: ($0.title + " " + $0.detail).lowercased()) }
    }

    var body: some View {
        let shown = items
        VStack(spacing: 0) {
            TextField("Go to a project, an agent, work, an ask, evidence or a colony:// address", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .padding(12)
                .focused($fieldFocused)
                .onSubmit { run(shown) }
                .onChange(of: query) { index = 0 }
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(shown.enumerated()), id: \.element.id) { position, item in
                            HStack {
                                Text(item.title).lineLimit(1)
                                Spacer(minLength: 8)
                                Text(item.detail).foregroundStyle(.dim)
                            }
                            .font(.system(size: 13))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(position == index ? theme.accent.opacity(0.25) : .clear)
                            .contentShape(.rect)
                            .onTapGesture {
                                index = position
                                run(shown)
                            }
                            .id(position)
                        }
                    }
                }
                .frame(maxHeight: 320)
                .onChange(of: index) { _, position in proxy.scrollTo(position) }
            }
        }
        .frame(width: 560)
        .background(.regularMaterial, in: .rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(theme.fill(0.1)))
        .shadow(radius: 24)
        .onAppear { fieldFocused = true }
        // Esc only reaches it while it has focus, so it never stays open without it.
        .onChange(of: fieldFocused) { _, focused in if !focused { close() } }
        .onKeyPress(.escape) { close(); return .handled }
        .onKeyPress(.downArrow) { index = min(index + 1, max(shown.count - 1, 0)); return .handled }
        .onKeyPress(.upArrow) { index = max(index - 1, 0); return .handled }
    }

    private func run(_ shown: [Item]) {
        guard shown.indices.contains(index) else { return }
        close()
        shown[index].run()
    }
}

/// Every character of the needle, in order: "lm2out" finds "lead-miner-2 run 21 · output/1".
func matches(_ needle: String, in haystack: String) -> Bool {
    var rest = haystack[...]
    for character in needle {
        guard let found = rest.firstIndex(of: character) else { return false }
        rest = rest[rest.index(after: found)...]
    }
    return true
}
