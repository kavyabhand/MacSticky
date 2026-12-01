import AppKit
import SwiftUI
import Combine

final class DeckPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class DeckController: NSObject {
    let panel: DeckPanel
    let store: NoteStore
    let settings: AppSettings
    let model: DeckModel
    let registry: EditorRegistry

    private enum Phase { case collapsed, expanded, collapsing }
    private var phase: Phase = .collapsed
    private var timer: Timer?          // only runs while the deck is open
    private var openCheck: Timer?
    let editor: NoteEditorController
    private var hoverStart: Date?
    private var leaveStart: Date?
    private var forcedOpen = false
    private var previousApp: NSRunningApplication?
    private var collapseToken = 0
    private var cancellables = Set<AnyCancellable>()
    private var monitors: [Any] = []

    init(store: NoteStore, settings: AppSettings, model: DeckModel, registry: EditorRegistry) {
        self.store = store
        self.settings = settings
        self.model = model
        self.registry = registry
        editor = NoteEditorController(store: store, settings: settings, deckModel: model, registry: registry)
        panel = DeckPanel(contentRect: NSRect(x: 0, y: 0, width: 20, height: 100),
                          styleMask: [.borderless, .nonactivatingPanel],
                          backing: .buffered, defer: false)
        super.init()

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.animationBehavior = .none

        let root = DeckRootView()
            .environmentObject(store)
            .environmentObject(settings)
            .environmentObject(model)
            .environmentObject(registry)
        let host = FirstMouseHostingView(rootView: AnyView(root))
        host.sizingOptions = []
        panel.contentView = host

        panel.setFrame(collapsedFrame(), display: true)
        panel.orderFrontRegardless()

        panel.acceptsMouseMovedEvents = true

        model.onOpenNote = { [weak self] id, rect in self?.openEditor(id, from: rect) }
        editor.onClosed = { [weak self] in
            guard let self else { return }
            self.leaveStart = nil
            if self.panel.isVisible, self.phase == .expanded { self.panel.makeKey() }
            self.tick()
        }

        observe()
        installMonitors()
    }

    // MARK: Geometry

    private var screen: NSScreen { NSScreen.screens.first ?? NSScreen.main! }

    private func place(thickness t: CGFloat, length l: CGFloat) -> NSRect {
        let vf = screen.visibleFrame
        let m = DeckMetrics.screenMargin
        switch settings.edge {
        case .left, .right:
            let len = min(l, vf.height - 2 * m)
            let x = settings.edge == .right ? vf.maxX - t : vf.minX
            let y: CGFloat
            switch settings.position {
            case .start: y = vf.maxY - m - len
            case .center: y = vf.midY - len / 2
            case .end: y = vf.minY + m
            }
            return NSRect(x: x, y: y, width: t, height: len).integral
        case .top, .bottom:
            let len = min(l, vf.width - 2 * m)
            let y = settings.edge == .top ? vf.maxY - t : vf.minY
            let x: CGFloat
            switch settings.position {
            case .start: x = vf.minX + m
            case .center: x = vf.midX - len / 2
            case .end: x = vf.maxX - m - len
            }
            return NSRect(x: x, y: y, width: len, height: t).integral
        }
    }

    private func collapsedFrame() -> NSRect {
        let n = store.notes.count
        let tabs = max(1, min(n, DeckMetrics.maxTabs)) + (n > DeckMetrics.maxTabs ? 1 : 0)
        let len = CGFloat(tabs) * (DeckMetrics.tabLength + DeckMetrics.tabSpacing) + 10
        return place(thickness: DeckMetrics.collapsedThickness, length: len)
    }

    private func expandedThickness() -> CGFloat {
        let card = settings.cardSize.size
        let cardThick = settings.edge.isVertical ? card.width : card.height
        return cardThick + 2 * DeckMetrics.scrollPadding + 2 * DeckMetrics.trayPadding + DeckMetrics.innerShadow
    }

    private func expandedFrame() -> NSRect {
        let card = settings.cardSize.size
        let cardLen = settings.edge.isVertical ? card.height : card.width
        let n = CGFloat(store.notes.count)
        let len = DeckMetrics.headerLength + DeckMetrics.headerSpacing
            + n * (cardLen + DeckMetrics.cardSpacing) + DeckMetrics.addCardLength
            + 2 * DeckMetrics.scrollPadding + 2 * DeckMetrics.trayPadding + 2 * DeckMetrics.alongInset
        return place(thickness: expandedThickness(), length: len)
    }

    private func refreshFrame() {
        switch phase {
        case .collapsed:
            panel.setFrame(collapsedFrame(), display: true)
        case .expanded, .collapsing:
            model.thickness = expandedThickness()
            panel.setFrame(expandedFrame(), display: true)
        }
    }

    private func resetToCollapsed() {
        if editor.isOpen { editor.close(animated: false) }
        setHeartbeat(false)
        phase = .collapsed
        collapseToken += 1
        panel.makeFirstResponder(nil)
        model.revealed = false
        model.windowExpanded = false
        model.showTabs = true
        model.tabsHot = false
        panel.setFrame(collapsedFrame(), display: true)
    }

    // MARK: Observation

    private func observe() {
        store.$notes.map(\.count).removeDuplicates().dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.refreshFrame() } }
            .store(in: &cancellables)
        settings.$edge.dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.resetToCollapsed() } }
            .store(in: &cancellables)
        Publishers.Merge(settings.$position.map { _ in () }, settings.$cardSize.map { _ in () })
            .dropFirst(2)
            .sink { [weak self] _ in DispatchQueue.main.async { self?.refreshFrame() } }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in DispatchQueue.main.async { self?.refreshFrame() } }
            .store(in: &cancellables)
    }

    private func installMonitors() {
        // Clicking into the deck activates the app so typing, menus and colour panels work.
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] e in
            guard let self else { return e }
            if e.window === self.panel {
                if !NSApp.isActive {
                    let front = NSWorkspace.shared.frontmostApplication
                    if front?.processIdentifier != ProcessInfo.processInfo.processIdentifier { self.previousApp = front }
                    NSApp.activate(ignoringOtherApps: true)
                }
                self.panel.makeKey()
            }
            return e
        }) { monitors.append(m) }

        // Hover tracking uses a tracking area: the app only wakes when the cursor
        // enters or leaves the deck, never for mouse movement elsewhere.
        if let view = panel.contentView {
            view.addTrackingArea(NSTrackingArea(rect: .zero,
                                                options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                                owner: self, userInfo: nil))
        }

        // Escape tucks the deck away.
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            guard let self, e.window === self.panel, e.keyCode == 53 else { return e }
            if self.model.confirmingDelete != nil {
                withAnimation { self.model.confirmingDelete = nil }
            } else {
                self.forcedOpen = false
                self.collapse()
            }
            return nil
        }) { monitors.append(m) }
    }

    @objc(mouseEntered:) func mouseEntered(with event: NSEvent) { tick() }
    @objc(mouseExited:) func mouseExited(with event: NSEvent) { tick() }

    /// A slow heartbeat while open, so the deck can tuck away after popovers / editors close.
    private func setHeartbeat(_ on: Bool) {
        if on, timer == nil {
            let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            t.tolerance = 0.1
            RunLoop.main.add(t, forMode: .default)
            timer = t
        } else if !on {
            timer?.invalidate()
            timer = nil
        }
    }

    // MARK: Hover logic

    private var isBusy: Bool {
        model.keepOpen
            || forcedOpen
            || model.openPopovers > 0
            || ColorPanelBridge.shared.isActive
            || NSEvent.pressedMouseButtons != 0
            || editor.isOpen
    }

    private func tick() {
        let p = NSEvent.mouseLocation
        let now = Date()
        switch phase {
        case .collapsed:
            let hot = panel.frame.insetBy(dx: -1, dy: -1).contains(p)
            if hot != model.tabsHot {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.65)) { model.tabsHot = hot }
            }
            if hot {
                if hoverStart == nil {
                    hoverStart = now
                    openCheck?.invalidate()
                    let t = Timer(timeInterval: settings.openDelay + 0.01, repeats: false) { [weak self] _ in
                        MainActor.assumeIsolated { self?.tick() }
                    }
                    RunLoop.main.add(t, forMode: .default)
                    openCheck = t
                }
                if now.timeIntervalSince(hoverStart!) >= settings.openDelay { expand() }
            } else {
                hoverStart = nil
                openCheck?.invalidate()
            }
        case .expanded:
            let inside = panel.frame.contains(p)
            if inside {
                leaveStart = nil
                forcedOpen = false
            } else if isBusy {
                leaveStart = nil
            } else {
                if leaveStart == nil { leaveStart = now }
                if now.timeIntervalSince(leaveStart!) >= settings.hideDelay { collapse() }
            }
        case .collapsing:
            if panel.frame.contains(p) { expand() }
        }
    }

    // MARK: Expand / collapse

    func expand() {
        hoverStart = nil
        leaveStart = nil
        switch phase {
        case .expanded:
            return
        case .collapsing:
            phase = .expanded
            setHeartbeat(true)
            collapseToken += 1
            model.revealed = true
            return
        case .collapsed:
            break
        }
        phase = .expanded
        setHeartbeat(true)
        model.tabsHot = false
        model.showTabs = false
        model.thickness = expandedThickness()
        model.windowExpanded = true
        panel.setFrame(expandedFrame(), display: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in
            guard let self, self.phase == .expanded else { return }
            self.model.revealed = true
        }
    }

    func collapse() {
        guard phase == .expanded else { return }
        if editor.isOpen { editor.close() }
        phase = .collapsing
        leaveStart = nil
        setHeartbeat(false)

        let wasKey = panel.isKeyWindow
        panel.makeFirstResponder(nil)
        registry.flushAll()
        model.confirmingDelete = nil
        model.revealed = false

        if wasKey && NSApp.isActive && (NSApp.keyWindow == nil || NSApp.keyWindow === panel) {
            if let prev = previousApp, !prev.isTerminated {
                NSApp.yieldActivation(to: prev)
                prev.activate()
            } else {
                NSApp.deactivate()
            }
        }
        previousApp = nil

        collapseToken += 1
        let token = collapseToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, self.phase == .collapsing, self.collapseToken == token else { return }
            self.phase = .collapsed
            self.model.windowExpanded = false
            self.panel.setFrame(self.collapsedFrame(), display: true)
            withAnimation(.easeOut(duration: 0.2)) { self.model.showTabs = true }
        }
    }

    func toggle() {
        if phase == .expanded {
            forcedOpen = false
            collapse()
        } else {
            forcedOpen = true
            expand()
        }
    }

    func newNote() {
        forcedOpen = true
        expand()
        let first = store.ordered.first(where: { !$0.pinned })?.colorID
        let colorID = settings.defaultColorID == "random" ? Palette.randomID(avoiding: first) : settings.defaultColorID
        var created: Note?
        withAnimation(.spring(response: 0.45, dampingFraction: 0.75)) {
            created = store.create(colorID: colorID)
        }
        guard let note = created else { return }
        // Let the deck slide out, then pop the new note open, ready to type.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self else { return }
            self.openEditor(note.id, from: self.newCardSourceRect())
        }
    }

    /// Roughly where a freshly inserted card sits in the deck.
    private func newCardSourceRect() -> NSRect {
        let f = panel.frame
        let card = settings.cardSize.size
        let pinned = CGFloat(store.notes.filter(\.pinned).count)
        let step = (settings.edge.isVertical ? card.height : card.width) + DeckMetrics.cardSpacing
        let lead = DeckMetrics.alongInset + DeckMetrics.trayPadding + DeckMetrics.headerLength
            + DeckMetrics.headerSpacing + DeckMetrics.scrollPadding + pinned * step
        switch settings.edge {
        case .right:
            return NSRect(x: f.maxX - DeckMetrics.trayPadding - DeckMetrics.scrollPadding - card.width,
                          y: f.maxY - lead - card.height, width: card.width, height: card.height)
        case .left:
            return NSRect(x: f.minX + DeckMetrics.trayPadding + DeckMetrics.scrollPadding,
                          y: f.maxY - lead - card.height, width: card.width, height: card.height)
        case .top:
            return NSRect(x: f.minX + lead, y: f.maxY - DeckMetrics.trayPadding - DeckMetrics.scrollPadding - card.height,
                          width: card.width, height: card.height)
        case .bottom:
            return NSRect(x: f.minX + lead, y: f.minY + DeckMetrics.trayPadding + DeckMetrics.scrollPadding,
                          width: card.width, height: card.height)
        }
    }

    func openEditor(_ id: UUID, from rect: NSRect) {
        if !NSApp.isActive {
            let front = NSWorkspace.shared.frontmostApplication
            if front?.processIdentifier != ProcessInfo.processInfo.processIdentifier { previousApp = front }
        }
        if phase != .expanded { expand() }
        editor.open(noteID: id, from: rect, deckFrame: panel.frame, edge: settings.edge, screen: screen)
    }
}
