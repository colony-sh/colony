import Foundation
import Testing
@testable import Colony

@Test func runsAreBuiltFromEventsAndReportsNewestFirst() {
    let base = "colony://local/agent/a/run"
    let events = [
        AgentEvent(seq: 1, at: 0, kind: "AgentCreated", subject: "colony://local/agent/a"),
        AgentEvent(seq: 2, at: 1_000, kind: "HeartbeatFired", subject: "\(base)/1"),
        AgentEvent(seq: 3, at: 2_000, kind: "OutputRecorded", subject: "\(base)/1/output/1"),
        AgentEvent(seq: 4, at: 42_000, kind: "HeartbeatAnswered", subject: "\(base)/1"),
        AgentEvent(seq: 5, at: 90_000, kind: "HeartbeatFired", subject: "\(base)/2"),
    ]
    let report = Report(address: "\(base)/1", agent: "a", run: 1, at: 42_000, headline: "h",
                        status: "acted", body: "", evidence: [], asks: [])
    let runs = RunSummary.build(events: events, reports: [report])

    #expect(runs.map(\.run) == [2, 1])
    #expect(runs[0].answered == nil && runs[0].report == nil)  // still going
    #expect(runs[1].duration == "41s")
    #expect(runs[1].outputs == 1)
    #expect(runs[1].report?.headline == "h")
    #expect(RunSummary.runNumber("\(base)/22/output/1") == 22)
    #expect(RunSummary.runNumber("colony://local/agent/a") == nil)
}
