import AppKit
import SwiftUI

enum PaperStyle: String, Codable, CaseIterable, Identifiable {
    case plain, lined, grid, dots
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .plain: return "square"
        case .lined: return "line.3.horizontal"
        case .grid: return "squareshape.split.3x3"
        case .dots: return "circle.grid.3x3"
        }
    }
}

struct Note: Codable, Identifiable, Equatable {
    var id = UUID()
    var content = Data()          // archived NSAttributedString
    var plainText = ""
    var colorID: String
    var paper: PaperStyle = .plain
    var pinned = false
    var created = Date()
    var modified = Date()
}

struct DeletedNote {
    let note: Note
    let index: Int
}

enum AttributedArchive {
    static func archive(_ s: NSAttributedString) -> Data {
        if s.length == 0 { return Data() }
        let copy = NSAttributedString(attributedString: s)
        return (try? NSKeyedArchiver.archivedData(withRootObject: copy, requiringSecureCoding: false)) ?? Data()
    }

    static func unarchive(_ d: Data) -> NSAttributedString? {
        guard !d.isEmpty, let u = try? NSKeyedUnarchiver(forReadingFrom: d) else { return nil }
        u.requiresSecureCoding = false
        defer { u.finishDecoding() }
        return u.decodeObject(forKey: NSKeyedArchiveRootObjectKey) as? NSAttributedString
    }
}

@MainActor
final class NoteStore: ObservableObject {
    @Published private(set) var notes: [Note] = []
    @Published var recentlyDeleted: DeletedNote?

    private let fileURL: URL
    private var saveWork: DispatchWorkItem?
    private var undoClear: DispatchWorkItem?

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MacSticky", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        fileURL = base.appendingPathComponent("notes.json")
        load()
    }

    /// Pinned notes first, then the rest in their stored order.
    var ordered: [Note] { notes.filter(\.pinned) + notes.filter { !$0.pinned } }

    // MARK: Mutations

    @discardableResult
    func create(colorID: String) -> Note {
        let note = Note(colorID: colorID)
        notes.insert(note, at: 0)
        scheduleSave()
        return note
    }

    func update(_ id: UUID, touch: Bool = true, _ change: (inout Note) -> Void) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        var n = notes[i]
        change(&n)
        if touch { n.modified = Date() }
        if n != notes[i] { notes[i] = n; scheduleSave() }
    }

    func updateContent(_ id: UUID, data: Data, plain: String) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        if notes[i].content == data { return }
        notes[i].content = data
        notes[i].plainText = plain
        notes[i].modified = Date()
        scheduleSave()
    }

    func delete(_ id: UUID) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        recentlyDeleted = DeletedNote(note: notes[i], index: i)
        notes.remove(at: i)
        scheduleSave()
        undoClear?.cancel()
        let w = DispatchWorkItem { [weak self] in
            withAnimation(.easeOut(duration: 0.25)) { self?.recentlyDeleted = nil }
        }
        undoClear = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: w)
    }

    func undoDelete() {
        guard let d = recentlyDeleted else { return }
        notes.insert(d.note, at: min(d.index, notes.count))
        recentlyDeleted = nil
        scheduleSave()
    }

    func duplicate(_ id: UUID) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        var copy = notes[i]
        copy.id = UUID()
        copy.pinned = false
        copy.created = Date()
        copy.modified = Date()
        notes.insert(copy, at: i + 1)
        scheduleSave()
    }

    func togglePin(_ id: UUID) {
        update(id, touch: false) { $0.pinned.toggle() }
    }

    func moveToFront(_ id: UUID) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        let n = notes.remove(at: i)
        notes.insert(n, at: 0)
        scheduleSave()
    }

    // MARK: Persistence

    func scheduleSave() {
        saveWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: w)
    }

    func saveNow() {
        saveWork?.cancel()
        saveWork = nil
        do {
            let enc = JSONEncoder()
            enc.dateEncodingStrategy = .iso8601
            let data = try enc.encode(notes)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            NSLog("MacSticky: save failed \(error)")
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else {
            notes = WelcomeNotes.make()
            saveNow()
            return
        }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        notes = (try? dec.decode([Note].self, from: data)) ?? []
    }
}

// MARK: - First launch content

@MainActor
enum WelcomeNotes {
    static func make() -> [Note] {
        let rounded = FontLibrary.choice("rounded")
        func title(_ s: String, _ color: NSColor) -> NSAttributedString {
            var a = AppSettings.baseAttributes(font: FontTools.with(rounded.font(size: 19), bold: true, italic: nil), color: color)
            a[.font] = FontTools.with(rounded.font(size: 19), bold: true, italic: nil)
            return NSAttributedString(string: s + "\n", attributes: a)
        }
        func body(_ s: String, _ color: NSColor, size: CGFloat = 14) -> NSMutableAttributedString {
            NSMutableAttributedString(string: s, attributes: AppSettings.baseAttributes(font: rounded.font(size: size), color: color))
        }
        func note(_ colorID: String, paper: PaperStyle, pinned: Bool = false, build: (NSColor) -> NSAttributedString) -> Note {
            let color = Palette.option(colorID).textColor
            let s = build(color)
            return Note(content: AttributedArchive.archive(s), plainText: s.string, colorID: colorID, paper: paper, pinned: pinned)
        }

        let hello = note("lemonade", paper: .plain, pinned: true) { c in
            let s = NSMutableAttributedString(attributedString: title("Hi there! ✨", c))
            let b = body("Your notes now live on the edge of your screen.\n\n• Hover the little tabs to slide them out\n• Click a note to write, select text to style it\n• Move away and the deck tucks itself in", c)
            let hl = (b.string as NSString).range(of: "edge of your screen")
            b.addAttribute(.backgroundColor, value: NSColor(hex: Palette.highlights[0], alpha: Palette.highlightAlpha), range: hl)
            s.append(b)
            return s
        }

        let todo = note("lavender", paper: .lined) { c in
            let s = NSMutableAttributedString(attributedString: title("Things to try", c))
            let b = body("☐ Recolor me with the palette\n☐ Highlight a word or two\n☐ Pick a fancy font\n☐ Move the deck to another edge\n☑ Install MacSticky", c)
            let done = (b.string as NSString).range(of: "Install MacSticky")
            b.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: done)
            b.addAttribute(.foregroundColor, value: c.withAlphaComponent(0.55), range: done)
            s.append(b)
            return s
        }

        let keys = note("aurora", paper: .dots) { c in
            let s = NSMutableAttributedString(attributedString: title("Shortcuts", c))
            s.append(body("⌃⌥N   new note\n⌃⌥S   show / hide notes\n⌘B ⌘I ⌘U   bold · italic · underline\nesc   tuck the deck away\n\nTick a ☐ by clicking it.", c))
            return s
        }
        return [hello, todo, keys]
    }
}
