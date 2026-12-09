import Darwin
import Foundation

/// The PATH your login shell sets up. An app opened from the Dock or Finder gets launchd's bare
/// PATH, which misses Homebrew, mise, cargo and the rest.
enum LoginPath {
    static let bare = "/usr/bin:/bin:/usr/sbin:/sbin"
    static let start = "__COLONY_PATH__"
    static let end = "__COLONY_END__"
    private static let cacheKey = "loginPATH"

    /// Our own PATH when it is already full (opened from a terminal). Otherwise the cached login
    /// PATH, refreshed in the background so a Dock launch stays fast. Only the first Dock launch
    /// waits for the shell.
    /// ponytail: that first wait blocks the window for the shell's start time, once per machine.
    /// Move it off the main thread if a first-run delay ever matters.
    static func resolve() -> String {
        let current = ProcessInfo.processInfo.environment["PATH"] ?? bare
        guard current == bare else { return current }
        if let cached = UserDefaults.standard.string(forKey: cacheKey) {
            Thread.detachNewThread {
                if let fresh = ask() { UserDefaults.standard.set(fresh, forKey: cacheKey) }
            }
            return cached
        }
        guard let fresh = ask() else { return current }
        UserDefaults.standard.set(fresh, forKey: cacheKey)
        return fresh
    }

    /// Runs the login shell interactively, since tools such as mise set PATH in the rc file.
    /// Gives up after 10 s: this machine's zsh takes about 4.5 s.
    static func ask() -> String? {
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: loginShell)
        shell.arguments = ["-l", "-i", "-c", "printf '\(start)%s\(end)' \"$PATH\""]
        let out = Pipe()
        shell.standardOutput = out
        shell.standardError = FileHandle.nullDevice
        shell.standardInput = FileHandle.nullDevice
        do { try shell.run() } catch { return nil }
        let pid = shell.processIdentifier
        let deadline = DispatchWorkItem { kill(pid, SIGTERM) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 10, execute: deadline)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        deadline.cancel()
        shell.waitUntilExit()
        return parse(String(decoding: data, as: UTF8.self))
    }

    /// The PATH between the markers. An interactive shell may print a banner around it.
    static func parse(_ output: String) -> String? {
        guard let open = output.range(of: start),
              let close = output.range(of: end, range: open.upperBound..<output.endIndex)
        else { return nil }
        let path = String(output[open.upperBound..<close.lowerBound])
        return path.isEmpty ? nil : path
    }

    private static var loginShell: String {
        if let entry = getpwuid(getuid()), let shell = entry.pointee.pw_shell { return String(cString: shell) }
        return "/bin/zsh"
    }
}
