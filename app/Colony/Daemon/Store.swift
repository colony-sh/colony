import Observation
import SwiftUI

/// An ask still waiting for you, with the report it came in.
struct OpenAsk: Identifiable {
    let report: Report
    let ask: Ask
    var id: String { ask.address }
}

/// What the window shows, read from colonyd through the ADE socket.
@MainActor @Observable
final class Store {
    enum Link {
        case connecting
        case connected(Hello)
        case down(String)
    }

    /// The full-size views the header switches between.
    enum Screen: String, CaseIterable {
        case coordinator = "Coordinator", board = "Board", mail = "Mail", terminal = "Terminal"
    }

    var link: Link = .connecting
    var screen: Screen = .terminal { didSet { showsProject = false } }
    /// The picked project's details show in place of the screen.
    var showsProject = false
    /// Bumped to give the terminal keyboard focus.
    var focusTerminalRequest = 0
    var agents: [Agent] = []
    /// The factory line. Nil from a daemon older than the `work` method.
    var work: [WorkItem]?
    /// The factories the daemon has. One or none: there is nothing to pick.
    private(set) var factories: [Factory] = []
    /// The factory the board shows. Nil: all of them.
    var factory: Factory?
    /// Projects and repositories as the daemon last told them. Nil from a daemon without projects.
    /// `projects` is what the app shows.
    var known: Projects?
    /// What `scope` is worked out from. Kept for the next start.
    var picked: Int64? { didSet { defaults.set(picked, forKey: "project") } }
    /// Deleted, and not yet sent: see `remove`.
    private(set) var removing: Project?
    /// What you just moved, for a moment.
    private(set) var moved: Undo?
    /// Why a project was not changed.
    var projectError: String?
    /// Where the factory runs. Nil from a daemon with only containers.
    var place: Place?
    /// The conversation with the coordinator. Nil from a daemon without one.
    var chat: Chat?
    /// Beside the conversation.
    var dashboard: Dashboard?
    /// Messages whose actions you answered, until the daemon says what came of it.
    private(set) var deciding: Set<Int64> = []
    /// Why the coordinator was not told.
    var chatError: String?
    /// Reports with an unanswered ask or note.
    var needsYou: [Report] = []
    /// Every other report, newest first.
    var feed: [Report] = []
    /// Answers sent and not yet confirmed by an AskAnswered event, by ask address.
    var pending: [String: String] = [:]
    /// Asks and reports put aside and not yet confirmed by the daemon, by address.
    private(set) var dismissing: Set<String> = []
    /// Why an answer or a dismissal failed, by address.
    var failed: [String: String] = [:]
    /// Bumped to move keyboard focus to the asks.
    var focusAsksRequest = 0
    /// The ask the keyboard answers.
    var selectedAsk: String?
    /// Bumped to show the ⌘K command bar.
    var paletteRequest = 0
    /// What an address resolved to, shown under the terminal.
    var opened: Opened?
    /// The agent whose workstream the right column shows, by name; nil shows the feed.
    var selectedAgent: String?
    /// The work the board shows in detail, by number.
    var selectedWork: Int?
    /// Dropped on the board, and not yet sent: see `drop`.
    private(set) var dropping: WorkItem?
    /// The selected agent's events, oldest first.
    var agentEvents: [AgentEvent] = []
    /// Why the last control (pause, run now, a message...) was refused.
    var controlError: String?
    let mirror = Mirror()
    let mail: Mail

    /// New asks after the first snapshot. The app uses it for notifications.
    @ObservationIgnored var onNewAsks: (([OpenAsk]) -> Void)?
    /// Asks that stopped waiting, answered here or anywhere else.
    @ObservationIgnored var onClosedAsks: (([String]) -> Void)?

    private let path: String
    private var client: ADEClient?
    private var seenAsks: Set<String>?
    private var dropTimer: Task<Void, Never>?
    private var removeTimer: Task<Void, Never>?
    private var movedTimer: Task<Void, Never>?
    private let defaults: UserDefaults

    init(path: String = ADEClient.defaultPath, defaults: UserDefaults = .standard) {
        self.path = path
        mail = Mail(path: path)
        self.defaults = defaults
        picked = (defaults.object(forKey: "project") as? NSNumber)?.int64Value
    }

    /// What needs you, less the reports you just put aside.
    var urgent: [Report] { needsYou.filter { !dismissing.contains($0.address) } }

    /// Unanswered and not already sent, in feed order.
    var openAsks: [OpenAsk] {
        needsYou.flatMap { report in
            report.asks
                .filter { $0.isOpen && pending[$0.address] == nil && !dismissing.contains($0.address) }
                .map { OpenAsk(report: report, ask: $0) }
        }
    }

    var waiting: Int { openAsks.count }

    /// Shows the answer at once. The next snapshot confirms it; an error puts the ask back.
    func answer(_ ask: String, with answer: String) {
        guard let client else {
            failed[ask] = "colonyd is not connected"
            return
        }
        failed[ask] = nil
        withAnimation(.snappy(duration: 0.15)) { pending[ask] = answer }
        Task {
            do {
                _ = try await client.request("answer", params: ["ask": ask, "answer": answer], as: Answered.self)
            } catch {
                withAnimation(.snappy(duration: 0.15)) { pending[ask] = nil }
                failed[ask] = String(describing: error)
            }
        }
    }

    /// Puts an ask aside without answering it, or a report you have seen. The next snapshot
    /// confirms it; an error puts it back.
    func dismiss(_ address: String) {
        guard let client else {
            failed[address] = "colonyd is not connected"
            return
        }
        failed[address] = nil
        withAnimation(.snappy(duration: 0.15)) { _ = dismissing.insert(address) }
        Task {
            do {
                _ = try await client.request("dismiss", params: ["address": address], as: Answered.self)
            } catch {
                withAnimation(.snappy(duration: 0.15)) { _ = dismissing.remove(address) }
                let why = String(describing: error)
                failed[address] = why.contains("unknown method") ? "This colonyd is too old to dismiss things. Update it first." : why
            }
        }
    }

    /// Sends pause, resume, retire, run or message for an agent. The daemon's event brings
    /// the change back, so nothing is shown before it lands. True when the daemon took it.
    @discardableResult
    func control(_ method: String, agent: String, message: String? = nil) async -> Bool {
        guard let client else {
            controlError = "colonyd is not connected"
            return false
        }
        controlError = nil
        var params = ["agent": agent]
        params["message"] = message
        do {
            _ = try await client.request(method, params: params, as: Answered.self)
            return true
        } catch {
            controlError = String(describing: error)
            return false
        }
    }

    /// Files work against a repository. Returns why the daemon refused it, or nil.
    func file(title: String, brief: String, repo: String, factory: Factory = .software) async -> String? {
        guard let client else { return "colonyd is not connected" }
        var params = ["title": title, "brief": brief, "repo": repo]
        if factory != .software { params["factory"] = factory.rawValue }
        do {
            let filed = try await client.request("file", params: params, as: Filed.self)
            show(project: home(repo: repo))
            // The new work is not in the list yet, so `select` cannot do this.
            if self.factory != nil { self.factory = factory }
            select(work: filed.id)
            return nil
        } catch {
            return String(describing: error)
        }
    }

    /// The screens this daemon has something for.
    var screens: [Screen] {
        Screen.allCases.filter { screen in
            switch screen {
            case .terminal: true
            case .mail: mail.available
            case .board: work != nil
            case .coordinator: work != nil && chat != nil
            }
        }
    }

    /// Says something to the coordinator, about the project picked. True when the daemon took it.
    @discardableResult
    func say(_ text: String) async -> Bool {
        var params: [String: any Sendable] = ["text": text]
        if let project { params["project"] = project.id }
        return await send("say", params)
    }

    /// Saves a whole project, a new one without an id of its own. Its id, or nil when the
    /// daemon refused it.
    @discardableResult
    func save(_ project: Project) async -> Int64? {
        let before = known
        var params: [String: any Sendable] = [
            "name": project.name, "goals": project.goals, "repos": project.repos, "agents": project.agents,
        ]
        if project.id != Project.none {
            params["id"] = project.id
            known?.save(project)
        }
        do {
            guard let client else { throw ADEClient.Failure.connect("colonyd is not connected") }
            let id = try await client.request("save_project", params: params, as: Saved.self).id
            if project.id == Project.none {
                known?.save(Project(id: id, name: project.name, goals: project.goals, repos: project.repos, agents: project.agents))
            }
            projectError = nil
            return id
        } catch {
            known = before
            projectError = String(describing: error)
            return nil
        }
    }

    /// Moves the factory onto this Mac, or back into containers. What runs now ends where it
    /// started. Shown at once; put back if the daemon refuses.
    func run(onThisMac native: Bool) {
        guard let before = place, before.native != native else { return }
        place?.native = native
        controlError = nil
        Task {
            do {
                guard let client else { throw ADEClient.Failure.connect("colonyd is not connected") }
                place = try await client.request("place", params: ["native": native], as: Place.self)
            } catch {
                place = before
                controlError = String(describing: error)
            }
        }
    }

    /// Any other change to projects. The daemon's event brings it back.
    @discardableResult
    func change(_ method: String, _ params: [String: any Sendable]) async -> Bool {
        do {
            guard let client else { throw ADEClient.Failure.connect("colonyd is not connected") }
            _ = try await client.raw(method, params: params)
            projectError = nil
            return true
        } catch {
            projectError = String(describing: error)
            return false
        }
    }

    /// Takes a project off the screen now and tells the daemon after `delay`, as `drop` does:
    /// deleting ends its standing directions, which the daemon cannot take back.
    func remove(_ project: Project, after delay: Duration = .seconds(5)) {
        sendRemove()
        moved = nil
        removing = project
        showsProject = false
        removeTimer = Task {
            try? await Task.sleep(for: delay)
            if !Task.isCancelled { sendRemove() }
        }
    }

    /// What can be taken back now, wherever you are. The board has its own for dropped work.
    var undo: Undo? {
        guard let removing else { return moved }
        return Undo(text: "Deleted \(removing.name)") { [weak self] in self?.undoRemove() }
    }

    func undoRemove() {
        removeTimer?.cancel()
        removing = nil
    }

    private func sendRemove() {
        removeTimer?.cancel()
        guard let project = removing else { return }
        let before = known
        removing = nil
        known?.projects.removeAll { $0.id == project.id }
        Task { if await !change("remove_project", ["id": project.id]) { known = before } }
    }

    /// Offers to take a move back, for five seconds.
    func offer(_ undo: Undo?) {
        movedTimer?.cancel()
        moved = undo
        guard undo != nil else { return }
        movedTimer = Task {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { moved = nil }
        }
    }

    /// Answers what a message proposes. On yes, the daemon does all of it now.
    func decide(_ message: Chat.Message, yes: Bool) {
        deciding.insert(message.id)
        Task {
            await send("decide", ["message": message.id, "yes": yes])
            deciding.remove(message.id)
        }
    }

    /// Ends a direction, or keeps or removes a dashboard. The daemon's event brings it back.
    func tell(_ method: String, _ params: [String: any Sendable]) {
        Task { await send(method, params) }
    }

    private func send(_ method: String, _ params: [String: any Sendable]) async -> Bool {
        do {
            guard let client else { throw ADEClient.Failure.connect("colonyd is not connected") }
            _ = try await client.raw(method, params: params)
            chatError = nil
            return true
        } catch {
            chatError = String(describing: error)
            return false
        }
    }

    func isKept(_ dashboard: Dashboard) -> Bool { chat?.dashboards.contains(dashboard) == true }

    /// Counts a dashboard's figures, over one repository or all of the project picked.
    func figures(_ dashboard: Dashboard, repo: String?) async throws -> Figures {
        guard let client else { throw ADEClient.Failure.connect("colonyd is not connected") }
        var params: [String: any Sendable] = ["queries": dashboard.blocks.map(\.sql)]
        if let repo { params["repo"] = repo }
        if let scope { params["project"] = scope }
        return try await client.request("query", params: params, as: Figures.self)
    }

    func show(_ screen: Screen) {
        self.screen = screen
        if screen == .terminal { focusTerminalRequest += 1 }
    }

    func select(work id: Int?) {
        selectedWork = id
        guard let id else { return }
        screen = .board
        if let item = work?.first(where: { $0.id == id }) {
            show(project: home(repo: item.repo))
            if factory != nil { factory = item.madeBy }
        }
    }

    /// The factory line of the project picked.
    var board: [WorkItem] { line.filter { isHere(home(repo: $0.repo)) } }

    /// The board, less what other factories make.
    var shown: [WorkItem] { board.filter { factory == nil || $0.madeBy == factory } }

    /// The factory line less what you dropped.
    var line: [WorkItem] {
        (work ?? []).filter { item in
            item.id != dropping?.id && item.ask.flatMap { pending[$0.address] } != "drop"
        }
    }

    /// Takes the work off the board now and tells the daemon after `delay`, since the daemon
    /// cannot take a drop back. If the app quits before that, nothing was dropped.
    func drop(_ item: WorkItem, after delay: Duration = .seconds(5)) {
        sendDrop()
        dropping = item
        if selectedWork == item.id { selectedWork = nil }
        dropTimer = Task {
            try? await Task.sleep(for: delay)
            if !Task.isCancelled { sendDrop() }
        }
    }

    func undoDrop() {
        dropTimer?.cancel()
        dropping = nil
    }

    private func sendDrop() {
        dropTimer?.cancel()
        guard let ask = dropping?.ask else { return }
        dropping = nil
        answer(ask.address, with: "drop")
    }

    /// Nil goes back to the feed.
    func select(agent name: String?) {
        if let name {
            screen = .terminal
            if ownAgents.contains(where: { $0.name == name }) { show(project: home(agent: name)) }
        }
        guard name != selectedAgent else { return }
        controlError = nil
        selectedAgent = name
        agentEvents = []
        Task { await loadAgentEvents() }
    }

    private func loadAgentEvents() async {
        guard let name = selectedAgent, let client,
              let agent = agents.first(where: { $0.name == name }) else { return }
        let events = try? await client.request(
            "open", params: ["address": agent.address], as: OpenJSON<[AgentEvent]>.self
        ).json
        if let events, selectedAgent == name { agentEvents = events }
    }

    /// Resolves an address through the daemon. Parsing runs off the main thread, so a large
    /// output never costs a frame.
    func resolve(_ address: String) async -> Opened {
        guard let client else {
            return Opened(address: address, lines: [], error: "colonyd is not connected")
        }
        do {
            let reply = try await client.raw("open", params: ["address": address])
            let lines = try await Task.detached { try Opened.lines(from: reply) }.value
            return Opened(address: address, lines: lines, error: nil)
        } catch {
            return Opened(address: address, lines: [], error: String(describing: error))
        }
    }

    /// Shows an address under the terminal.
    func open(_ address: String) {
        screen = .terminal
        Task { opened = await resolve(address) }
    }

    /// Follows the daemon; on any failure, keeps the last state on screen and retries every 2 s.
    func connect() async {
        while !Task.isCancelled {
            do {
                try await follow()
            } catch {
                link = .down(String(describing: error))
            }
            client = nil
            try? await Task.sleep(for: .seconds(2))
        }
    }

    /// Subscribes first, so the snapshot read after it misses no event. The subscription's first
    /// line triggers that snapshot, and every event after it a refetch. A burst of events
    /// collapses into one refetch.
    /// ponytail: refetches everything per change. Apply events in place if this shows in the frame budget.
    private func follow() async throws {
        let requests = try ADEClient(path: path)
        let stream = try ADEClient(path: path)
        defer { Task { await requests.close(); await stream.close() } }
        let events = try await stream.subscribe()
        client = requests
        let hello = try await requests.request("hello", as: Hello.self)
        link = .connected(hello)
        factories = (hello.factories ?? []).compactMap(Factory.init)
        if let factory, !factories.contains(factory) { self.factory = nil }

        let (changes, changed) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let watcher = Task {
            do { for try await _ in events { changed.yield() } } catch {}
            changed.finish()
        }
        defer { watcher.cancel() }

        for await _ in changes {
            async let agents = requests.request("agents", as: [Agent].self)
            async let feed = requests.request("feed", as: Feed.self)
            async let work = Self.known("work", requests, as: [WorkItem].self)
            async let chat = Self.known("chat", requests, as: Chat.self)
            async let projects = Self.known("projects", requests, as: Projects.self)
            async let place = Self.known("place", requests, as: Place.self)
            self.place = try await place
            show(agents: try await agents, feed: try await feed, work: try await work,
                 chat: try await chat, projects: try await projects)
            await loadAgentEvents()
        }
        throw ADEClient.Failure.closed
    }

    /// Nil when the daemon does not know the method.
    private static func known<T: Decodable & Sendable>(_ method: String, _ client: ADEClient, as: T.Type) async throws -> T? {
        do {
            return try await client.request(method, as: T.self)
        } catch ADEClient.Failure.daemon(let why) where why.contains("unknown method") {
            return nil
        }
    }

    private func show(agents: [Agent], feed: Feed, work: [WorkItem]?, chat: Chat?, projects: Projects?) {
        let first = self.agents.isEmpty && self.feed.isEmpty && needsYou.isEmpty
        let urgent = Set(feed.needsYou.map(\.id))
        let before = Set(openAsks.map(\.id))
        let answered = Set((feed.needsYou + feed.feed).flatMap(\.asks).filter { $0.answer != nil }.map(\.address))
        withAnimation(first ? nil : .snappy(duration: 0.15)) {
            self.agents = agents.sorted { ($0.isRetired ? 1 : 0, $0.name) < ($1.isRetired ? 1 : 0, $1.name) }
            self.work = work
            known = projects
            // A new dashboard opens by itself; one from before the app started does not.
            if let last = self.chat?.messages.last?.id,
               let new = chat?.messages.last(where: { $0.id > last && $0.dashboard != nil })?.dashboard { dashboard = new }
            self.chat = chat
            needsYou = feed.needsYou
            self.feed = feed.feed.filter { !urgent.contains($0.id) }
            pending = pending.filter { !answered.contains($0.key) }
            dismissing.formIntersection(feed.needsYou.flatMap { [$0.address] + $0.asks.filter(\.isOpen).map(\.address) })
        }
        let open = openAsks
        let now = Set(open.map(\.id))
        if let seen = seenAsks {
            let new = open.filter { !seen.contains($0.id) }
            if !new.isEmpty { onNewAsks?(new) }
        }
        seenAsks = (seenAsks ?? []).union(now)
        let closed = before.subtracting(now)
        if !closed.isEmpty { onClosedAsks?(Array(closed)) }
    }
}

struct Opened: Equatable {
    static let maxLines = 20_000

    let address: String
    let lines: [String]
    let error: String?

    var isDiff: Bool { address.contains("/diff") || lines.first?.hasPrefix("diff --git") == true }

    /// A text result as is; a JSON result pretty-printed. Cut at `maxLines`.
    nonisolated static func lines(from reply: Data) throws -> [String] {
        let object = try JSONSerialization.jsonObject(with: reply) as? [String: Any]
        if let error = object?["error"] as? String { throw ADEClient.Failure.daemon(error) }
        let result = object?["result"] as? [String: Any]
        var text = result?["text"] as? String ?? ""
        if let json = result?["json"] {
            let data = try JSONSerialization.data(
                withJSONObject: json, options: [.prettyPrinted, .sortedKeys, .fragmentsAllowed, .withoutEscapingSlashes])
            text = String(decoding: data, as: UTF8.self)
        }
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if lines.count > maxLines {
            lines = Array(lines.prefix(maxLines)) + ["… cut at \(maxLines) lines"]
        }
        return lines
    }
}

private struct Filed: Decodable, Sendable {
    let id: Int
}

private struct Saved: Decodable, Sendable {
    let id: Int64
}

private struct Answered: Decodable, Sendable {
    let seq: Int64
}
