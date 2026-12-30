import AppKit
import Observation
import SwiftUI

/// Your mail, as colonyd's private copy has it. It never enters Colony's log, so no event
/// tells of it: this holds connections of its own and asks `mail_wait` for news.
/// See colony-shell/crates/colony-mail/src/service.rs.
@MainActor @Observable
final class Mail {
    struct Person: Codable, Equatable, Hashable, Sendable {
        let name: String
        let email: String

        var shown: String { name.isEmpty ? email : name }

        /// As it stands in a To line.
        var line: String {
            guard !name.isEmpty else { return email }
            let plain = name.allSatisfy { $0.isLetter || $0.isNumber || $0 == " " }
            let safe = name.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"")
            return plain ? "\(name) <\(email)>" : "\"\(safe)\" <\(email)>"
        }
    }

    struct Account: Decodable, Identifiable, Equatable, Sendable {
        let id: Int64
        let email: String
        let name: String
        let error: String?
        let syncedAt: Double?
    }

    struct Provider: Decodable, Equatable, Sendable {
        let name: String
        let domains: [String]
        let imap: String
        let smtp: String
        let smtpPort: Int
        let passwordPage: String
    }

    struct ThreadID: Hashable, Sendable {
        let account: Int64
        let thread: String
    }

    /// A conversation in the list.
    struct Conversation: Decodable, Identifiable, Equatable, Sendable {
        let account: Int64
        let thread: String
        let subject: String
        let snippet: String
        let people: [String]
        let to: [Person]
        let date: Double
        let unread: Bool
        let starred: Bool
        let files: Bool
        let count: Int
        let inInbox: Bool

        var id: ThreadID { ThreadID(account: account, thread: thread) }
        var title: String { subject.isEmpty ? "(no subject)" : subject }
    }

    struct Message: Decodable, Identifiable, Equatable, Sendable {
        struct File: Decodable, Equatable, Hashable, Sendable {
            let name: String
            let mime: String
            let size: Int
        }

        let id: Int64
        let role: String
        let seen: Bool
        let date: Double
        /// Its text is still being fetched.
        let partial: Bool
        let messageId: String
        let references: [String]
        let from: Person
        let to: [Person]
        let cc: [Person]
        let replyTo: [Person]
        let subject: String
        let text: String
        /// Cleaned by the daemon: nothing in it runs or loads.
        let html: String?
        let attachments: [File]

        var when: Date { Date(timeIntervalSince1970: date / 1000) }
        /// Mail ends its lines with \r\n, which is one character in Swift and not a \n.
        var plain: String { text.replacing("\r\n", with: "\n") }
    }

    struct Letter: Codable, Equatable, Sendable {
        var to = ""
        var cc = ""
        var bcc = ""
        var subject = ""
        var body = ""
        var inReplyTo: String?
        var references: [String] = []
        var files: [String] = []

        /// Nothing in it that would be missed.
        var isBlank: Bool { to.isEmpty && cc.isEmpty && bcc.isEmpty && subject.isEmpty && body.isEmpty && files.isEmpty }

        var params: [String: any Sendable] {
            var all: [String: any Sendable] = [
                "to": to, "cc": cc, "bcc": bcc, "subject": subject, "body": body, "references": references, "files": files,
            ]
            if let inReplyTo { all["in_reply_to"] = inReplyTo }
            return all
        }
    }

    struct Draft: Decodable, Identifiable, Equatable, Sendable {
        let id: Int64
        let account: Int64
        /// draft, queued or sending.
        let stage: String
        let error: String?
        let to: String
        let cc: String
        let bcc: String
        let subject: String
        let body: String
        let inReplyTo: String?
        let references: [String]
        let files: [String]

        var letter: Letter {
            Letter(to: to, cc: cc, bcc: bcc, subject: subject, body: body, inReplyTo: inReplyTo, references: references, files: files)
        }
    }

    /// What you are writing now.
    struct Writing: Equatable {
        let id = UUID()
        /// Nil until it was first saved.
        var draft: Int64?
        var account: Int64
        var letter: Letter
    }

    enum Mailbox: String, CaseIterable {
        case inbox = "Inbox", starred = "Starred", sent = "Sent", archive = "Archive", drafts = "Drafts"
        var method: String { rawValue.lowercased() }
    }

    enum Answer { case reply, replyAll, forward }

    /// False from a daemon without mail.
    private(set) var available = false
    private(set) var accounts: [Account] = []
    private(set) var providers: [Provider] = []
    private(set) var unread = 0
    private(set) var drafts: [Draft] = []
    /// The open conversation, oldest first.
    private(set) var messages: [Message] = []
    /// Why the last thing you asked for failed.
    var error: String?
    var mailbox: Mailbox = .inbox { didSet { if mailbox != oldValue { selected = nil; Task { await load() } } } }
    var find = "" { didSet { if find != oldValue { Task { await load() } } } }
    private(set) var selected: ThreadID?
    var writing: Writing?
    /// Shows the form for an account.
    var addsAccount = false
    /// Archived or put in the trash, and not yet sent: see `leave`.
    private(set) var leaving: (id: ThreadID, action: String)?
    /// On its way out, and can still be taken back.
    private(set) var going: Writing?

    private var all: [Conversation] = []
    private var client: ADEClient?
    private var leaveTimer: Task<Void, Never>?
    private var goingTimer: Task<Void, Never>?
    /// The newest request for the list or a conversation: an older one that ends later is dropped.
    private var turn = 0
    private let path: String
    static let outgoing = URL(filePath: NSHomeDirectory()).appending(path: ".colony/mail/outgoing")

    init(path: String = ADEClient.defaultPath) { self.path = path }

    var conversations: [Conversation] { all.filter { $0.id != leaving?.id } }
    var current: Conversation? { all.first { $0.id == selected } }

    // MARK: Following the daemon

    /// Follows the daemon for as long as the app runs, as `Store.connect` does.
    func connect() async {
        while !Task.isCancelled {
            try? await follow()
            client = nil
            try? await Task.sleep(for: .seconds(2))
        }
    }

    private func follow() async throws {
        let requests = try ADEClient(path: path), news = try ADEClient(path: path)
        defer { Task { await requests.close(); await news.close() } }
        client = requests
        var version: Int?
        while !Task.isCancelled {
            let params: [String: any Sendable] = version.map { ["version": $0] } ?? [:]
            let next: Int
            do {
                next = try await news.request("mail_wait", params: params, as: Version.self).version
            } catch ADEClient.Failure.daemon {
                // A daemon without mail. One that has it comes with a new connection.
                available = false
                try await Task.sleep(for: .seconds(60))
                continue
            }
            if next != version { await load() }
            version = next
        }
    }

    /// Reads again everything on screen.
    func load() async {
        guard let client else { return }
        turn += 1
        let mine = turn
        var params: [String: any Sendable] = ["mailbox": mailbox.method, "find": find]
        if mailbox == .drafts { params["mailbox"] = "inbox" }
        do {
            async let accounts = client.request("mail_accounts", as: Accounts.self)
            async let list = client.request("mail_threads", params: params, as: List.self)
            async let drafts = client.request("mail_drafts", as: Drafts.self)
            let (a, l, d) = (try await accounts, try await list, try await drafts)
            guard mine == turn else { return }
            available = true
            self.accounts = a.accounts
            providers = a.providers
            all = l.threads
            unread = l.unread
            self.drafts = d.drafts
            if let going, let back = d.drafts.first(where: { $0.id == going.draft }), back.stage == "draft" {
                // The server refused it, or you took it back elsewhere.
                self.going = nil
                error = back.error
            }
            await loadMessages()
        } catch {
            if mine == turn { self.error = String(describing: error) }
        }
    }

    private func loadMessages() async {
        guard let id = selected, let client else { return messages = [] }
        let params: [String: any Sendable] = ["account": id.account, "thread": id.thread]
        guard let read = try? await client.request("mail_thread", params: params, as: Messages.self).messages,
              selected == id else { return }
        // It was moved or deleted somewhere else.
        if read.isEmpty { selected = nil }
        messages = read
    }

    /// Sends a request that changes something. True when the daemon took it.
    @discardableResult
    private func tell(_ method: String, _ params: [String: any Sendable] = [:]) async -> Bool {
        do {
            guard let client else { throw ADEClient.Failure.connect("colonyd is not connected") }
            _ = try await client.raw(method, params: params)
            error = nil
            return true
        } catch {
            self.error = String(describing: error)
            return false
        }
    }

    // MARK: Reading

    /// Opens a conversation, which marks it as read.
    func select(_ id: ThreadID?) {
        guard id != selected else { return }
        selected = id
        messages = []
        guard let id else { return }
        Task {
            await loadMessages()
            if selected == id, current?.unread == true { await act("read", on: id) }
        }
    }

    func move(_ step: Int) {
        let ids = conversations.map(\.id)
        guard !ids.isEmpty else { return }
        let index = selected.flatMap { ids.firstIndex(of: $0) } ?? (step > 0 ? -1 : ids.count)
        select(ids[min(max(index + step, 0), ids.count - 1)])
    }

    func act(_ action: String, on id: ThreadID) async {
        await tell("mail_act", ["account": id.account, "thread": id.thread, "action": action])
    }

    func toggleStar(_ conversation: Conversation) {
        Task { await act(conversation.starred ? "unstar" : "star", on: conversation.id) }
    }

    /// Closes it too, or it would be read again at once.
    func markUnread(_ id: ThreadID) {
        if selected == id { select(nil) }
        Task { await act("unread", on: id) }
    }

    /// Takes a conversation off the list now and tells the daemon after `delay`, as
    /// `Store.drop` does. The next one opens, so a full inbox is gone through without the mouse.
    func leave(_ id: ThreadID, _ action: String, after delay: Duration = .seconds(5)) {
        sendLeave()
        let ids = conversations.map(\.id)
        let next = ids.firstIndex(of: id).flatMap { at in at + 1 < ids.count ? ids[at + 1] : at > 0 ? ids[at - 1] : nil }
        leaving = (id, action)
        if selected == id { select(next) }
        leaveTimer = Task {
            try? await Task.sleep(for: delay)
            if !Task.isCancelled { sendLeave() }
        }
    }

    private func sendLeave() {
        leaveTimer?.cancel()
        guard let (id, action) = leaving else { return }
        Task {
            await act(action, on: id)
            await load()
            if leaving?.id == id { leaving = nil }
        }
    }

    /// What can be taken back now.
    var undo: Undo? {
        if let going {
            return Undo(text: "Sending your message…") { [weak self] in self?.unsend(going) }
        }
        guard let leaving else { return nil }
        return Undo(text: leaving.action == "trash" ? "Moved to the trash" : "Archived") { [weak self] in
            self?.leaveTimer?.cancel()
            self?.leaving = nil
            self?.select(leaving.id)
        }
    }

    /// A private copy of a file a message carries.
    func file(_ index: Int, of message: Message) async -> URL? {
        do {
            guard let client else { throw ADEClient.Failure.connect("colonyd is not connected") }
            let params: [String: any Sendable] = ["message": message.id, "index": index]
            let copy = try await client.request("mail_attachment", params: params, as: Copy.self)
            error = nil
            return URL(filePath: copy.path)
        } catch {
            self.error = String(describing: error)
            return nil
        }
    }

    // MARK: Writing

    func write(_ letter: Letter = Letter(), from account: Int64? = nil) {
        guard let account = account ?? current?.account ?? accounts.first?.id else { return addsAccount = true }
        Task {
            await keepDraft()
            writing = Writing(draft: nil, account: account, letter: letter)
        }
    }

    func open(_ draft: Draft) {
        guard draft.stage == "draft" else { return }
        Task {
            await keepDraft()
            writing = Writing(draft: draft.id, account: draft.account, letter: draft.letter)
            error = draft.error
        }
    }

    func answer(_ kind: Answer, _ message: Message? = nil) {
        guard let id = selected, let message = message ?? messages.last else { return }
        write(Self.answer(kind, message, mine: Set(accounts.map(\.email))), from: id.account)
    }

    /// The start of an answer: who it is to, and what it quotes.
    nonisolated static func answer(_ kind: Answer, _ message: Message, mine: Set<String>) -> Letter {
        let mine = Set(mine.map { $0.lowercased() })
        let own = mine.contains(message.from.email.lowercased())
        let others = { (people: [Person]) in people.filter { !mine.contains($0.email.lowercased()) } }
        let line = { (people: [Person]) in people.map(\.line).joined(separator: ", ") }
        let day = message.when.formatted(date: .abbreviated, time: .shortened)
        var letter = Letter()
        if kind == .forward {
            letter.subject = prefixed("Fwd: ", message.subject)
            letter.body = "\n\n---------- Forwarded message ----------\nFrom: \(message.from.line)\nDate: \(day)\n"
                + "Subject: \(message.subject)\nTo: \(line(message.to))\n\n\(message.plain)"
            return letter
        }
        // An answer to what you wrote yourself goes to whom you wrote it.
        let to = own ? message.to : message.replyTo.isEmpty ? [message.from] : message.replyTo
        letter.to = line(to)
        if kind == .replyAll {
            let known = Set(to.map { $0.email.lowercased() })
            letter.cc = line(others(own ? message.cc : message.to + message.cc).filter { !known.contains($0.email.lowercased()) })
        }
        letter.subject = prefixed("Re: ", message.subject)
        letter.inReplyTo = message.messageId.isEmpty ? nil : message.messageId
        letter.references = message.references + (message.messageId.isEmpty ? [] : [message.messageId])
        let quoted = message.plain.trimmingCharacters(in: .newlines).split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.hasPrefix(">") ? ">\($0)" : "> \($0)" }.joined(separator: "\n")
        letter.body = "\n\nOn \(day), \(message.from.shown) wrote:\n\(quoted)\n"
        return letter
    }

    private nonisolated static func prefixed(_ prefix: String, _ subject: String) -> String {
        subject.lowercased().hasPrefix(prefix.lowercased().trimmingCharacters(in: .whitespaces)) ? subject : prefix + subject
    }

    /// Saves what you wrote so far. An empty letter is not kept.
    @discardableResult
    func saveDraft() async -> Bool {
        guard let now = writing, now.draft != nil || !now.letter.isBlank else { return true }
        do {
            guard let client else { throw ADEClient.Failure.connect("colonyd is not connected") }
            var params: [String: any Sendable] = ["account": now.account, "letter": now.letter.params]
            params["id"] = now.draft
            let id = try await client.request("mail_save_draft", params: params, as: Saved.self).id
            if writing != nil, writing?.draft == now.draft { writing?.draft = id }
            return true
        } catch {
            self.error = String(describing: error)
            return false
        }
    }

    /// Closes the letter and keeps it as a draft.
    func keepDraft() async {
        if await saveDraft() { writing = nil }
    }

    func discard() {
        guard let now = writing else { return }
        writing = nil
        if let id = now.draft { delete(draft: id) }
    }

    func delete(draft id: Int64) {
        Task { await tell("mail_delete_draft", ["id": id]) }
    }

    /// It goes ten seconds from now. On an error the letter stays open.
    func send() async {
        guard await saveDraft(), let sent = writing, let id = sent.draft else { return }
        guard await tell("mail_send", ["id": id]) else { return }
        writing = nil
        going = sent
        goingTimer?.cancel()
        goingTimer = Task {
            // One second less than the daemon gives, so that Undo is never too late.
            try? await Task.sleep(for: .seconds(9))
            if !Task.isCancelled, going?.id == sent.id { going = nil }
        }
    }

    func unsend(_ sent: Writing) {
        going = nil
        Task {
            guard let id = sent.draft, await tell("mail_unsend", ["id": id]) else { return }
            await keepDraft()
            writing = sent
        }
    }

    /// Copies files to where the daemon takes them from. It reads no other folder.
    func attach(_ files: [URL]) {
        for file in files {
            let open = file.startAccessingSecurityScopedResource()
            defer { if open { file.stopAccessingSecurityScopedResource() } }
            do {
                let folder = Self.outgoing.appending(path: UUID().uuidString)
                try FileManager.default.createDirectory(
                    at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                let copy = folder.appending(path: file.lastPathComponent)
                try FileManager.default.copyItem(at: file, to: copy)
                writing?.letter.files.append(copy.path)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    func detach(_ file: String) {
        writing?.letter.files.removeAll { $0 == file }
        let folder = URL(filePath: file).deletingLastPathComponent()
        if folder.deletingLastPathComponent().path == Self.outgoing.path { try? FileManager.default.removeItem(at: folder) }
    }

    // MARK: Accounts

    struct Server: Equatable, Sendable {
        var host = ""
        var port = 993
        /// tls or starttls. `none` is only for a server on this Mac.
        var security = "tls"

        var params: [String: any Sendable] { ["host": host, "port": port, "security": security] }
    }

    /// Signs in to both servers first. Returns why that failed, or nil.
    func add(email: String, name: String, password: String, imap: Server, smtp: Server) async -> String? {
        guard let client else { return "colonyd is not connected" }
        let params: [String: any Sendable] = [
            "email": email, "name": name, "password": password, "imap": imap.params, "smtp": smtp.params,
        ]
        do {
            _ = try await client.raw("mail_add_account", params: params)
            await load()
            return nil
        } catch {
            return String(describing: error)
        }
    }

    func remove(_ account: Account) {
        if selected?.account == account.id { select(nil) }
        if writing?.account == account.id { writing = nil }
        Task { await tell("mail_remove_account", ["id": account.id]) }
    }

    func look() { Task { await tell("mail_look") } }

    private struct Version: Decodable, Sendable { let version: Int }
    private struct Accounts: Decodable, Sendable { let accounts: [Account]; let providers: [Provider] }
    private struct List: Decodable, Sendable { let threads: [Conversation]; let unread: Int }
    private struct Messages: Decodable, Sendable { let messages: [Message] }
    private struct Drafts: Decodable, Sendable { let drafts: [Draft] }
    private struct Saved: Decodable, Sendable { let id: Int64 }
    private struct Copy: Decodable, Sendable { let path: String }
}
