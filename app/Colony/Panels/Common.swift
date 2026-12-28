import SwiftUI

struct PanelTitle: View {
    @Environment(\.theme) private var theme
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.dim)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(theme.background)
    }
}

/// A circle for what agents do, a diamond for what you decide.
struct StateDot: View {
    @Environment(\.theme) private var theme
    let state: String
    var gate = false
    /// Nothing there now: an outline.
    var hollow = false

    var body: some View {
        let color = theme.color(state)
        Group {
            if gate {
                Rectangle().fill(hollow ? .clear : color).stroke(color, lineWidth: 1.5)
                    .frame(width: 6, height: 6).rotationEffect(.degrees(45))
            } else {
                Circle().fill(hollow ? .clear : color).stroke(color, lineWidth: hollow ? 1.5 : 0)
                    .frame(width: 7, height: 7)
            }
        }
        .frame(width: 9, height: 9)
        .accessibilityHidden(true)
    }
}

/// "output/1" for colony://local/agent/a/run/3/output/1: the part after the run.
/// Other addresses lose only the "colony://local/" prefix.
func evidenceLabel(_ address: String) -> String {
    let parts = address.split(separator: "/")
    guard let run = parts.firstIndex(of: "run"), run + 2 < parts.count else {
        return address.replacingOccurrences(of: "colony://local/", with: "")
    }
    return parts[(run + 2)...].joined(separator: "/")
}

/// Lays children out in rows, wrapping when a row is full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private func rows(width: CGFloat, subviews: Subviews) -> [(indices: [Int], width: CGFloat, height: CGFloat)] {
        var rows: [(indices: [Int], width: CGFloat, height: CGFloat)] = []
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            if let last = rows.last, last.width + spacing + size.width <= width {
                rows[rows.count - 1].indices.append(index)
                rows[rows.count - 1].width += spacing + size.width
                rows[rows.count - 1].height = max(last.height, size.height)
            } else {
                rows.append(([index], size.width, size.height))
            }
        }
        return rows
    }
}

func shortTime(_ date: Date) -> String {
    Calendar.current.isDateInToday(date)
        ? date.formatted(date: .omitted, time: .shortened)
        : date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
}
