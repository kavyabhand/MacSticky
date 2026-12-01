import AppKit
import SwiftUI

struct FormatState: Equatable {
    var bold = false
    var italic = false
    var underline = false
    var strike = false
    var size: CGFloat = 15
    var fontName = "Font"
    var color: NSColor?
    var highlight: NSColor?
}

enum ListKind {
    case bullet, check
    var prefix: String { self == .bullet ? "• " : "☐ " }
}

// MARK: - Shared text helpers

@MainActor
enum TextTools {
    /// Show neutral (black/white-ish) text in the colour that suits the paper.
    static func normalizeAutoColors(_ storage: NSMutableAttributedString, to c: NSColor) {
        let full = NSRange(location: 0, length: storage.length)
        guard full.length > 0 else { return }
        storage.beginEditing()
        storage.enumerateAttribute(.foregroundColor, in: full, options: []) { v, r, _ in
            let col = v as? NSColor
            if col == nil || col!.isAutoLike {
                let alpha = col?.alphaComponent ?? 1
                storage.addAttribute(.foregroundColor, value: c.withAlphaComponent(alpha), range: r)
            }
        }
        storage.endEditing()
    }

    /// Flip ☐ ⇄ ☑ at `i` and strike / unstrike the rest of the line.
    static func toggleCheck(_ storage: NSMutableAttributedString, at i: Int, autoColor: NSColor) {
        let ns = storage.string as NSString
        guard i < ns.length else { return }
        let checking = ns.substring(with: NSRange(location: i, length: 1)) == "☐"
        let para = ns.paragraphRange(for: NSRange(location: i, length: 0))
        storage.beginEditing()
        let attrs = storage.attributes(at: i, effectiveRange: nil)
        storage.replaceCharacters(in: NSRange(location: i, length: 1),
                                  with: NSAttributedString(string: checking ? "☑" : "☐", attributes: attrs))
        let restStart = i + 2
        let restLen = NSMaxRange(para) - restStart
        if restLen > 0 {
            let rest = NSRange(location: restStart, length: restLen)
            storage.enumerateAttribute(.foregroundColor, in: rest, options: []) { v, r, _ in
                let c = (v as? NSColor) ?? autoColor
                storage.addAttribute(.foregroundColor, value: c.withAlphaComponent(checking ? 0.55 : 1), range: r)
            }
            if checking {
                storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: rest)
            } else {
                storage.removeAttribute(.strikethroughStyle, range: rest)
            }
        }
        storage.endEditing()
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }

    /// Builds a TextKit 1 stack. The scroll view keeps the storage alive (text views don't own it).
    static func makeTextSystem(width: CGFloat, owner: NoteScrollView) -> NSTextContainer {
        let storage = NSTextStorage()
        owner.storageRef = storage
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: width, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        container.lineFragmentPadding = 4
        layout.addTextContainer(container)
        return container
    }

    static func makeScrollView() -> NoteScrollView {
        let scroll = NoteScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.borderType = .noBorder
        return scroll
    }

    static func configure(_ tv: NSTextView) {
        tv.minSize = .zero
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.drawsBackground = false
        tv.isRichText = true
        tv.importsGraphics = false
        tv.textContainerInset = NSSize(width: 4, height: 2)
        tv.focusRingType = .none
    }
}

extension NSTextView {
    /// Index of a ☐/☑ at the start of a line under the mouse, if any.
    func checkboxIndex(at event: NSEvent) -> Int? {
        guard let lm = layoutManager, let tc = textContainer, let storage = textStorage, storage.length > 0 else { return nil }
        let p = convert(event.locationInWindow, from: nil)
        let cp = NSPoint(x: p.x - textContainerOrigin.x, y: p.y - textContainerOrigin.y)
        let glyph = lm.glyphIndex(for: cp, in: tc)
        let rect = lm.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: tc)
        guard rect.insetBy(dx: -3, dy: -2).contains(cp) else { return nil }
        let ci = lm.characterIndexForGlyph(at: glyph)
        guard ci < storage.length else { return nil }
        let ns = storage.string as NSString
        let ch = ns.substring(with: NSRange(location: ci, length: 1))
        guard ch == "☐" || ch == "☑" else { return nil }
        guard ns.paragraphRange(for: NSRange(location: ci, length: 0)).location == ci else { return nil }
        return ci
    }
}

// MARK: - Controller (drives the expanded editor)

@MainActor
final class RichTextController: NSObject, ObservableObject, NSTextViewDelegate {
    let noteID: UUID
    weak var textView: NoteTextView?
    @Published var state = FormatState()

    var autoColor: NSColor?
    var baseFont: NSFont = .systemFont(ofSize: 15)
    var onCommit: ((Data, String) -> Void)?
    var snapshot: NSAttributedString?

    private var pending: DispatchWorkItem?

    init(noteID: UUID) { self.noteID = noteID }

    var baseAttributes: [NSAttributedString.Key: Any] {
        AppSettings.baseAttributes(font: baseFont, color: autoColor ?? .labelColor)
    }

    func textDidChange(_ notification: Notification) {
        scheduleCommit()
        refreshState()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        refreshState()
    }

    // MARK: Commit

    func scheduleCommit() {
        pending?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.commitNow() }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
    }

    func commitNow() {
        pending?.cancel()
        pending = nil
        guard let storage = textView?.textStorage else { return }
        let copy = NSAttributedString(attributedString: storage)
        snapshot = copy
        onCommit?(AttributedArchive.archive(copy), copy.string)
    }

    func cancelPending() {
        pending?.cancel()
        pending = nil
    }

    func focus(atEnd: Bool = true) {
        guard let tv = textView, let w = tv.window else { return }
        w.makeFirstResponder(tv)
        if atEnd { tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0)) }
    }

    private func refocus() {
        guard let tv = textView, let w = tv.window else { return }
        if w.firstResponder !== tv { w.makeFirstResponder(tv) }
    }

    // MARK: State

    func refreshState() {
        guard let tv = textView, let storage = tv.textStorage else { return }
        let sel = tv.selectedRange()
        let attrs: [NSAttributedString.Key: Any]
        if sel.length > 0, sel.location < storage.length {
            attrs = storage.attributes(at: sel.location, effectiveRange: nil)
        } else {
            attrs = tv.typingAttributes
        }
        var s = FormatState()
        let font = (attrs[.font] as? NSFont) ?? baseFont
        s.bold = FontTools.isBold(font)
        s.italic = FontTools.isItalic(font) || ((attrs[.obliqueness] as? NSNumber)?.doubleValue ?? 0) > 0
        s.underline = ((attrs[.underlineStyle] as? NSNumber)?.intValue ?? 0) != 0
        s.strike = ((attrs[.strikethroughStyle] as? NSNumber)?.intValue ?? 0) != 0
        s.size = font.pointSize
        s.fontName = FontLibrary.displayName(for: font)
        s.color = attrs[.foregroundColor] as? NSColor
        s.highlight = attrs[.backgroundColor] as? NSColor
        if s != state { state = s }
    }

    // MARK: Attribute editing

    private func font(in a: [NSAttributedString.Key: Any]) -> NSFont {
        (a[.font] as? NSFont) ?? baseFont
    }

    private func apply(_ transform: (inout [NSAttributedString.Key: Any]) -> Void) {
        guard let tv = textView, let storage = tv.textStorage else { return }
        let ranges = tv.selectedRanges.map(\.rangeValue).filter { $0.length > 0 }
        if ranges.isEmpty {
            var t = tv.typingAttributes
            transform(&t)
            tv.typingAttributes = t
        } else if tv.shouldChangeText(inRanges: ranges.map { NSValue(range: $0) }, replacementStrings: nil) {
            storage.beginEditing()
            for r in ranges {
                storage.enumerateAttributes(in: r, options: []) { attrs, sub, _ in
                    var a = attrs
                    transform(&a)
                    storage.setAttributes(a, range: sub)
                }
            }
            storage.endEditing()
            tv.didChangeText()
        }
        refreshState()
        refocus()
    }

    func toggleBold() {
        let on = !state.bold
        apply { a in a[.font] = FontTools.with(font(in: a), bold: on, italic: nil) }
    }

    func toggleItalic() {
        let on = !state.italic
        apply { a in
            let nf = FontTools.with(font(in: a), bold: nil, italic: on)
            a[.font] = nf
            if on && !FontTools.isItalic(nf) {
                a[.obliqueness] = 0.18
            } else if !on {
                a[.obliqueness] = nil
            }
        }
    }

    func toggleUnderline() {
        let on = !state.underline
        apply { a in a[.underlineStyle] = on ? NSUnderlineStyle.single.rawValue : nil }
    }

    func toggleStrike() {
        let on = !state.strike
        apply { a in a[.strikethroughStyle] = on ? NSUnderlineStyle.single.rawValue : nil }
    }

    func setColor(_ c: NSColor?) {
        let color = c ?? autoColor ?? .labelColor
        apply { a in a[.foregroundColor] = color }
    }

    func setHighlight(_ c: NSColor?) {
        apply { a in a[.backgroundColor] = c }
    }

    func setFont(_ choice: FontChoice) {
        apply { a in
            let old = font(in: a)
            let nf = choice.font(size: old.pointSize)
            a[.font] = FontTools.with(nf, bold: FontTools.isBold(old) ? true : nil,
                                      italic: FontTools.isItalic(old) ? true : nil)
        }
    }

    func changeSize(by step: CGFloat) {
        apply { a in
            let f = font(in: a)
            let delta = f.pointSize >= 20 ? step * 2 : step
            let ns = min(max(f.pointSize + delta, 9), 72)
            a[.font] = NSFont(descriptor: f.fontDescriptor, size: ns) ?? f
        }
    }

    func clearFormatting() {
        let base = baseAttributes
        apply { a in a = base }
    }

    // MARK: Lists

    func toggleList(_ kind: ListKind) {
        guard let tv = textView, let storage = tv.textStorage else { return }
        let ns = storage.string as NSString
        let sel = tv.selectedRange()
        let para = ns.paragraphRange(for: sel)

        var starts: [Int] = []
        var loc = para.location
        repeat {
            starts.append(loc)
            let r = ns.paragraphRange(for: NSRange(location: loc, length: 0))
            loc = NSMaxRange(r)
        } while loc < NSMaxRange(para)

        let prefixes = ["• ", "☐ ", "☑ "]
        func prefix(at i: Int) -> String? {
            for p in prefixes {
                let l = (p as NSString).length
                if i + l <= ns.length, ns.substring(with: NSRange(location: i, length: l)) == p { return p }
            }
            return nil
        }
        func isEmptyLine(_ i: Int) -> Bool {
            let r = ns.paragraphRange(for: NSRange(location: i, length: 0))
            return ns.substring(with: r).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        if starts.count > 1 { starts = starts.filter { !isEmptyLine($0) || prefix(at: $0) != nil } }
        if starts.isEmpty { return }

        let allHave = starts.allSatisfy { s in
            let p = prefix(at: s)
            return kind == .bullet ? p == "• " : (p == "☐ " || p == "☑ ")
        }

        tv.undoManager?.beginUndoGrouping()
        var cursorShift = 0
        for s in starts.reversed() {
            let existing = prefix(at: s)
            let len = existing.map { ($0 as NSString).length } ?? 0
            let r = NSRange(location: s, length: len)
            let replacement = allHave ? "" : kind.prefix
            var attrs: [NSAttributedString.Key: Any] = s < storage.length ? storage.attributes(at: s, effectiveRange: nil) : tv.typingAttributes
            attrs[.strikethroughStyle] = nil
            attrs[.backgroundColor] = nil
            if tv.shouldChangeText(in: r, replacementString: replacement) {
                storage.replaceCharacters(in: r, with: NSAttributedString(string: replacement, attributes: attrs))
                tv.didChangeText()
                if s <= sel.location { cursorShift += (replacement as NSString).length - len }
            }
        }
        tv.undoManager?.endUndoGrouping()

        let newLoc = max(0, min(sel.location + cursorShift, (tv.string as NSString).length))
        tv.setSelectedRange(NSRange(location: newLoc, length: sel.length))
        refocus()
    }

    func toggleCheck(at i: Int) {
        guard let tv = textView, let storage = tv.textStorage else { return }
        let ns = storage.string as NSString
        guard i < ns.length else { return }
        let para = ns.paragraphRange(for: NSRange(location: i, length: 0))
        let whole = NSRange(location: i, length: NSMaxRange(para) - i)
        guard tv.shouldChangeText(in: whole, replacementString: nil) else { return }
        TextTools.toggleCheck(storage, at: i, autoColor: autoColor ?? .labelColor)
        tv.didChangeText()
    }

    func updateAutoColor(_ c: NSColor) {
        guard let old = autoColor, old.hexString != c.hexString else { autoColor = c; return }
        autoColor = c
        guard let tv = textView, let storage = tv.textStorage else { return }
        tv.insertionPointColor = c
        TextTools.normalizeAutoColors(storage, to: c)
        var t = tv.typingAttributes
        if let tc = t[.foregroundColor] as? NSColor, !tc.isAutoLike {} else { t[.foregroundColor] = c }
        tv.typingAttributes = t
        scheduleCommit()
        refreshState()
    }
}

// MARK: - Registry

@MainActor
final class EditorRegistry: ObservableObject {
    private var controllers: [UUID: RichTextController] = [:]

    func controller(for id: UUID) -> RichTextController {
        if let c = controllers[id] { return c }
        let c = RichTextController(noteID: id)
        controllers[id] = c
        return c
    }

    func remove(_ id: UUID) {
        controllers[id]?.cancelPending()
        controllers[id] = nil
    }

    func flushAll() {
        controllers.values.forEach { $0.commitNow() }
    }
}

// MARK: - Editable text view

final class NoteTextView: NSTextView {
    weak var controller: RichTextController?

    override func mouseDown(with event: NSEvent) {
        if let i = checkboxIndex(at: event) {
            controller?.toggleCheck(at: i)
            return
        }
        super.mouseDown(with: event)
    }

    /// Continue bullet / checklist on Return; an empty item ends the list.
    override func insertNewline(_ sender: Any?) {
        guard let storage = textStorage else { super.insertNewline(sender); return }
        let ns = storage.string as NSString
        let sel = selectedRange()
        let para = ns.paragraphRange(for: NSRange(location: sel.location, length: 0))
        var line = ns.substring(with: para)
        if line.hasSuffix("\n") { line.removeLast() }
        for p in ["• ", "☐ ", "☑ "] where line.hasPrefix(p) {
            if line == p {
                let r = NSRange(location: para.location, length: (p as NSString).length)
                if shouldChangeText(in: r, replacementString: "") {
                    storage.replaceCharacters(in: r, with: "")
                    didChangeText()
                }
                return
            }
            super.insertNewline(sender)
            var attrs = typingAttributes
            attrs[.strikethroughStyle] = nil
            if let c = attrs[.foregroundColor] as? NSColor { attrs[.foregroundColor] = c.withAlphaComponent(1) }
            typingAttributes = attrs
            insertText(p == "• " ? "• " : "☐ ", replacementRange: selectedRange())
            return
        }
        super.insertNewline(sender)
    }

    @objc func msBold(_ sender: Any?) { controller?.toggleBold() }
    @objc func msItalic(_ sender: Any?) { controller?.toggleItalic() }
    @objc func msUnderline(_ sender: Any?) { controller?.toggleUnderline() }
    @objc func msStrike(_ sender: Any?) { controller?.toggleStrike() }
    @objc func msBigger(_ sender: Any?) { controller?.changeSize(by: 1) }
    @objc func msSmaller(_ sender: Any?) { controller?.changeSize(by: -1) }
}

final class NoteScrollView: NSScrollView {
    var storageRef: NSTextStorage?

    override func layout() {
        super.layout()
        // Keep the text view as wide as the card, and tall enough to catch clicks anywhere.
        if let tv = documentView as? NSTextView {
            let size = contentSize
            if abs(tv.frame.width - size.width) > 0.5 {
                tv.setFrameSize(NSSize(width: size.width, height: tv.frame.height))
            }
            if tv.minSize.height != size.height {
                tv.minSize = NSSize(width: 0, height: size.height)
                tv.sizeToFit()
            }
        }
    }
}

// MARK: - Editable SwiftUI wrapper (expanded editor)

struct RichTextEditor: NSViewRepresentable {
    let controller: RichTextController
    let content: Data
    let autoColor: NSColor
    let baseFont: NSFont
    let onCommit: (Data, String) -> Void

    func makeCoordinator() -> RichTextController { controller }

    func makeNSView(context: Context) -> NoteScrollView {
        let scroll = TextTools.makeScrollView()
        let tv = NoteTextView(frame: NSRect(x: 0, y: 0, width: 100, height: 100),
                              textContainer: TextTools.makeTextSystem(width: 100, owner: scroll))
        TextTools.configure(tv)
        tv.allowsUndo = true
        tv.usesFontPanel = false
        tv.usesFindBar = false
        tv.isAutomaticQuoteSubstitutionEnabled = true
        tv.isAutomaticDashSubstitutionEnabled = true
        tv.isContinuousSpellCheckingEnabled = false
        tv.textContainerInset = NSSize(width: 6, height: 4)
        tv.insertionPointColor = autoColor

        controller.autoColor = autoColor
        controller.baseFont = baseFont

        if let storage = tv.textStorage {
            if let existing = controller.snapshot ?? AttributedArchive.unarchive(content) {
                storage.setAttributedString(existing)
            }
            TextTools.normalizeAutoColors(storage, to: autoColor)
            tv.typingAttributes = storage.length > 0
                ? storage.attributes(at: storage.length - 1, effectiveRange: nil)
                : controller.baseAttributes
        }

        tv.delegate = controller
        tv.controller = controller
        controller.textView = tv
        controller.onCommit = onCommit
        scroll.documentView = tv
        controller.refreshState()
        return scroll
    }

    func updateNSView(_ scroll: NoteScrollView, context: Context) {
        controller.onCommit = onCommit
        controller.baseFont = baseFont
        if let tv = scroll.documentView as? NoteTextView, controller.textView !== tv { controller.textView = tv }
        controller.updateAutoColor(autoColor)
    }

    static func dismantleNSView(_ scroll: NoteScrollView, coordinator: RichTextController) {
        if coordinator.textView === scroll.documentView { coordinator.commitNow() }
    }
}

// MARK: - Read-only preview used on the deck cards

final class PreviewTextView: NSTextView {
    var onOpen: (() -> Void)?
    var onToggle: ((Int) -> Void)?

    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if let i = checkboxIndex(at: event) { onToggle?(i); return }
        onOpen?()
    }

    override func resetCursorRects() {
        addCursorRect(visibleRect, cursor: .pointingHand)
    }
}

struct NotePreview: NSViewRepresentable {
    let content: Data
    let autoColor: NSColor
    let onOpen: (NSRect) -> Void
    let onChange: (Data, String) -> Void

    final class Coordinator {
        var lastData: Data?
        var lastColor = ""
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NoteScrollView {
        let scroll = TextTools.makeScrollView()
        let tv = PreviewTextView(frame: NSRect(x: 0, y: 0, width: 100, height: 100),
                                 textContainer: TextTools.makeTextSystem(width: 100, owner: scroll))
        TextTools.configure(tv)
        tv.isEditable = false
        tv.isSelectable = false
        scroll.documentView = tv
        wire(tv, scroll: scroll, coordinator: context.coordinator)
        reload(tv, coordinator: context.coordinator)
        return scroll
    }

    func updateNSView(_ scroll: NoteScrollView, context: Context) {
        guard let tv = scroll.documentView as? PreviewTextView else { return }
        wire(tv, scroll: scroll, coordinator: context.coordinator)
        reload(tv, coordinator: context.coordinator)
    }

    private func wire(_ tv: PreviewTextView, scroll: NoteScrollView, coordinator: Coordinator) {
        let open = onOpen
        let change = onChange
        let color = autoColor
        tv.onOpen = { [weak scroll] in
            guard let scroll, let w = scroll.window else { return }
            open(w.convertToScreen(scroll.convert(scroll.bounds, to: nil)))
        }
        tv.onToggle = { [weak tv] i in
            guard let tv, let storage = tv.textStorage else { return }
            TextTools.toggleCheck(storage, at: i, autoColor: color)
            let data = AttributedArchive.archive(storage)
            coordinator.lastData = data
            change(data, storage.string)
        }
    }

    private func reload(_ tv: PreviewTextView, coordinator: Coordinator) {
        let hex = autoColor.hexString
        guard coordinator.lastData != content || coordinator.lastColor != hex, let storage = tv.textStorage else { return }
        coordinator.lastData = content
        coordinator.lastColor = hex
        storage.setAttributedString(AttributedArchive.unarchive(content) ?? NSAttributedString())
        TextTools.normalizeAutoColors(storage, to: autoColor)
    }
}
