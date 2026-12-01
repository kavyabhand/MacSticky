import SwiftUI
import AppKit

@MainActor
final class DeckModel: ObservableObject {
    @Published var windowExpanded = false
    @Published var revealed = false
    @Published var showTabs = true
    @Published var tabsHot = false
    @Published var keepOpen = false
    @Published var openPopovers = 0
    @Published var editingNoteID: UUID?
    @Published var confirmingDelete: UUID?
    @Published var thickness: CGFloat = 300

    var onNewNote: () -> Void = {}
    var onOpenSettings: () -> Void = {}
    var onOpenNote: (UUID, NSRect) -> Void = { _, _ in }

    func popover(_ open: Bool) {
        openPopovers = max(0, openPopovers + (open ? 1 : -1))
    }
}

enum DeckMetrics {
    static let collapsedThickness: CGFloat = 18
    static let tabLength: CGFloat = 30
    static let tabSpacing: CGFloat = 5
    static let trayPadding: CGFloat = 12
    static let scrollPadding: CGFloat = 12
    static let innerShadow: CGFloat = 18
    static let alongInset: CGFloat = 10
    static let headerLength: CGFloat = 34
    static let headerSpacing: CGFloat = 6
    static let cardSpacing: CGFloat = 16
    static let addCardLength: CGFloat = 60
    static let screenMargin: CGFloat = 12
    static let maxTabs = 8
}

// MARK: - Frosted glass with per-corner rounding

struct GlassBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .popover
    var corners: RectangleCornerRadii

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.blendingMode = .behindWindow
        v.state = .active
        v.material = material
        v.maskImage = mask()
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) {
        v.material = material
        v.maskImage = mask()
    }

    private func mask() -> NSImage {
        let r = max(corners.topLeading, corners.topTrailing, corners.bottomLeading, corners.bottomTrailing, 1)
        let side = r * 2 + 2
        let c = corners
        let img = NSImage(size: NSSize(width: side, height: side), flipped: true) { rect in
            let path = UnevenRoundedRectangle(cornerRadii: c, style: .circular).path(in: rect)
            NSColor.black.setFill()
            NSBezierPath(cgPath: path.cgPath).fill()
            return true
        }
        img.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
        img.resizingMode = .stretch
        return img
    }
}

// MARK: - Buttons

struct IconButton: View {
    let symbol: String
    var size: CGFloat = 12
    var active = false
    var prominent = false
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .frame(width: 28, height: 28)
                .foregroundStyle(prominent ? Color.white : (active ? Color.accentColor : Color.primary.opacity(0.8)))
                .background {
                    if prominent {
                        Circle().fill(Palette.brandGradient)
                            .shadow(color: Color(hex: "B388FF").opacity(0.45), radius: hover ? 6 : 3, y: 1)
                    } else {
                        Circle().fill(Color.primary.opacity(hover || active ? 0.1 : 0))
                    }
                }
                .scaleEffect(hover ? 1.08 : 1)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { hover = h } }
    }
}

struct CardIconButton: View {
    let symbol: String
    let tint: Color
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 22, height: 22)
                .foregroundStyle(tint)
                .background(Circle().fill(tint.opacity(hover ? 0.15 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

struct FormatButton<Label: View>: View {
    var active = false
    let tint: Color
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            label()
                .frame(minWidth: 24, minHeight: 22)
                .padding(.horizontal, 1)
                .foregroundStyle(tint)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(tint.opacity(active ? 0.2 : (hover ? 0.1 : 0)))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

struct Swatch: View {
    let colors: [Color]
    var selected = false
    var size: CGFloat = 22
    var help: String = ""
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(LinearGradient(colors: colors.count > 1 ? colors : colors + colors,
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.5))
                .padding(3)
                .overlay(Circle().strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2))
                .frame(width: size + 6, height: size + 6)
                .scaleEffect(hover ? 1.12 : 1)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { h in withAnimation(.spring(response: 0.2, dampingFraction: 0.6)) { hover = h } }
    }
}

/// Keeps the deck open while a popover is showing.
struct TrackPopover: ViewModifier {
    @Binding var isPresented: Bool
    @EnvironmentObject var model: DeckModel
    func body(content: Content) -> some View {
        content.onChange(of: isPresented) { _, open in model.popover(open) }
    }
}

extension View {
    func trackingPopover(_ isPresented: Binding<Bool>) -> some View {
        modifier(TrackPopover(isPresented: isPresented))
    }
}

// MARK: - NSColorPanel bridge (custom colours)

@MainActor
final class ColorPanelBridge: NSObject {
    static let shared = ColorPanelBridge()
    private var handler: ((NSColor) -> Void)?

    var isActive: Bool { handler != nil && NSColorPanel.shared.isVisible }

    func show(initial: NSColor?, handler: @escaping (NSColor) -> Void) {
        let p = NSColorPanel.shared
        self.handler = nil
        p.showsAlpha = false
        if let c = initial { p.color = c }
        p.setTarget(self)
        p.setAction(#selector(changed(_:)))
        p.isContinuous = true
        self.handler = handler
        p.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
    }

    @objc private func changed(_ sender: NSColorPanel) {
        handler?(sender.color)
    }
}

final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
