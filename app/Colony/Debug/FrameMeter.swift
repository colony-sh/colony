#if DEBUG
import SwiftUI

/// Debug readout of frame pacing: the mean and worst interval between display ticks over the last second.
struct FrameMeter: View {
    @State private var meter = Meter()

    var body: some View {
        TimelineView(.animation) { context in
            Text(meter.tick(context.date))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.green)
                .padding(4)
                .background(.black.opacity(0.6), in: .rect(cornerRadius: 4))
        }
    }
}

@MainActor
private final class Meter {
    private var last: Date?
    private var windowStart = Date()
    private var intervals: [Double] = []
    private var shown = "frame –"

    func tick(_ now: Date) -> String {
        if let last { intervals.append(now.timeIntervalSince(last) * 1000) }
        last = now
        if now.timeIntervalSince(windowStart) >= 1, !intervals.isEmpty {
            let mean = intervals.reduce(0, +) / Double(intervals.count)
            shown = String(format: "frame %.1f ms  worst %.1f ms", mean, intervals.max()!)
            intervals.removeAll(keepingCapacity: true)
            windowStart = now
        }
        return shown
    }
}
#endif
