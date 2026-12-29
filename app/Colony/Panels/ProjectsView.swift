import SwiftUI

/// The sidebar's projects: pick one to narrow the app to it. Each shows how many questions wait.
struct ProjectsSection: View {
    let store: Store
    @Environment(\.theme) private var theme

    var body: some View {
        Section {
            if store.projects.isEmpty {
                Text("Group repositories, agents and goals.")
                    .font(.system(size: 11)).foregroundStyle(.dim).padding(.horizontal, 12)
            } else {
                row("All projects", nil, waiting: store.waiting)
                ForEach(store.projects) { row($0.name, $0.id, waiting: store.waiting(in: $0.id)) }
                if store.hasLoose {
                    row("No project", Project.none, waiting: store.waiting(in: Project.none)).foregroundStyle(.dim)
                }
            }
            if let error = store.projectError, !store.showsProject {
                Text(error).font(.system(size: 11)).foregroundStyle(theme.failed).padding(.horizontal, 12)
            }
        } header: {
            HStack {
                PanelTitle(text: "PROJECTS")
                Button { store.newProject() } label: { Image(systemName: "plus") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.dim)
                    .help("New project")
                    .accessibilityLabel("New project")
                    .padding(.trailing, 12)
            }
            .background(theme.background)
        }
    }

    private func row(_ name: String, _ id: Int64?, waiting: Int) -> some View {
        let selected = store.scope == id
        return Button { store.pick(id) } label: {
            HStack {
                Text(name).lineLimit(1)
                Spacer(minLength: 0)
                if waiting > 0 {
                    Text("◆ \(waiting)").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.needsYou)
                        .accessibilityLabel(waiting == 1 ? "1 ask waiting" : "\(waiting) asks waiting")
                }
            }
            .font(.system(size: 13, weight: selected ? .semibold : .regular))
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
            .background(selected ? theme.accent.opacity(0.2) : .clear, in: .rect(cornerRadius: 6))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 6)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Above the screens while a project is picked: its goals, its size, and the way to its details.
struct ProjectBar: View {
    let store: Store
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(store.projectName(store.scope ?? Project.none)).font(.system(size: 14, weight: .semibold))
                Text(line).font(.system(size: 12)).foregroundStyle(.dim)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            Text(size).font(.system(size: 12)).foregroundStyle(.dim).fixedSize()
            if store.project != nil {
                Button(store.showsProject ? "Done" : "Project details") { store.showsProject.toggle() }
                    .buttonStyle(Pill())
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
    }

    private var line: String {
        guard let project = store.project else { return "Repositories and agents you have not put in a project" }
        return project.goals.isEmpty ? "No goals yet" : project.goals.replacingOccurrences(of: "\n", with: " ")
    }

    private var size: String {
        let repos = store.repos.count
        let agents = store.project?.agents.count
            ?? store.ownAgents.count { !$0.isRetired && store.home(agent: $0.name) == Project.none }
        return "\(repos) \(repos == 1 ? "repository" : "repositories"), \(agents) \(agents == 1 ? "agent" : "agents")"
    }
}

/// Everything about a project that you can change. Text is saved when you leave its field.
struct ProjectDetails: View {
    let project: Project
    let store: Store
    @Environment(\.theme) private var theme
    @State private var name: String
    @State private var goals: String
    @State private var direction = ""
    @State private var choosing = false
    @FocusState private var focus: Field?

    private enum Field { case name, goals }

    init(project: Project, store: Store) {
        self.project = project
        self.store = store
        _name = State(initialValue: project.name)
        _goals = State(initialValue: project.goals)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if let error = store.projectError {
                    Text(error).font(.system(size: 12)).foregroundStyle(theme.failed).textSelection(.enabled)
                }
                words
                HStack(alignment: .top, spacing: 32) {
                    repositories.frame(maxWidth: .infinity, alignment: .leading)
                    agents.frame(maxWidth: .infinity, alignment: .leading)
                }
                directions
                HStack(spacing: 12) {
                    Button("Delete project") { store.remove(project) }.buttonStyle(Pill())
                    Text("Its repositories, agents and work stay. They move to “No project”. Its standing directions end.")
                        .font(.system(size: 12)).foregroundStyle(.dim)
                }
            }
            .frame(maxWidth: 820, alignment: .leading)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        // Else the hidden terminal keeps the keyboard.
        .onAppear { focus = .name }
        .onChange(of: focus) { saveWords() }
        .onDisappear { saveWords() }
        // Changed somewhere else: take it, unless you changed it here.
        .onChange(of: project.name) { old, new in if name == old { name = new } }
        .onChange(of: project.goals) { old, new in if goals == old { goals = new } }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { put(url.path, \.repos) }
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 8) {
            title("Name")
            TextField("What you call it", text: $name)
                .focused($focus, equals: .name)
                .onSubmit { saveWords() }
                .accessibilityLabel("Name")
            title("Goals").padding(.top, 6)
            TextField("What this project is for, and what matters most", text: $goals, axis: .vertical)
                .lineLimit(3...8)
                .focused($focus, equals: .goals)
                .accessibilityLabel("Goals")
            Text("Its agents, the scout, the planner and the coordinator read these before they start.")
                .font(.system(size: 12)).foregroundStyle(.dim)
        }
        .textFieldStyle(.roundedBorder)
        .font(.system(size: 13))
    }

    private var repositories: some View {
        VStack(alignment: .leading, spacing: 8) {
            title("Repositories")
            ForEach(project.repos, id: \.self) { repo in
                let open = store.line.count { $0.repo == repo && !$0.isFinished }
                row(folder(repo), open == 0 ? "No open work" : "\(open) \(open == 1 ? "piece" : "pieces") of work open") {
                    Toggle("Find work daily", isOn: Binding(get: { store.isWatched(repo) }, set: { store.watch(repo, $0) }))
                        .font(.system(size: 12))
                        .help("The scout looks through issues, failing CI and TODOs once a day, and stages what it finds.")
                } out: { store.put(repo, \.repos, in: Project.none) }
                .help(repo)
            }
            Menu("Add a repository") {
                ForEach(store.knownRepos.filter { !project.repos.contains($0) }, id: \.self) { repo in
                    Button(label(folder(repo), in: store.home(repo: repo))) { put(repo, \.repos) }
                }
                Divider()
                Button("Choose a folder…") { choosing = true }
            }
            .fixedSize()
        }
    }

    private var agents: some View {
        VStack(alignment: .leading, spacing: 8) {
            title("Agents")
            ForEach(project.agents, id: \.self) { name in
                row(name, store.agents.first { $0.name == name }?.state ?? "") {} out: { store.put(name, \.agents, in: Project.none) }
            }
            let others = store.ownAgents.filter { !$0.isRetired && !project.agents.contains($0.name) }
            Menu("Add an agent") {
                ForEach(others) { agent in
                    Button(label(agent.name, in: store.home(agent: agent.name))) { put(agent.name, \.agents) }
                }
            }
            .fixedSize()
            .disabled(others.isEmpty)
            Text("The factory’s own agents work for every project.").font(.system(size: 12)).foregroundStyle(.dim)
        }
    }

    private var directions: some View {
        VStack(alignment: .leading, spacing: 8) {
            title("Standing directions")
            ForEach(store.directions) { DirectionRow(direction: $0, store: store) }
            HStack(spacing: 8) {
                TextField("Such as: only bugs this week", text: $direction)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(keep)
                    .accessibilityLabel("New standing direction")
                Button("Keep it", action: keep).buttonStyle(Pill()).disabled(trimmed(direction).isEmpty)
            }
        }
        .font(.system(size: 13))
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.system(size: 13, weight: .semibold)).accessibilityAddTraits(.isHeader)
    }

    private func row(
        _ name: String, _ note: String, @ViewBuilder more: () -> some View, out: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: 13, weight: .medium))
                Text(note).font(.system(size: 11)).foregroundStyle(.dim)
            }
            Spacer(minLength: 0)
            more()
            CloseButton(label: "Take \(name) out of this project", action: out)
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .padding(.vertical, 6)
        .background(theme.fill(), in: .rect(cornerRadius: 8))
    }

    /// Where it comes from, when adding it here takes it from somewhere.
    private func label(_ name: String, in home: Int64) -> String {
        home == Project.none ? name : "\(name), from \(store.projectName(home))"
    }

    private func put(_ item: String, _ kind: WritableKeyPath<Project, [String]>) { store.put(item, kind, in: project.id) }

    private func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Changes only the words, in what the project is now.
    private func saveWords() {
        guard var now = store.projects.first(where: { $0.id == project.id }) else { return }
        let words = (trimmed(name), trimmed(goals))
        guard words != (now.name, now.goals) else { return }
        (now.name, now.goals) = words
        Task { await store.save(now) }
    }

    /// The text stays if the daemon refuses it.
    private func keep() {
        let text = trimmed(direction)
        guard !text.isEmpty else { return }
        Task { if await store.change("direct", ["text": text, "project": project.id]) { direction = "" } }
    }
}

/// A standing direction, whom it is for, and the way to end it.
struct DirectionRow: View {
    let direction: Chat.Direction
    let store: Store

    var body: some View {
        HStack(spacing: 8) {
            Text(direction.text)
            if let place { Text(place).font(.system(size: 11)).foregroundStyle(.dim) }
            Spacer(minLength: 0)
            CloseButton(label: "End this direction") { store.tell("end_direction", ["id": direction.id]) }
        }
        .font(.system(size: 13))
    }

    private var place: String? {
        if let repo = direction.repo { return folder(repo) }
        if let project = direction.project { return store.projectName(project) }
        return store.projects.isEmpty ? nil : "Every project"
    }
}

/// What you just did, for as long as it can be taken back.
struct UndoBar: View {
    let undo: Undo
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 12) {
            Text(undo.text).lineLimit(1)
            Button("Undo", action: undo.run)
                .buttonStyle(.plain)
                .fontWeight(.semibold)
                .foregroundStyle(theme.link)
        }
        .font(.system(size: 13))
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.regularMaterial, in: .rect(cornerRadius: 9))
        .shadow(radius: 12)
        .frame(maxWidth: 480)
        .padding(.bottom, 16)
    }
}
