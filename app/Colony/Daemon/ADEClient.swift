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
    private var streams: [Int: AsyncThrowingStream<Data, Error>.Continuation] = [:]
    private var reader: Task<Void, Never>?
    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()

    init(path: String = ADEClient.defaultPath) throws {
        handle = FileHandle(fileDescriptor: try unixConnect(path), closeOnDealloc: true)
    }

    func request<T: Decodable & Sendable>(
        _ method: String, params: [String: any Sendable] = [:], as: T.Type
    ) async throws -> T {
        try decoder.decode(Reply<T>.self, from: try await raw(method, params: params)).result
    }

    /// The whole reply line, for results with no fixed shape (`open`).
    func raw(_ method: String, params: [String: any Sendable] = [:]) async throws -> Data {
        startReading()
        let id = newID()
        let line = try encode(id: id, method: method, params: params)
        let reply = try await withCheckedThrowingContinuation { waiter in
            waiting[id] = waiter
            do {
                try handle.write(contentsOf: line)
            } catch {
                waiting[id] = nil
                waiter.resume(throwing: error)
            }
        }
        return reply
    }

    /// Every line the daemon sends for this subscription: first `{result: {subscribed, after}}`,
    /// then one `{event}` per log event, from `after` on. Ends with `Failure.closed` when the
    /// connection goes. The daemon hands the whole connection to the stream, so use a client of its own.
    func subscribe(after seq: Int64? = nil) throws -> AsyncThrowingStream<Data, Error> {
        startReading()
        let id = newID()
        let (stream, out) = AsyncThrowingStream.makeStream(of: Data.self)
        streams[id] = out
        var params: [String: Any] = [:]
        if let seq { params["after"] = seq }
        do {
            try handle.write(contentsOf: try encode(id: id, method: "subscribe", params: params))
        } catch {
            streams[id] = nil
            throw error
        }
        return stream
    }

    /// Ends the connection. Pending requests and streams fail with `Failure.closed`.
    func close() {
        shutdown(handle.fileDescriptor, SHUT_RDWR)
    }

    private func newID() -> Int {
        nextID += 1
        return nextID
    }

    private func encode(id: Int, method: String, params: [String: Any]) throws -> Data {
        var line = try JSONSerialization.data(withJSONObject: ["id": id, "method": method, "params": params])
        line.append(UInt8(ascii: "\n"))
        return line
    }

    private func startReading() {
        if reader == nil { reader = Task { await readLoop() } }
    }

    /// Reads through this handle's own readability handler. Not `FileHandle.bytes`: that serves
    /// every handle from one shared blocking reader, so an idle connection starves the others.
    private func readLoop() async {
        let (chunks, out) = AsyncStream.makeStream(of: Data.self)
        handle.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                out.finish()
            } else {
                out.yield(chunk)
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
        for stream in streams.values { stream.finish(throwing: Failure.closed) }
        streams = [:]
    }

    private func route(_ line: Data) {
        guard let envelope = try? decoder.decode(Envelope.self, from: line), let id = envelope.id else { return }
        if let stream = streams[id] {
            if let error = envelope.error {
                stream.finish(throwing: Failure.daemon(error))
                streams[id] = nil
            } else {
                stream.yield(line)
            }
        } else if let waiter = waiting.removeValue(forKey: id) {
            if let error = envelope.error {
                waiter.resume(throwing: Failure.daemon(error))
            } else {
                waiter.resume(returning: line)
            }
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
