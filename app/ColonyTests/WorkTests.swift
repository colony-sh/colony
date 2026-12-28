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
