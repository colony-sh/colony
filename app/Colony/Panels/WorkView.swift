import AppKit
import SwiftUI

extension WorkItem {
    /// The agent or report state with the same meaning, for its colour.
    var colorState: String {
        if state == "stuck" { return "blocked" }
        if ask != nil { return state == "staged" ? "waiting" : "needs_you" }
        return active != nil ? "running" : "waiting"
    }
}

/// One piece of work, under the board: the decision it waits on, its plan, diff and history,
/// and what it is checked with.
struct WorkDetails: View {
    enum Tab: String, CaseIterable { case plan = "Plan", diff = "Diff", sessions = "Sessions", history = "History" }

    let work: WorkItem
    let store: Store
    @Binding var revising: Bool
    @Environment(\.theme) private var theme
    @State private var tab: Tab
    @State private var diff: Opened?
    @State private var words = ""

    init(work: WorkItem, store: Store, revising: Binding<Bool>) {
        self.work = work
        self.store = store
        _revising = revising
        _tab = State(initialValue: work.state == "merge_gate" ? .diff : work.state == "stuck" ? .history : .plan)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            ScrollView { standing }.frame(maxWidth: 340)
            VStack(alignment: .leading, spacing: 10) {
                Picker("Show", selection: $tab) {
                    ForEach(Tab.allCases, id: \.self) { Text($0 == .diff && work.madeBy.writes ? "Text" : $0.rawValue) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                shown.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            if let plan = work.plan { ScrollView { proof(plan) }.frame(maxWidth: 340) }
        }
        .padding(16)
        .padding(.trailing, 20)
        .background(theme.panel)
        .overlay(alignment: .topTrailing) {
            Button { store.select(work: nil) } label: { Image(systemName: "xmark").frame(width: 28, height: 28).contentShape(.rect) }
                .buttonStyle(.plain)
                .foregroundStyle(.dim)
                .help("Close details")
                .accessibilityLabel("Close details")
                .padding(6)
        }
        // A new step can bring a new diff.
        .task(id: "\(tab) \(work.history.count)") {
            if tab == .diff, work.hasDiff { diff = await store.resolve(work.address + "/diff") }
        }
    }

    // MARK: Where it stands

    private var standing: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(work.title).font(.system(size: 17, weight: .semibold)).textSelection(.enabled)
                Text(origin).font(.system(size: 12)).foregroundStyle(.dim).help(work.repo)
            }
            if let ask = work.ask {
                decision(ask)
            } else {
                HStack(spacing: 8) {
                    StateDot(state: work.colorState)
                    Text(work.isFinished ? work.detail.capitalized : "\(work.column?.title(work.madeBy) ?? ""): \(work.fact.lowercased())")
                        .font(.system(size: 13))
                    if let run = work.liveRun {
                        Spacer(minLength: 0)
                        Button("Watch") { store.session = run.address }.buttonStyle(Pill())
                            .help("Follow the agent's session as it works")
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.fill(), in: .rect(cornerRadius: 9))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var origin: String {
        ["#\(work.id)", work.sourceName, "\(work.branch) into \(work.base) of \(work.repoName)"]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// What the gate has to say for itself. The plan's own report repeats the plan, and a
    /// staged item's its brief: both are beside it.
    private var evidence: String {
        switch work.state {
        case "plan_gate": "The \(work.madeBy.maker) starts when you approve. It gets the spec and the checks, not the scenarios."
        case "staged": "Nothing runs until you start it."
        default: (store.needsYou + store.feed).first { $0.address == work.address }?.body ?? ""
        }
    }

    private func decision(_ ask: WorkItem.OpenQuestion) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(ask.question).font(.system(size: 14, weight: .semibold))
            if !evidence.isEmpty {
                Text(evidence).font(.system(size: 12)).foregroundStyle(.dim).textSelection(.enabled)
            }
            if store.pending[ask.address] != nil {
                Text("Sending…").font(.system(size: 12)).foregroundStyle(.dim)
            } else if revising || ask.options.isEmpty {
                TextField("What should change?", text: $words, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 13))
                    .lineLimit(3...6)
                HStack(spacing: 6) {
                    Button("Send to the planner") { revise(ask) }
                        .buttonStyle(Pill(prominent: true))
                        .disabled(trimmed.isEmpty)
                    if !ask.options.isEmpty { Button("Cancel") { revising = false }.buttonStyle(Pill()) }
                }
            } else {
                HStack(spacing: 6) {
                    ForEach(Array(ask.options.enumerated()), id: \.offset) { index, option in
                        Button("\(index + 1)  \(option.capitalized)") { store.decide(work, option, revising: $revising) }
                            .buttonStyle(Pill(prominent: index == 0))
                    }
                }
            }
            if let error = store.failed[ask.address] {
                Text(error).font(.system(size: 11)).foregroundStyle(theme.failed)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(work.state == "staged" ? theme.fill() : theme.needsYouFill.opacity(0.11), in: .rect(cornerRadius: 9))
    }

    private var trimmed: String { words.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func revise(_ ask: WorkItem.OpenQuestion) {
        store.answer(ask.address, with: ask.options.isEmpty ? trimmed : "revise: \(trimmed)")
        revising = false
        words = ""
    }

    // MARK: Plan, diff and history

    @ViewBuilder private var shown: some View {
        switch tab {
        case .plan:
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let plan = work.plan {
                        Text(plan.spec)
                    } else {
                        if !work.brief.isEmpty { Text(work.brief) }
                        Text(work.state == "staged" ? "The planner writes a spec once you start it." : "No spec yet.")
                            .foregroundStyle(.dim)
                    }
                }
                .font(.system(size: 13))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .diff:
            if work.madeBy.writes, let diff, diff.error == nil, let files = WrittenFile.read(diff.lines) {
                ScrollView { written(files) }
            } else if let diff, diff.error == nil {
                ScrollView([.vertical, .horizontal]) { EvidenceLines(opened: diff).padding(8) }
                    .background(theme.background, in: .rect(cornerRadius: 8))
            } else {
                Text(work.hasDiff ? diff?.error ?? "Loading…" : work.madeBy.writes ? "Nothing written yet." : "Nothing built yet.")
                    .font(.system(size: 13)).foregroundStyle(.dim)
            }
        case .sessions:
            if let runs = work.runs, !runs.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) { ForEach(runs.reversed()) { session($0) } }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                Text(work.runs == nil ? "This colonyd is too old to show sessions. Update it first." : "No agent has worked on it yet.")
                    .font(.system(size: 13)).foregroundStyle(.dim)
            }
        case .history:
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(work.history.enumerated().reversed()), id: \.offset) { _, step in
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(step.state.replacingOccurrences(of: "_", with: " ")) · \(shortTime(Date(timeIntervalSince1970: Double(step.at) / 1000)))")
                                .font(.system(size: 11)).foregroundStyle(.dim)
                            Text(step.why).font(.system(size: 13)).textSelection(.enabled)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func session(_ run: WorkItem.Run) -> some View {
        Button { store.session = run.address } label: {
            HStack(spacing: 8) {
                StateDot(state: run.ended == nil ? "running" : run.outcome == "missed" ? "blocked" : "idle")
                VStack(alignment: .leading, spacing: 1) {
                    Text(run.line).font(.system(size: 13))
                    Text("\(run.agent) · \(shortTime(Date(timeIntervalSince1970: Double(run.at) / 1000)))")
                        .font(.system(size: 11)).foregroundStyle(.dim)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(.dim)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens its session")
    }

    /// The new files as a reader gets them, each ready to copy to where it goes out.
    private func written(_ files: [WrittenFile]) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(files) { file in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(file.path).font(.system(size: 11, weight: .semibold)).foregroundStyle(.dim)
                        Button("Copy") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(file.text, forType: .string)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.link)
                        .accessibilityLabel("Copy \(file.path)")
                    }
                    Text(file.text).font(.system(size: 13)).lineSpacing(3).textSelection(.enabled)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func proof(_ plan: WorkItem.Plan) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Checks, run by the daemon").font(.system(size: 11, weight: .semibold)).foregroundStyle(.dim)
            ForEach(plan.checks, id: \.self) { mark($0, passed: work.checksPassed, mono: true) }
            Text("Scenarios, hidden from the \(work.madeBy.maker)").font(.system(size: 11, weight: .semibold)).foregroundStyle(.dim)
                .padding(.top, 8)
            ForEach(plan.scenarios, id: \.self) { mark($0, passed: work.scenariosPassed, mono: false) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func mark(_ text: String, passed: Bool, mono: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(passed ? "✓" : "·").foregroundStyle(passed ? theme.running : theme.idle)
                .accessibilityLabel(passed ? "passed" : "not run yet")
            Text(text).font(.system(size: 12, design: mono ? .monospaced : .default)).textSelection(.enabled)
        }
    }
}

extension Store {
    /// Answers a piece of work's question. Revise asks for your words first, and a drop can
    /// be taken back for a moment.
    func decide(_ work: WorkItem, _ option: String, revising: Binding<Bool>) {
        guard let ask = work.ask else { return }
        switch option {
        case "revise":
            select(work: work.id)
            revising.wrappedValue = true
        case "drop": drop(work)
        default: answer(ask.address, with: option)
        }
    }
}

/// The app's small rounded button; the prominent one is what you most likely want.
struct Pill: ButtonStyle {
    var prominent = false
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .fixedSize()
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .foregroundStyle(prominent ? theme.onNeedsYou : theme.ink)
            .background(prominent ? theme.needsYouFill : theme.fill(0.13), in: .capsule)
            .opacity(!enabled ? 0.4 : configuration.isPressed ? 0.7 : 1)
            .contentShape(.capsule)
    }
}

/// Files work: what to do, any detail, and the repository. The text stays if the daemon
/// refuses it.
struct FileWorkView: View {
    let store: Store
    @State var factory: Factory = .software
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @State private var title = ""
    @State private var brief = ""
    @State private var repo = ""
    @State private var choosing = false
    @State private var sending = false
    @State private var error: String?

    private var ready: Bool {
        !sending && !repo.isEmpty && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("File work").font(.system(size: 13, weight: .semibold))
            if store.factories.count > 1 {
                Picker("Factory", selection: $factory) {
                    ForEach(store.factories) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text(factory.makes).font(.system(size: 11)).foregroundStyle(.dim)
            }
            TextField(factory.prompt, text: $title)
            TextField("Details for the planner (optional)", text: $brief, axis: .vertical).lineLimit(4...10)
            HStack {
                TextField("Repository folder", text: $repo)
                Button("Choose…") { choosing = true }
            }
            Text("It starts from the last commit on the branch that is checked out there. The plan comes to you first.")
                .font(.system(size: 11))
                .foregroundStyle(.dim)
            if let error { Text(error).font(.system(size: 11)).foregroundStyle(theme.failed) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("File", action: file).keyboardShortcut(.defaultAction).disabled(!ready)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(16)
        .frame(width: 440)
        .onAppear { repo = store.repos.first ?? "" }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { repo = url.path }
        }
    }

    private func file() {
        sending = true
        Task {
            error = await store.file(title: title, brief: brief, repo: (repo as NSString).expandingTildeInPath, factory: factory)
            sending = false
            if error == nil { dismiss() }
        }
    }
}
