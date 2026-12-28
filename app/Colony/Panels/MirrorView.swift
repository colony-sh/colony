import SwiftUI

/// The mirror in its workstream: on or off, what it has locked, and how it scores.
struct MirrorPanel: View {
    @Environment(\.theme) private var theme
    let agent: Agent
    let mirror: Mirror
    let isOn: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Circle().fill(isOn ? theme.running : theme.idle).frame(width: 7, height: 7)
                Text(isOn ? "On · guesses every morning at 06:50" : "Off")
            }
            .font(.system(size: 12))
            if let locked = mirror.score?.locked {
                Text("\(locked.answers) \(locked.answers == 1 ? "answer" : "answers")\(locked.project ? " and the day's project" : "") locked, \(shortTime(Date(timeIntervalSince1970: locked.at)))")
                    .font(.system(size: 12))
                Text("You see a guess only after you have decided, so it cannot sway you.")
                    .font(.system(size: 11)).foregroundStyle(.dim)
            }
            score
            if let problem = mirror.score?.problem { note(problem, theme.failed) }
            if let unread = mirror.score?.unread, !unread.isEmpty {
                note("Not read: \(unread.joined(separator: ", ")). macOS may be blocking it.", theme.needsYou)
            }
            HStack(spacing: 6) {
                Button("Sites and digest…") { mirror.showSetup = true }
                if isOn {
                    Button("Run now") { Task { await mirror.runNow() } }.disabled(agent.state != "sleeping")
                }
                Spacer(minLength: 0)
                // Also when only half of it is on, so it can always be stopped.
                if mirror.scheduled || (agent.state != "paused" && !agent.isRetired) {
                    Button("Turn off") { Task { await mirror.turnOff() } }
                }
            }
            .controlSize(.small)
            .disabled(mirror.busy != nil)
            MirrorStatus(mirror: mirror)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.fill(0.04), in: .rect(cornerRadius: 8))
        .padding(.horizontal, 10)
        // A run that ends has locked new guesses, and may have graded old ones.
        .task(id: "\(agent.runs) \(agent.state)") { if agent.state != "running" { await mirror.grade() } }
    }

    @ViewBuilder private var score: some View {
        Text("SCORE").font(.system(size: 10, weight: .semibold)).foregroundStyle(.dim)
        if let score = mirror.score, !score.kinds.isEmpty {
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
                GridRow {
                    Text("Kind"); Text("Mirror"); Text("Usual")
                        .help("What you would score by always guessing the most common answer")
                }
                .foregroundStyle(.dim)
                ForEach(score.kinds, id: \.kind) { kind in
                    GridRow {
                        Text(kind.kind).lineLimit(2)
                        Text("\(kind.right) of \(kind.of)").foregroundStyle(kind.right > kind.usual ? theme.running : theme.ink)
                        Text("\(kind.usual) of \(kind.of)").foregroundStyle(.dim)
                    }
                }
            }
            .font(.system(size: 11))
            if !score.misses.isEmpty {
                DisclosureGroup("Misses (\(score.misses.count))") {
                    ForEach(Array(score.misses.enumerated()), id: \.offset) { _, miss in
                        Text(miss).foregroundStyle(.dim).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .font(.system(size: 11))
            }
        } else {
            Text("Nothing to score yet. Answers count once you give yours, projects the next day.")
                .font(.system(size: 11)).foregroundStyle(.dim)
        }
    }

    private func note(_ text: String, _ color: Color) -> some View {
        Text(text).font(.system(size: 11)).foregroundStyle(color).textSelection(.enabled)
    }
}

/// What the mirror's script is doing, or why it stopped.
private struct MirrorStatus: View {
    @Environment(\.theme) private var theme
    let mirror: Mirror

    var body: some View {
        if let busy = mirror.busy {
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text(busy).foregroundStyle(.dim)
            }
            .font(.system(size: 11))
        } else if let error = mirror.error {
            Text(error).font(.system(size: 11)).foregroundStyle(theme.failed).textSelection(.enabled)
        }
    }
}

/// Tick the sites the mirror may see, read exactly what it will see, then turn it on.
struct MirrorSetup: View {
    @Environment(\.theme) private var theme
    let mirror: Mirror
    /// The agent is running mornings already, so there is nothing to turn on.
    let isOn: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var file = Mirror.digestFiles[0]

    private var shown: [Mirror.Site] {
        search.isEmpty ? mirror.sites : mirror.sites.filter { $0.host.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Mirror: what it may see").font(.system(size: 13, weight: .semibold))
            HStack(alignment: .top, spacing: 16) {
                sites.frame(width: 260)
                digest
            }
            HStack {
                MirrorStatus(mirror: mirror)
                Spacer()
                Button(isOn ? "Done" : "Close") { dismiss() }.keyboardShortcut(.cancelAction)
                if !isOn {
                    Button("I have read it, turn on") { Task { await mirror.turnOn(); if mirror.error == nil { dismiss() } } }
                        .disabled(mirror.busy != nil || mirror.digest.isEmpty || !mirror.sites.contains(where: \.on))
                }
            }
        }
        .padding(16)
        .frame(width: 820, height: 560)
        .task {
            mirror.load()
            if mirror.sites.isEmpty { await mirror.listSites() }
        }
    }

    private var sites: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(mirror.sites.count(where: \.on)) of \(mirror.sites.count) sites ticked").foregroundStyle(.dim)
                Spacer()
                Button("Refresh") { Task { await mirror.listSites() } }
                    .controlSize(.small).disabled(mirror.busy != nil)
                    .help("Add sites you visited since. New ones start unticked.")
            }
            TextField("Find a site", text: $search).textFieldStyle(.roundedBorder)
            List(shown) { site in
                Toggle(isOn: Binding { site.on } set: { mirror.tick([site.host], $0) }) {
                    HStack {
                        Text(site.host).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 4)
                        Text("\(site.visits)").foregroundStyle(.dim)
                    }
                }
                .listRowBackground(Color.clear)
            }
            .scrollContentBackground(.hidden)
            .background(theme.fill(0.04), in: .rect(cornerRadius: 6))
            HStack {
                Button("Tick shown") { mirror.tick(Set(shown.map(\.host)), true) }
                Button("Untick shown") { mirror.tick(Set(shown.map(\.host)), false) }
            }
            .controlSize(.small)
        }
        .font(.system(size: 12))
    }

    private var digest: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("", selection: $file) {
                    ForEach(Mirror.digestFiles, id: \.self) { Text($0.dropLast(3).capitalized).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
                Button("Write again") { Task { await mirror.writeDigest() } }
                    .controlSize(.small).disabled(mirror.busy != nil)
            }
            if let text = mirror.digest[file] {
                ScrollView {
                    Text(text)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                }
                .background(theme.fill(0.04), in: .rect(cornerRadius: 6))
            } else {
                ContentUnavailableView {
                    Label("No digest for these sites yet", systemImage: "doc.text")
                } description: {
                    Text("Write it to read exactly what the mirror will see.")
                } actions: {
                    Button("Write the digest") { Task { await mirror.writeDigest() } }.disabled(mirror.busy != nil)
                }
            }
            Text("The last 14 days. These four files are all the mirror reads, and it sees them only when it is on.")
                .font(.system(size: 11)).foregroundStyle(.dim)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
