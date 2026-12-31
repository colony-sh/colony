import Foundation

/// What an agent was told, said, ran and got back in one run, as the daemon keeps it.
struct Session: Equatable, Sendable {
    struct Entry: Equatable, Identifiable, Sendable {
        enum Kind: String, Sendable { case system, user, text, thinking, call, end }

        let id: Int
        let kind: Kind
        let at: Date
        /// The words; for a call, what it ran or was given.
        let text: String
        /// The tool a call is to, or the model a system prompt went to.
        var name = ""
        /// Pairs a call with its result.
        var call: String?
        /// What came back. Nil while a call runs.
        var output: String?
        /// The call or the run went wrong.
        var failed = false
    }

    /// One reply to `session`.
    struct Page: @unchecked Sendable {
        // Only read, once parsed.
        let entries: [[String: Any]]
        let next: Int64
        let more: Bool
        let live: Bool
        let isPrivate: Bool
        let fromLog: Bool
    }

    private(set) var entries: [Entry] = []
    private(set) var next: Int64 = 0
    private(set) var live = false
    private(set) var isPrivate = false
    /// From before sessions were kept: its calls come first, then all it said.
    private(set) var fromLog = false

    static func page(from reply: Data) throws -> Page {
        let object = try JSONSerialization.jsonObject(with: reply) as? [String: Any]
        guard let result = object?["result"] as? [String: Any] else { throw ADEClient.Failure.daemon("not a session") }
        return Page(
            entries: result["entries"] as? [[String: Any]] ?? [], next: (result["next"] as? NSNumber)?.int64Value ?? 0,
            more: result["more"] as? Bool ?? false, live: result["live"] as? Bool ?? false,
            isPrivate: result["private"] as? Bool ?? false, fromLog: result["from_log"] as? Bool ?? false)
    }

    /// Adds what came after the last page. A page from the log is always the whole session.
    mutating func add(_ page: Page) {
        if page.fromLog { entries = [] }
        (next, live, isPrivate, fromLog) = (page.next, page.live, page.isPrivate, page.fromLog)
        for raw in page.entries {
            guard let kind = raw["kind"] as? String else { continue }
            if kind == "result" {
                // A model may use an id again. Results come in the order of their calls.
                let id = raw["id"] as? String
                guard let index = entries.firstIndex(where: { $0.kind == .call && $0.call == id && $0.output == nil }) else { continue }
                (entries[index].output, entries[index].failed) = Self.output(raw["output"] as? String ?? "")
                continue
            }
            guard let kind = Entry.Kind(rawValue: kind) else { continue }
            var entry = Entry(
                id: entries.count, kind: kind, at: Date(timeIntervalSince1970: ((raw["at"] as? NSNumber)?.doubleValue ?? 0) / 1000),
                text: kind == .call ? Self.input(raw["input"]) : (raw["text"] as? String ?? "").trimmingCharacters(in: .newlines))
            entry.name = raw["tool"] as? String ?? raw["model"] as? String ?? ""
            entry.call = raw["id"] as? String
            entry.failed = kind == .end && ["error", "timeout"].contains((raw["status"] as? String)?.lowercased())
            entries.append(entry)
        }
    }

    /// A command as it was typed; anything else as JSON.
    private static func input(_ value: Any?) -> String {
        if let object = value as? [String: Any], object.count == 1, let command = object["command"] as? String { return command }
        return pretty(value)
    }

    /// A tool's result as you would have seen it, and whether it failed.
    private static func output(_ json: String) -> (String, Bool) {
        guard let result = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let success = result["success"] as? Bool else { return (json, false) }
        if !success { return (result["error"] as? String ?? pretty(result["data"]), true) }
        guard let data = result["data"] as? [String: Any], let out = data["stdout"] as? String else {
            return (result["data"] as? String ?? pretty(result["data"]), false)
        }
        let exit = (data["exit"] as? NSNumber)?.intValue
        var parts = [out, data["stderr"] as? String ?? ""].map { $0.trimmingCharacters(in: .newlines) }
        if data["truncated"] as? Bool == true { parts.append("[cut here: the agent did not get the rest either]") }
        if let exit, exit != 0 { parts.append("[exit \(exit)]") }
        return (parts.filter { !$0.isEmpty }.joined(separator: "\n"), exit != 0)
    }

    private static func pretty(_ value: Any?) -> String {
        guard let value, !(value is NSNull),
              let data = try? JSONSerialization.data(
                withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .fragmentsAllowed, .withoutEscapingSlashes])
        else { return "" }
        return String(decoding: data, as: UTF8.self)
    }
}

extension Store {
    /// The next page of a run's session. Parsing runs off the main thread.
    func session(_ address: String, after: Int64) async throws -> Session.Page {
        do {
            let reply = try await ask("session", ["address": address, "after": after])
            return try await Task.detached { try Session.page(from: reply) }.value
        } catch ADEClient.Failure.daemon(let why) where why.contains("unknown method") {
            throw ADEClient.Failure.daemon("This colonyd is too old to show sessions. Update it first.")
        }
    }
}
