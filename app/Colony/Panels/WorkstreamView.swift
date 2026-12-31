import SwiftUI

/// One agent's workstream: what it is set up to do, then every run, newest first.
struct WorkstreamView: View {
    @Environment(\.theme) private var theme
    let agent: Agent
    let store: Store

    var body: some View {
        let runs = RunSummary.build(
            events: store.agentEvents,
            reports: (store.needsYou + store.feed).filter { $0.agent == agent.name })
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8, pinnedViews: [.sectionHeaders]) {
                Section {
                    if agent.name != "mirror" { details }
                    if agent.name == "mirror" {
                        // Its own controls: launchd fires it, not its beat; a message would be kept in the log, and a retired name is gone for good.
                        MirrorPanel(agent: agent, mirror: store.mirror, isOn: store.mirrorIsOn)
                    } else if !agent.isRetired { AgentControls(agent: agent, store: store) }
                    ForEach(runs) { RunRow(run: $0, agent: agent, store: store) }
                } header: {
                    HStack {
                        PanelTitle(text: agent.name.uppercased())
                        Button { store.select(agent: nil) } label: { Image(systemName: "xmark") }
                            .buttonStyle(.plain)
                            .foregroundStyle(.dim)
                            .help("Back to the feed")
                            .padding(.trailing, 12)
                    }
                    .background(theme.background)
                }
            }
            .padding(.bottom, 12)
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                StateDot(state: agent.state)
                Text(summary)
            }
            .font(.system(size: 12))
            if !agent.grants.isEmpty {
                FlowLayout(spacing: 4) {
                    ForEach(agent.grants, id: \.self) { host in
                        Text(host)
                            .font(.system(size: 11, design: .monospaced))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(theme.fill(0.06), in: .rect(cornerRadius: 4))
                    }
                }
            }
            if !agent.notes.isEmpty {
                Text("NOTES").font(.system(size: 10, weight: .semibold)).foregroundStyle(.dim)
                ForEach(agent.notes, id: \.self) { note in
                    Text(note).font(.system(size: 12)).foregroundStyle(.dim)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.fill(0.04), in: .rect(cornerRadius: 8))
        .padding(.horizontal, 10)
    }

    private var summary: String {
        var parts = [agent.state]
        if let every = agent.everySecs { parts.append(every % 86400 == 0 ? "every \(every / 86400)d" : "every \(every / 60)m") }
        if let beat = agent.nextBeat, !agent.isRetired {
            parts.append("next \(shortTime(Date(timeIntervalSince1970: Double(beat) / 1000)))")
        }
        parts.append(agent.runs == 1 ? "1 run" : "\(agent.runs) runs")
        return parts.joined(separator: " · ")
    }
}

/// Pause, resume, run now and retire, and a message for the next run. Return sends the
/// message; Retire asks once more in place.
private struct AgentControls: View {
    @Environment(\.theme) private var theme
    let agent: Agent
    let store: Store

    @State private var message = ""
    @State private var sending = false
    @State private var confirmRetire = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if agent.state == "sleeping" { button("Run now", "run") }
                if agent.state == "paused" {
                    button("Resume", "resume")
                } else {
                    button("Pause", "pause")
                }
                Spacer(minLength: 0)
                if confirmRetire {
                    Text("Stop for good?").font(.system(size: 11)).foregroundStyle(.dim)
                    button("Retire", "retire", role: .destructive)
                    Button("Cancel") { confirmRetire = false }
                } else {
                    Button("Retire…") { confirmRetire = true }
                }
            }
            .controlSize(.small)
            TextField("Message for the next run", text: $message, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
                .lineLimit(1...4)
                .disabled(sending)
                .onSubmit(send)
            if let waiting = agent.messages, !waiting.isEmpty {
                Text("WAITING FOR THE NEXT RUN").font(.system(size: 10, weight: .semibold)).foregroundStyle(.dim)
                ForEach(Array(waiting.enumerated()), id: \.offset) { _, text in
                    Text(text).font(.system(size: 12)).foregroundStyle(.dim)
                }
            }
            if let error = store.controlError {
                Text(error).font(.system(size: 11)).foregroundStyle(theme.failed)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.fill(0.04), in: .rect(cornerRadius: 8))
        .padding(.horizontal, 10)
        .onChange(of: agent.name) {
            message = ""
            confirmRetire = false
        }
    }

    private func button(_ title: String, _ method: String, role: ButtonRole? = nil) -> some View {
        Button(title, role: role) {
            confirmRetire = false
            Task { await store.control(method, agent: agent.name) }
        }
    }

    private func send() {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        sending = true
        Task {
            // The text stays in the box if the daemon refuses it.
            if await store.control("message", agent: agent.name, message: text) { message = "" }
            sending = false
        }
    }
}

private struct RunRow: View {
    @Environment(\.theme) private var theme
    let run: RunSummary
    let agent: Agent
    let store: Store

    private var detail: String? {
        var parts: [String] = []
        if let duration = run.duration { parts.append(duration) }
        if run.diffs > 0 { parts.append(run.diffs == 1 ? "1 diff" : "\(run.diffs) diffs") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        if let report = run.report {
            ReportCard(report: report, urgent: false, selected: nil, store: store, detail: detail)
        } else {
            // No report: an idle run, or one still going.
            HStack(spacing: 6) {
                StateDot(state: run.answered == nil ? "running" : "idle")
                Text(["run \(run.run)", run.answered == nil ? "running" : "idle", detail].compactMap { $0 }.joined(separator: " · "))
                Spacer(minLength: 0)
                if agent.name != "mirror" {
                    Button("Session") { store.session = "\(agent.address)/run/\(run.run)" }
                        .buttonStyle(.plain).foregroundStyle(theme.link)
                }
                if let fired = run.fired { Text(shortTime(fired)).foregroundStyle(.dim) }
            }
            .font(.system(size: 11))
            .foregroundStyle(.dim)
            .padding(.horizontal, 20)
            .padding(.vertical, 4)
        }
    }
}
