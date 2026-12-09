import Observation

/// What the window shows, read from colonyd through the ADE socket.
@MainActor @Observable
final class Store {
    enum Link {
        case connecting
        case connected(Hello)
        case down(String)
    }

    var link: Link = .connecting
    private var client: ADEClient?

    /// Retries every 2 s until the daemon answers `hello`.
    func connect() async {
        while !Task.isCancelled {
            do {
                let client = try ADEClient()
                self.client = client
                link = .connected(try await client.request("hello", as: Hello.self))
                return
            } catch {
                link = .down(String(describing: error))
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}

struct Hello: Decodable, Sendable {
    let `protocol`: Int
    let pid: Int
    let viewport: String?
}
