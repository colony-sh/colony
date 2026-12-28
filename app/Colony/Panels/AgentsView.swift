import SwiftUI

/// The agents and the factory line. Click an agent to see it in the right column, and again
/// for the feed; click a piece of work to see it on the board.
struct AgentsView: View {
    @Environment(\.theme) private var theme
    let store: Store
    @State private var filing = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                Section {
                    ForEach(store.agents) { agent in
                        let selected = store.selectedAgent == agent.name
                        AgentRow(agent: agent)
                            .background(selected ? theme.accent.opacity(0.25) : .clear, in: .rect(cornerRadius: 6))
                            .padding(.horizontal, 6)
                            .contentShape(.rect)
                            .onTapGesture { store.select(agent: selected ? nil : agent.name) }
                    }
                } header: {
                    PanelTitle(text: "AGENTS")
                }
                // On the other screens the line has its own view.
                if let work = store.work, store.screen == .terminal { factory(work) }
            }
        }
        .sheet(isPresented: $filing) { FileWorkView(store: store) }
    }

    private func factory(_ work: [WorkItem]) -> some View {
        Section {
            if work.isEmpty {
                Text("Nothing on the line.")
                    .font(.system(size: 11))
                    .foregroundStyle(.dim)
                    .padding(.horizontal, 12)
            }
            ForEach(WorkItem.board(work)) { item in
                WorkRow(work: item)
                    .padding(.horizontal, 6)
                    .contentShape(.rect)
                    .onTapGesture { store.select(work: item.id) }
            }
        } header: {
            HStack {
                PanelTitle(text: "FACTORY")
                Button { filing = true } label: { Image(systemName: "plus") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.dim)
                    .help("File work")
                    .accessibilityLabel("File work")
                    .padding(.trailing, 12)
            }
            .background(theme.background)
        }
    }
}

private struct WorkRow: View {
    let work: WorkItem

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            StateDot(state: work.colorState, gate: work.column?.isGate == true)
            VStack(alignment: .leading, spacing: 2) {
                Text(work.title).font(.system(size: 13, weight: .medium)).lineLimit(2)
                Text(work.detail).font(.system(size: 11)).foregroundStyle(.dim)
            }
            Spacer(minLength: 0)
            Text("\(work.id)").font(.system(size: 11)).foregroundStyle(.dim)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .opacity(work.isFinished ? 0.45 : 1)
    }
}

private struct AgentRow: View {
    @Environment(\.theme) private var theme
    let agent: Agent

    private var waiting: Int { agent.openAsks.count + agent.proposedNotes.count }

    private var detail: String {
        if let beat = agent.nextBeat, !agent.isRetired {
            return "\(agent.state) · next \(shortTime(Date(timeIntervalSince1970: Double(beat) / 1000)))"
        }
        return agent.state
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            StateDot(state: agent.state)
            VStack(alignment: .leading, spacing: 2) {
                Text(agent.name).font(.system(size: 13, weight: .medium))
                Text(detail).font(.system(size: 11)).foregroundStyle(.dim)
            }
            Spacer(minLength: 0)
            if waiting > 0 {
                Text("\(waiting)")
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 6)
                    .background(theme.needsYouFill.opacity(0.25), in: .capsule)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .opacity(agent.isRetired ? 0.45 : 1)
    }
}
