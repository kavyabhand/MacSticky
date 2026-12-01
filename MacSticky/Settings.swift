import SwiftUI
import ServiceManagement

enum DockEdge: String, CaseIterable, Identifiable {
    case top, bottom, left, right
    var id: String { rawValue }

    var title: String {
        switch self {
        case .top: return "Top"
        case .bottom: return "Bottom"
        case .left: return "Left"
        case .right: return "Right"
        }
    }

    /// Whether the deck runs vertically (docked to left / right).
    var isVertical: Bool { self == .left || self == .right }

    var alignment: Alignment {
        switch self {
        case .top: return .top
        case .bottom: return .bottom
        case .left: return .leading
        case .right: return .trailing
        }
    }

    func hiddenOffset(_ d: CGFloat) -> CGSize {
        switch self {
        case .top: return CGSize(width: 0, height: -d)
        case .bottom: return CGSize(width: 0, height: d)
        case .left: return CGSize(width: -d, height: 0)
        case .right: return CGSize(width: d, height: 0)
        }
    }

    /// Only the corners facing into the screen are rounded.
    func cornerRadii(_ r: CGFloat) -> RectangleCornerRadii {
        switch self {
        case .top: return RectangleCornerRadii(topLeading: 0, bottomLeading: r, bottomTrailing: r, topTrailing: 0)
        case .bottom: return RectangleCornerRadii(topLeading: r, bottomLeading: 0, bottomTrailing: 0, topTrailing: r)
        case .left: return RectangleCornerRadii(topLeading: 0, bottomLeading: 0, bottomTrailing: r, topTrailing: r)
        case .right: return RectangleCornerRadii(topLeading: r, bottomLeading: r, bottomTrailing: 0, topTrailing: 0)
        }
    }

    func shape(radius: CGFloat) -> UnevenRoundedRectangle {
        UnevenRoundedRectangle(cornerRadii: cornerRadii(radius), style: .continuous)
    }

    /// Padding around the tray: nothing on the screen-edge side, room for a shadow elsewhere.
    func trayInsets(inner: CGFloat, along: CGFloat) -> EdgeInsets {
        switch self {
        case .top: return EdgeInsets(top: 0, leading: along, bottom: inner, trailing: along)
        case .bottom: return EdgeInsets(top: inner, leading: along, bottom: 0, trailing: along)
        case .left: return EdgeInsets(top: along, leading: 0, bottom: along, trailing: inner)
        case .right: return EdgeInsets(top: along, leading: inner, bottom: along, trailing: 0)
        }
    }

    func positionLabel(_ p: EdgePosition) -> String {
        switch (isVertical, p) {
        case (true, .start): return "Top"
        case (true, .center): return "Middle"
        case (true, .end): return "Bottom"
        case (false, .start): return "Left"
        case (false, .center): return "Center"
        case (false, .end): return "Right"
        }
    }
}

enum EdgePosition: String, CaseIterable, Identifiable {
    case start, center, end
    var id: String { rawValue }
}

enum CardSize: String, CaseIterable, Identifiable {
    case small, medium, large
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var size: CGSize {
        switch self {
        case .small: return CGSize(width: 210, height: 210)
        case .medium: return CGSize(width: 250, height: 250)
        case .large: return CGSize(width: 300, height: 300)
        }
    }
}

@MainActor
final class AppSettings: ObservableObject {
    private let d = UserDefaults.standard

    @Published var edge: DockEdge { didSet { d.set(edge.rawValue, forKey: "edge") } }
    @Published var position: EdgePosition { didSet { d.set(position.rawValue, forKey: "position") } }
    @Published var cardSize: CardSize { didSet { d.set(cardSize.rawValue, forKey: "cardSize") } }
    @Published var openDelay: Double { didSet { d.set(openDelay, forKey: "openDelay") } }
    @Published var hideDelay: Double { didSet { d.set(hideDelay, forKey: "hideDelay") } }
    @Published var defaultColorID: String { didSet { d.set(defaultColorID, forKey: "defaultColorID") } }
    @Published var defaultFontID: String { didSet { d.set(defaultFontID, forKey: "defaultFontID") } }
    @Published var defaultFontSize: Double { didSet { d.set(defaultFontSize, forKey: "defaultFontSize") } }

    init() {
        edge = DockEdge(rawValue: d.string(forKey: "edge") ?? "") ?? .right
        position = EdgePosition(rawValue: d.string(forKey: "position") ?? "") ?? .center
        cardSize = CardSize(rawValue: d.string(forKey: "cardSize") ?? "") ?? .medium
        openDelay = d.object(forKey: "openDelay") as? Double ?? 0.12
        hideDelay = d.object(forKey: "hideDelay") as? Double ?? 0.6
        defaultColorID = d.string(forKey: "defaultColorID") ?? "random"
        defaultFontID = d.string(forKey: "defaultFontID") ?? "rounded"
        defaultFontSize = d.object(forKey: "defaultFontSize") as? Double ?? 15
    }

    var defaultFont: NSFont {
        FontLibrary.choice(defaultFontID).font(size: CGFloat(defaultFontSize))
    }

    nonisolated static func baseAttributes(font: NSFont, color: NSColor) -> [NSAttributedString.Key: Any] {
        let ps = NSMutableParagraphStyle()
        ps.lineSpacing = 2
        ps.paragraphSpacing = 3
        return [.font: font, .foregroundColor: color, .paragraphStyle: ps]
    }
}

enum LaunchAtLogin {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    @discardableResult
    static func set(_ on: Bool) -> Bool {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            return true
        } catch {
            NSLog("MacSticky: launch at login change failed: \(error)")
            return false
        }
    }
}
