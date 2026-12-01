import SwiftUI
import AppKit

struct SettingsView: View {
    @EnvironmentObject var settings: AppSettings
    @State private var launchAtLogin = LaunchAtLogin.isEnabled

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    AppGlyph().frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("MacSticky")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                        Text("Pretty sticky notes that live on the edge of your screen.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Where should your notes live?") {
                HStack {
                    Spacer()
                    EdgePicker(edge: $settings.edge)
                    Spacer()
                }
                .padding(.vertical, 6)
                Picker("Position along the edge", selection: $settings.position) {
                    ForEach(EdgePosition.allCases) { p in
                        Text(settings.edge.positionLabel(p)).tag(p)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section("Notes") {
                Picker("Note size", selection: $settings.cardSize) {
                    ForEach(CardSize.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)

                VStack(alignment: .leading, spacing: 8) {
                    Text("New note colour")
                    DefaultColorRow(selection: $settings.defaultColorID)
                }

                Picker("Default font", selection: $settings.defaultFontID) {
                    ForEach(FontLibrary.all) { f in
                        Text(f.name).tag(f.id)
                    }
                }
                Stepper(value: $settings.defaultFontSize, in: 10...32, step: 1) {
                    HStack {
                        Text("Default text size")
                        Spacer()
                        Text("\(Int(settings.defaultFontSize)) pt").foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                Text("The quick brown fox jumps over the lazy dog")
                    .font(Font(settings.defaultFont as CTFont))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Section("Behaviour") {
                LabeledContent {
                    HStack {
                        Slider(value: $settings.openDelay, in: 0...0.8)
                        Text(String(format: "%.2fs", settings.openDelay)).monospacedDigit().frame(width: 44)
                    }
                } label: { Text("Slide out after hovering") }
                LabeledContent {
                    HStack {
                        Slider(value: $settings.hideDelay, in: 0.2...3)
                        Text(String(format: "%.1fs", settings.hideDelay)).monospacedDigit().frame(width: 44)
                    }
                } label: { Text("Tuck away after leaving") }
                Toggle("Open MacSticky at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        if !LaunchAtLogin.set(on) { launchAtLogin = LaunchAtLogin.isEnabled }
                    }
            }

            Section("Shortcuts") {
                shortcut("Show / hide notes", "⌃⌥S")
                shortcut("New note", "⌃⌥N")
                shortcut("Tuck the deck away", "esc")
                shortcut("Bold · Italic · Underline", "⌘B ⌘I ⌘U")
                shortcut("Bigger · smaller text", "⌘+ ⌘−")
            }
        }
        .formStyle(.grouped)
        .frame(width: 500, height: 720)
    }

    private func shortcut(_ title: String, _ keys: String) -> some View {
        LabeledContent(title) {
            Text(keys)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)))
        }
    }
}

struct DefaultColorRow: View {
    @Binding var selection: String

    var body: some View {
        let options = Palette.solids.prefix(11) + Palette.gradients.prefix(5)
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(28), spacing: 4), count: 12), alignment: .leading, spacing: 4) {
            Button { selection = "random" } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(AngularGradient(colors: [Color(hex: "FFF4A8"), Color(hex: "FFCCE1"),
                                                                       Color(hex: "C4E3FF"), Color(hex: "CDF5D7"),
                                                                       Color(hex: "FFF4A8")], center: .center)))
                    .foregroundStyle(.black.opacity(0.6))
                    .padding(3)
                    .overlay(Circle().strokeBorder(selection == "random" ? Color.accentColor : .clear, lineWidth: 2))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Surprise me")
            ForEach(Array(options)) { opt in
                Swatch(colors: opt.colors, selected: selection == opt.id, help: opt.name) { selection = opt.id }
            }
        }
    }
}

struct EdgePicker: View {
    @Binding var edge: DockEdge

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: "8E8BE8"), Color(hex: "86A8E7"), Color(hex: "8FE3DD")],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            VStack(spacing: 0) {
                Rectangle().fill(Color.white.opacity(0.35)).frame(height: 9)
                Spacer()
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            Image(systemName: "apple.logo")
                .font(.system(size: 26))
                .foregroundStyle(.white.opacity(0.25))
            ForEach(DockEdge.allCases) { e in
                EdgeZone(edge: e, selected: edge == e) {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { edge = e }
                }
            }
        }
        .frame(width: 280, height: 175)
        .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
    }
}

private struct EdgeZone: View {
    let edge: DockEdge
    let selected: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            let layout = edge.isVertical ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
            layout {
                ForEach(["FFF4A8", "FFCCE1", "C4E3FF", "CDF5D7"], id: \.self) { hex in
                    edge.shape(radius: 3)
                        .fill(Color(hex: hex))
                        .frame(width: edge.isVertical ? (selected ? 10 : 6) : 18,
                               height: edge.isVertical ? 18 : (selected ? 10 : 6))
                        .shadow(color: .black.opacity(0.2), radius: 1)
                }
            }
            .opacity(selected ? 1 : (hover ? 0.75 : 0.35))
            .frame(width: edge.isVertical ? 34 : 150, height: edge.isVertical ? 110 : 30, alignment: edge.alignment)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Dock to the \(edge.title.lowercased()) edge")
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edge.alignment)
        .padding(.top, edge == .top ? 9 : 0)
    }
}

struct AppGlyph: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Palette.brandGradient)
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Color(hex: "CDF5D7"))
                .frame(width: 26, height: 26)
                .rotationEffect(.degrees(-12))
                .offset(x: -5, y: 3)
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Color(hex: "FFF4A8"))
                .frame(width: 26, height: 26)
                .rotationEffect(.degrees(8))
                .offset(x: 4, y: -2)
                .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
        }
    }
}

@MainActor
final class SettingsWindowController {
    private var window: NSWindow?
    private let settings: AppSettings

    init(settings: AppSettings) { self.settings = settings }

    func show() {
        if window == nil {
            let host = NSHostingController(rootView: SettingsView().environmentObject(settings))
            let w = NSWindow(contentViewController: host)
            w.title = "MacSticky Settings"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
