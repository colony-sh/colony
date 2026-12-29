import SwiftUI

/// Repositories and agents grouped under goals of yours, from the daemon's `projects`.
/// A repository or an agent is in one project at most.
struct Projects: Decodable, Sendable {
    var projects: [Project]
    /// Every repository the factory knows, in a project or not.
    var repos: [Repo]

    struct Repo: Decodable, Sendable {
        let repo: String
        /// The scout looks through it for work every day.
        var watched: Bool
    }

    /// Shows a saved project before the daemon's event brings it back.
    mutating func save(_ project: Project) {
        for index in projects.indices {
            projects[index].repos.removeAll(where: project.repos.contains)
            projects[index].agents.removeAll(where: project.agents.contains)
        }
        if let index = projects.firstIndex(where: { $0.id == project.id }) {
            projects[index] = project
        } else {
            projects.append(project)
        }
    }
}

struct Project: Decodable, Sendable, Identifiable, Equatable {
    /// Whatever is in no project, as the daemon's `query` has it.
    static let none: Int64 = 0

    let id: Int64
    var name: String
    var goals: String
    var repos: [String]
    var agents: [String]
}

/// Something done that you can take back for a moment.
struct Undo {
    let text: String
    let run: @MainActor () -> Void
}

func folder(_ path: String) -> String { (path as NSString).lastPathComponent }

extension Store {
    // MARK: What belongs where

    /// Yours, less one you are deleting. Empty from a daemon older than the `projects` method.
    var projects: [Project] { (known?.projects ?? []).filter { $0.id != removing?.id } }

    /// The project picked: nil is all of them, `Project.none` is whatever is in none. One that
    /// is gone counts as nil, so nothing hides behind it.
    var scope: Int64? {
        guard let picked else { return nil }
        return picked == Project.none ? (hasLoose ? picked : nil) : projects.contains { $0.id == picked } ? picked : nil
    }

    var project: Project? { projects.first { $0.id == scope } }

    /// Something is in no project, while there are projects.
    var hasLoose: Bool {
        !projects.isEmpty
            && (knownRepos.contains { home(repo: $0) == Project.none }
                || ownAgents.contains { !$0.isRetired && home(agent: $0.name) == Project.none }
                || waiting(in: Project.none) > 0)
    }

    func home(repo: String) -> Int64 { projects.first { $0.repos.contains(repo) }?.id ?? Project.none }
    func home(agent: String) -> Int64 { projects.first { $0.agents.contains(agent) }?.id ?? Project.none }

    /// A report about work is its repository's, any other its agent's.
    func home(_ report: Report) -> Int64 {
        guard report.isWork else { return home(agent: report.agent) }
        return work?.first { $0.address == report.address }.map { home(repo: $0.repo) } ?? Project.none
    }

    func isHere(_ project: Int64) -> Bool { scope == nil || scope == project }

    func projectName(_ id: Int64) -> String { projects.first { $0.id == id }?.name ?? "No project" }

    /// What to add to something's own name while all projects show. Nil without projects.
    func projectTag(_ id: Int64) -> String? { scope == nil && !projects.isEmpty ? projectName(id) : nil }

    /// Every repository the factory knows, the one it worked in last first.
    var knownRepos: [String] {
        var seen = Set<String>()
        let all = (work ?? []).sorted { $0.id > $1.id }.map(\.repo)
            + projects.flatMap(\.repos) + (known?.repos ?? []).map(\.repo)
        return all.filter { seen.insert($0).inserted }
    }

    var repos: [String] { knownRepos.filter { isHere(home(repo: $0)) } }

    /// The factory's own agents work for every project.
    var sharedAgents: [Agent] { agents.filter { $0.onWork == true } }
    var ownAgents: [Agent] { agents.filter { $0.onWork != true } }

    /// The standing directions that hold in the project picked.
    var directions: [Chat.Direction] {
        (chat?.directions ?? []).filter { direction in
            if let repo = direction.repo { return isHere(home(repo: repo)) }
            guard let project = direction.project else { return true }
            return isHere(project) && project != removing?.id
        }
    }

    // MARK: What needs you

    /// What needs you in the project picked, project by project.
    var urgentHere: [(project: Int64, reports: [Report])] {
        let all = Dictionary(grouping: urgent, by: home)
        return (projects.map(\.id) + [Project.none]).filter(isHere).compactMap { id in all[id].map { (id, $0) } }
    }

    /// The asks of `urgentHere`, in the order shown.
    var asksHere: [OpenAsk] {
        let open = Dictionary(grouping: openAsks) { home($0.report) }
        return (projects.map(\.id) + [Project.none]).filter(isHere).flatMap { open[$0] ?? [] }
    }

    func waiting(in project: Int64) -> Int { openAsks.count { home($0.report) == project } }

    /// Asks and failed runs outside the project picked.
    var elsewhere: Int {
        openAsks.count { !isHere(home($0.report)) } + urgent.count { $0.isFailure && !isHere(home($0)) }
    }

    // MARK: Picking and changing

    func pick(_ id: Int64?) {
        picked = id
        if project == nil { showsProject = false }
        if let item = work?.first(where: { $0.id == selectedWork }), !isHere(home(repo: item.repo)) { selectedWork = nil }
        if let agent = ownAgents.first(where: { $0.name == selectedAgent }), !isHere(home(agent: agent.name)) { select(agent: nil) }
        selectedAsk = nil
    }

    /// Picks a project only when something in it is about to be shown and would be hidden.
    func show(project id: Int64) { if !isHere(id) { pick(id) } }

    /// Makes a project and opens its details, to be named there.
    func newProject() {
        let taken = Set((known?.projects ?? []).map { $0.name.lowercased() })
        let name = (1...).lazy.map { $0 == 1 ? "New project" : "New project \($0)" }.first { !taken.contains($0.lowercased()) }!
        Task {
            guard let id = await save(Project(id: Project.none, name: name, goals: "", repos: [], agents: [])) else { return }
            pick(id)
            showsProject = true
        }
    }

    /// Puts a repository or an agent in a project, which takes it out of any other;
    /// `Project.none` only takes it out.
    func put(_ item: String, _ kind: WritableKeyPath<Project, [String]>, in id: Int64, undoable: Bool = true) {
        let from = projects.first { $0[keyPath: kind].contains(item) }
        guard from?.id ?? Project.none != id, var changed = projects.first(where: { $0.id == id }) ?? from else { return }
        if changed.id == id { changed[keyPath: kind].append(item) } else { changed[keyPath: kind].removeAll { $0 == item } }
        let into = projectName(id)
        Task { [weak self] in
            guard let self, await save(changed) != nil, undoable, let from else { return }
            let name = folder(item)
            offer(Undo(text: id == Project.none ? "Took \(name) out of \(from.name)" : "Moved \(name) from \(from.name) to \(into)") { [weak self] in
                self?.offer(nil)
                self?.put(item, kind, in: from.id, undoable: false)
            })
        }
    }

    /// Turns the scout's daily look through a repository on or off.
    func watch(_ repo: String, _ on: Bool) {
        Task { await change(on ? "watch" : "unwatch", ["repo": repo]) }
    }

    func isWatched(_ repo: String) -> Bool { known?.repos.first { $0.repo == repo }?.watched == true }
}
