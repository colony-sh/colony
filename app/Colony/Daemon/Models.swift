import Foundation

/// The shapes the ADE socket returns (snake_case keys, decoded as camelCase).
/// Only the fields the app shows; the daemon sends more.

struct Hello: Decodable, Sendable {
    let `protocol`: Int
    let pid: Int
    let viewport: String?
    /// The kinds of work it takes. Nil from a daemon with only the software factory.
    let factories: [String]?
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
    /// One of the factory's own, which works for every project.
    let onWork: Bool?

    var id: String { name }
    var isRetired: Bool { state == "retired" }

    struct ProposedNote: Decodable, Sendable {
        let address: String
        let note: String
    }
}

/// Which factory makes a piece of work.
enum Factory: String, CaseIterable, Sendable, Identifiable {
    case software, marketing, content

    var id: Self { self }
    var name: String { rawValue.capitalized }
    /// It makes text to read, not a change to code.
    var writes: Bool { self != .software }
    /// What its worker is called.
    var maker: String { writes ? "writer" : "builder" }
    /// What to type to file work for it.
    var prompt: String {
        switch self {
        case .software: "What to change"
        case .marketing: "What to promote, and to whom"
        case .content: "What to write, and for whom"
        }
    }
    var makes: String {
        switch self {
        case .software: "Changes the code."
        case .marketing: "Writes a campaign: a plan and every piece it needs. Nothing is published or sent."
        case .content: "Writes one finished piece, such as an article or a guide. Nothing is published."
        }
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
    /// Nil from a daemon with only the software factory. See `madeBy`.
    let factory: String?
    let branch: String
    /// staged, plan, plan_gate, build, verify, merge_gate, merge, stuck, merged or dropped.
    let state: String
    /// The station on it now, by agent name.
    let active: String?
    /// The question it waits on you with.
    let ask: OpenQuestion?
    /// When you put that question aside, Unix ms. The work still waits at it.
    let dismissed: Int64?
    let hasPlan: Bool
    let hasDiff: Bool
    /// Nil from a daemon that does not send it, or before the planner is done.
    let plan: Plan?
    /// Failed steps since you last answered.
    let fails: Int
    /// Its place in what you put first. Nil: not among it.
    let rank: Int?
    let history: [Step]

    var madeBy: Factory { factory.flatMap(Factory.init) ?? .software }
    var isFinished: Bool { state == "merged" || state == "dropped" }
    /// "plan gate · you", "build · factory-builder", "verify".
    var detail: String {
        let with = ask != nil ? "you" : active
        return [state.replacingOccurrences(of: "_", with: " "), with].compactMap { $0 }.joined(separator: " · ")
    }

    struct OpenQuestion: Decodable, Sendable {
        let address: String
        let question: String
        /// Empty: it takes your words.
        let options: [String]
    }

    struct Plan: Decodable, Sendable {
        let spec: String
        let checks: [String]
        let scenarios: [String]
        /// What always holds in what is built, which the daemon checked before it asked you.
        /// Nil: there is none, or the daemon does not send it.
        let model: Model?
        /// Why the planner wrote no model.
        let noModel: String?
    }

    /// A TLA+ model, with each of its rules in plain words.
    struct Model: Decodable, Sendable {
        let name: String
        let tla: String
        let cfg: String
        let rules: [Rule]
        /// The actions the tests must record the code doing.
        let steps: [String]?
        /// How many situations the checker went through.
        let states: Int?

        struct Rule: Decodable, Sendable {
            let name: String
            let says: String
        }

        /// "Checked in 1,204 situations."
        var checked: String {
            guard let states, states > 0 else { return "Checked before you were asked." }
            return "Checked in \(states.formatted()) situation\(states == 1 ? "" : "s")."
        }
    }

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

    var repoName: String { (repo as NSString).lastPathComponent }

    /// "Issue 12", "Failing CI", "TODO in Models.swift": where the scout found it.
    var sourceName: String? {
        guard let source else { return nil }
        if source.hasPrefix("issue#") { return "Issue \(source.dropFirst(6))" }
        if source.hasPrefix("chat@") { return "You asked" }
        if source.hasPrefix("ci:") { return "Failing CI" }
        if source.hasPrefix("todo:") {
            let file = source.dropFirst(5).split(separator: "@").first.map(String.init) ?? ""
            return "TODO in \((file as NSString).lastPathComponent)"
        }
        return source.prefix(1).uppercased() + source.dropFirst()
    }

    /// Nil when dropped: it is off the board.
    var column: BoardColumn? {
        switch state {
        case "staged": .staged
        case "plan": .plan
        case "plan_gate": .approve
        case "build", "stuck": .build
        case "verify": .verify
        case "merge_gate", "merge": .merge
        case "merged": .merged
        default: nil
        }
    }

    /// The daemon ran the checks before it let the work past Build.
    var checksPassed: Bool { ["verify", "merge_gate", "merge", "merged"].contains(state) }
    var scenariosPassed: Bool { ["merge_gate", "merge", "merged"].contains(state) }

    /// One line for its card.
    var fact: String {
        switch state {
        case "staged", "merged": return ""
        case "plan_gate":
            guard let plan else { return "Plan ready" }
            let rules = plan.model.map { "\($0.rules.count) rule\($0.rules.count == 1 ? "" : "s"), " }
                ?? (plan.noModel == nil ? "" : "No model, ")
            return "\(rules)\(plan.checks.count) checks, \(plan.scenarios.count) scenarios"
        case "merge_gate": return "Every check and scenario passed"
        case "stuck": return "Out of attempts"
        default:
            let now = active == nil ? "Waiting its turn" : "Running"
            return fails == 0 ? now : "\(now), failed \(fails == 1 ? "once" : "\(fails) times")"
        }
    }
}

/// The board, left to right.
enum BoardColumn: String, CaseIterable, Identifiable {
    case staged = "Staged", plan = "Plan", approve = "You approve", build = "Build"
    case verify = "Verify", merge = "You merge", merged = "Merged"

    var id: Self { self }
    /// Its heading, where a factory that writes has its own words for two stages.
    func title(_ factory: Factory?) -> String {
        guard factory?.writes == true else { return rawValue }
        return self == .build ? "Write" : self == .verify ? "Review" : rawValue
    }
    /// A decision of yours, not a station.
    var isGate: Bool { self == .approve || self == .merge }

    /// This column's work: what waits on you, what a station is on, then in the order the line
    /// takes it: what you put first, then oldest first. What was staged or merged last is on top, the newest 20 merged.
    func items(_ work: [WorkItem]) -> [WorkItem] {
        let mine = work.filter { $0.column == self }
        if self == .staged { return mine.sorted { $0.id > $1.id } }
        if self == .merged { return Array(mine.sorted { $0.id > $1.id }.prefix(20)) }
        func rank(_ item: WorkItem) -> Int { item.ask != nil ? 0 : item.active != nil ? 1 : 2 }
        return mine.sorted { (rank($0), $0.rank ?? .max, $0.id) < (rank($1), $1.rank ?? .max, $1.id) }
    }
}

/// A file as it reads, taken from the diff that adds it.
struct WrittenFile: Equatable, Identifiable {
    let path: String
    let text: String
    var id: String { path }

    /// Nil unless the diff only adds text files: then the diff itself says more.
    static func read(_ diff: [String]) -> [WrittenFile]? {
        var files: [WrittenFile] = []
        var path: String?
        var isNew = false, inText = false
        var text: [Substring] = []
        /// Closes the file being read. False when it was not a new text file.
        func close() -> Bool {
            guard let name = path else { return false }
            files.append(WrittenFile(path: name, text: text.joined(separator: "\n")))
            return true
        }
        for (index, line) in diff.enumerated() {
            if line.hasPrefix("diff --git ") {
                guard index == 0 || close() else { return nil }
                (path, isNew, inText, text) = (nil, false, false, [])
            } else if !inText {
                if line.hasPrefix("new file mode") { isNew = true }
                if line.hasPrefix("+++ b/"), isNew { path = String(line.dropFirst(6)) }
                if line.hasPrefix("@@") {
                    guard path != nil else { return nil }
                    inText = true
                }
            } else if line.hasPrefix("+") {
                text.append(line.dropFirst())
            } else if !line.isEmpty, !line.hasPrefix("\\") {
                return nil
            }
        }
        return close() ? files : nil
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
        return shortDuration(answered.timeIntervalSince(fired))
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
    /// It needs you only to have seen it: a run that did not finish.
    var isFailure: Bool { status == "blocked" && !asks.contains(where: \.isOpen) }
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
    /// Put aside without an answer. Nil from a daemon that cannot.
    let dismissed: Bool?

    var isOpen: Bool { answer == nil && dismissed != true }

    var id: String { address }
}
