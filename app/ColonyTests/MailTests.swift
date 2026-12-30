import Foundation
import Testing
@testable import Colony

private func message(from: Mail.Person, to: [Mail.Person], cc: [Mail.Person] = [], replyTo: [Mail.Person] = [],
                     subject: String = "Lunch", text: String = "Noon?\n> earlier") throws -> Mail.Message {
    func json(_ people: [Mail.Person]) throws -> String { String(decoding: try JSONEncoder().encode(people), as: UTF8.self) }
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    let line = String(decoding: try JSONEncoder().encode(text), as: UTF8.self)
    return try decoder.decode(Mail.Message.self, from: Data("""
    {"id":1,"role":"inbox","seen":false,"starred":false,"date":0,"partial":false,"message_id":"2@x","references":["1@x"],
     "from":\(try json([from]).dropFirst().dropLast()),"to":\(try json(to)),"cc":\(try json(cc)),"reply_to":\(try json(replyTo)),
     "subject":"\(subject)","text":\(line),"html":null,"attachments":[]}
    """.utf8))
}

private let bob = Mail.Person(name: "Bob", email: "bob@x.com"), cy = Mail.Person(name: "Li, Cy", email: "cy@x.com")
private let me = Mail.Person(name: "", email: "Ann@x.com")

@Test func aReplyGoesToWhoeverWroteAndNeverToYou() throws {
    let asked = try message(from: bob, to: [me, cy])
    let reply = Mail.answer(.reply, asked, mine: ["ann@x.com"])
    #expect(reply.to == "Bob <bob@x.com>")
    #expect(reply.cc.isEmpty)
    #expect(reply.subject == "Re: Lunch")
    #expect(reply.inReplyTo == "2@x")
    #expect(reply.references == ["1@x", "2@x"])
    #expect(reply.body.hasSuffix("> Noon?\n>> earlier\n"))
    #expect(Mail.answer(.replyAll, asked, mine: ["ann@x.com"]).cc == "\"Li, Cy\" <cy@x.com>")

    let sent = try message(from: bob, to: [me], text: "Noon?\r\n\r\nBob\r\n")
    #expect(Mail.answer(.reply, sent, mine: []).body.hasSuffix("wrote:\n> Noon?\n> \n> Bob\n"))

    let list = Mail.Person(name: "", email: "list@x.com")
    #expect(Mail.answer(.reply, try message(from: bob, to: [me], replyTo: [list]), mine: ["ann@x.com"]).to == "list@x.com")
    #expect(Mail.answer(.reply, try message(from: me, to: [bob], subject: "RE: Lunch"), mine: ["ann@x.com"]).to == "Bob <bob@x.com>")
    #expect(Mail.answer(.reply, try message(from: bob, to: [me], subject: "RE: Lunch"), mine: []).subject == "RE: Lunch")
}

@Test func aForwardIsToNobodyYetAndStartsAnew() throws {
    let forward = Mail.answer(.forward, try message(from: bob, to: [me]), mine: [])
    #expect(forward.to.isEmpty && forward.inReplyTo == nil && forward.references.isEmpty)
    #expect(forward.subject == "Fwd: Lunch")
    #expect(forward.body.contains("From: Bob <bob@x.com>") && forward.body.contains("Noon?"))
}

@Test func anAddressPicksItsServiceOnlyWhenThatIsSure() {
    let gmail = Mail.Provider(name: "Gmail", domains: ["gmail.com"], imap: "", smtp: "", smtpPort: 465, passwordPage: "")
    #expect(MailSetup.service(for: "ann@Gmail.com", in: [gmail]) == 0)
    #expect(MailSetup.service(for: "ann@own.dev", in: [gmail]) == nil)
    #expect(MailSetup.service(for: "gmail.com", in: [gmail]) == nil)
}

@Test func onlyWebAndMailAddressesBecomeLinks() {
    let links = linked("See https://a.com/x and file:///etc/passwd").runs.compactMap(\.link)
    #expect(links == [URL(string: "https://a.com/x")!])
}

@Test func aMessageMayLoadNothing() {
    let page = MailHTML.page("<p>Hi</p>")
    #expect(page.range(of: "Content-Security-Policy")!.lowerBound < page.range(of: "<p>Hi")!.lowerBound)
    #expect(MailHTML.policy.hasPrefix("default-src 'none'"))
}

/// The list, an archive you take back and one you do not, against a daemon that keeps count.
@MainActor
@Test func archivingCanBeTakenBack() async throws {
    let asked = Asked()
    let path = try mailDaemon(asked)
    let mail = Mail(path: path)
    let following = Task { await mail.connect() }
    defer { following.cancel() }
    for _ in 0..<100 where mail.conversations.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
    let id = try #require(mail.conversations.first?.id)
    #expect(mail.available && mail.unread == 1)

    mail.leave(id, "archive", after: .milliseconds(200))
    #expect(mail.conversations.isEmpty)
    mail.undo?.run()
    #expect(mail.conversations.count == 1)
    try await Task.sleep(for: .milliseconds(400))
    #expect(asked.count("mail_act") == 0)

    mail.leave(id, "archive", after: .milliseconds(50))
    try await Task.sleep(for: .milliseconds(500))
    #expect(asked.count("mail_act") == 1)
}

/// A sent message you take back is open again, as you wrote it.
@MainActor
@Test func aSentMessageCanBeTakenBack() async throws {
    let asked = Asked()
    let mail = Mail(path: try mailDaemon(asked))
    let following = Task { await mail.connect() }
    defer { following.cancel() }
    for _ in 0..<100 where mail.accounts.isEmpty { try await Task.sleep(for: .milliseconds(20)) }

    mail.write(Mail.Letter(to: "bob@x.com", body: "Noon?"))
    for _ in 0..<100 where mail.writing == nil { try await Task.sleep(for: .milliseconds(20)) }
    await mail.send()
    #expect(mail.writing == nil)
    mail.undo?.run()
    for _ in 0..<100 where mail.writing == nil { try await Task.sleep(for: .milliseconds(20)) }
    #expect(mail.writing?.draft == 7 && mail.writing?.letter.body == "Noon?")
    #expect(asked.count("mail_unsend") == 1 && mail.undo == nil)
}

private func mailDaemon(_ asked: Asked) throws -> String {
    let path = NSTemporaryDirectory() + "mail-\(UUID().uuidString.prefix(8)).sock"
    try FakeDaemon.start(path: path) { peer in
        FakeDaemon.serveLines(peer) { id, method in
            asked.add(method)
            let result: String
            switch method {
            case "mail_wait":
                if asked.count("mail_wait") > 1 { Thread.sleep(forTimeInterval: 5) }
                result = #"{"version":1}"#
            case "mail_accounts": result = #"{"accounts":[{"id":1,"email":"ann@x.com","name":"Ann","error":null,"synced_at":1}],"providers":[]}"#
            case "mail_threads":
                result = #"{"unread":1,"threads":[{"account":1,"thread":"a","subject":"Lunch","snippet":"","people":["Bob"],"to":[],"date":0,"unread":false,"starred":false,"files":false,"count":1,"in_inbox":true}]}"#
            case "mail_drafts": result = #"{"drafts":[]}"#
            case "mail_save_draft": result = #"{"id":7}"#
            case "mail_thread": result = #"{"messages":[]}"#
            default: result = "{}"
            }
            return #"{"id":\#(id),"result":\#(result)}"#
        }
    }
    return path
}

private final class Asked: @unchecked Sendable {
    private let lock = NSLock()
    private var methods: [String] = []
    func add(_ method: String) { lock.withLock { methods.append(method) } }
    func count(_ method: String) -> Int { lock.withLock { methods.filter { $0 == method }.count } }
}
