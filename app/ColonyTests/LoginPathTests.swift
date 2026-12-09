import Testing
@testable import Colony

@Test func loginPathIsReadBetweenTheMarkers() {
    let noisy = "welcome banner\n\(LoginPath.start)/opt/homebrew/bin:/usr/bin\(LoginPath.end)\nbye"
    #expect(LoginPath.parse(noisy) == "/opt/homebrew/bin:/usr/bin")
    #expect(LoginPath.parse("no markers here") == nil)
    #expect(LoginPath.parse("\(LoginPath.start)\(LoginPath.end)") == nil)
}
