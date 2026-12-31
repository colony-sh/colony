import SwiftUI

/// One agent's session, over the screen it was opened from: what it was told, what it said,
/// each command it ran and what came back. It follows a run that is going on. Esc closes it.
struct SessionView: View {
    let address: String
    let store: Store
    @Environment(\.theme) private var theme
    @State private var session = Session()
    /// Set by the first page: whether to start at the end.
    @State private var follows: Bool?
    @State private var position = ScrollPosition()
    /// The end shows, so what comes next is scrolled to. Unfolding an entry or scrolling up ends that.
    @State private var atEnd = false
    @State private var error: String?
    @FocusState private var focused: Bool

    private var agent: String { address.split(separator: "/").dropFirst(3).first.map(String.init) ?? "" }
    /// The agent is at it as the daemon last told: a run that waited for your answer goes on.
    private var running: Bool { store.agents.first { $0.name == agent }?.state == "running" }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                StateDot(state: session.live ? "running" : "idle")
                Text(agent).font(.system(size: 13, weight: .semibold))
                Text("run \(RunSummary.runNumber(address) ?? 0)\(follows == nil ? "" : session.live ? " · running" : " · ended")")
                    .font(.system(size: 12)).foregroundStyle(.dim)
                Spacer(minLength: 0)
                CloseButton(label: "Close session", size: 24) { store.closeSession() }
            }
            .padding(.horizontal, 16)
            .frame(height: 40)
            Divider()
            if let error {
                Text(error).font(.system(size: 12)).foregroundStyle(theme.failed)
                    .padding(.horizontal, 16).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
            }
            if let follows { transcript(follows) } else { Spacer(minLength: 0) }
        }
        .background(theme.background)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onAppear { focused = true }
        .onKeyPress(.escape) { store.closeSession(); return .handled }
        .task(id: running) { await follow() }
    }

    private func transcript(_ follows: Bool) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                if let note {
                    Text(note).font(.system(size: 12)).foregroundStyle(.dim)
                }
                ForEach(session.entries) { SessionEntry(entry: $0, live: session.live) }
                if session.live, session.entries.last.map({ $0.kind != .call || $0.output != nil }) ?? true {
                    Text("Waiting for the model…").font(.system(size: 12)).foregroundStyle(.dim)
                }
            }
            .frame(maxWidth: 860, alignment: .leading)
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(follows ? .bottom : .top, for: .initialOffset)
        .scrollPosition($position)
        .onScrollGeometryChange(for: Bool.self) { $0.visibleRect.maxY >= $0.contentSize.height - 20 } action: { atEnd = $1 }
    }

    private var note: String? {
        if session.isPrivate { return "This agent's runs are private, so no session is kept." }
        if session.fromLog, !session.entries.isEmpty {
            return "This run is from before sessions were kept. Its commands come first, then everything it said."
        }
        return session.entries.isEmpty && !session.live ? "Nothing was kept of this run. It may have stopped before it reached the model." : nil
    }

    /// Reads what there is, then what is new every second until the run ends.
    private func follow() async {
        while !Task.isCancelled {
            var pause = Duration.seconds(1)
            do {
                let page = try await store.session(address, after: session.next)
                // Closed, or started again, while it was on its way.
                if Task.isCancelled { return }
                let stay = follows == true && atEnd && !page.entries.isEmpty
                session.add(page)
                if stay { position.scrollTo(edge: .bottom) }
                error = nil
                if page.more { continue }
                if follows == nil { follows = page.live }
                if !page.live { return }
            } catch {
                if Task.isCancelled { return }
                self.error = String(describing: error)
                pause = .seconds(3)
            }
            try? await Task.sleep(for: pause)
        }
    }
}

private struct SessionEntry: View {
    let entry: Session.Entry
    let live: Bool
    @Environment(\.theme) private var theme
    @State private var open = false

    var body: some View {
        switch entry.kind {
        case .text:
            Text(entry.text).font(.system(size: 13)).lineSpacing(3).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .system: folded("Instructions\(entry.name.isEmpty ? "" : " for \(entry.name)")")
        case .user: folded("What it was told")
        case .thinking: folded("Thinking")
        case .call: call
        case .end:
            Text(["Ended \(shortTime(entry.at))", entry.text.isEmpty ? nil : entry.text].compactMap { $0 }.joined(separator: ": "))
                .font(.system(size: 12))
                .foregroundStyle(entry.failed ? theme.failed : theme.dim)
                .textSelection(.enabled)
        }
    }

    private func folded(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { open.toggle() } label: {
                HStack(spacing: 6) {
                    Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: 9, weight: .semibold)).frame(width: 10)
                    Text(title).font(.system(size: 12, weight: .semibold))
                    if !open { Text(entry.text.split(separator: "\n").first ?? "").font(.system(size: 12)).lineLimit(1) }
                }
                .foregroundStyle(.dim)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(open ? "Folds it" : "Shows all of it")
            if open {
                Text(entry.text).font(.system(size: 12)).foregroundStyle(.dim).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 16)
            }
        }
    }

    private static let shortLines = 12

    private var call: some View {
        let lines = (entry.output ?? "").split(separator: "\n", omittingEmptySubsequences: false)
        let long = lines.count > Self.shortLines
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(entry.name == "shell" ? "$" : entry.name).foregroundStyle(.dim)
                Text(entry.text).lineLimit(open ? nil : Self.shortLines).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(shortTime(entry.at)).font(.system(size: 11)).foregroundStyle(.dim)
            }
            if entry.output == nil {
                Text(live ? "Running…" : "No result: the run ended first.").foregroundStyle(.dim)
            } else if !lines.isEmpty, entry.output != "" {
                Divider()
                // The end of an output says how it went.
                Text(open || !long ? entry.output ?? "" : lines.suffix(Self.shortLines).joined(separator: "\n"))
                    .foregroundStyle(entry.failed ? theme.failed : theme.dim)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if long || entry.text.split(separator: "\n").count > Self.shortLines {
                Button(open ? "Show less" : long ? "Show all \(lines.count) lines" : "Show all") { open.toggle() }
                    .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(theme.link)
            }
        }
        .font(.system(size: 12, design: .monospaced))
        .padding(10)
        .background(theme.fill(0.05), in: .rect(cornerRadius: 8))
    }
}
