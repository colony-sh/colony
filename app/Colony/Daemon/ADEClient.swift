import Darwin
import Foundation

/// A connection to colonyd's ADE socket: newline-delimited JSON, protocol 1.
/// Requests carry an id, and each reply is routed back to the request with that id.
/// See colony-shell/crates/colony-exec/src/ade.rs.
actor ADEClient {
    enum Failure: Error, CustomStringConvertible {
        case connect(String)
        case daemon(String)
        case closed

        var description: String {
            switch self {
            case .connect(let why): why
            case .daemon(let why): why
            case .closed: "connection closed"
            }
        }
    }

    static var defaultPath: String { NSHomeDirectory() + "/.colony/events/ade.sock" }

    private let handle: FileHandle
    private var nextID = 0
    private var waiting: [Int: CheckedContinuation<Data, Error>] = [:]
    private var reader: Task<Void, Never>?

    init(path: String = ADEClient.defaultPath) throws {
        handle = FileHandle(fileDescriptor: try unixConnect(path), closeOnDealloc: true)
    }

    func request<T: Decodable & Sendable>(
        _ method: String, params: [String: String] = [:], as: T.Type
    ) async throws -> T {
        if reader == nil { reader = Task { await readLoop() } }
        nextID += 1
        let id = nextID
        var line = try JSONSerialization.data(withJSONObject: ["id": id, "method": method, "params": params])
        line.append(UInt8(ascii: "\n"))
        let reply = try await withCheckedThrowingContinuation { waiter in
            waiting[id] = waiter
            do {
                try handle.write(contentsOf: line)
            } catch {
                waiting[id] = nil
                waiter.resume(throwing: error)
            }
        }
        return try JSONDecoder().decode(Reply<T>.self, from: reply).result
    }

    /// Reads through this handle's own readability handler. Not `FileHandle.bytes`: that serves
    /// every handle from one shared blocking reader, so an idle connection starves the others.
    private func readLoop() async {
        let chunks = AsyncStream<Data> { out in
            handle.readabilityHandler = { handle in
                let chunk = handle.availableData
                if chunk.isEmpty {
                    handle.readabilityHandler = nil
                    out.finish()
                } else {
                    out.yield(chunk)
                }
            }
        }
        var buffer = Data()
        for await chunk in chunks {
            buffer.append(chunk)
            while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
                route(Data(buffer[..<newline]))
                buffer = Data(buffer[(newline + 1)...])
            }
        }
        for waiter in waiting.values { waiter.resume(throwing: Failure.closed) }
        waiting = [:]
    }

    private func route(_ line: Data) {
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: line),
              let id = envelope.id,
              let waiter = waiting.removeValue(forKey: id)
        else { return }
        if let error = envelope.error {
            waiter.resume(throwing: Failure.daemon(error))
        } else {
            waiter.resume(returning: line)
        }
    }
}

private struct Envelope: Decodable {
    let id: Int?
    let error: String?
}

private struct Reply<T: Decodable>: Decodable {
    let result: T
}

func unixAddress(_ path: String) throws -> sockaddr_un {
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(path.utf8)
    guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else {
        throw ADEClient.Failure.connect("socket path too long: \(path)")
    }
    withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: bytes) }
    return addr
}

private func unixConnect(_ path: String) throws -> Int32 {
    var addr = try unixAddress(path)
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { throw ADEClient.Failure.connect(String(cString: strerror(errno))) }
    let rc = withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
        }
    }
    guard rc == 0 else {
        let why = String(cString: strerror(errno))
        close(fd)
        throw ADEClient.Failure.connect(why)
    }
    return fd
}
