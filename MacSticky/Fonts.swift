import AppKit

struct FontChoice: Identifiable {
    let id: String
    let name: String
    let builder: (CGFloat) -> NSFont?

    func font(size: CGFloat) -> NSFont { builder(size) ?? .systemFont(ofSize: size) }
}

enum FontLibrary {
    private static func system(_ design: NSFontDescriptor.SystemDesign) -> (CGFloat) -> NSFont? {
        return { size in
            let base = NSFont.systemFont(ofSize: size)
            guard let d = base.fontDescriptor.withDesign(design) else { return base }
            return NSFont(descriptor: d, size: size)
        }
    }

    private static func named(_ name: String) -> (CGFloat) -> NSFont? {
        return { NSFont(name: name, size: $0) }
    }

    static let all: [FontChoice] = {
        let list: [FontChoice] = [
            FontChoice(id: "system", name: "SF Pro", builder: { NSFont.systemFont(ofSize: $0) }),
            FontChoice(id: "rounded", name: "SF Rounded", builder: system(.rounded)),
            FontChoice(id: "serif", name: "New York", builder: system(.serif)),
            FontChoice(id: "mono", name: "SF Mono", builder: system(.monospaced)),
            FontChoice(id: "avenir", name: "Avenir Next", builder: named("AvenirNext-Regular")),
            FontChoice(id: "helvetica", name: "Helvetica Neue", builder: named("HelveticaNeue")),
            FontChoice(id: "futura", name: "Futura", builder: named("Futura-Medium")),
            FontChoice(id: "gill", name: "Gill Sans", builder: named("GillSans")),
            FontChoice(id: "optima", name: "Optima", builder: named("Optima-Regular")),
            FontChoice(id: "georgia", name: "Georgia", builder: named("Georgia")),
            FontChoice(id: "baskerville", name: "Baskerville", builder: named("Baskerville")),
            FontChoice(id: "didot", name: "Didot", builder: named("Didot")),
            FontChoice(id: "typewriter", name: "American Typewriter", builder: named("AmericanTypewriter")),
            FontChoice(id: "courier", name: "Courier New", builder: named("CourierNewPSMT")),
            FontChoice(id: "noteworthy", name: "Noteworthy", builder: named("Noteworthy-Light")),
            FontChoice(id: "marker", name: "Marker Felt", builder: named("MarkerFelt-Thin")),
            FontChoice(id: "chalkboard", name: "Chalkboard SE", builder: named("ChalkboardSE-Regular")),
            FontChoice(id: "bradley", name: "Bradley Hand", builder: named("BradleyHandITCTT-Bold")),
            FontChoice(id: "snell", name: "Snell Roundhand", builder: named("SnellRoundhand")),
            FontChoice(id: "comic", name: "Comic Sans MS", builder: named("ComicSansMS")),
        ]
        return list.filter { $0.builder(14) != nil }
    }()

    static func choice(_ id: String) -> FontChoice {
        all.first { $0.id == id } ?? all[0]
    }

    private static let familyNames: [String: String] = {
        var map: [String: String] = [:]
        for c in all {
            if let fam = c.font(size: 14).familyName, map[fam] == nil { map[fam] = c.name }
        }
        return map
    }()

    static func displayName(for font: NSFont) -> String {
        guard let fam = font.familyName else { return "Font" }
        return familyNames[fam] ?? (fam.hasPrefix(".") ? "SF Pro" : fam)
    }
}

enum FontTools {
    /// Change bold / italic while keeping the family when possible.
    static func with(_ font: NSFont, bold: Bool?, italic: Bool?) -> NSFont {
        let isSystem = font.fontName.hasPrefix(".") || (font.familyName ?? "").hasPrefix(".")
        if isSystem {
            var t = font.fontDescriptor.symbolicTraits
            if let b = bold { if b { t.insert(.bold) } else { t.remove(.bold) } }
            if let i = italic { if i { t.insert(.italic) } else { t.remove(.italic) } }
            return NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(t), size: font.pointSize) ?? font
        }
        let fm = NSFontManager.shared
        var f = font
        if let b = bold { f = b ? fm.convert(f, toHaveTrait: .boldFontMask) : fm.convert(f, toNotHaveTrait: .boldFontMask) }
        if let i = italic { f = i ? fm.convert(f, toHaveTrait: .italicFontMask) : fm.convert(f, toNotHaveTrait: .italicFontMask) }
        return f
    }

    static func isBold(_ font: NSFont) -> Bool {
        font.fontDescriptor.symbolicTraits.contains(.bold)
    }

    static func isItalic(_ font: NSFont) -> Bool {
        font.fontDescriptor.symbolicTraits.contains(.italic)
    }
}
