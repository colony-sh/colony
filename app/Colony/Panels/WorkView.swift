import SwiftUI

extension WorkItem {
    /// The agent or report state with the same meaning, for its colour.
    var colorState: String {
        if state == "stuck" { return "blocked" }
        if ask != nil { return "needs_you" }
        return active != nil ? "running" : "waiting"
    }
}

/// One piece of work: where it stands, the question it waits on, its plan and diff, its history.
struct WorkView: View {
    let work: WorkItem
    let store: Store

    /// The report with its open question, or the newest one about it.
    private var report: Report? {
        (store.needsYou + store.feed).first { $0.address == work.address }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8, pinnedViews: [.sectionHeaders]) {
                Section {
                    details
                    if let report {
                        ReportCard(report: report, urgent: work.ask != nil, selected: nil, store: store)
                        // A staged item's report repeats its brief, which is above.
                        if !report.body.isEmpty, work.state != "staged" { text(report.body) }
                    }
                    history
                } header: {
                    HStack {
                        PanelTitle(text: "WORK \(work.id)")
                        Button { store.select(work: nil) } label: { Image(systemName: "xmark") }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .help("Back to the feed")
                            .accessibilityLabel("Back to the feed")
                            .padding(.trailing, 12)
                    }
                    .background(.background)
                }
            }
            .padding(.bottom, 12)
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(work.title).font(.system(size: 13, weight: .medium))
            HStack(spacing: 6) {
                Circle().fill(stateColor(work.colorState)).frame(width: 7, height: 7)
                Text(work.detail)
            }
            .font(.system(size: 12))
            Text("\(work.branch) into \(work.base) of \((work.repo as NSString).lastPathComponent)")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .help(work.repo)
            if let source = work.source {
                Text("found in \(source)").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
            }
            if !work.brief.isEmpty {
                Text(work.brief).font(.system(size: 12)).foregroundStyle(.secondary).textSelection(.enabled)
            }
            if work.hasPlan || work.hasDiff {
                HStack(spacing: 6) {
                    if work.hasPlan { Button("Plan") { store.open(work.address + "/plan") } }
                    if work.hasDiff { Button("Diff") { store.open(work.address + "/diff") } }
                }
                .controlSize(.small)
            }
        }
        .modifier(Panel())
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("HISTORY").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            ForEach(Array(work.history.enumerated().reversed()), id: \.offset) { _, step in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(step.state.replacingOccurrences(of: "_", with: " "))
                        Text(step.why).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Text(shortTime(Date(timeIntervalSince1970: Double(step.at) / 1000))).foregroundStyle(.tertiary)
                }
                .font(.system(size: 11))
            }
        }
        .modifier(Panel())
    }

    private func text(_ body: String) -> some View {
        Text(body).font(.system(size: 12)).textSelection(.enabled).modifier(Panel())
    }
}

private struct Panel: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.04), in: .rect(cornerRadius: 8))
            .padding(.horizontal, 10)
    }
}

/// Files work: what to do, any detail, and the repository. The text stays if the daemon
/// refuses it.
struct FileWorkView: View {
    let store: Store
    @Environment(\.dismiss) private var dismiss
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
            TextField("What to do", text: $title)
            TextField("Details for the planner (optional)", text: $brief, axis: .vertical).lineLimit(4...10)
            HStack {
                TextField("Repository folder", text: $repo)
                Button("Choose…") { choosing = true }
            }
            Text("It starts from the last commit on the branch that is checked out there. The plan comes to you first.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            if let error { Text(error).font(.system(size: 11)).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("File", action: file).keyboardShortcut(.defaultAction).disabled(!ready)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(16)
        .frame(width: 440)
        .onAppear { repo = store.work?.max { $0.id < $1.id }?.repo ?? "" }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { repo = url.path }
        }
    }

    private func file() {
        sending = true
        Task {
            error = await store.file(title: title, brief: brief, repo: (repo as NSString).expandingTildeInPath)
            sending = false
            if error == nil { dismiss() }
        }
    }
}
