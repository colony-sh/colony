import AppKit
import SwiftUI

/// What an evidence address resolved to, under the terminal. Lines render lazily, so a long
/// output scrolls as smoothly as a short one. Esc or × closes it.
struct OpenView: View {
    let opened: Opened
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("OPEN").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                Text(opened.address)
                    .font(.system(size: 11, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                Spacer(minLength: 0)
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(opened.lines.joined(separator: "\n"), forType: .string)
                }
                Button(action: close) { Image(systemName: "xmark") }
            }
            .buttonStyle(.plain)
            .font(.system(size: 11))
            .padding(.horizontal, 12)
            .frame(height: 28)
            Divider()
            if let error = opened.error {
                Text(error)
                    .font(.system(size: 12))
                    .foregroundStyle(.red)
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ScrollView([.vertical, .horizontal]) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(opened.lines.indices, id: \.self) { index in
                            line(opened.lines[index])
                        }
                    }
                    .padding(8)
                }
            }
        }
        .background(Color(nsColor: .textBackgroundColor).opacity(0.4))
    }

    private func line(_ text: String) -> some View {
        Text(text.isEmpty ? " " : text)
            .font(.system(size: 12, design: .monospaced))
            .foregroundStyle(color(text))
            .fixedSize()
    }

    private func color(_ text: String) -> Color {
        guard opened.isDiff else { return .primary }
        if text.hasPrefix("+"), !text.hasPrefix("+++") { return .green }
        if text.hasPrefix("-"), !text.hasPrefix("---") { return .red }
        if text.hasPrefix("@@") { return .cyan }
        return .primary
    }
}
