import AppKit
import SwiftUI

// MARK: - Hex helpers

extension NSColor {
    convenience init(hex: String, alpha: CGFloat = 1) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        let r = CGFloat((v >> 16) & 0xFF) / 255
        let g = CGFloat((v >> 8) & 0xFF) / 255
        let b = CGFloat(v & 0xFF) / 255
        self.init(srgbRed: r, green: g, blue: b, alpha: alpha)
    }

    var hexString: String {
        guard let c = usingColorSpace(.sRGB) else { return "000000" }
        return String(format: "%02X%02X%02X",
                      Int((c.redComponent * 255).rounded()),
                      Int((c.greenComponent * 255).rounded()),
                      Int((c.blueComponent * 255).rounded()))
    }

    /// Perceived brightness 0...1
    var luminance: CGFloat {
        guard let c = usingColorSpace(.sRGB) else { return 0.5 }
        return 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent
    }

    var saturationValue: CGFloat {
        guard let c = usingColorSpace(.sRGB) else { return 0 }
        let mx = max(c.redComponent, c.greenComponent, c.blueComponent)
        let mn = min(c.redComponent, c.greenComponent, c.blueComponent)
        return mx == 0 ? 0 : (mx - mn) / mx
    }

    /// Near-black / near-white neutral colours count as "automatic" text colours.
    var isAutoLike: Bool {
        guard usingColorSpace(.sRGB) != nil else { return true }
        return saturationValue < 0.12 && (luminance < 0.22 || luminance > 0.9)
    }
}

extension Color {
    init(hex: String, opacity: Double = 1) {
        self.init(nsColor: NSColor(hex: hex, alpha: opacity))
    }
}

// MARK: - Note colours

struct NoteColorOption: Identifiable, Hashable {
    let id: String
    let name: String
    let hexes: [String]

    var isGradient: Bool { hexes.count > 1 }
    var nsColors: [NSColor] { hexes.map { NSColor(hex: $0) } }

    /// Colours used to paint the note. Solid colours get a whisper of depth.
    var colors: [Color] {
        if hexes.count == 1 {
            let base = NSColor(hex: hexes[0])
            let deeper = base.blended(withFraction: isDark ? 0.18 : 0.07, of: isDark ? .white : .black) ?? base
            return [Color(nsColor: base), Color(nsColor: deeper)]
        }
        return hexes.map { Color(hex: $0) }
    }

    var isDark: Bool {
        let l = nsColors.map(\.luminance).reduce(0, +) / CGFloat(max(nsColors.count, 1))
        return l < 0.5
    }

    var textColor: NSColor { isDark ? NSColor(hex: "F5F5F7") : NSColor(hex: "1F1F24") }
}

enum Palette {
    static let solids: [NoteColorOption] = [
        .init(id: "lemon", name: "Lemon", hexes: ["FFF4A8"]),
        .init(id: "butter", name: "Butter", hexes: ["FFE38A"]),
        .init(id: "peach", name: "Peach", hexes: ["FFD6B8"]),
        .init(id: "coral", name: "Coral", hexes: ["FFB4A2"]),
        .init(id: "blush", name: "Blush", hexes: ["FFCCE1"]),
        .init(id: "lilac", name: "Lilac", hexes: ["EBCFFF"]),
        .init(id: "lavender", name: "Lavender", hexes: ["D6D3FF"]),
        .init(id: "sky", name: "Sky", hexes: ["C4E3FF"]),
        .init(id: "aqua", name: "Aqua", hexes: ["BDF2EC"]),
        .init(id: "mint", name: "Mint", hexes: ["CDF5D7"]),
        .init(id: "matcha", name: "Matcha", hexes: ["E0EEB8"]),
        .init(id: "sand", name: "Sand", hexes: ["F2E6D4"]),
        .init(id: "cloud", name: "Cloud", hexes: ["F7F7F9"]),
        .init(id: "midnight", name: "Midnight", hexes: ["2A2D43"]),
        .init(id: "plum", name: "Plum", hexes: ["4B2E5C"]),
        .init(id: "forest", name: "Forest", hexes: ["25463B"]),
        .init(id: "ink", name: "Ink", hexes: ["1F2A44"]),
        .init(id: "cocoa", name: "Cocoa", hexes: ["4A3832"]),
    ]

    static let gradients: [NoteColorOption] = [
        .init(id: "sunset", name: "Sunset", hexes: ["FFE1A8", "FFB3C7"]),
        .init(id: "cotton", name: "Cotton Candy", hexes: ["FFD1EA", "D4C6FF"]),
        .init(id: "aurora", name: "Aurora", hexes: ["C8F7DC", "B9DCFF"]),
        .init(id: "lemonade", name: "Lemonade", hexes: ["FFF6B0", "FFD0B0"]),
        .init(id: "ocean", name: "Ocean", hexes: ["A8E6FF", "C7B8FF"]),
        .init(id: "rose", name: "Rosé", hexes: ["FFE8E3", "FFC2D1"]),
        .init(id: "dusk", name: "Dusk", hexes: ["3B2F63", "7B4B94"]),
        .init(id: "nightfall", name: "Nightfall", hexes: ["1E2A4A", "3D5A80"]),
    ]

    static let all: [NoteColorOption] = solids + gradients

    static let randomPool = ["lemon", "peach", "blush", "lilac", "lavender", "sky", "aqua", "mint",
                             "matcha", "sunset", "cotton", "aurora", "lemonade", "ocean", "rose"]

    static func option(_ id: String) -> NoteColorOption {
        if id.hasPrefix("custom:") {
            return NoteColorOption(id: id, name: "Custom", hexes: [String(id.dropFirst(7))])
        }
        return all.first { $0.id == id } ?? solids[0]
    }

    static func randomID(avoiding: String?) -> String {
        let pool = randomPool.filter { $0 != avoiding }
        return pool.randomElement() ?? "lemon"
    }

    static let textColors: [String] = [
        "1F1F24", "6E6E73", "E5484D", "F76B15", "C98A00", "30A46C", "12A594",
        "0A84FF", "5E5CE6", "8E4EC6", "E93D82", "8D6346", "FFFFFF",
    ]

    static let highlights: [String] = ["FFE45C", "A6F0AE", "9CD3FF", "FFB3D9", "D3B8FF", "FFC48C"]
    static let highlightAlpha: CGFloat = 0.65

    static let brand: [Color] = [Color(hex: "FF8BA7"), Color(hex: "B388FF")]
    static var brandGradient: LinearGradient {
        LinearGradient(colors: brand, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}
