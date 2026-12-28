import SwiftUI

/// One ask or proposed note. Click an option, or press its number when the ask is selected.
/// An ask can also be put aside unanswered; a note has drop for that.
struct AskLine: View {
    @Environment(\.theme) private var theme
    let ask: Ask
    let selected: Bool
    let store: Store
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 4) {
                Text(ask.note ? "Note: \(ask.question)" : ask.question)
                    .font(.system(size: 12))
                    .lineLimit(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if waits, !ask.note {
                    CloseButton(label: "Dismiss without answering", size: 18) { store.dismiss(ask.address) }
                }
            }
            if let answer = ask.answer {
                Text("✓ \(answer)\(ask.by.map { " · \($0)" } ?? "")")
                    .font(.system(size: 11))
                    .foregroundStyle(.dim)
            } else if let sent = store.pending[ask.address] {
                Text("✓ \(sent) · sending")
                    .font(.system(size: 11))
                    .foregroundStyle(.dim)
            } else if !waits {
                Text(ask.dismissed == true ? "Dismissed" : "Dismissed · sending")
                    .font(.system(size: 11))
                    .foregroundStyle(.dim)
            } else {
                if ask.options.isEmpty {
                    TextField("Answer", text: $text)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { if !text.isEmpty { store.answer(ask.address, with: text) } }
                } else {
                    // In a row when they fit, else one per line.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 4) { options }
                        VStack(alignment: .leading, spacing: 4) { options }
                    }
                }
                if let error = store.failed[ask.address] {
                    Text(error).font(.system(size: 11)).foregroundStyle(theme.failed)
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.fill(0.04), in: .rect(cornerRadius: 6))
        .overlay {
            if selected { RoundedRectangle(cornerRadius: 6).stroke(theme.needsYou, lineWidth: 1.5) }
        }
    }

    private var waits: Bool {
        ask.isOpen && store.pending[ask.address] == nil && !store.dismissing.contains(ask.address)
    }

    private var options: some View {
        ForEach(Array(ask.options.enumerated()), id: \.offset) { index, option in
            Button {
                store.answer(ask.address, with: option)
            } label: {
                Text(selected && index < 9 ? "\(index + 1)  \(option)" : option)
                    .font(.system(size: 11, weight: .medium))
                    .fixedSize()
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(theme.needsYouFill.opacity(0.2), in: .capsule)
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
        }
    }
}
