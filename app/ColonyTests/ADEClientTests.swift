import Darwin
import Foundation
import Testing
@testable import Colony

/// Replies arrive in the reverse order of the requests: each must still reach its own caller,
/// even while another connection sits idle, as a subscribe stream does.
@Test func eachReplyReachesTheRequestWithItsID() async throws {
    let quietPath = socketPath()
    try FakeDaemon.start(path: quietPath, silent: true)
    let quiet = try ADEClient(path: quietPath)
    let pending = Task { try await quiet.request("subscribe", as: Hello.self) }
    defer { pending.cancel() }

    let path = socketPath()
    try FakeDaemon.start(path: path)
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

private func socketPath() -> String {
    NSTemporaryDirectory() + "ade-\(UUID().uuidString.prefix(8)).sock"
}

/// Silent: accepts and never answers. Otherwise waits for two request lines, then answers them last first: hello gets a result, anything else an error.
private enum FakeDaemon {
    static func start(path: String, silent: Bool = false) throws {
        unlink(path)
        var addr = try unixAddress(path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0, listen(fd, 1) == 0 else { throw ADEClient.Failure.connect("fake daemon") }
        Thread.detachNewThread {
            let peer = FileHandle(fileDescriptor: accept(fd, nil, nil), closeOnDealloc: true)
            if silent { Thread.sleep(forTimeInterval: 5); return }
            var buffer = Data()
            while buffer.filter({ $0 == 10 }).count < 2 {
                let chunk = peer.availableData
                if chunk.isEmpty { return }
                buffer.append(chunk)
            }
            let requests = buffer.split(separator: 10).map {
                try! JSONSerialization.jsonObject(with: Data($0)) as! [String: Any]
            }
            for request in requests.reversed() {
                let id = request["id"] as! Int
                let reply: [String: Any] = request["method"] as? String == "hello"
                    ? ["id": id, "result": ["protocol": 1, "pid": 7]]
                    : ["id": id, "error": "nope"]
                peer.write(try! JSONSerialization.data(withJSONObject: reply) + Data([10]))
            }
            Thread.sleep(forTimeInterval: 2)
        }
    }
}
