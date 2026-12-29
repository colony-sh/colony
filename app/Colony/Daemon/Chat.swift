import Foundation

/// The conversation with the factory's coordinator, from the daemon's `chat`.
struct Chat: Decodable, Sendable {
    let messages: [Message]
    let directions: [Direction]
    /// The ones you kept.
    let dashboards: [Dashboard]
    /// It has a message of yours to answer.
    let thinking: Bool

    struct Message: Decodable, Sendable, Identifiable {
        let id: Int64
        /// Unix ms.
        let at: Int64
        /// You said it, and not the coordinator.
        let you: Bool
        let text: String
        /// Work it staged because of what you said.
        let staged: [Int]?
        /// Work whose question it puts in front of you.
        let show: [Int]?
        /// What happens if you say yes.
        let actions: [Action]?
        let dashboard: Dashboard?
        /// What the daemon left out of the reply, and why.
        let notes: [String]?
        /// Your answer to `actions`. Nil: not answered.
        let yes: Bool?
        /// What came of each action.
        let results: [String]

        /// The button that does what it proposes.
        var yesLabel: String {
            let kinds = (actions ?? []).map(\.action.do)
            if kinds.count > 1 { return kinds.allSatisfy { $0 == "start" } ? "Start all \(kinds.count)" : "Do all \(kinds.count)" }
            return switch kinds.first {
            case "start": "Start it"
            case "retry": "Try again"
            case "drop": "Drop it"
            case "revise": "Send it"
            case "scout": "Look now"
            case "order": "Use this order"
            case "direct": "Keep it"
            case "end_direction": "End it"
            default: "Do it"
            }
        }
    }

    /// The daemon's own words for an action, and which it is.
    struct Action: Decodable, Sendable {
        let text: String
        /// What starting work hands to the planner, to read before you say yes.
        let detail: String?
        let action: Kind
        struct Kind: Decodable, Sendable { let `do`: String }
    }

    struct Direction: Decodable, Sendable, Identifiable {
        let id: Int64
        let text: String
        /// Nil: every repository.
        let repo: String?
        /// Nil: every project.
        let project: Int64?
    }
}

/// Questions about the factory's history. The coordinator writes them; the daemon counts.
struct Dashboard: Decodable, Sendable, Hashable {
    let name: String
    /// "Last 7 days".
    let span: String
    let blocks: [Block]

    struct Block: Decodable, Sendable, Hashable {
        let title: String
        /// number, bars or table.
        let kind: String
        /// seconds or percent. Nil: a count.
        let unit: String?
        let sql: String
    }
}

/// The daemon's `query`: one result per block.
struct Figures: Decodable, Sendable {
    /// Every repository the factory knows, by short name.
    let repos: [String]
    let results: [Result]

    struct Result: Decodable, Sendable {
        let columns: [String]?
        let rows: [[Cell]]?
        let error: String?
    }

    enum Cell: Decodable, Sendable, Equatable {
        case number(Double), text(String), none

        init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer()
            if value.decodeNil() {
                self = .none
            } else if let number = try? value.decode(Double.self) {
                self = .number(number)
            } else {
                self = .text(try value.decode(String.self))
            }
        }

        var number: Double? { if case .number(let number) = self { number } else { nil } }

        func shown(_ unit: String? = nil) -> String {
            switch self {
            case .none: "–"
            case .text(let text): text
            case .number(let number):
                switch unit {
                case "seconds": shortDuration(number)
                case "percent": number.formatted(.number.precision(.fractionLength(0))) + "%"
                default:
                    abs(number) < 10_000
                        ? number.formatted(.number.precision(.fractionLength(0...1)))
                        : number.formatted(.number.notation(.compactName).precision(.significantDigits(1...3)))
                }
            }
        }
    }
}

/// "41s", "3m", "1h 5m", "2d 3h".
func shortDuration(_ seconds: Double) -> String {
    let seconds = Int(seconds.rounded())
    if seconds < 60 { return "\(seconds)s" }
    if seconds < 3600 { return "\(seconds / 60)m" }
    if seconds < 86_400 { return "\(seconds / 3600)h \(seconds / 60 % 60)m" }
    return "\(seconds / 86_400)d \(seconds / 3600 % 24)h"
}
