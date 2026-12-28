import AppKit
import SwiftUI

/// What an evidence address resolved to, under the terminal. Lines render lazily, so a long
/// output scrolls as smoothly as a short one. Esc or × closes it.
struct OpenView: View {
    @Environment(\.theme) private var theme
    let opened: Opened
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("OPEN").font(.system(size: 11, weight: .semibold)).foregroundStyle(.dim)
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
                    .foregroundStyle(theme.failed)
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ScrollView([.vertical, .horizontal]) {
                    EvidenceLines(opened: opened).padding(8)
                }
            }
        }
        .background(theme.panel)
    }
}

/// The lines of an output or a diff, rendered lazily.
struct EvidenceLines: View {
    @Environment(\.theme) private var theme
    let opened: Opened

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(opened.lines.indices, id: \.self) { index in
                line(opened.lines[index])
            }
        }
    }

    private func line(_ text: String) -> some View {
        Text(text.isEmpty ? " " : text)
            .font(.system(size: 12, design: .monospaced))
            .foregroundStyle(color(text))
            .fixedSize()
    }

    private func color(_ text: String) -> Color {
        guard opened.isDiff else { return theme.ink }
        if text.hasPrefix("+"), !text.hasPrefix("+++") { return theme.running }
        if text.hasPrefix("-"), !text.hasPrefix("---") { return theme.failed }
        if text.hasPrefix("@@") { return theme.link }
        return theme.ink
    }
}
