import SwiftUI

/// Click an agent to see its workstream in the right column; click it again for the feed.
struct AgentsView: View {
    let store: Store

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                Section {
                    ForEach(store.agents) { agent in
                        let selected = store.selectedAgent == agent.name
                        AgentRow(agent: agent)
                            .background(selected ? Color.accentColor.opacity(0.25) : .clear, in: .rect(cornerRadius: 6))
                            .padding(.horizontal, 6)
                            .contentShape(.rect)
                            .onTapGesture { store.select(agent: selected ? nil : agent.name) }
                    }
                } header: {
                    PanelTitle(text: "AGENTS")
                }
            }
        }
    }
}

private struct AgentRow: View {
    let agent: Agent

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
            Circle().fill(stateColor(agent.state)).frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 2) {
                Text(agent.name).font(.system(size: 13, weight: .medium))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if waiting > 0 {
                Text("\(waiting)")
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 6)
                    .background(.orange.opacity(0.25), in: .capsule)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .opacity(agent.isRetired ? 0.45 : 1)
    }
}
