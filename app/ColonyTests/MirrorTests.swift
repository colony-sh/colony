import Foundation
import Testing
@testable import Colony

private let list = "# Busiest first.\n\n[x] kept.test  9\n[ ] bank.test  4\n"

/// Ticking one site changes that line only, and the script reads it back as ticked.
@Test func tickingASiteChangesOnlyItsLine() {
    #expect(Mirror.ticking(["bank.test"], true, in: list) == "# Busiest first.\n\n[x] kept.test  9\n[x] bank.test  4\n")
    #expect(Mirror.ticking(["kept.test"], true, in: list) == list)
    #expect(Mirror.ticking(["bank"], true, in: list) == list)
    let sites = Mirror.sites(in: "[X] a.test\n[ x ] b.test  2\n[] c.test  1\nnot a site\n")
    #expect(sites.map(\.host) == ["a.test", "b.test", "c.test"])
    #expect(sites.map(\.on) == [true, true, false])
}

/// The scripts in the app write a digest in a made-up home. Changing a tick hides it until
/// it is written again, so nobody approves a digest that is not the one the mirror will read.
@MainActor
@Test func aDigestOlderThanTheTicksIsNotShown() async throws {
    let home = FileManager.default.temporaryDirectory.appending(path: "mirror-\(UUID().uuidString)")
    let root = home.appending(path: ".colony/mirror")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home) }
    try Data(list.utf8).write(to: root.appending(path: "sites.txt"))

    let mirror = Mirror(home: home)
    #expect(mirror.digest.isEmpty)
    await mirror.writeDigest()
    #expect(mirror.error == nil)
    #expect(Set(mirror.digest.keys) == Set(Mirror.digestFiles))

    try await Task.sleep(for: .milliseconds(20))
    mirror.tick(["bank.test"], true)
    #expect(mirror.sites.filter(\.on).map(\.host) == ["kept.test", "bank.test"])
    #expect(mirror.digest.isEmpty)
    let mode = try FileManager.default.attributesOfItem(atPath: root.appending(path: "sites.txt").path)[.posixPermissions] as? Int
    #expect(mode == 0o600)

    await mirror.grade()
    #expect(mirror.score == Mirror.Score(kinds: [], misses: [], problem: nil, unread: [], locked: nil))
    #expect(!mirror.scheduled)
}
