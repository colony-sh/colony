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
                if store.known != nil { ProjectsSection(store: store) }
                if store.chat != nil { coordinator }
                if store.projects.isEmpty {
                    agents("AGENTS", store.agents)
                } else {
                    agents("AGENTS", store.ownAgents.filter { store.isHere(store.home(agent: $0.name)) })
                    agents("SHARED BY EVERY PROJECT", store.sharedAgents)
                }
                // On the other screens the line has its own view.
                if store.work != nil, store.screen == .terminal { factory(store.board) }
                if let kept = store.chat?.dashboards, !kept.isEmpty { dashboards(kept) }
            }
        }
        .sheet(isPresented: $filing) { FileWorkView(store: store) }
    }

    private func agents(_ title: String, _ agents: [Agent]) -> some View {
        Section {
            if agents.isEmpty, !store.projects.isEmpty {
                Text(store.scope == nil ? "None yet." : "None in this project.")
                    .font(.system(size: 11)).foregroundStyle(.dim).padding(.horizontal, 12)
            }
            ForEach(agents) { agent in
                let selected = store.selectedAgent == agent.name
                AgentRow(agent: agent, project: agent.onWork == true ? nil : store.projectTag(store.home(agent: agent.name)))
                    .background(selected ? theme.accent.opacity(0.25) : .clear, in: .rect(cornerRadius: 6))
                    .padding(.horizontal, 6)
                    .contentShape(.rect)
                    .onTapGesture { store.select(agent: selected ? nil : agent.name) }
            }
        } header: {
            PanelTitle(text: title)
        }
    }

    private var coordinator: some View {
        Button { store.show(.coordinator) } label: {
            HStack(spacing: 10) {
                Image(systemName: "bubble.left").font(.system(size: 15))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Coordinator").font(.system(size: 13, weight: .semibold))
                    Text("Ask, direct or get an update").font(.system(size: 11)).foregroundStyle(.dim).lineLimit(1)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(store.screen == .coordinator ? theme.accent.opacity(0.2) : theme.fill(0.08), in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
        .padding(.top, 10)
        .accessibilityAddTraits(store.screen == .coordinator ? .isSelected : [])
    }

    private func dashboards(_ kept: [Dashboard]) -> some View {
        Section {
            ForEach(kept, id: \.name) { dashboard in
                let selected = store.screen == .coordinator && store.dashboard == dashboard
                Button {
                    store.dashboard = dashboard
                    store.show(.coordinator)
                } label: {
                    Text(dashboard.name)
                        .font(.system(size: 13))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 7)
                        .background(selected ? theme.fill(0.1) : .clear, in: .rect(cornerRadius: 6))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 6)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        } header: {
            PanelTitle(text: "DASHBOARDS")
        }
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
    /// Its project, where that is not plain.
    let project: String?

    private var waiting: Int { agent.openAsks.count + agent.proposedNotes.count }

    private var detail: String {
        // The morning job fires it; its own beat is a month away.
        if agent.name == "mirror", agent.state == "sleeping" { return "sleeping · mornings at 06:50" }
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
                if let project { Text(project).font(.system(size: 11)).foregroundStyle(.dim).lineLimit(1) }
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
