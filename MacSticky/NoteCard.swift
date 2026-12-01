import SwiftUI
import AppKit

struct NoteCard: View {
    let note: Note
    let index: Int

    @EnvironmentObject var store: NoteStore
    @EnvironmentObject var model: DeckModel
    @EnvironmentObject var settings: AppSettings

    @State private var hovering = false
    @State private var showStyle = false

    private var option: NoteColorOption { Palette.option(note.colorID) }
    private var tint: Color { Color(nsColor: option.textColor) }
    private var editing: Bool { model.editingNoteID == note.id }

    /// Padding around the text preview; used to work out the card's on-screen rect.
    static let headerHeight: CGFloat = 32
    static let sideInset: CGFloat = 8
    static let bottomInset: CGFloat = 10

    var body: some View {
        let size = settings.cardSize.size
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

        ZStack {
            // Ghost slot while this note is out being edited
            shape
                .strokeBorder(Color.primary.opacity(0.22), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                .background(shape.fill(Color.primary.opacity(0.04)))
                .overlay(
                    Label("Editing", systemImage: "pencil.line")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                )
                .opacity(editing ? 1 : 0)

            card(size: size, shape: shape)
                .opacity(editing ? 0 : 1)
        }
        .frame(width: size.width, height: size.height)
        .rotationEffect(.degrees(model.revealed ? 0 : (index.isMultiple(of: 2) ? 4 : -4)))
        .offset(model.revealed ? .zero : settings.edge.hiddenOffset(90))
        .opacity(model.revealed ? 1 : 0)
        .animation(model.revealed
                   ? .spring(response: 0.5, dampingFraction: 0.74).delay(min(Double(index), 8) * 0.035)
                   : .easeIn(duration: 0.15),
                   value: model.revealed)
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: hovering)
        .animation(.easeInOut(duration: 0.25), value: note.colorID)
        .onHover { hovering = $0 }
        .contextMenu { menuItems }
    }

    private func card(size: CGSize, shape: RoundedRectangle) -> some View {
        let id = note.id
        return VStack(spacing: 0) {
            header
            NotePreview(
                content: note.content,
                autoColor: option.textColor,
                onOpen: { r in
                    let cardRect = NSRect(x: r.minX - Self.sideInset, y: r.minY - Self.bottomInset,
                                          width: r.width + 2 * Self.sideInset,
                                          height: r.height + Self.bottomInset + Self.headerHeight)
                    model.onOpenNote(id, cardRect)
                },
                onChange: { data, plain in store.updateContent(id, data: data, plain: plain) }
            )
            .overlay(alignment: .topLeading) {
                if note.plainText.isEmpty {
                    Text("Click to write…")
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundStyle(tint.opacity(0.4))
                        .padding(.horizontal, 8)
                        .padding(.top, 2)
                        .allowsHitTesting(false)
                }
            }
            .padding(.horizontal, Self.sideInset)
            .padding(.bottom, Self.bottomInset)
        }
        .frame(width: size.width, height: size.height)
        .background(NoteBackground(option: option, paper: note.paper))
        .overlay { if model.confirmingDelete == note.id { DeleteConfirm(noteID: note.id) } }
        .clipShape(shape)
        .overlay(shape.strokeBorder(option.isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.07), lineWidth: 0.75))
        .overlay(alignment: .top) { Tape().offset(y: -7) }
        .shadow(color: .black.opacity(hovering ? 0.24 : 0.13), radius: hovering ? 11 : 5, y: hovering ? 6 : 2)
        .scaleEffect(hovering ? 1.02 : 1)
    }

    private var header: some View {
        HStack(spacing: 2) {
            if note.pinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 9, weight: .bold))
                    .rotationEffect(.degrees(35))
                    .foregroundStyle(tint.opacity(0.7))
                    .padding(.trailing, 3)
            }
            Text(Self.dateLabel(note.modified))
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(tint.opacity(0.5))
            Spacer(minLength: 4)

            Group {
                CardIconButton(symbol: "paintpalette", tint: tint.opacity(0.8)) { showStyle.toggle() }
                    .help("Note colour & paper")
                    .popover(isPresented: $showStyle, arrowEdge: .bottom) {
                        NoteStylePopover(noteID: note.id).environmentObject(store)
                    }
                    .trackingPopover($showStyle)
                CardIconButton(symbol: note.pinned ? "pin.slash" : "pin", tint: tint.opacity(0.8)) {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { store.togglePin(note.id) }
                }
                .help(note.pinned ? "Unpin" : "Pin to the front")
                Menu { menuItems } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 11, weight: .bold))
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .foregroundStyle(tint.opacity(0.8))
            }
            .opacity(hovering || showStyle ? 1 : 0)
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .frame(height: Self.headerHeight)
    }

    @ViewBuilder private var menuItems: some View {
        NoteMenuItems(note: note)
    }

    static func dateLabel(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return d.formatted(date: .omitted, time: .shortened) }
        if cal.isDateInYesterday(d) { return "Yesterday" }
        return d.formatted(.dateTime.month(.abbreviated).day())
    }
}

struct NoteMenuItems: View {
    let note: Note
    @EnvironmentObject var store: NoteStore
    @EnvironmentObject var model: DeckModel

    var body: some View {
        Button { withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { store.duplicate(note.id) } } label: {
            Label("Duplicate", systemImage: "plus.square.on.square")
        }
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(note.plainText, forType: .string)
        } label: {
            Label("Copy Text", systemImage: "doc.on.doc")
        }
        Button { withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { store.togglePin(note.id) } } label: {
            Label(note.pinned ? "Unpin" : "Pin to Front", systemImage: "pin")
        }
        Button { withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { store.moveToFront(note.id) } } label: {
            Label("Move to Front", systemImage: "arrow.up.to.line")
        }
        Divider()
        Button(role: .destructive) {
            withAnimation(.easeOut(duration: 0.2)) { model.confirmingDelete = note.id }
        } label: {
            Label("Delete…", systemImage: "trash")
        }
    }
}

struct DeleteConfirm: View {
    let noteID: UUID
    var onDeleted: () -> Void = {}
    @EnvironmentObject var store: NoteStore
    @EnvironmentObject var model: DeckModel

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            VStack(spacing: 12) {
                Image(systemName: "trash.circle.fill")
                    .font(.system(size: 30))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, Color(hex: "E5484D"))
                Text("Delete this note?")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                HStack(spacing: 8) {
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) { model.confirmingDelete = nil }
                    } label: {
                        Text("Keep").frame(width: 64, height: 26)
                            .background(Capsule().fill(Color.primary.opacity(0.1)))
                    }
                    Button {
                        model.confirmingDelete = nil
                        onDeleted()
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { store.delete(noteID) }
                    } label: {
                        Text("Delete").frame(width: 64, height: 26)
                            .background(Capsule().fill(Color(hex: "E5484D")))
                            .foregroundStyle(.white)
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
            }
        }
        .transition(.opacity)
    }
}

// MARK: - Decoration

struct NoteBackground: View {
    let option: NoteColorOption
    let paper: PaperStyle

    var body: some View {
        ZStack {
            LinearGradient(colors: option.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            LinearGradient(colors: [Color.white.opacity(option.isDark ? 0.07 : 0.35), .clear],
                           startPoint: .top, endPoint: .center)
            PaperPattern(style: paper, color: option.isDark ? .white : .black)
        }
    }
}

struct PaperPattern: View {
    let style: PaperStyle
    let color: Color

    var body: some View {
        Canvas { ctx, size in
            switch style {
            case .plain:
                break
            case .lined:
                var p = Path()
                var y: CGFloat = 52
                while y < size.height {
                    p.move(to: CGPoint(x: 12, y: y))
                    p.addLine(to: CGPoint(x: size.width - 12, y: y))
                    y += 21
                }
                ctx.stroke(p, with: .color(color.opacity(0.09)), lineWidth: 1)
                var margin = Path()
                margin.move(to: CGPoint(x: 26, y: 34))
                margin.addLine(to: CGPoint(x: 26, y: size.height))
                ctx.stroke(margin, with: .color(Color(hex: "FF6B81").opacity(0.18)), lineWidth: 1)
            case .grid:
                var p = Path()
                var x: CGFloat = 8
                while x < size.width { p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height)); x += 16 }
                var y: CGFloat = 8
                while y < size.height { p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y)); y += 16 }
                ctx.stroke(p, with: .color(color.opacity(0.06)), lineWidth: 0.75)
            case .dots:
                var y: CGFloat = 10
                while y < size.height {
                    var x: CGFloat = 10
                    while x < size.width {
                        ctx.fill(Path(ellipseIn: CGRect(x: x - 1, y: y - 1, width: 2, height: 2)),
                                 with: .color(color.opacity(0.14)))
                        x += 14
                    }
                    y += 14
                }
            }
        }
        .allowsHitTesting(false)
    }
}

struct Tape: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 2, style: .continuous)
            .fill(Color.white.opacity(0.45))
            .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Color.white.opacity(0.5), lineWidth: 0.5))
            .frame(width: 48, height: 15)
            .rotationEffect(.degrees(-3))
            .shadow(color: .black.opacity(0.08), radius: 0.5, y: 0.5)
            .allowsHitTesting(false)
    }
}
