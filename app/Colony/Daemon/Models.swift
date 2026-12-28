import Foundation

/// The shapes the ADE socket returns (snake_case keys, decoded as camelCase).
/// Only the fields the app shows; the daemon sends more.

struct Hello: Decodable, Sendable {
    let `protocol`: Int
    let pid: Int
    let viewport: String?
}

struct Agent: Decodable, Sendable, Identifiable {
    let name: String
    let address: String
    /// sleeping, running, parked, paused or retired.
    let state: String
    let nextBeat: Int64?
    let everySecs: Int?
    let runs: Int
    let grants: [String]
    let notes: [String]
    let openAsks: [String]
    let proposedNotes: [ProposedNote]
    /// Waiting for its next run. Nil from a daemon older than the `message` method.
    let messages: [String]?

    var id: String { name }
    var isRetired: Bool { state == "retired" }

    struct ProposedNote: Decodable, Sendable {
        let address: String
        let note: String
    }
}

/// A piece of work on the factory line.
struct WorkItem: Decodable, Sendable, Identifiable {
    let id: Int
    let address: String
    let title: String
    let brief: String
    let repo: String
    let base: String
    /// Where the scout found it, such as issue#12. Nil: a person filed it.
    let source: String?
    let branch: String
    /// staged, plan, plan_gate, build, verify, merge_gate, merge, stuck, merged or dropped.
    let state: String
    /// The station on it now, by agent name.
    let active: String?
    /// The question it waits on you with.
    let ask: OpenQuestion?
    let hasPlan: Bool
    let hasDiff: Bool
    let history: [Step]

    var isFinished: Bool { state == "merged" || state == "dropped" }
    /// "plan gate · you", "build · factory-builder", "verify".
    var detail: String {
        let with = ask != nil ? "you" : active
        return [state.replacingOccurrences(of: "_", with: " "), with].compactMap { $0 }.joined(separator: " · ")
    }

    struct OpenQuestion: Decodable, Sendable { let address: String }

    struct Step: Decodable, Sendable {
        let at: Int64
        let state: String
        let why: String
    }

    /// The board's order: what waits on you, then what a station is on, then the rest, newest
    /// first in each; then the `finished` newest that are merged or dropped.
    static func board(_ work: [WorkItem], finished: Int = 5) -> [WorkItem] {
        let newest = work.sorted { $0.id > $1.id }
        let open = newest.filter { !$0.isFinished }
        return open.filter { $0.ask != nil }
            + open.filter { $0.ask == nil && $0.active != nil }
            + open.filter { $0.ask == nil && $0.active == nil }
            + newest.filter(\.isFinished).prefix(finished)
    }
}

/// One event about an agent, from `open` on its address. The daemon sends no data with these.
struct AgentEvent: Decodable, Sendable {
    let seq: Int64
    let at: Int64
    let kind: String
    let subject: String?
}

/// `open`'s reply when the address resolved to JSON.
struct OpenJSON<T: Decodable & Sendable>: Decodable, Sendable {
    let json: T
}

/// One run in an agent's workstream: its events, and its report when it posted one.
struct RunSummary: Identifiable {
    let run: Int
    var fired: Date?
    var answered: Date?
    var outputs = 0
    var diffs = 0
    var report: Report?

    var id: Int { run }

    /// "41s", "3m", "1h 5m": how long the run took, once it has answered.
    var duration: String? {
        guard let fired, let answered else { return nil }
        let seconds = Int(answered.timeIntervalSince(fired).rounded())
        if seconds < 60 { return "\(seconds)s" }
        if seconds < 3600 { return "\(seconds / 60)m" }
        return "\(seconds / 3600)h \(seconds / 60 % 60)m"
    }

    /// Runs newest first, from the agent's events and its reports.
    /// ponytail: reports come from the feed, which holds the newest 200 across all agents;
    /// older runs show their events only.
    static func build(events: [AgentEvent], reports: [Report]) -> [RunSummary] {
        var runs: [Int: RunSummary] = [:]
        for event in events {
            guard let run = event.subject.flatMap(runNumber) else { continue }
            let at = Date(timeIntervalSince1970: Double(event.at) / 1000)
            var summary = runs[run] ?? RunSummary(run: run)
            switch event.kind {
            case "HeartbeatFired": summary.fired = summary.fired ?? at
            case "HeartbeatAnswered": summary.answered = at
            case "OutputRecorded": summary.outputs += 1
            case "DiffRecorded": summary.diffs += 1
            default: break
            }
            runs[run] = summary
        }
        for report in reports {
            runs[report.run, default: RunSummary(run: report.run)].report = report
        }
        return runs.values.sorted { $0.run > $1.run }
    }

    /// 22 for colony://local/agent/a/run/22 and anything under it.
    static func runNumber(_ address: String) -> Int? {
        let parts = address.split(separator: "/")
        guard let index = parts.firstIndex(of: "run"), index + 1 < parts.count else { return nil }
        return Int(parts[index + 1])
    }
}

struct Feed: Decodable, Sendable {
    let needsYou: [Report]
    let feed: [Report]
}

struct Report: Decodable, Sendable, Identifiable {
    let address: String
    let agent: String
    let run: Int
    /// Unix ms.
    let at: Int64
    let headline: String
    let status: String
    let body: String
    let evidence: [String]
    let asks: [Ask]

    /// Every report about one piece of work has the work's address, so the time tells them apart.
    var id: String { "\(address)@\(at)" }
    var date: Date { Date(timeIntervalSince1970: Double(at) / 1000) }
    var isWork: Bool { address.contains("/data/work/") }
    /// "lead-miner · run 3", or "factory · work 3" for a report about work on the line.
    var source: String { "\(agent) · \(isWork ? "work" : "run") \(run)" }
}

struct Ask: Decodable, Sendable, Identifiable {
    let address: String
    let question: String
    let options: [String]
    /// A proposed note, kept or dropped, rather than a question its run waits on.
    let note: Bool
    let answer: String?
    let by: String?

    var id: String { address }
}
