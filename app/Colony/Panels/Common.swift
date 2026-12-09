import SwiftUI

struct PanelTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.background)
    }
}

/// One colour per state, shared by agents and reports.
func stateColor(_ state: String) -> Color {
    switch state {
    case "running", "acted": .green
    case "parked", "needs_you", "needsyou": .orange
    case "blocked", "missed": .red
    case "paused": .yellow
    default: .gray
    }
}

func shortTime(_ date: Date) -> String {
    Calendar.current.isDateInToday(date)
        ? date.formatted(date: .omitted, time: .shortened)
        : date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
}
