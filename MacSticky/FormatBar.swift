import SwiftUI
import AppKit

struct EditorToolbar: View {
    @ObservedObject var controller: RichTextController
    let option: NoteColorOption

    @State private var showFonts = false
    @State private var showTextColor = false
    @State private var showHighlight = false

    private var tint: Color { Color(nsColor: option.textColor) }

    var body: some View {
        let s = controller.state
        HStack(spacing: 2) {
            FormatButton(tint: tint, action: { showFonts.toggle() }) {
                HStack(spacing: 4) {
                    Text(s.fontName)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .frame(maxWidth: 92, alignment: .leading)
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                }
                .padding(.horizontal, 6)
            }
            .help("Font")
            .popover(isPresented: $showFonts, arrowEdge: .bottom) {
                FontPopover { controller.setFont($0) }
            }
            .trackingPopover($showFonts)

            divider

            FormatButton(tint: tint, action: { controller.changeSize(by: -1) }) {
                Image(systemName: "minus").font(.system(size: 10, weight: .bold))
            }
            .help("Smaller  ⌘−")
            Text("\(Int(s.size.rounded()))")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint.opacity(0.85))
                .frame(width: 22)
            FormatButton(tint: tint, action: { controller.changeSize(by: 1) }) {
                Image(systemName: "plus").font(.system(size: 10, weight: .bold))
            }
            .help("Bigger  ⌘+")

            divider

            FormatButton(active: s.bold, tint: tint, action: controller.toggleBold) {
                Image(systemName: "bold").font(.system(size: 12, weight: .bold))
            }.help("Bold  ⌘B")
            FormatButton(active: s.italic, tint: tint, action: controller.toggleItalic) {
                Image(systemName: "italic").font(.system(size: 12, weight: .semibold))
            }.help("Italic  ⌘I")
            FormatButton(active: s.underline, tint: tint, action: controller.toggleUnderline) {
                Image(systemName: "underline").font(.system(size: 12, weight: .semibold))
            }.help("Underline  ⌘U")
            FormatButton(active: s.strike, tint: tint, action: controller.toggleStrike) {
                Image(systemName: "strikethrough").font(.system(size: 12, weight: .semibold))
            }.help("Strikethrough  ⇧⌘X")

            divider

            FormatButton(tint: tint, action: { showTextColor.toggle() }) {
                VStack(spacing: 1) {
                    Text("A").font(.system(size: 13, weight: .heavy, design: .rounded))
                    Capsule()
                        .fill(Color(nsColor: s.color ?? option.textColor))
                        .overlay(Capsule().strokeBorder(Color.black.opacity(0.15), lineWidth: 0.5))
                        .frame(width: 14, height: 3)
                }
            }
            .help("Text colour")
            .popover(isPresented: $showTextColor, arrowEdge: .bottom) {
                TextColorPopover(current: s.color) { controller.setColor($0) }
            }
            .trackingPopover($showTextColor)

            FormatButton(tint: tint, action: { showHighlight.toggle() }) {
                VStack(spacing: 1) {
                    Image(systemName: "highlighter").font(.system(size: 12, weight: .semibold))
                    Capsule()
                        .fill(s.highlight.map { Color(nsColor: $0) } ?? Color.clear)
                        .overlay(Capsule().strokeBorder(Color.black.opacity(0.15), lineWidth: 0.5))
                        .frame(width: 14, height: 3)
                }
            }
            .help("Highlight")
            .popover(isPresented: $showHighlight, arrowEdge: .bottom) {
                HighlightPopover { controller.setHighlight($0) }
            }
            .trackingPopover($showHighlight)

            divider

            FormatButton(tint: tint, action: { controller.toggleList(.bullet) }) {
                Image(systemName: "list.bullet").font(.system(size: 12, weight: .semibold))
            }.help("Bulleted list")
            FormatButton(tint: tint, action: { controller.toggleList(.check) }) {
                Image(systemName: "checklist").font(.system(size: 12, weight: .semibold))
            }.help("Checklist")

            Spacer(minLength: 0)

            FormatButton(tint: tint, action: controller.clearFormatting) {
                Image(systemName: "eraser").font(.system(size: 12, weight: .semibold))
            }.help("Clear formatting")
        }
        .frame(height: 30)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(option.isDark ? Color.white.opacity(0.1) : Color.black.opacity(0.055))
        )
    }

    private var divider: some View {
        Rectangle().fill(tint.opacity(0.18)).frame(width: 1, height: 16).padding(.horizontal, 4)
    }
}

// MARK: - Popovers

struct FontPopover: View {
    let onPick: (FontChoice) -> Void
    @State private var hovered: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Font").font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(.secondary)
                .padding(.horizontal, 8)
            ScrollView(showsIndicators: true) {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(FontLibrary.all) { choice in
                        Button { onPick(choice) } label: {
                            HStack {
                                Text(choice.name)
                                    .font(Font(choice.font(size: 15) as CTFont))
                                Spacer()
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 6)
                                .fill(hovered == choice.id ? Color.accentColor.opacity(0.15) : .clear))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { h in hovered = h ? choice.id : (hovered == choice.id ? nil : hovered) }
                    }
                }
            }
        }
        .padding(8)
        .frame(width: 230, height: 300)
    }
}

struct TextColorPopover: View {
    let current: NSColor?
    let onPick: (NSColor?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Text colour").font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(28), spacing: 4), count: 7), spacing: 4) {
                ForEach(Palette.textColors, id: \.self) { hex in
                    Swatch(colors: [Color(hex: hex)], selected: current?.hexString == hex) {
                        onPick(NSColor(hex: hex))
                    }
                }
            }
            HStack {
                Button("Automatic") { onPick(nil) }
                Spacer()
                Button("Custom…") {
                    ColorPanelBridge.shared.show(initial: current) { onPick($0) }
                }
            }
            .controlSize(.small)
        }
        .padding(12)
        .frame(width: 236)
    }
}

struct HighlightPopover: View {
    let onPick: (NSColor?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Highlighter").font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(.secondary)
            HStack(spacing: 4) {
                Button { onPick(nil) } label: {
                    ZStack {
                        Circle().strokeBorder(Color.primary.opacity(0.25), lineWidth: 1)
                        Rectangle().fill(Color.red.opacity(0.7)).frame(width: 1.5, height: 20).rotationEffect(.degrees(45))
                    }
                    .frame(width: 22, height: 22)
                    .padding(3)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("No highlight")
                ForEach(Palette.highlights, id: \.self) { hex in
                    Swatch(colors: [Color(hex: hex)]) {
                        onPick(NSColor(hex: hex, alpha: Palette.highlightAlpha))
                    }
                }
            }
            Button("Custom…") {
                ColorPanelBridge.shared.show(initial: nil) { onPick($0.withAlphaComponent(Palette.highlightAlpha)) }
            }
            .controlSize(.small)
        }
        .padding(12)
    }
}

struct NoteStylePopover: View {
    let noteID: UUID
    @EnvironmentObject var store: NoteStore

    private var note: Note? { store.notes.first { $0.id == noteID } }

    var body: some View {
        let current = note?.colorID
        VStack(alignment: .leading, spacing: 10) {
            section("Colour")
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(28), spacing: 4), count: 7), spacing: 4) {
                ForEach(Palette.solids) { opt in
                    Swatch(colors: opt.colors, selected: current == opt.id, help: opt.name) { set(opt.id) }
                }
            }
            section("Gradients")
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(28), spacing: 4), count: 7), spacing: 4) {
                ForEach(Palette.gradients) { opt in
                    Swatch(colors: opt.colors, selected: current == opt.id, help: opt.name) { set(opt.id) }
                }
            }
            HStack {
                Button("Custom colour…") {
                    let initial = current.map { Palette.option($0).nsColors.first } ?? nil
                    ColorPanelBridge.shared.show(initial: initial) { c in set("custom:" + c.hexString) }
                }
                .controlSize(.small)
                Spacer()
            }
            Divider()
            section("Paper")
            HStack(spacing: 6) {
                ForEach(PaperStyle.allCases) { p in
                    let selected = note?.paper == p
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { store.update(noteID, touch: false) { $0.paper = p } }
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: p.symbol).font(.system(size: 13, weight: .medium))
                            Text(p.title).font(.system(size: 9, weight: .semibold, design: .rounded))
                        }
                        .frame(width: 50, height: 40)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(selected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05)))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 1.5))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(12)
        .frame(width: 236)
    }

    private func set(_ id: String) {
        withAnimation(.easeInOut(duration: 0.25)) { store.update(noteID, touch: false) { $0.colorID = id } }
    }

    private func section(_ title: String) -> some View {
        Text(title).font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(.secondary)
    }
}
