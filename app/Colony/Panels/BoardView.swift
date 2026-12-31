import SwiftUI

/// The factory line, one column per stage. Decide on a card, or click it for its details below.
/// Keys: ↑↓ or j/k go through what is waiting and moving, 1–9 answer, Esc closes the details.
struct BoardView: View {
    let store: Store
    @Environment(\.theme) private var theme
    @State private var revising = false
    @FocusState private var focused: Bool

    private var selected: WorkItem? { store.shown.first { $0.id == store.selectedWork } }

    var body: some View {
        VStack(spacing: 0) {
            if store.project?.repos.isEmpty == true, store.board.isEmpty {
                VStack(spacing: 6) {
                    Text("This project has no repositories, so nothing goes through the factory.").font(.system(size: 14))
                    Text("Add one in Project details when you want work built here.").font(.system(size: 12)).foregroundStyle(.dim)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let place = store.place.flatMap { $0.can ? $0 : nil }
                if store.factories.count > 1 || place != nil {
                    // Under each other in a narrow window, which this row would else push out.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { pickers(place, apart: true) }
                        VStack(alignment: .leading, spacing: 8) { pickers(place, apart: false) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                }
                FilingBar(store: store)
                Divider()
                columns
            }
            if let selected {
                Divider()
                WorkDetails(work: selected, store: store, revising: $revising)
                    .id(selected.id)
                    .frame(height: 300)
            }
        }
        .overlay(alignment: .bottom) { undo }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        // Else the hidden terminal keeps the keyboard.
        .onAppear { focused = true }
        .onChange(of: store.selectedWork) { revising = false }
        .onKeyPress { press in handle(press) }
    }

    @ViewBuilder private func pickers(_ place: Place?, apart: Bool) -> some View {
        if store.factories.count > 1 { FactoryPicker(store: store) }
        if apart { Spacer(minLength: 0) }
        if let place { PlacePicker(store: store, place: place) }
    }

    private var columns: some View {
        let work = store.shown
        let shown = BoardColumn.allCases.map { (column: $0, items: $0.items(work)) }
        // An empty stage shrinks, and a decision that waits gets more room.
        let shares = shown.map { $0.items.isEmpty ? 0.6 : $0.column.isGate ? 1.25 : 1.0 }
        return GeometryReader { geo in
            let unit = max(geo.size.width, 1080) / shares.reduce(0, +)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(zip(shown, shares)), id: \.0.column) { entry, share in
                        column(entry.column, entry.items)
                            .frame(width: unit * share, height: geo.size.height, alignment: .top)
                            .background(entry.column.isGate ? theme.needsYouFill.opacity(0.05) : .clear)
                            .overlay(alignment: .trailing) { Divider() }
                    }
                }
            }
        }
    }

    private func column(_ column: BoardColumn, _ items: [WorkItem]) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                StateDot(state: state(of: items), gate: column.isGate, hollow: items.isEmpty)
                Text(column.title(store.factory)).foregroundStyle(column.isGate ? theme.needsYou : theme.ink)
                Spacer(minLength: 0)
                if !items.isEmpty { Text("\(items.count)").foregroundStyle(.dim) }
            }
            .font(.system(size: 12, weight: .semibold))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(items) { WorkCard(work: $0, store: store, revising: $revising) }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 12)
            }
        }
    }

    private func state(of items: [WorkItem]) -> String {
        let states = items.map(\.colorState)
        return ["blocked", "needs_you", "running"].first(where: states.contains) ?? "waiting"
    }

    @ViewBuilder private var undo: some View {
        if let dropped = store.dropping {
            UndoBar(undo: Undo(text: "Dropped “\(dropped.title)”") { store.undoDrop() })
        }
    }

    private func handle(_ press: KeyPress) -> KeyPress.Result {
        guard press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
        switch (press.key, press.characters) {
        case (.escape, _): store.select(work: nil)
        case (.downArrow, _), (_, "j"): move(1)
        case (.upArrow, _), (_, "k"): move(-1)
        default:
            guard let digit = Int(press.characters), let selected, let ask = selected.ask,
                  store.pending[ask.address] == nil, ask.options.indices.contains(digit - 1) else { return .ignored }
            store.decide(selected, ask.options[digit - 1], revising: $revising)
        }
        return .handled
    }

    private func move(_ step: Int) {
        let order = WorkItem.board(store.shown, finished: 0).map(\.id)
        guard !order.isEmpty else { return }
        let index = store.selectedWork.flatMap { order.firstIndex(of: $0) } ?? (step > 0 ? -1 : order.count)
        store.select(work: order[min(max(index + step, 0), order.count - 1)])
    }
}

/// Picks the factory the board shows. Each says how much waits for you in it, so nothing
/// that needs you hides behind the one picked.
private struct FactoryPicker: View {
    @Bindable var store: Store

    var body: some View {
        Picker("Factory", selection: $store.factory) {
            Text(label("All", store.board)).tag(Factory?.none)
            ForEach(store.factories) { factory in
                Text(label(factory.name, store.board.filter { $0.madeBy == factory })).tag(Optional(factory))
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }

    private func label(_ name: String, _ work: [WorkItem]) -> String {
        let waiting = work.filter { $0.ask != nil && $0.state != "staged" }.count
        return waiting == 0 ? name : "\(name) · \(waiting) for you"
    }
}

/// Picks where the factory's agents and checks run.
private struct PlacePicker: View {
    let store: Store
    let place: Place
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 8) {
            if let error = store.controlError { Text(error).font(.system(size: 11)).foregroundStyle(theme.failed) }
            Picker("Runs", selection: Binding(get: { place.native }, set: { store.run(onThisMac: $0) })) {
                Text("In a container").tag(false)
                Text("On this Mac").tag(true)
            }
            .font(.system(size: 12))
            .fixedSize()
            .help("On this Mac, the factory uses the tools you have installed. Each command is kept to a copy of the project. What is running now ends where it started.")
        }
    }
}

private struct WorkCard: View {
    let work: WorkItem
    let store: Store
    @Binding var revising: Bool
    @Environment(\.theme) private var theme

    var body: some View {
        let selected = store.selectedWork == work.id
        VStack(alignment: .leading, spacing: 8) {
            Button { store.select(work: selected ? nil : work.id) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(work.title).font(.system(size: 13, weight: .medium)).lineLimit(4)
                    Text([work.sourceName ?? "#\(work.id)", store.factory == nil && work.madeBy.writes ? work.madeBy.name : nil, work.repoName, store.projectTag(store.home(repo: work.repo))].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 11)).foregroundStyle(.dim)
                    if !work.fact.isEmpty {
                        Text(work.fact).font(.system(size: 11)).foregroundStyle(work.colorState == "waiting" ? theme.dim : theme.color(work.colorState))
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            if let ask = work.ask { buttons(ask) }
        }
        .padding(10)
        .background(theme.fill(work.ask != nil && work.state != "staged" ? 0.1 : 0.055), in: .rect(cornerRadius: 8))
        .overlay { if selected { RoundedRectangle(cornerRadius: 8).stroke(theme.accent, lineWidth: 1.5) } }
    }

    @ViewBuilder private func buttons(_ ask: WorkItem.OpenQuestion) -> some View {
        if store.pending[ask.address] != nil {
            Text("Sending…").font(.system(size: 11)).foregroundStyle(.dim)
        } else if let first = ask.options.first {
            // What was staged is started or dismissed; its details also offer Revise.
            let second = work.state == "staged" ? "drop" : "revise"
            FlowLayout(spacing: 5) {
                Button(first.capitalized) { store.decide(work, first, revising: $revising) }
                    .buttonStyle(Pill(prominent: work.state != "staged"))
                Button(second == "drop" ? "Dismiss" : "Revise") { store.decide(work, second, revising: $revising) }
                    .buttonStyle(Pill())
            }
            if let error = store.failed[ask.address] {
                Text(error).font(.system(size: 11)).foregroundStyle(theme.failed)
            }
        }
    }
}

/// Files work from the board: a title and a repository. The sheet behind + takes details too.
private struct FilingBar: View {
    let store: Store
    @Environment(\.theme) private var theme
    @State private var title = ""
    @State private var repo: String?
    /// Which factory gets it while the board shows all of them.
    @State private var other: Factory = .software
    @State private var sending = false
    @State private var error: String?
    @State private var detailing = false

    var body: some View {
        let repos = store.repos
        let chosen = repo.flatMap { repos.contains($0) ? $0 : nil } ?? repos.first
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if store.factory == nil, store.factories.count > 1 {
                    Picker("Factory", selection: $other) {
                        ForEach(store.factories) { Text($0.name).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .help(other.makes)
                }
                TextField(store.factories.count > 1 ? factory.prompt : store.chat == nil ? "File work" : "File work, or ask the coordinator", text: $title)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { file(chosen) }
                if repos.count > 1 {
                    Picker("Repository", selection: Binding(get: { chosen }, set: { repo = $0 })) {
                        ForEach(repos, id: \.self) { Text(($0 as NSString).lastPathComponent).tag(Optional($0)) }
                    }
                    .labelsHidden()
                    .fixedSize()
                } else if let chosen {
                    Text((chosen as NSString).lastPathComponent).foregroundStyle(.dim).help(chosen)
                }
                Button("File work") { file(chosen) }.disabled(!ready || chosen == nil)
                if store.chat != nil {
                    Button("Ask coordinator", action: ask)
                        .buttonStyle(.plain)
                        .foregroundStyle(theme.link)
                        .disabled(sending)
                }
                Button { detailing = true } label: { Image(systemName: "plus") }
                    .help("File work with details, or in another repository")
                    .accessibilityLabel("File work with details, or in another repository")
            }
            .font(.system(size: 13))
            if let error { Text(error).font(.system(size: 11)).foregroundStyle(theme.failed) }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .sheet(isPresented: $detailing) { FileWorkView(store: store, factory: factory) }
    }

    private var factory: Factory { store.factory ?? other }
    private var ready: Bool { !sending && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Says what you typed, or opens the conversation.
    private func ask() {
        guard ready else { return store.show(.coordinator) }
        sending = true
        Task {
            if await store.say(title) { title = "" }
            sending = false
            store.show(.coordinator)
        }
    }

    private func file(_ repo: String?) {
        guard ready else { return }
        guard let repo else { return detailing = true }
        sending = true
        Task {
            error = await store.file(title: title, brief: "", repo: repo, factory: factory)
            sending = false
            if error == nil { title = "" }
        }
    }
}
