import Observation
import SwiftUI

/// What the window shows, read from colonyd through the ADE socket.
@MainActor @Observable
final class Store {
    enum Link {
        case connecting
        case connected(Hello)
        case down(String)
    }

    var link: Link = .connecting
    var agents: [Agent] = []
    /// Reports with an unanswered ask or note.
    var needsYou: [Report] = []
    /// Every other report, newest first.
    var feed: [Report] = []
    private var client: ADEClient?

    var waiting: Int {
        needsYou.reduce(0) { count, report in count + report.asks.filter { $0.answer == nil }.count }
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
        let requests = try ADEClient()
        let stream = try ADEClient()
        defer { Task { await requests.close(); await stream.close() } }
        let events = try await stream.subscribe()
        client = requests
        link = .connected(try await requests.request("hello", as: Hello.self))

        let (changes, changed) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let watcher = Task {
            do { for try await _ in events { changed.yield() } } catch {}
            changed.finish()
        }
        defer { watcher.cancel() }

        for await _ in changes {
            async let agents = requests.request("agents", as: [Agent].self)
            async let feed = requests.request("feed", as: Feed.self)
            show(agents: try await agents, feed: try await feed)
        }
        throw ADEClient.Failure.closed
    }

    private func show(agents: [Agent], feed: Feed) {
        let first = self.agents.isEmpty && self.feed.isEmpty && needsYou.isEmpty
        let urgent = Set(feed.needsYou.map(\.id))
        withAnimation(first ? nil : .snappy(duration: 0.15)) {
            self.agents = agents.sorted { ($0.isRetired ? 1 : 0, $0.name) < ($1.isRetired ? 1 : 0, $1.name) }
            needsYou = feed.needsYou
            self.feed = feed.feed.filter { !urgent.contains($0.id) }
        }
    }
}
