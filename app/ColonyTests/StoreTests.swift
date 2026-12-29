import Foundation
import Testing
@testable import Colony

private let askAddress = "colony://local/agent/a/run/1/ask/1"

/// The answer shows at once; when the daemon refuses it, the ask comes back with the reason.
@MainActor
@Test func aRefusedAnswerShowsAtOnceThenComesBack() async throws {
    let path = NSTemporaryDirectory() + "ade-\(UUID().uuidString.prefix(8)).sock"
    let report = #"{"address":"colony://local/agent/a/run/1","agent":"a","run":1,"at":0,"headline":"h","status":"needs_you","body":"","evidence":[],"asks":[{"address":"\#(askAddress)","question":"Send it?","options":["yes","no"],"note":false}]}"#
    let gate = DispatchSemaphore(value: 0)  // holds the answer's reply until the optimistic state is checked
    try FakeDaemon.start(path: path) { peer in
        FakeDaemon.serveLines(peer) { id, method in
            switch method {
            case "subscribe": #"{"id":\#(id),"result":{"subscribed":true,"after":0}}"#
            case "hello": #"{"id":\#(id),"result":{"protocol":1,"pid":1}}"#
            case "projects": #"{"id":\#(id),"error":"unknown method 'projects'"}"#
            case "agents", "work": #"{"id":\#(id),"result":[]}"#
            case "chat": #"{"id":\#(id),"result":{"messages":[],"directions":[],"dashboards":[],"thinking":false}}"#
            case "feed": #"{"id":\#(id),"result":{"needs_you":[\#(report)],"feed":[]}}"#
            default: { gate.wait(); return #"{"id":\#(id),"error":"no such ask"}"# }()
            }
        }
    }
    let store = Store(path: path)
    let following = Task { await store.connect() }
    defer { following.cancel() }
    try await until { store.waiting == 1 }

    store.answer(askAddress, with: "yes")
    #expect(store.pending[askAddress] == "yes")
    #expect(store.waiting == 0)

    gate.signal()
    try await until { store.failed[askAddress] != nil }
    #expect(store.failed[askAddress] == "no such ask")
    #expect(store.pending[askAddress] == nil)
    #expect(store.waiting == 1)
}

/// A dismissed ask and a dismissed failed run go at once; the snapshot after them keeps them
/// gone, and one the daemon refuses comes back with the reason.
@MainActor
@Test func whatIsDismissedGoesAtOnceAndComesBackIfRefused() async throws {
    let path = NSTemporaryDirectory() + "ade-\(UUID().uuidString.prefix(8)).sock"
    let run = "colony://local/agent/a/run/"
    let asks = #"{"address":"\#(run)1","agent":"a","run":1,"at":0,"headline":"h","status":"needs_you","body":"","evidence":[],"asks":[{"address":"\#(askAddress)","question":"Send it?","options":["yes","no"],"note":false,"dismissed":false}]}"#
    let failure = #"{"address":"\#(run)2","agent":"a","run":2,"at":0,"headline":"h","status":"blocked","body":"","evidence":[],"asks":[]}"#
    let gate = DispatchSemaphore(value: 0)
    try FakeDaemon.start(path: path) { peer in
        FakeDaemon.serveLines(peer) { id, method in
            switch method {
            case "subscribe": #"{"id":\#(id),"result":{"subscribed":true,"after":0}}"#
            case "hello": #"{"id":\#(id),"result":{"protocol":1,"pid":1}}"#
            case "projects": #"{"id":\#(id),"error":"unknown method 'projects'"}"#
            case "agents", "work": #"{"id":\#(id),"result":[]}"#
            case "chat": #"{"id":\#(id),"result":{"messages":[],"directions":[],"dashboards":[],"thinking":false}}"#
            case "feed": #"{"id":\#(id),"result":{"needs_you":[\#(asks),\#(failure)],"feed":[]}}"#
            default: { gate.wait(); return #"{"id":\#(id),"error":"unknown method 'dismiss'"}"# }()
            }
        }
    }
    let store = Store(path: path)
    let following = Task { await store.connect() }
    defer { following.cancel() }
    try await until { store.waiting == 1 }
    #expect(store.urgent.map(\.isFailure) == [false, true])

    store.dismiss(askAddress)
    #expect(store.waiting == 0)
    #expect(store.pending.isEmpty, "it is not an answer")
    store.dismiss(run + "2")
    #expect(store.urgent.map(\.run) == [1])

    gate.signal()
    gate.signal()
    try await until { store.failed[askAddress] != nil && store.failed[run + "2"] != nil }
    #expect(store.failed[askAddress]?.contains("too old") == true)
    #expect(store.waiting == 1)
    #expect(store.urgent.count == 2)
}

/// An ask someone dismissed is no longer open, and a daemon that cannot dismiss says nothing.
@Test func aDismissedAskIsNotOpen() throws {
    func ask(_ more: String) throws -> Ask {
        let json = #"{"address":"\#(askAddress)","question":"q","options":[],"note":false\#(more)}"#
        return try JSONDecoder().decode(Ask.self, from: Data(json.utf8))
    }
    #expect(try ask("").isOpen)
    #expect(try ask(#","dismissed":false"#).isOpen)
    #expect(try !ask(#","dismissed":true"#).isOpen)
    #expect(try !ask(#","answer":"yes","dismissed":false"#).isOpen)
}

/// A control the daemon takes returns true; one it refuses shows the daemon's reason.
@MainActor
@Test func aRefusedControlShowsWhy() async throws {
    let path = NSTemporaryDirectory() + "ade-\(UUID().uuidString.prefix(8)).sock"
    try FakeDaemon.start(path: path) { peer in
        FakeDaemon.serveLines(peer) { id, method in
            switch method {
            case "subscribe": #"{"id":\#(id),"result":{"subscribed":true,"after":0}}"#
            case "hello": #"{"id":\#(id),"result":{"protocol":1,"pid":1}}"#
            case "projects": #"{"id":\#(id),"error":"unknown method 'projects'"}"#
            case "agents", "work": #"{"id":\#(id),"result":[]}"#
            case "chat": #"{"id":\#(id),"result":{"messages":[],"directions":[],"dashboards":[],"thinking":false}}"#
            case "feed": #"{"id":\#(id),"result":{"needs_you":[],"feed":[]}}"#
            case "message": #"{"id":\#(id),"result":{"seq":9}}"#
            default: #"{"id":\#(id),"error":"a is paused"}"#
            }
        }
    }
    let store = Store(path: path)
    let following = Task { await store.connect() }
    defer { following.cancel() }
    try await until { if case .connected = store.link { true } else { false } }

    #expect(await store.control("message", agent: "a", message: "hi"))
    #expect(store.controlError == nil)
    #expect(await store.control("run", agent: "a") == false)
    #expect(store.controlError == "a is paused")
}

@MainActor
private func until(_ condition: () -> Bool) async throws {
    for _ in 0..<300 {
        if condition() { return }
        try await Task.sleep(for: .milliseconds(10))
    }
    Issue.record("timed out")
    throw CancellationError()
}
