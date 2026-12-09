import SwiftUI

/// What needs you first, then everything else, newest first: the viewport's order.
struct FeedView: View {
    let needsYou: [Report]
    let feed: [Report]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8, pinnedViews: [.sectionHeaders]) {
                if !needsYou.isEmpty {
                    Section {
                        ForEach(needsYou) { ReportCard(report: $0, urgent: true) }
                    } header: {
                        PanelTitle(text: "NEEDS YOU")
                    }
                }
                Section {
                    ForEach(feed) { ReportCard(report: $0, urgent: false) }
                } header: {
                    PanelTitle(text: "FEED")
                }
            }
            .padding(.bottom, 12)
        }
    }
}

private struct ReportCard: View {
    let report: Report
    let urgent: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle().fill(stateColor(report.status)).frame(width: 7, height: 7)
                Text("\(report.agent) · run \(report.run)")
                Spacer(minLength: 0)
                Text(shortTime(report.date)).foregroundStyle(.tertiary)
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)

            Text(report.headline)
                .font(.system(size: 13))
                .lineLimit(3)

            ForEach(report.asks) { AskLine(ask: $0) }

            if !report.evidence.isEmpty {
                Text(report.evidence.count == 1 ? "1 piece of evidence" : "\(report.evidence.count) pieces of evidence")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(.white.opacity(urgent ? 0.08 : 0.04), in: .rect(cornerRadius: 8))
        .padding(.horizontal, 10)
    }
}

private struct AskLine: View {
    let ask: Ask

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(ask.note ? "Note: \(ask.question)" : ask.question)
                .font(.system(size: 12))
                .lineLimit(4)
            if let answer = ask.answer {
                Text("✓ \(answer)\(ask.by.map { " · \($0)" } ?? "")")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else {
                // In a row when they fit, else one per line.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 4) { options }
                    VStack(alignment: .leading, spacing: 4) { options }
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.04), in: .rect(cornerRadius: 6))
    }

    private var options: some View {
        ForEach(ask.options, id: \.self) { option in
            Text(option)
                .font(.system(size: 11, weight: .medium))
                .fixedSize()
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(.orange.opacity(0.2), in: .capsule)
        }
    }
}
