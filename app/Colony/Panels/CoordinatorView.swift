import SwiftUI

/// Tell the factory's coordinator what you want, or ask it how things stand. A dashboard it
/// makes opens beside the conversation.
struct CoordinatorView: View {
    let store: Store

    var body: some View {
        GeometryReader { geo in
            let beside = geo.size.width >= 880
            let layout = beside ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                ChatView(store: store).frame(maxWidth: .infinity, maxHeight: .infinity)
                if let dashboard = store.dashboard {
                    Divider()
                    DashboardView(dashboard: dashboard, store: store)
                        .frame(width: beside ? geo.size.width * 0.58 : nil, height: beside ? nil : geo.size.height * 0.5)
                }
            }
        }
    }
}

private struct ChatView: View {
    let store: Store
    @Environment(\.theme) private var theme
    @State private var draft = ""
    @FocusState private var focused: Bool

    private var chat: Chat? { store.chat }

    var body: some View {
        VStack(spacing: 0) {
            if let directions = chat?.directions, !directions.isEmpty {
                standing(directions)
                Divider()
            }
            conversation
            VStack(alignment: .leading, spacing: 10) {
                if let error = store.chatError {
                    Text(error).font(.system(size: 12)).foregroundStyle(theme.failed)
                }
                FlowLayout(spacing: 6) {
                    ForEach(ideas, id: \.self) { idea in
                        Button(idea) { send(idea) }.buttonStyle(Outlined())
                    }
                }
                input
            }
            .column()
            .padding(.bottom, 18)
        }
        // Else the hidden terminal keeps the keyboard.
        .onAppear { focused = true }
    }

    private func standing(_ directions: [Chat.Direction]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Standing directions").font(.system(size: 11, weight: .semibold)).foregroundStyle(.dim)
            ForEach(directions) { direction in
                HStack(spacing: 8) {
                    Text(direction.text)
                    if let repo = direction.repo {
                        Text((repo as NSString).lastPathComponent).font(.system(size: 11)).foregroundStyle(.dim)
                    }
                    Spacer(minLength: 0)
                    CloseButton(label: "End this direction") { store.tell("end_direction", ["id": direction.id]) }
                }
                .font(.system(size: 13))
            }
        }
        .column()
        .padding(.vertical, 10)
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(chat?.messages ?? []) { MessageView(message: $0, store: store) }
                    if chat?.messages.isEmpty != false {
                        Text("Say what you want done, ask how things stand, or ask for a dashboard. Plans and merges stay yours to approve.")
                            .font(.system(size: 14)).foregroundStyle(.dim)
                    }
                    if chat?.thinking == true {
                        Text("Reading the factory…").font(.system(size: 13)).foregroundStyle(.dim)
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .column()
                .padding(.top, 20)
            }
            .defaultScrollAnchor(.bottom)
            .onChange(of: chat?.messages.last?.id) { withAnimation { proxy.scrollTo("end") } }
        }
    }

    private var input: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField(store.dashboard == nil ? "Ask, direct or request a dashboard" : "Change this dashboard, or ask anything",
                      text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .lineLimit(1...8)
                .focused($focused)
                .onSubmit { send(draft) }
                .padding(.vertical, 6)
                .accessibilityLabel("Message the coordinator")
            Button("Send") { send(draft) }
                .buttonStyle(.plain)
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 15)
                .padding(.vertical, 7)
                .foregroundStyle(theme.background)
                .background(theme.ink, in: .rect(cornerRadius: 7))
        }
        .padding(7)
        .padding(.leading, 7)
        .background(theme.fill(), in: .rect(cornerRadius: 11))
        .overlay { RoundedRectangle(cornerRadius: 11).stroke(theme.fill(0.2)) }
    }

    private var ideas: [String] {
        let staged = store.board.contains { $0.state == "staged" }
        return store.dashboard == nil
            ? ["Give me an update", "What needs me?", "Where does work get stuck?", "Show tokens by agent"]
            : ["Show tokens by agent", "What merged this week?"] + (staged ? ["Start everything staged"] : [])
    }

    /// The text stays if the daemon refuses it.
    private func send(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        Task {
            if await store.say(text), draft.trimmingCharacters(in: .whitespacesAndNewlines) == text { draft = "" }
        }
    }
}

private struct MessageView: View {
    let message: Chat.Message
    let store: Store
    @Environment(\.theme) private var theme

    var body: some View {
        if message.you {
            Text(message.text)
                .font(.system(size: 14))
                .lineSpacing(3)
                .textSelection(.enabled)
                .foregroundStyle(theme.onBubble)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(theme.bubble, in: .rect(cornerRadius: 12))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, 100)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                if !message.text.isEmpty {
                    Text(message.text).font(.system(size: 14)).lineSpacing(3).textSelection(.enabled)
                }
                decisions
                if let actions = message.actions { proposal(actions) }
                if let dashboard = message.dashboard {
                    Button { store.dashboard = dashboard } label: {
                        Label { Text(dashboard.name) } icon: {
                            Image(systemName: "chart.bar.xaxis").foregroundStyle(theme.chart)
                        }
                    }
                    .buttonStyle(Outlined(large: true))
                }
                ForEach(message.notes ?? [], id: \.self) {
                    Text($0).font(.system(size: 12)).foregroundStyle(.dim)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// As the work stands now, not as it was when the message came.
    @ViewBuilder private var decisions: some View {
        let ids = (message.show ?? []) + (message.staged ?? [])
        // Putting one aside hides it here, until a later message brings it up again.
        let cards = store.board.filter { work in
            guard ids.contains(work.id), let ask = work.ask else { return false }
            return !store.dismissing.contains(ask.address) && (work.dismissed ?? 0) <= message.at
        }
        if !cards.isEmpty || message.show != nil {
            VStack(spacing: 0) {
                ForEach(cards) { work in
                    DecisionRow(work: work, store: store)
                    if work.id != cards.last?.id { Divider() }
                }
                if cards.isEmpty {
                    Text("Nothing is waiting for you now.")
                        .font(.system(size: 13)).foregroundStyle(.dim)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
            }
            .background(theme.fill(0.055), in: .rect(cornerRadius: 10))
        }
    }

    @ViewBuilder private func proposal(_ actions: [Chat.Action]) -> some View {
        if let yes = message.yes {
            ForEach(Array((yes ? message.results : ["Left as it was."]).enumerated()), id: \.offset) {
                Text($1).font(.system(size: 13)).foregroundStyle(.dim)
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(actions.enumerated()), id: \.offset) { _, action in
                    Text(action.text)
                    if let detail = action.detail {
                        Text(detail).font(.system(size: 12)).foregroundStyle(.dim).padding(.bottom, 4)
                    }
                }
                .textSelection(.enabled)
                if store.deciding.contains(message.id) {
                    Text("Sending…").font(.system(size: 12)).foregroundStyle(.dim)
                } else {
                    HStack(spacing: 6) {
                        Button(message.yesLabel) { store.decide(message, yes: true) }.buttonStyle(Pill(prominent: true))
                        Button("Not now") { store.decide(message, yes: false) }.buttonStyle(Pill())
                    }
                    .padding(.top, 4)
                }
            }
            .font(.system(size: 13))
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.needsYouFill.opacity(0.11), in: .rect(cornerRadius: 10))
        }
    }
}

/// One piece of work that waits on you, with the likely answer.
private struct DecisionRow: View {
    let work: WorkItem
    let store: Store
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 12) {
            StateDot(state: work.colorState, gate: work.column?.isGate == true)
            VStack(alignment: .leading, spacing: 2) {
                Text(work.title).font(.system(size: 13, weight: .medium))
                Text(work.fact.isEmpty ? "Staged in \(work.repoName)" : work.fact)
                    .font(.system(size: 12))
                    .foregroundStyle(work.colorState == "waiting" ? theme.dim : theme.color(work.colorState))
                if work.state == "staged", !work.brief.isEmpty {
                    Text(work.brief).font(.system(size: 12)).foregroundStyle(.dim).lineLimit(4)
                }
                if let error = work.ask.flatMap({ store.failed[$0.address] }) {
                    Text(error).font(.system(size: 11)).foregroundStyle(theme.failed)
                }
            }
            Spacer(minLength: 0)
            if let ask = work.ask, store.pending[ask.address] != nil {
                Text("Sending…").font(.system(size: 12)).foregroundStyle(.dim)
            } else {
                Button("Details") { store.select(work: work.id) }.buttonStyle(Pill())
                if let ask = work.ask, let first = ask.options.first {
                    Button(first.capitalized) { store.answer(ask.address, with: first) }
                        .buttonStyle(Pill(prominent: work.state != "staged"))
                }
                if let ask = work.ask {
                    CloseButton(label: "Dismiss. It stays on the board.", size: 22) { store.dismiss(ask.address) }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}

struct CloseButton: View {
    let label: String
    var size: CGFloat = 28
    let action: () -> Void

    var body: some View {
        Button(action: action) { Image(systemName: "xmark").frame(width: size, height: size).contentShape(.rect) }
            .buttonStyle(.plain)
            .foregroundStyle(.dim)
            .help(label)
            .accessibilityLabel(label)
    }
}

private struct Outlined: ButtonStyle {
    /// A block rather than a pill.
    var large = false
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        let shape = large ? AnyShape(.rect(cornerRadius: 9)) : AnyShape(.capsule(style: .circular))
        configuration.label
            .font(.system(size: large ? 13 : 12, weight: large ? .semibold : .regular))
            .padding(.horizontal, 12)
            .padding(.vertical, large ? 10 : 6)
            .overlay { shape.stroke(theme.fill(0.16)) }
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(shape)
    }
}

private extension View {
    /// The conversation's width, centred.
    func column() -> some View {
        frame(maxWidth: 720, alignment: .leading).padding(.horizontal, 20).frame(maxWidth: .infinity)
    }
}
