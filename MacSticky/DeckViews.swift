import SwiftUI

struct DeckRootView: View {
    @EnvironmentObject var model: DeckModel
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        ZStack(alignment: settings.edge.alignment) {
            if model.showTabs && !model.windowExpanded {
                TabStrip()
                    .transition(.opacity)
            }
            if model.windowExpanded {
                TrayView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: settings.edge.alignment)
    }
}

// MARK: - Collapsed tabs

struct TabStrip: View {
    @EnvironmentObject var store: NoteStore
    @EnvironmentObject var model: DeckModel
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        let edge = settings.edge
        let notes = Array(store.ordered.prefix(DeckMetrics.maxTabs))
        let layout = edge.isVertical
            ? AnyLayout(VStackLayout(spacing: DeckMetrics.tabSpacing))
            : AnyLayout(HStackLayout(spacing: DeckMetrics.tabSpacing))

        layout {
            if notes.isEmpty {
                tab(colors: Palette.brand, edge: edge)
            }
            ForEach(notes) { note in
                tab(colors: Palette.option(note.colorID).colors, edge: edge)
            }
            if store.notes.count > DeckMetrics.maxTabs {
                Circle().fill(Color.primary.opacity(0.35))
                    .frame(width: 5, height: 5)
                    .frame(width: edge.isVertical ? 12 : 10, height: edge.isVertical ? 10 : 12)
            }
        }
        .padding(edge.isVertical ? .vertical : .horizontal, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edge.alignment)
    }

    private func tab(colors: [Color], edge: DockEdge) -> some View {
        let thick: CGFloat = model.tabsHot ? 15 : 9
        let shape = edge.shape(radius: 5)
        return shape
            .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(shape.stroke(Color.black.opacity(0.14), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.28), radius: 1.5)
            .frame(width: edge.isVertical ? thick : DeckMetrics.tabLength,
                   height: edge.isVertical ? DeckMetrics.tabLength : thick)
    }
}

// MARK: - Expanded tray

struct TrayView: View {
    @EnvironmentObject var model: DeckModel
    @EnvironmentObject var settings: AppSettings

    var body: some View {
        let edge = settings.edge
        let shape = edge.shape(radius: 26)
        TrayContent(edge: edge)
            .padding(DeckMetrics.trayPadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                ZStack {
                    shape.stroke(Color.black.opacity(0.35), lineWidth: 3).blur(radius: 9)
                    GlassBackground(material: .popover, corners: edge.cornerRadii(26))
                    shape.fill(LinearGradient(colors: [Color.white.opacity(0.10), Color.white.opacity(0.02)],
                                              startPoint: .top, endPoint: .bottom))
                    shape.stroke(Color.white.opacity(0.25), lineWidth: 1)
                }
            }
            .padding(edge.trayInsets(inner: DeckMetrics.innerShadow, along: DeckMetrics.alongInset))
            .offset(model.revealed ? .zero : edge.hiddenOffset(model.thickness + 30))
            .animation(model.revealed
                       ? .spring(response: 0.42, dampingFraction: 0.84)
                       : .easeIn(duration: 0.22),
                       value: model.revealed)
    }
}

struct TrayContent: View {
    let edge: DockEdge
    @EnvironmentObject var store: NoteStore
    @EnvironmentObject var model: DeckModel

    var body: some View {
        let vertical = edge.isVertical
        let outer = vertical
            ? AnyLayout(VStackLayout(spacing: DeckMetrics.headerSpacing))
            : AnyLayout(HStackLayout(spacing: DeckMetrics.headerSpacing))
        let inner = vertical
            ? AnyLayout(VStackLayout(spacing: DeckMetrics.cardSpacing))
            : AnyLayout(HStackLayout(spacing: DeckMetrics.cardSpacing))
        let notes = store.ordered

        outer {
            DeckHeader(vertical: vertical)
            ScrollView(vertical ? .vertical : .horizontal, showsIndicators: false) {
                inner {
                    ForEach(Array(notes.enumerated()), id: \.element.id) { index, note in
                        NoteCard(note: note, index: index)
                            .transition(.asymmetric(insertion: .scale(scale: 0.6).combined(with: .opacity),
                                                    removal: .scale(scale: 0.8).combined(with: .opacity)))
                    }
                    AddNoteCard(vertical: vertical, index: notes.count)
                }
                .padding(DeckMetrics.scrollPadding)
            }
        }
        .overlay(alignment: .bottom) {
            if store.recentlyDeleted != nil {
                UndoToast()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: store.recentlyDeleted != nil)
    }
}

struct DeckHeader: View {
    let vertical: Bool
    @EnvironmentObject var store: NoteStore
    @EnvironmentObject var model: DeckModel

    var body: some View {
        if vertical {
            HStack(spacing: 4) {
                brand
                Spacer(minLength: 4)
                buttons
            }
            .padding(.horizontal, 8)
            .frame(height: DeckMetrics.headerLength)
        } else {
            VStack(spacing: 6) {
                Image(systemName: "note.text")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.brandGradient)
                    .padding(.bottom, 4)
                buttons
                Spacer()
                countBadge
            }
            .padding(.vertical, 8)
            .frame(width: DeckMetrics.headerLength)
        }
    }

    private var brand: some View {
        HStack(spacing: 6) {
            Image(systemName: "note.text")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.brandGradient)
            Text("Stickies")
                .font(.system(size: 14, weight: .bold, design: .rounded))
            countBadge
        }
    }

    private var countBadge: some View {
        Text("\(store.notes.count)")
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.primary.opacity(0.08)))
    }

    @ViewBuilder private var buttons: some View {
        IconButton(symbol: "plus", size: 13, prominent: true) { model.onNewNote() }
            .help("New note  ⌃⌥N")
        IconButton(symbol: model.keepOpen ? "pin.fill" : "pin", active: model.keepOpen) {
            model.keepOpen.toggle()
        }
        .help(model.keepOpen ? "Let the deck tuck away" : "Keep the deck open")
        IconButton(symbol: "gearshape") { model.onOpenSettings() }
            .help("Settings")
    }
}

struct AddNoteCard: View {
    let vertical: Bool
    let index: Int
    @EnvironmentObject var model: DeckModel
    @EnvironmentObject var settings: AppSettings
    @State private var hover = false

    var body: some View {
        let card = settings.cardSize.size
        Button { model.onNewNote() } label: {
            let content = vertical
                ? AnyLayout(HStackLayout(spacing: 6))
                : AnyLayout(VStackLayout(spacing: 6))
            content {
                Image(systemName: "plus")
                    .font(.system(size: 14, weight: .bold))
                Text("New note")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(Color.primary.opacity(hover ? 0.75 : 0.45))
            .frame(width: vertical ? card.width : DeckMetrics.addCardLength,
                   height: vertical ? DeckMetrics.addCardLength : card.height)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.primary.opacity(hover ? 0.07 : 0.03))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.primary.opacity(hover ? 0.35 : 0.18),
                                  style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .offset(model.revealed ? .zero : settings.edge.hiddenOffset(90))
        .opacity(model.revealed ? 1 : 0)
        .animation(model.revealed
                   ? .spring(response: 0.5, dampingFraction: 0.78).delay(min(Double(index), 8) * 0.035)
                   : .easeIn(duration: 0.15),
                   value: model.revealed)
    }
}

struct UndoToast: View {
    @EnvironmentObject var store: NoteStore

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "trash")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            Text("Note deleted")
                .font(.system(size: 12, weight: .medium, design: .rounded))
            Button {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) { store.undoDelete() }
            } label: {
                Text("Undo")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Palette.brandGradient))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .background(Capsule().fill(.regularMaterial))
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08)))
        .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
        .padding(.bottom, 8)
    }
}
