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
    let runs: Int
    let openAsks: [String]
    let proposedNotes: [ProposedNote]

    var id: String { name }
    var isRetired: Bool { state == "retired" }

    struct ProposedNote: Decodable, Sendable {
        let address: String
        let note: String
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

    var id: String { address }
    var date: Date { Date(timeIntervalSince1970: Double(at) / 1000) }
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
