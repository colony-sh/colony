import Foundation
import Testing
@testable import Colony

private func decode<T: Decodable>(_ json: String, as: T.Type = T.self) throws -> T {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    return try decoder.decode(T.self, from: Data(json.utf8))
}

private func report(_ address: String, agent: String, asks: Int = 1, status: String = "needs_you") -> String {
    let asks = (0..<asks).map { #"{"address":"\#(address)/ask/\#($0)","question":"q","options":["yes"],"note":false}"# }
    return #"{"address":"\#(address)","agent":"\#(agent)","run":1,"at":0,"headline":"h","status":"\#(status)","body":"","evidence":[],"asks":[\#(asks.joined(separator: ","))]}"#
}

private func agent(_ name: String, shared: Bool = false) -> String {
    #"{"name":"\#(name)","address":"colony://local/agent/\#(name)","state":"sleeping","runs":0,"grants":[],"notes":[],"open_asks":[],"proposed_notes":[],"on_work":\#(shared)}"#
}

private func work(_ id: Int, _ repo: String) -> String {
    #"{"id":\#(id),"address":"colony://local/data/work/\#(id)","title":"t\#(id)","brief":"","repo":"\#(repo)","base":"main","branch":"b","state":"plan_gate","fails":0,"has_plan":false,"has_diff":false,"history":[]}"#
}

private let projects = #"{"projects":[{"id":7,"name":"Colony","goals":"g","repos":["/a/web"],"agents":["miner"]},{"id":9,"name":"Site","goals":"","repos":["/b/web"],"agents":[]}],"repos":[{"repo":"/a/web","watched":true},{"repo":"/b/web","watched":false},{"repo":"/c","watched":false}]}"#
private let line = "[\(work(1, "/a/web")),\(work(2, "/b/web")),\(work(3, "/c"))]"
private let agents = "[\(agent("miner")),\(agent("loose")),\(agent("factory-scout", shared: true))]"
private let urgent = [
    report("colony://local/data/work/1", agent: "factory"), report("colony://local/data/work/2", agent: "factory"),
    report("colony://local/data/work/3", agent: "factory"), report("colony://local/agent/miner/run/1", agent: "miner"),
    report("colony://local/agent/factory-scout/run/1", agent: "factory-scout"),
    report("colony://local/agent/loose/run/2", agent: "loose", asks: 0, status: "blocked"),
].joined(separator: ",")

/// Settings in memory: a suite of its own would leave a file in ~/Library/Preferences.
private final class OwnDefaults: UserDefaults, @unchecked Sendable {
    private var values: [String: Any] = [:]
    override func object(forKey key: String) -> Any? { values[key] }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
}

private func ownDefaults() -> UserDefaults { OwnDefaults(suiteName: nil)! }

/// Three pieces of work and three agents over two projects, with no daemon.
@MainActor private func filled(_ defaults: UserDefaults = ownDefaults()) throws -> Store {
    let store = Store(path: "/nonexistent", defaults: defaults)
    store.known = try decode(projects)
    store.work = try decode(line)
    store.agents = try decode(agents)
    store.needsYou = try decode("[\(urgent)]")
    return store
}

/// Two repositories with one folder name stay apart, and nothing that waits is ever uncounted.
@MainActor
@Test func aProjectNarrowsTheAppAndHidesNoQuestion() throws {
    let store = try filled()
    #expect(store.scope == nil)
    #expect(store.board.map(\.id) == [1, 2, 3])
    #expect(store.urgentHere.map(\.project) == [7, 9, Project.none])
    #expect(store.asksHere.count == store.waiting)
    #expect(store.elsewhere == 0)

    let all = store.waiting
    for id in [7, 9, Project.none] {
        store.pick(id)
        #expect(store.scope == id)
        #expect(store.waiting == all, "the title bar counts everything")
        #expect(store.asksHere.count == store.waiting(in: id))
        #expect(store.asksHere.count + store.urgentHere.flatMap(\.reports).count(where: \.isFailure) + store.elsewhere == all + 1)
    }
    #expect([7, 9, Project.none].map(store.waiting(in:)).reduce(0, +) == all)

    store.pick(7)
    #expect(store.board.map(\.id) == [1])
    #expect(store.repos == ["/a/web"])
    #expect(store.asksHere.map(\.report.agent) == ["factory", "miner"])
    store.pick(Project.none)
    #expect(store.repos == ["/c"])
    #expect(store.asksHere.map(\.report.agent) == ["factory", "factory-scout"])
}

/// What is opened from anywhere is never hidden by the project picked, and what a pick hides
/// is no longer selected.
@MainActor
@Test func openingSomethingPicksItsProject() throws {
    let store = try filled()
    store.pick(7)
    store.select(work: 2)
    #expect(store.scope == 9)
    store.pick(7)
    #expect(store.selectedWork == nil)
    store.select(agent: "loose")
    #expect(store.scope == Project.none)
    store.select(agent: "factory-scout")
    #expect(store.scope == Project.none, "a shared agent shows in every project")
    store.pick(nil)
    store.select(work: 1)
    #expect(store.scope == nil, "All projects hides nothing")
}

/// The pick outlives the app. One whose project is gone, or that an older daemon does not
/// know, counts as all of them.
@MainActor
@Test func thePickIsKeptAndFallsBackToAll() throws {
    let defaults = ownDefaults()
    try filled(defaults).pick(9)
    let store = try filled(defaults)
    #expect(store.scope == 9)
    store.known?.projects.removeAll { $0.id == 9 }
    #expect(store.scope == nil)
    #expect(store.board.count == 3)
    store.known = nil
    store.pick(Project.none)
    #expect(store.scope == nil)
    #expect(store.board.count == 3)
    #expect(!store.hasLoose)
}

/// Directions for another project, or for a repository of one, do not show.
@MainActor
@Test func directionsAreThoseThatHoldHere() throws {
    let store = try filled()
    store.chat = try decode(#"{"messages":[],"dashboards":[],"thinking":false,"directions":[{"id":1,"text":"all"},{"id":2,"text":"colony","project":7},{"id":3,"text":"site","project":9},{"id":4,"text":"web","repo":"/b/web"}]}"#)
    #expect(store.directions.map(\.id) == [1, 2, 3, 4])
    store.pick(7)
    #expect(store.directions.map(\.id) == [1, 2])
    store.pick(9)
    #expect(store.directions.map(\.id) == [1, 3, 4])
}

/// A deleted project goes at once and what was in it stays; undone, it is back and still picked.
@MainActor
@Test func deletingAProjectCanBeUndone() async throws {
    let store = try filled()
    store.pick(7)
    let project = try #require(store.project)
    store.remove(project, after: .milliseconds(50))
    #expect(store.projects.map(\.id) == [9])
    #expect(store.scope == nil)
    #expect(store.home(repo: "/a/web") == Project.none)
    #expect(store.board.count == 3)
    try #require(store.undo).run()
    try await Task.sleep(for: .milliseconds(120))
    #expect(store.scope == 7)
    #expect(store.projectError == nil, "the daemon was not told")

    store.remove(project, after: .milliseconds(1))
    try await Task.sleep(for: .milliseconds(100))
    #expect(store.projectError == "colonyd is not connected")
    #expect(store.projects.map(\.id) == [7, 9], "refused: it is back")
}

/// A move shows at once, takes it out of the project it was in, and can be taken back.
@MainActor
@Test func aMoveTakesItOutOfTheOtherAndCanBeUndone() async throws {
    let path = NSTemporaryDirectory() + "ade-\(UUID().uuidString.prefix(8)).sock"
    try FakeDaemon.start(path: path) { peer in
        FakeDaemon.serveLines(peer) { id, method in
            switch method {
            case "subscribe": #"{"id":\#(id),"result":{"subscribed":true,"after":0}}"#
            case "hello": #"{"id":\#(id),"result":{"protocol":1,"pid":1}}"#
            case "agents": #"{"id":\#(id),"result":\#(agents)}"#
            case "work": #"{"id":\#(id),"result":\#(line)}"#
            case "feed": #"{"id":\#(id),"result":{"needs_you":[],"feed":[]}}"#
            case "projects", "place": #"{"id":\#(id),"result":\#(projects)}"#
            case "save_project": #"{"id":\#(id),"result":{"id":7}}"#
            default: #"{"id":\#(id),"error":"unknown method '\#(method)'"}"#
            }
        }
    }
    let store = Store(path: path, defaults: ownDefaults())
    let following = Task { await store.connect() }
    defer { following.cancel() }
    func until(_ done: () -> Bool) async throws {
        for _ in 0..<200 where !done() { try await Task.sleep(for: .milliseconds(10)) }
        #expect(done())
    }
    try await until { store.projects.count == 2 }

    store.put("/c", \.repos, in: 7)
    try await until { store.home(repo: "/c") == 7 }
    #expect(store.undo == nil, "it was in none: take it out again there")
    store.put("/b/web", \.repos, in: 7)
    try await until { store.undo != nil }
    #expect(store.undo?.text == "Moved web from Site to Colony")
    #expect(store.projects.map(\.repos) == [["/a/web", "/c", "/b/web"], []])
    store.undo?.run()
    #expect(store.undo == nil)
    try await until { store.home(repo: "/b/web") == 9 }
    #expect(store.projects.map(\.repos) == [["/a/web", "/c"], ["/b/web"]])
    store.put("miner", \.agents, in: Project.none)
    try await until { store.home(agent: "miner") == Project.none }
}
