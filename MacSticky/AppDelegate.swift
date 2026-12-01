import AppKit
import Carbon.HIToolbox

// MARK: - Global hotkeys (no accessibility permission needed)

enum HotKeys {
    nonisolated(unsafe) static var handlers: [UInt32: () -> Void] = [:]
    nonisolated(unsafe) static var refs: [EventHotKeyRef?] = []
    nonisolated(unsafe) static var installed = false

    static func register(id: UInt32, keyCode: Int, modifiers: Int, handler: @escaping () -> Void) {
        if !installed {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var hk = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                  nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
                let id = hk.id
                DispatchQueue.main.async { HotKeys.handlers[id]?() }
                return noErr
            }, 1, &spec, nil, nil)
            installed = true
        }
        handlers[id] = handler
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: OSType(0x4D53_4B59), id: id) // 'MSKY'
        RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), hkID, GetApplicationEventTarget(), 0, &ref)
        refs.append(ref)
    }
}

// MARK: - Menu bar icon

@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    private let item: NSStatusItem
    private let deck: DeckController
    private let settings: AppSettings
    private let openSettings: () -> Void

    init(deck: DeckController, settings: AppSettings, openSettings: @escaping () -> Void) {
        self.deck = deck
        self.settings = settings
        self.openSettings = openSettings
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()
        if let b = item.button {
            let img = NSImage(systemSymbolName: "note.text", accessibilityDescription: "MacSticky")
            img?.isTemplate = true
            b.image = img
        }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        add(menu, "New Note", #selector(newNote), "n", [.control, .option], symbol: "square.and.pencil")
        add(menu, "Show Notes", #selector(showNotes), "s", [.control, .option], symbol: "rectangle.stack")
        menu.addItem(.separator())

        let dockItem = NSMenuItem(title: "Dock to Edge", action: nil, keyEquivalent: "")
        dockItem.image = NSImage(systemSymbolName: "rectangle.righthalf.inset.filled", accessibilityDescription: nil)
        let sub = NSMenu()
        for e in DockEdge.allCases {
            let mi = NSMenuItem(title: e.title, action: #selector(pickEdge(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = e.rawValue
            mi.state = settings.edge == e ? .on : .off
            sub.addItem(mi)
        }
        dockItem.submenu = sub
        menu.addItem(dockItem)

        let sizeItem = NSMenuItem(title: "Note Size", action: nil, keyEquivalent: "")
        sizeItem.image = NSImage(systemSymbolName: "arrow.up.left.and.arrow.down.right", accessibilityDescription: nil)
        let sizes = NSMenu()
        for s in CardSize.allCases {
            let mi = NSMenuItem(title: s.title, action: #selector(pickSize(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = s.rawValue
            mi.state = settings.cardSize == s ? .on : .off
            sizes.addItem(mi)
        }
        sizeItem.submenu = sizes
        menu.addItem(sizeItem)

        add(menu, "Settings…", #selector(showSettings), ",", [.command], symbol: "gearshape")
        menu.addItem(.separator())
        add(menu, "Quit MacSticky", #selector(quit), "q", [.command], symbol: nil)
    }

    private func add(_ menu: NSMenu, _ title: String, _ sel: Selector, _ key: String,
                     _ mods: NSEvent.ModifierFlags, symbol: String?) {
        let mi = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        mi.keyEquivalentModifierMask = mods
        mi.target = self
        if let symbol { mi.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        menu.addItem(mi)
    }

    @objc private func newNote() { deck.newNote() }
    @objc private func showNotes() { deck.toggle() }
    @objc private func showSettings() { openSettings() }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func pickEdge(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let e = DockEdge(rawValue: raw) { settings.edge = e }
    }
    @objc private func pickSize(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let s = CardSize(rawValue: raw) { settings.cardSize = s }
    }
}

// MARK: - App delegate

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var settings: AppSettings!
    private var store: NoteStore!
    private var model: DeckModel!
    private var registry: EditorRegistry!
    private var deck: DeckController!
    private var statusBar: StatusBarController!
    private var settingsWindow: SettingsWindowController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        settings = AppSettings()
        store = NoteStore()
        model = DeckModel()
        registry = EditorRegistry()
        deck = DeckController(store: store, settings: settings, model: model, registry: registry)
        settingsWindow = SettingsWindowController(settings: settings)
        statusBar = StatusBarController(deck: deck, settings: settings) { [weak self] in self?.openSettings() }

        model.onNewNote = { [weak self] in self?.deck.newNote() }
        model.onOpenSettings = { [weak self] in self?.openSettings() }

        installMainMenu()
        installSignalSaver()

        let mods = controlKey | optionKey
        HotKeys.register(id: 1, keyCode: kVK_ANSI_S, modifiers: mods) { [weak self] in
            MainActor.assumeIsolated { self?.deck.toggle() }
        }
        HotKeys.register(id: 2, keyCode: kVK_ANSI_N, modifiers: mods) { [weak self] in
            MainActor.assumeIsolated { self?.deck.newNote() }
        }
    }

    private var sigterm: DispatchSourceSignal?

    /// Save notes even if the app is killed (e.g. `kill`, rebuilds).
    private func installSignalSaver() {
        signal(SIGTERM, SIG_IGN)
        let src = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        src.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.registry.flushAll()
                self?.store.saveNow()
            }
            exit(0)
        }
        src.resume()
        sigterm = src
    }

    func applicationWillTerminate(_ notification: Notification) {
        registry.flushAll()
        store.saveNow()
    }

    @objc func openSettings() { settingsWindow.show() }
    @objc func newNoteAction(_ sender: Any?) { deck.newNote() }

    /// A hidden main menu so standard shortcuts (copy, paste, undo, ⌘B…) work while editing.
    private func installMainMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit MacSticky", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: "File")
        let newItem = NSMenuItem(title: "New Note", action: #selector(newNoteAction(_:)), keyEquivalent: "n")
        newItem.target = self
        fileMenu.addItem(newItem)
        fileMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileItem.submenu = fileMenu
        main.addItem(fileItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        let pastePlain = edit.addItem(withTitle: "Paste as Plain Text",
                                      action: #selector(NSTextView.pasteAsPlainText(_:)), keyEquivalent: "v")
        pastePlain.keyEquivalentModifierMask = [.command, .option, .shift]
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        let formatItem = NSMenuItem()
        let format = NSMenu(title: "Format")
        format.addItem(withTitle: "Bold", action: #selector(NoteTextView.msBold(_:)), keyEquivalent: "b")
        format.addItem(withTitle: "Italic", action: #selector(NoteTextView.msItalic(_:)), keyEquivalent: "i")
        format.addItem(withTitle: "Underline", action: #selector(NoteTextView.msUnderline(_:)), keyEquivalent: "u")
        let strike = format.addItem(withTitle: "Strikethrough", action: #selector(NoteTextView.msStrike(_:)), keyEquivalent: "x")
        strike.keyEquivalentModifierMask = [.command, .shift]
        format.addItem(withTitle: "Bigger", action: #selector(NoteTextView.msBigger(_:)), keyEquivalent: "+")
        format.addItem(withTitle: "Bigger", action: #selector(NoteTextView.msBigger(_:)), keyEquivalent: "=")
        format.addItem(withTitle: "Smaller", action: #selector(NoteTextView.msSmaller(_:)), keyEquivalent: "-")
        formatItem.submenu = format
        main.addItem(formatItem)

        NSApp.mainMenu = main
    }
}
