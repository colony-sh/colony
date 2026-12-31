import Foundation
import Testing
@testable import Colony

private func item(_ id: Int, _ state: String, active: String? = nil, asks: Bool = false) -> String {
    let who = active.map { "\"\($0)\"" } ?? "null"
    let ask = asks ? #"{"address":"colony://local/data/work/\#(id)/ask/1","question":"q","options":["start","revise","drop"]}"# : "null"
    return #"{"id":\#(id),"address":"colony://local/data/work/\#(id)","title":"t\#(id)","brief":"","repo":"/r","base":"main","source":null,"branch":"factory/\#(id)","state":"\#(state)","active":\#(who),"fails":0,"ask":\#(ask),"has_plan":false,"has_diff":false,"plan":null,"history":[{"at":1,"state":"plan","why":"filed"}]}"#
}

/// What waits on you comes first, then what is being worked on; only the newest finished show.
@Test func theBoardPutsWhatWaitsOnYouFirst() throws {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    let json = "[" + [
        item(1, "merged"), item(2, "plan_gate", asks: true), item(3, "build", active: "factory-builder"),
        item(4, "verify"), item(5, "dropped"), item(6, "staged", asks: true),
    ].joined(separator: ",") + "]"
    let work = try decoder.decode([WorkItem].self, from: Data(json.utf8))
    let board = WorkItem.board(work, finished: 1)
    #expect(board.map(\.id) == [6, 2, 3, 4, 5])
    #expect(BoardColumn.allCases.map { $0.items(work).map(\.id) } == [[6], [], [2], [3], [4], [], [1]])
    #expect(board.map(\.detail) == ["staged · you", "plan gate · you", "build · factory-builder", "verify", "dropped"])
}

/// A drop leaves the board at once. Undone, nothing is sent; else the daemon gets it.
@MainActor
@Test func aDropCanBeUndone() async throws {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    let work = try decoder.decode(WorkItem.self, from: Data(item(6, "staged", asks: true).utf8))
    let ask = try #require(work.ask).address
    let store = Store(path: "/nonexistent")
    store.work = [work]

    store.drop(work, after: .milliseconds(50))
    #expect(store.board.isEmpty)
    store.undoDrop()
    try await Task.sleep(for: .milliseconds(120))
    #expect(store.board.map(\.id) == [6])
    #expect(store.failed[ask] == nil)

    store.drop(work, after: .milliseconds(1))
    try await Task.sleep(for: .milliseconds(100))
    #expect(store.failed[ask] == "colonyd is not connected")
    #expect(store.board.map(\.id) == [6])
}

/// Filing selects the new work; a daemon without the factory shows no board and stays connected.
@MainActor
@Test(arguments: [true, false])
func workIsFiledAndAnOlderDaemonHasNoBoard(hasFactory: Bool) async throws {
    let path = NSTemporaryDirectory() + "ade-\(UUID().uuidString.prefix(8)).sock"
    try FakeDaemon.start(path: path) { peer in
        FakeDaemon.serveLines(peer) { id, method in
            switch method {
            case "subscribe": #"{"id":\#(id),"result":{"subscribed":true,"after":0}}"#
            case "hello": #"{"id":\#(id),"result":{"protocol":1,"pid":1}}"#
            case "agents": #"{"id":\#(id),"result":[]}"#
            case "feed": #"{"id":\#(id),"result":{"needs_you":[],"feed":[\#(report)]}}"#
            case "work" where hasFactory: #"{"id":\#(id),"result":[\#(item(3, "plan"))]}"#
            case "file" where hasFactory: #"{"id":\#(id),"result":{"id":3,"address":"colony://local/data/work/3"}}"#
            default: #"{"id":\#(id),"error":"unknown method '\#(method)'"}"#
            }
        }
    }
    let store = Store(path: path)
    let following = Task { await store.connect() }
    defer { following.cancel() }
    for _ in 0..<300 where store.feed.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
    #expect(store.feed.first?.source == "factory · work 3")
    #expect((store.work != nil) == hasFactory)

    store.select(agent: "a")
    let refused = await store.file(title: "t", brief: "", repo: "/r")
    #expect((refused == nil) == hasFactory)
    #expect(store.selectedWork == (hasFactory ? 3 : nil))
    #expect(store.screen == (hasFactory ? .board : .terminal))
}

private let report = #"{"address":"colony://local/data/work/3","agent":"factory","run":3,"at":0,"headline":"h","status":"fine","body":"","evidence":[],"asks":[]}"#

/// The coordinator's reply as the daemon sends it, and how a dashboard's figures read.
@Test func theChatAndItsFiguresDecode() throws {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    let json = #"""
    {"messages":[{"id":1,"at":1,"you":true,"text":"hi","yes":null,"results":[]},
     {"id":2,"at":2,"you":false,"text":"ok","answers":1,"staged":[4],"show":[2],"yes":null,"results":[],
      "actions":[{"text":"Start #4 New","detail":"In r. Brief: b","action":{"do":"start","work":4}},{"text":"Start #1 Old","action":{"do":"start","work":1}}],
      "dashboard":{"name":"Now","span":"","blocks":[{"title":"t","kind":"number","unit":"seconds","sql":"SELECT 1"}]}}],
     "directions":[{"id":3,"text":"Only bugs","repo":null}],"dashboards":[],"thinking":false}
    """#
    let chat = try decoder.decode(Chat.self, from: Data(json.utf8))
    #expect(chat.messages[1].yesLabel == "Start all 2")
    #expect(chat.messages[1].actions?.map(\.detail) == ["In r. Brief: b", nil])
    #expect(chat.messages[1].dashboard?.blocks.first?.unit == "seconds")

    let figures = try decoder.decode(Figures.self, from: Data(#"""
    {"repos":["a"],"results":[{"columns":["x"],"rows":[["Plan",16800],[null,58.4],["b",41200000]]},{"error":"no"}]}
    """#.utf8))
    let rows = try #require(figures.results[0].rows)
    #expect(rows[0][1].shown("seconds") == "4h 40m")
    #expect(rows[1].map { $0.shown("percent") } == ["–", "58%"])
    #expect(rows[2][1].number == 41_200_000)
    #expect(figures.results[1].error == "no")
}

/// Picking a factory narrows the board, and picking work of another one goes to that one.
@MainActor
@Test func theBoardShowsOneFactoryOrAll() throws {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    let marketing = item(2, "build").replacingOccurrences(of: #""source":null"#, with: #""source":null,"factory":"marketing""#)
    let store = Store(path: "/nonexistent")
    store.work = try decoder.decode([WorkItem].self, from: Data("[\(item(1, "plan")),\(marketing)]".utf8))
    // An older daemon names no factory: that work is software.
    #expect(store.shown.map(\.madeBy) == [.software, .marketing])
    store.select(work: 2)
    #expect(store.factory == nil)

    store.factory = .marketing
    #expect(store.shown.map(\.id) == [2])
    store.select(work: 1)
    #expect(store.factory == .software)
    #expect(store.shown.map(\.id) == [1])
    #expect(store.board.count == 2)

    #expect(BoardColumn.build.title(.marketing) == "Write")
    #expect(BoardColumn.verify.title(.content) == "Review")
    #expect(BoardColumn.build.title(nil) == "Build")
}

/// New files read as text; anything that changes a file stays a diff.
@Test func newFilesReadAsText() {
    let new = """
    diff --git a/content/a.md b/content/a.md
    new file mode 100644
    index 0000000..1111111
    --- /dev/null
    +++ b/content/a.md
    @@ -0,0 +1,3 @@
    +# Hello
    +
    +++ two pluses
    diff --git a/b.md b/b.md
    new file mode 100644
    --- /dev/null
    +++ b/b.md
    @@ -0,0 +1 @@
    +Bye
    \\ No newline at end of file
    """.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    #expect(WrittenFile.read(new) == [
        WrittenFile(path: "content/a.md", text: "# Hello\n\n++ two pluses"), WrittenFile(path: "b.md", text: "Bye"),
    ])
    let edit = ["diff --git a/c b/c", "index 1..2 100644", "--- a/c", "+++ b/c", "@@ -1 +1 @@", "-x", "+y"]
    #expect(WrittenFile.read(edit) == nil)
    #expect(WrittenFile.read(new + edit) == nil)
    #expect(WrittenFile.read(edit + new) == nil)
    #expect(WrittenFile.read([]) == nil)
}

/// A session as it grows: a result joins its call, and each reads as it would in a terminal.
@Test func aSessionReadsAsItWasRun() throws {
    func page(_ entries: String, next: Int, live: Bool, log: Bool = false) throws -> Session.Page {
        try Session.page(from: Data(#"{"id":1,"result":{"entries":[\#(entries)],"next":\#(next),"more":false,"live":\#(live),"private":false,"from_log":\#(log)}}"#.utf8))
    }
    var session = Session()
    session.add(try page(#"""
    {"kind":"system","text":"You build.","model":"m","at":1000},{"kind":"user","text":"Greet","at":1000},{"kind":"new_kind","at":1},
    {"kind":"call","id":"c","tool":"shell","input":{"command":"ls"},"at":2000},{"kind":"call","id":"c","tool":"file_read","input":{"path":"a","n":1},"at":2000}
    """#, next: 40, live: true))
    #expect(session.entries.map(\.kind) == [.system, .user, .call, .call])
    #expect(session.entries[0].name == "m")
    #expect(session.entries[2].text == "ls")
    #expect(session.entries[3].text.contains(#""path" : "a""#))
    #expect(session.entries[2].output == nil && session.live && session.next == 40)

    session.add(try page(#"""
    {"kind":"result","id":"c","output":"{\"success\":false,\"data\":null,\"error\":\"no a\"}"},
    {"kind":"result","id":"c","output":"{\"success\":true,\"data\":{\"exit\":2,\"stdout\":\"x\\n\",\"stderr\":\"bad\\n\",\"truncated\":false}}"},
    {"kind":"text","text":"Done.\n","at":3000},{"kind":"end","status":"ERROR","text":"stopped","at":4000}
    """#, next: 90, live: false))
    #expect(session.entries[2].output == "no a" && session.entries[2].failed)
    #expect(session.entries[3].output == "x\nbad\n[exit 2]" && session.entries[3].failed)
    #expect(session.entries.suffix(2).map(\.text) == ["Done.", "stopped"])
    #expect(session.entries.last?.failed == true && !session.live)

    // One from the log is whole each time.
    session.add(try page(#"{"kind":"text","text":"old","at":1}"#, next: 0, live: false, log: true))
    #expect(session.entries.map(\.text) == ["old"])
}

/// The run going on can be watched; one from an older daemon has none.
@Test func workHasTheRunsOfItsAgents() throws {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    let old = item(1, "build", active: "factory-builder")
    let runs = #""runs":[{"address":"a/run/1","agent":"factory-planner","state":"plan","at":0,"ended":240000,"outcome":"missed","tokens":41200},{"address":"a/run/2","agent":"factory-builder","state":"build","at":0,"ended":null,"outcome":null,"tokens":0}],"history""#
    let work = try decoder.decode(WorkItem.self, from: Data(old.replacingOccurrences(of: #""history""#, with: runs).utf8))
    #expect(work.liveRun?.address == "a/run/2")
    #expect(work.runs?.map(\.line) == ["Plan · 4m · did not finish · 41k tokens", "Build · running"])
    #expect(try decoder.decode(WorkItem.self, from: Data(old.utf8)).liveRun == nil)
}
