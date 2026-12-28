import Foundation
import Observation

/// The mirror agent's side of this Mac: the sites it may see, the digest it reads, whether
/// it is on, and how its guesses score. The work is done by scripts/mirror, which ships in
/// the app; this reads and writes the files in ~/.colony/mirror.
@MainActor @Observable
final class Mirror {
    struct Site: Identifiable, Equatable {
        let host: String
        let visits: Int
        var on: Bool
        var id: String { host }
    }

    /// score.json. It says what is locked, never what was guessed.
    struct Score: Decodable, Equatable {
        struct Kind: Decodable, Equatable { let kind: String; let right: Int; let usual: Int; let of: Int }
        struct Locked: Decodable, Equatable { let run: Int; let at: Double; let answers: Int; let project: Bool }
        let kinds: [Kind]
        let misses: [String]
        let problem: String?
        let unread: [String]
        let locked: Locked?
    }

    static let digestFiles = ["reading.md", "commits.md", "questions.md", "conversations.md"]

    private(set) var sites: [Site] = []
    /// The digest's text by file name. Empty when it is not written, or older than the ticks.
    private(set) var digest: [String: String] = [:]
    private(set) var score: Score?
    /// The morning job is installed.
    private(set) var scheduled = false
    /// What is running now, for the person to read; nil when nothing is.
    private(set) var busy: String?
    private(set) var error: String?
    /// Shows the sites and digest sheet.
    var showSetup = false

    private let home: URL
    private let scripts: URL
    private var root: URL { home.appending(path: ".colony/mirror") }
    private var sitesFile: URL { root.appending(path: "sites.txt") }

    init(home: URL = URL(filePath: NSHomeDirectory()),
         scripts: URL = Bundle.main.resourceURL!.appending(path: "mirror")) {
        self.home = home
        self.scripts = scripts
        load()
    }

    /// Reads the files as they are now.
    func load() {
        sites = Self.sites(in: read(sitesFile) ?? "")
        let ticked = modified(sitesFile), written = modified(root.appending(path: "digest/reading.md"))
        digest = [:]
        if let written, written >= ticked ?? .distantPast {
            for name in Self.digestFiles { digest[name] = read(root.appending(path: "digest/" + name)) }
        }
        score = (try? Data(contentsOf: root.appending(path: "score.json")))
            .flatMap { try? JSONDecoder().decode(Score.self, from: $0) }
        scheduled = FileManager.default.fileExists(
            atPath: home.appending(path: "Library/LaunchAgents/sh.colony.mirror.plist").path)
    }

    func tick(_ hosts: Set<String>, _ on: Bool) {
        // Read again first: another window or a text editor may have changed the file.
        let text = read(sitesFile) ?? ""
        let new = Self.ticking(hosts, on, in: text)
        guard new != text else { return }
        do {
            try Data(new.utf8).write(to: sitesFile, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: sitesFile.path)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        load()
    }

    func listSites() async { await run("Listing your sites", "mirror.py", "sites") }
    func writeDigest() async { await run("Writing the digest", "mirror.py", "digest") }
    func grade() async { await run("Checking the score", "mirror.py", "score") }
    /// Only a person who has read the digest may call this.
    func turnOn() async { await run("Turning the mirror on", "install.sh", "--i-read-the-digest") }
    func turnOff() async { await run("Turning the mirror off", "install.sh", "--off") }
    /// Grades, writes today's digest and guesses, as the morning job does.
    func runNow() async {
        await run("Starting a run", tool: "/bin/launchctl", ["kickstart", "gui/\(getuid())/sh.colony.mirror"])
    }

    private func run(_ what: String, _ script: String, _ argument: String) async {
        let path = scripts.appending(path: script).path
        let tool = script.hasSuffix(".py") ? ["/usr/bin/python3", "-B"] : ["/bin/bash"]
        await run(what, tool: tool[0], Array(tool.dropFirst()) + [path, argument])
    }

    private func run(_ what: String, tool: String, _ arguments: [String]) async {
        guard busy == nil else { return }
        busy = what
        error = await Self.launch(tool, arguments, home: home)
        busy = nil
        load()
    }

    /// Runs a tool off the main thread. Returns its output if it failed, else nil.
    private nonisolated static func launch(_ tool: String, _ arguments: [String], home: URL) async -> String? {
        await Task.detached {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(filePath: tool)
            process.arguments = arguments
            process.environment = ProcessInfo.processInfo.environment.merging(["HOME": home.path]) { $1 }
            process.standardOutput = pipe
            process.standardError = pipe
            do { try process.run() } catch { return error.localizedDescription }
            let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            if process.terminationStatus == 0 { return nil }
            let text = output.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? "It stopped with code \(process.terminationStatus)." : String(text.suffix(600))
        }.value
    }

    private func read(_ file: URL) -> String? { try? String(contentsOf: file, encoding: .utf8) }

    private func modified(_ file: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
    }

    /// "[x] example.com  12", as mirror.py reads and writes it.
    private nonisolated static func site(_ line: Substring) -> Site? {
        guard let m = line.wholeMatch(of: /\s*\[\s*([xX]?)\s*\]\s+(\S+)\s*(\d*).*/) else { return nil }
        return Site(host: String(m.2), visits: Int(m.3) ?? 0, on: !m.1.isEmpty)
    }

    nonisolated static func sites(in text: String) -> [Site] {
        var seen = Set<String>()
        return text.split(separator: "\n").compactMap(site).filter { seen.insert($0.host).inserted }
    }

    /// `text` with these hosts ticked or not, and every other line as it was.
    nonisolated static func ticking(_ hosts: Set<String>, _ on: Bool, in text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false).map { line in
            guard let site = site(line), hosts.contains(site.host), site.on != on else { return String(line) }
            return "[\(on ? "x" : " ")] \(site.host)  \(site.visits)"
        }.joined(separator: "\n")
    }
}

extension Store {
    private var mirrorAgent: Agent? { agents.first { $0.name == "mirror" } }
    /// Its morning job is installed and its agent takes the beat.
    var mirrorIsOn: Bool {
        guard mirror.scheduled, let agent = mirrorAgent else { return false }
        return agent.state != "paused" && !agent.isRetired
    }

    /// Its workstream, or how to set it up when it was never on.
    func showMirror() {
        if let agent = mirrorAgent { select(agent: agent.name) } else { mirror.showSetup = true }
    }
}
