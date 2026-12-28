import SwiftUI

/// Pick a scheme, follow the Mac's light and dark setting, or change any of the six colours.
struct AppearanceView: View {
    let close: () -> Void
    @Environment(\.theme) private var theme
    @AppStorage("look") private var saved = Data()

    private var look: Look { Look(saved) }

    private static let roles: [(name: String, key: WritableKeyPath<Scheme, String> & Sendable)] = [
        ("Background", \.background), ("Text", \.text), ("Accent", \.accent),
        ("Needs you", \.needsYou), ("Running", \.running), ("Stuck", \.stuck),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Appearance").font(.system(size: 15, weight: .semibold))
                Spacer()
                Button(action: close) { Image(systemName: "xmark").frame(width: 28, height: 28).contentShape(.rect) }
                    .buttonStyle(.plain)
                    .foregroundStyle(.dim)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel("Close appearance")
            }
            Toggle("Match the Mac’s light and dark setting", isOn: binding(\.followsMac))
                .font(.system(size: 13))
            if look.followsMac {
                Picker("Light", selection: binding(\.light)) { options(dark: false) }
                Picker("Dark", selection: binding(\.dark)) { options(dark: true) }
            } else {
                LazyVGrid(columns: [GridItem(spacing: 7), GridItem()], spacing: 7) {
                    ForEach(look.schemes) { swatch($0) }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Your colors").font(.system(size: 11, weight: .semibold)).foregroundStyle(.dim)
                LazyVGrid(columns: Array(repeating: GridItem(alignment: .leading), count: 2), spacing: 9) {
                    ForEach(Self.roles, id: \.name) { role in
                        HStack(spacing: 6) {
                            ColorPicker(role.name, selection: color(role.key), supportsOpacity: false).labelsHidden()
                            Text(role.name).font(.system(size: 12)).lineLimit(1)
                        }
                    }
                }
                Text("Changing a color saves it as “My colors”. Text is adjusted so it stays readable.")
                    .font(.system(size: 12)).foregroundStyle(.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(width: 372)
        // The shadow is the panel's alone: on the whole view, every swatch would cast one.
        .background {
            RoundedRectangle(cornerRadius: 12).fill(theme.panel).shadow(color: .black.opacity(0.35), radius: 20, y: 8)
        }
        .overlay { RoundedRectangle(cornerRadius: 12).stroke(theme.fill(0.18)) }
    }

    /// The schemes of one kind, and yours whichever it is.
    private func options(dark: Bool) -> some View {
        ForEach(look.schemes.filter { $0.isDark == dark || $0.id == Scheme.mineID }) { Text($0.name).tag($0.id) }
    }

    private func swatch(_ scheme: Scheme) -> some View {
        let chosen = look.scheme == scheme.id
        func dot(_ hex: String) -> some View { Circle().fill(RGB(hex: hex).color).frame(width: 10, height: 10) }
        return Button { binding(\.scheme).wrappedValue = scheme.id } label: {
            VStack(alignment: .leading, spacing: 8) {
                Text(scheme.name).font(.system(size: 12, weight: .semibold))
                HStack(spacing: 6) {
                    Rectangle().fill(RGB(hex: scheme.needsYou).color).frame(width: 8, height: 8).rotationEffect(.degrees(45))
                    dot(scheme.running)
                    dot(scheme.stuck)
                    RoundedRectangle(cornerRadius: 3).fill(RGB(hex: scheme.accent).color).frame(width: 24, height: 10)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(Theme(scheme).ink)
            .background(RGB(hex: scheme.background).color, in: .rect(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(chosen ? theme.accent : theme.fill(0.18), lineWidth: chosen ? 2 : 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func binding<Value>(_ key: WritableKeyPath<Look, Value>) -> Binding<Value> {
        Binding { look[keyPath: key] } set: { value in
            var look = look
            look[keyPath: key] = value
            saved = look.data
        }
    }

    private func color(_ role: WritableKeyPath<Scheme, String>) -> Binding<Color> {
        Binding { RGB(hex: theme.scheme[keyPath: role]).color } set: { color in
            let now = color.resolve(in: EnvironmentValues())
            func byte(_ value: Float) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
            var look = look
            look.set(
                role, to: String(format: "#%02x%02x%02x", byte(now.red), byte(now.green), byte(now.blue)),
                macIsDark: NSApp.macIsDark)
            saved = look.data
        }
    }
}
