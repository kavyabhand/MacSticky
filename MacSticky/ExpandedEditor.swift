import AppKit
import SwiftUI

final class EditorPanel: NSPanel {
    var onClose: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func performClose(_ sender: Any?) { onClose?() }
}

@MainActor
final class EditorModel: ObservableObject {
    @Published var noteID: UUID?
    @Published var presented = false
    /// Rects in the hosting view's (top-left origin) coordinates.
    @Published var srcRect: CGRect = .zero
    @Published var finalRect: CGRect = .zero

    var onClose: () -> Void = {}
    var onDeleted: () -> Void = {}
}

/// Shows one note large, flying out of (and back into) its slot in the deck.
@MainActor
final class NoteEditorController {
    static let size = CGSize(width: 520, height: 470)
    private static let pad: CGFloat = 50

    let em = EditorModel()
    var onClosed: () -> Void = {}
    var isOpen: Bool { em.noteID != nil }

    private let store: NoteStore
    private let settings: AppSettings
    private let deckModel: DeckModel
    private let registry: EditorRegistry
    private var panel: EditorPanel?
    private var host: NSView?
    private var unionFrame: NSRect = .zero
    private var token = 0
    private var observers: [Any] = []

    init(store: NoteStore, settings: AppSettings, deckModel: DeckModel, registry: EditorRegistry) {
        self.store = store
        self.settings = settings
        self.deckModel = deckModel
        self.registry = registry
        em.onClose = { [weak self] in self?.close() }
        em.onDeleted = { [weak self] in self?.close(animated: false) }

        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                // Clicking another app sends the note back to the deck.
                if self?.isOpen == true && !ColorPanelBridge.shared.isActive { self?.close() }
            }
        })
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            guard let self, let panel = self.panel, e.window === panel, e.keyCode == 53 else { return e }
            if self.deckModel.confirmingDelete != nil {
                withAnimation { self.deckModel.confirmingDelete = nil }
            } else {
                self.close()
            }
            return nil
        }) { observers.append(m) }
    }

    private func makePanel() -> EditorPanel {
        let p = EditorPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        p.isFloatingPanel = true
        p.hidesOnDeactivate = false
        p.isMovable = false
        p.isReleasedWhenClosed = false
        p.becomesKeyOnlyIfNeeded = false
        p.animationBehavior = .none
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.onClose = { [weak self] in self?.close() }

        let container = NSView()
        container.wantsLayer = true
        p.contentView = container
        let root = EditorRoot(em: em)
            .environmentObject(store)
            .environmentObject(settings)
            .environmentObject(deckModel)
            .environmentObject(registry)
        let h = FirstMouseHostingView(rootView: AnyView(root))
        h.sizingOptions = []
        h.autoresizingMask = []
        container.addSubview(h)
        host = h
        panel = p
        return p
    }

    private func local(_ r: NSRect, in frame: NSRect) -> CGRect {
        CGRect(x: r.minX - frame.minX, y: frame.maxY - r.maxY, width: r.width, height: r.height)
    }

    // MARK: Open / close

    func open(noteID: UUID, from src: NSRect, deckFrame: NSRect, edge: DockEdge, screen: NSScreen) {
        if let current = em.noteID { teardown(current) }
        token += 1
        let t = token
        let panel = panel ?? makePanel()

        // Where the big card lands: right next to the deck.
        let vf = screen.visibleFrame
        let w = Self.size.width, h = Self.size.height
        let inset = DeckMetrics.innerShadow - 6
        var x: CGFloat, y: CGFloat
        switch edge {
        case .right: x = deckFrame.minX + inset - w; y = src.midY - h / 2
        case .left: x = deckFrame.maxX - inset; y = src.midY - h / 2
        case .top: y = deckFrame.minY + inset - h; x = src.midX - w / 2
        case .bottom: y = deckFrame.maxY - inset; x = src.midX - w / 2
        }
        x = min(max(x, vf.minX + 12), vf.maxX - 12 - w)
        y = min(max(y, vf.minY + 12), vf.maxY - 12 - h)
        let final = NSRect(x: x, y: y, width: w, height: h).integral

        // While animating, the window covers both the slot and the destination.
        unionFrame = final.union(src).insetBy(dx: -Self.pad, dy: -Self.pad)
        host?.frame = NSRect(origin: .zero, size: unionFrame.size)
        panel.setFrame(unionFrame, display: false)

        em.srcRect = local(src, in: unionFrame)
        em.finalRect = local(final, in: unionFrame)
        em.presented = false
        em.noteID = noteID
        deckModel.editingNoteID = noteID
        panel.alphaValue = 1

        if !NSApp.isActive { NSApp.activate(ignoringOtherApps: true) }
        panel.orderFrontRegardless()
        panel.makeKey()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in
            guard let self, self.token == t else { return }
            self.em.presented = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self, self.token == t else { return }
            self.registry.controller(for: noteID).focus()
        }
        // Once settled, shrink the window to just the card so it doesn't cover the deck.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self, self.token == t, let host = self.host else { return }
            let tight = final.insetBy(dx: -Self.pad, dy: -Self.pad)
            host.setFrameOrigin(NSPoint(x: self.unionFrame.minX - tight.minX, y: self.unionFrame.minY - tight.minY))
            panel.setFrame(tight, display: true)
        }
    }

    func close(animated: Bool = true) {
        guard let id = em.noteID, let panel else { return }
        token += 1
        let t = token
        registry.controller(for: id).commitNow()
        panel.makeFirstResponder(nil)
        deckModel.confirmingDelete = nil

        if animated {
            host?.setFrameOrigin(.zero)
            panel.setFrame(unionFrame, display: true)
            em.presented = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.36) { [weak self] in
                guard let self, self.token == t else { return }
                self.finish(id)
            }
        } else {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.18
                panel.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.token == t else { return }
                    self.finish(id)
                }
            })
        }
    }

    private func teardown(_ id: UUID) {
        registry.controller(for: id).commitNow()
        registry.remove(id)
    }

    private func finish(_ id: UUID) {
        panel?.orderOut(nil)
        panel?.alphaValue = 1
        teardown(id)
        em.noteID = nil
        em.presented = false
        deckModel.editingNoteID = nil
        onClosed()
    }
}

// MARK: - Views

struct EditorRoot: View {
    @ObservedObject var em: EditorModel
    @EnvironmentObject var store: NoteStore

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if let id = em.noteID, let note = store.notes.first(where: { $0.id == id }) {
                let r = em.presented ? em.finalRect : em.srcRect
                ExpandedNoteView(note: note, em: em)
                    .id(id)
                    .frame(width: r.width, height: r.height)
                    .offset(x: r.minX, y: r.minY)
                    .animation(em.presented
                               ? .spring(response: 0.46, dampingFraction: 0.8)
                               : .spring(response: 0.34, dampingFraction: 0.92),
                               value: em.presented)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct ExpandedNoteView: View {
    let note: Note
    @ObservedObject var em: EditorModel

    @EnvironmentObject var store: NoteStore
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var model: DeckModel
    @EnvironmentObject var registry: EditorRegistry

    @State private var showStyle = false

    private var option: NoteColorOption { Palette.option(note.colorID) }
    private var tint: Color { Color(nsColor: option.textColor) }

    var body: some View {
        let controller = registry.controller(for: note.id)
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        let id = note.id

        VStack(spacing: 10) {
            header
            EditorToolbar(controller: controller, option: option)
            RichTextEditor(
                controller: controller,
                content: note.content,
                autoColor: option.textColor,
                baseFont: settings.defaultFont,
                onCommit: { data, plain in store.updateContent(id, data: data, plain: plain) }
            )
            footer
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
        .opacity(em.presented ? 1 : 0)
        .background(NoteBackground(option: option, paper: note.paper))
        .overlay {
            if model.confirmingDelete == note.id {
                DeleteConfirm(noteID: note.id, onDeleted: em.onDeleted)
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(option.isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.08), lineWidth: 0.75))
        .overlay(alignment: .top) { Tape().scaleEffect(1.25).offset(y: -9).opacity(em.presented ? 1 : 0) }
        .shadow(color: .black.opacity(0.28), radius: 26, y: 12)
        .animation(.easeInOut(duration: 0.25), value: note.colorID)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button { showStyle.toggle() } label: {
                HStack(spacing: 4) {
                    Circle()
                        .fill(LinearGradient(colors: option.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                        .overlay(Circle().strokeBorder(tint.opacity(0.35), lineWidth: 1))
                        .frame(width: 18, height: 18)
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                }
                .foregroundStyle(tint.opacity(0.7))
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(Capsule().fill(tint.opacity(0.08)))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Note colour & paper")
            .popover(isPresented: $showStyle, arrowEdge: .bottom) {
                NoteStylePopover(noteID: note.id).environmentObject(store)
            }
            .trackingPopover($showStyle)

            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .lineLimit(1)
                Text("Edited " + NoteCard.dateLabel(note.modified))
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .opacity(0.6)
            }
            .foregroundStyle(tint.opacity(0.85))

            Spacer(minLength: 8)

            CardIconButton(symbol: note.pinned ? "pin.fill" : "pin", tint: tint.opacity(0.8)) {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { store.togglePin(note.id) }
            }
            .help(note.pinned ? "Unpin" : "Pin to the front")

            Menu { NoteMenuItems(note: note) } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .bold))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .foregroundStyle(tint.opacity(0.8))

            Button { em.onClose() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 26, height: 26)
                    .foregroundStyle(tint.opacity(0.8))
                    .background(Circle().fill(tint.opacity(0.12)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Done (esc)")
        }
    }

    private var footer: some View {
        let text = note.plainText
        let words = text.split { $0.isWhitespace || $0.isNewline }.count
        return HStack {
            Text("\(words) word\(words == 1 ? "" : "s") · \(text.count) characters")
            Spacer()
            Text("esc to put it back")
        }
        .font(.system(size: 10, weight: .medium, design: .rounded))
        .foregroundStyle(tint.opacity(0.45))
    }

    private var title: String {
        let first = note.plainText.split(separator: "\n").first.map(String.init)?
            .trimmingCharacters(in: .whitespaces) ?? ""
        return first.isEmpty ? "New note" : first
    }
}
