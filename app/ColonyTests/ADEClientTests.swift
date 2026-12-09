import Darwin
import Foundation
import Testing
@testable import Colony

/// Replies arrive in the reverse order of the requests: each must still reach its own caller,
/// even while another connection sits idle, as a subscribe stream does.
@Test func eachReplyReachesTheRequestWithItsID() async throws {
    let quietPath = socketPath()
    try FakeDaemon.start(path: quietPath) { _ in Thread.sleep(forTimeInterval: 5) }
    let quiet = try ADEClient(path: quietPath)
    let pending = Task { try await quiet.request("subscribe", as: Hello.self) }
    defer { pending.cancel() }

    let path = socketPath()
    try FakeDaemon.start(path: path) { peer in
        for request in FakeDaemon.read(peer, lines: 2).reversed() {
            let id = request["id"] as! Int
            FakeDaemon.send(peer, request["method"] as? String == "hello"
                ? ["id": id, "result": ["protocol": 1, "pid": 7]]
                : ["id": id, "error": "nope"])
        }
        Thread.sleep(forTimeInterval: 2)
    }
    let client = try ADEClient(path: path)

    async let hello = client.request("hello", as: Hello.self)
    async let boom = client.request("boom", as: Hello.self)

    #expect(try await hello.pid == 7)
    do {
        _ = try await boom
        Issue.record("boom should have failed")
    } catch ADEClient.Failure.daemon(let why) {
        #expect(why == "nope")
    }
}

/// A subscription gets its first reply and every event after it, then ends when the daemon goes.
@Test func subscribeStreamsEveryLineThenEndsClosed() async throws {
    let path = socketPath()
    try FakeDaemon.start(path: path) { peer in
        let id = FakeDaemon.read(peer, lines: 1)[0]["id"] as! Int
        FakeDaemon.send(peer, ["id": id, "result": ["subscribed": true, "after": 5]])
        FakeDaemon.send(peer, ["id": id, "event": ["seq": 6]])
        FakeDaemon.send(peer, ["id": id, "event": ["seq": 7]])
    }
    let client = try ADEClient(path: path)

    var lines = 0
    do {
        for try await _ in try await client.subscribe() { lines += 1 }
        Issue.record("the stream should end with closed")
    } catch ADEClient.Failure.closed {}
    #expect(lines == 3)
}

private func socketPath() -> String {
    NSTemporaryDirectory() + "ade-\(UUID().uuidString.prefix(8)).sock"
}

/// A daemon that runs `serve` on its own thread for each connection, which closes when it returns.
enum FakeDaemon {
    static func start(path: String, serve: @escaping @Sendable (FileHandle) -> Void) throws {
        unlink(path)
        var addr = try unixAddress(path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0, listen(fd, 8) == 0 else { throw ADEClient.Failure.connect("fake daemon") }
        Thread.detachNewThread {
            while true {
                let peer = accept(fd, nil, nil)
                if peer < 0 { return }
                Thread.detachNewThread { serve(FileHandle(fileDescriptor: peer, closeOnDealloc: true)) }
            }
        }
    }

    /// Answers each request line with `reply(id, method)`, a JSON line, until the peer goes.
    static func serveLines(_ peer: FileHandle, reply: (Int, String) -> String?) {
        var buffer = Data()
        while true {
            let chunk = peer.availableData
            if chunk.isEmpty { return }
            buffer.append(chunk)
            while let newline = buffer.firstIndex(of: 10) {
                let request = try! JSONSerialization.jsonObject(with: Data(buffer[..<newline])) as! [String: Any]
                buffer = Data(buffer[(newline + 1)...])
                if let line = reply(request["id"] as! Int, request["method"] as! String) {
                    peer.write(Data((line + "\n").utf8))
                }
            }
        }
    }

    static func read(_ peer: FileHandle, lines count: Int) -> [[String: Any]] {
        var buffer = Data()
        while buffer.filter({ $0 == 10 }).count < count {
            let chunk = peer.availableData
            if chunk.isEmpty { break }
            buffer.append(chunk)
        }
        return buffer.split(separator: 10).map {
            try! JSONSerialization.jsonObject(with: Data($0)) as! [String: Any]
        }
    }

    static func send(_ peer: FileHandle, _ object: [String: Any]) {
        peer.write(try! JSONSerialization.data(withJSONObject: object) + Data([10]))
    }
}
