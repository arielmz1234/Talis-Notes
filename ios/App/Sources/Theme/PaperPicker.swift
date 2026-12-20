import SwiftUI
import TaliCore

/// A notebook's paper: a built-in style or one of hers (stored as "custom:<id>").
enum PaperChoice: Hashable {
  case style(PaperStyle)
  case custom(String)

  var key: String {
    switch self {
    case .style(let s): s.rawValue
    case .custom(let id): id
    }
  }

  /// The built-in style a notebook keeps; Blank under one of hers, as `NotesDb` reads such a notebook back.
  var style: PaperStyle {
    if case .style(let s) = self { s } else { .BLANK }
  }

  var customId: String? {
    if case .custom(let id) = self { id } else { nil }
  }
}

/// Cuts what's under the papers, [below] them, and nothing at the top or sides.
private struct FoldWindow: Shape {
  var below: CGFloat
  func path(in r: CGRect) -> Path { Path(CGRect(x: r.minX - 1000, y: r.minY - 1000, width: r.width + 2000, height: r.height + 1000 + below)) }
}

/// The papers to choose from (Android's `PaperPicker`): as many tiles as fit on one row (up to
/// [perRow]) with More at the end; More unfolds the rest, her own papers and Your own underneath.
/// Blank, Lines and Grid come first; the paper in use takes the first place when it isn't on the
/// first row (changed only while folded, so a paper picked from the open list doesn't jump up under
/// her finger). The paper in use wears a small pencil: tapping it again opens its card. Holding one of
/// hers opens its card too, with Delete among its buttons: when notebooks use it, a card then asks
/// which paper they get instead (`ReplacePaperCard`); when none do, it just goes.
struct PaperPicker: View {
  @Binding var choice: PaperChoice
  var customs: [CustomPaper] = []
  var tileWidth: CGFloat = 62
  var perRow = 4
  var dark = false
  var onAdd: (() -> Void)?
  var onRemove: ((CustomPaper) -> Void)?
  var onEditCurrent: (() -> Void)?
  /// Opens with every paper showing and no More (the replace card).
  var startOpen = false
  @Environment(\.tali) private var c
  @Environment(Library.self) private var lib
  @State private var expanded = false
  /// One of hers held: its card, then (deleting it while notebooks use it) the card that asks what
  /// they get instead.
  @State private var holding: PaperHold?
  @State private var width: CGFloat = 0
  @State private var shownCurrent: PaperChoice?
  @Namespace private var glide

  static let folded: [PaperStyle] = [.BLANK, .LINES, .GRID]

  init(
    choice: Binding<PaperChoice>, customs: [CustomPaper] = [], tileWidth: CGFloat = 62, perRow: Int = 4, dark: Bool = false, onAdd: (() -> Void)? = nil,
    onRemove: ((CustomPaper) -> Void)? = nil, onEditCurrent: (() -> Void)? = nil, startOpen: Bool = false
  ) {
    _choice = choice
    self.customs = customs
    self.tileWidth = tileWidth
    self.perRow = perRow
    self.dark = dark
    self.onAdd = onAdd
    self.onRemove = onRemove
    self.onEditCurrent = onEditCurrent
    self.startOpen = startOpen
    _expanded = State(initialValue: startOpen)
  }

  private var fit: Int {
    guard width > 0 else { return max(2, perRow) }
    return min(max(Int((width + 4) / (tileWidth + 4)), 2), max(2, perRow))
  }

  private var all: [PaperChoice] {
    PaperPicker.folded.map(PaperChoice.style) + PaperStyle.allCases.filter { !PaperPicker.folded.contains($0) }.map(PaperChoice.style)
      + customs.map { .custom($0.id) }
  }

  var body: some View {
    // With no More (opened from the start), the first row has its place for one more paper.
    let usual = Array(all.prefix(startOpen ? fit : fit - 1))
    let current = expanded ? (shownCurrent ?? choice) : choice
    let known = all.contains(current)
    let first = usual.contains(current) || !known ? usual : Array(([current] + usual).prefix(usual.count))
    let rest = all.filter { !first.contains($0) }
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 4) {
        ForEach(first, id: \.self) { tile($0) }
        if !startOpen { moreTile }
      }
      if expanded {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(tileWidth), spacing: 4), count: fit), alignment: .leading, spacing: 4) {
          ForEach(Array(rest.enumerated()), id: \.element) { i, p in
            tile(p).transition(appearing(i))
          }
          if let onAdd { ownTile(onAdd).transition(appearing(rest.count)) }
        }
        .transition(.opacity)
      }
    }
    .slidingHighlight(glide, selected: choice, fill: .color(c.accentSoft), corner: 10)
    // On a phone, folding rolls the other papers up under what's below them.
    .clipShape(FoldWindow(below: PhoneWriting.onPhone ? 2 : 1000))
    // As wide as the room it's offered, whatever the tiles would like: measured from its own tiles,
    // a first layout with every tile (before the width was known) made the new-notebook card wider
    // than a small phone's screen, and the width it then read was that overflow.
    .modifier(OfferedWidth())
    .background(GeometryReader { g in Color.clear.onAppear { width = g.size.width }.onChange(of: g.size.width) { _, w in width = w } })
    .onChange(of: expanded) { _, open in shownCurrent = open ? choice : nil }
    // Over everything (the ⋯ menu and the new-notebook card are small): shown without iOS's slide,
    // the cards arrive on their own. Both are one cover (the same id), so Delete swaps one card
    // for the other in place.
    .fullScreenCover(item: $holding) { hold in
      Group {
        switch hold {
        case .edit(let p):
          EditPaperCover(
            paper: p,
            unused: lib.usingPaper(p.id) == 0,
            onClose: { closeHold() },
            onSave: { changed in
              PaperSettings.shared.update(changed)
              closeHold()
            },
            onDelete: {
              if lib.usingPaper(p.id) > 0 {
                var still = Transaction()
                still.disablesAnimations = true
                withTransaction(still) { holding = .replace(p) }
              } else {
                onRemove?(p)
                closeHold()
              }
            })
        case .replace(let p):
          ReplacePaperCard(paper: p, users: lib.usingPaper(p.id), dark: dark, onClose: { closeHold() }) { replacement in
            lib.replacePaper(p.id, with: replacement)
            if choice == .custom(p.id) { choice = replacement }
            onRemove?(p)
            closeHold()
          }
        }
      }
      .environment(\.tali, c)
      .environment(lib)
      .presentationBackground(.clear)
    }
  }

  private func closeHold() {
    var still = Transaction()
    still.disablesAnimations = true
    withTransaction(still) { holding = nil }
  }

  /// Rows drift down into place and fade in, one after another.
  private func appearing(_ i: Int) -> AnyTransition {
    .opacity.combined(with: .offset(y: -8)).animation(Ease.outStrong(duration: 0.22).delay(Double(min(i / fit, 3)) * 0.04))
  }

  private func name(_ p: PaperChoice) -> String {
    switch p {
    case .style(let s): paperName(s)
    case .custom(let id): customs.first { $0.id == id }?.name ?? ""
    }
  }

  @ViewBuilder private func swatch(_ p: PaperChoice) -> some View {
    switch p {
    case .style(let s):
      PaperSwatch(style: s, dark: dark, look: PaperSettings.shared.looks[s.rawValue], weight: CGFloat(PaperSettings.shared.weight(s, custom: nil)))
    case .custom(let id):
      if let cp = customs.first(where: { $0.id == id }) { CustomPaperSwatch(paper: cp, dark: dark) }
    }
  }

  private var swatchSize: CGSize { CGSize(width: tileWidth * 0.62, height: tileWidth * 0.62 / 1.22) }

  private func tile(_ p: PaperChoice) -> some View {
    let on = p == choice
    let mine = customs.first { if case .custom(let id) = p { $0.id == id } else { false } }
    return VStack(spacing: 4) {
      swatch(p)
        .frame(width: swatchSize.width, height: swatchSize.height)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(on ? c.accent : .clear, lineWidth: 1.5))
        .overlay(alignment: .topTrailing) {
          if on, onEditCurrent != nil {
            Circle().fill(c.accent).frame(width: 16, height: 16)
              .overlay(Image(systemName: "pencil").font(.system(size: 8, weight: .bold)).foregroundStyle(.white))
              .offset(x: 5, y: -5)
              .transition(.scale(scale: 0.6).combined(with: .opacity))
          }
        }
      Text(name(p)).font(TaliFont.body(10, .semibold)).foregroundStyle(on ? c.accent : c.inkMuted).lineLimit(1).padding(.horizontal, 2)
    }
    .padding(.vertical, 6)
    .frame(width: tileWidth)
    .slidingOption(p, in: glide)
    .contentShape(Rectangle())
    .onTapGesture {
      if on, let onEditCurrent { onEditCurrent() } else { withAnimation(.easeOut(duration: 0.2)) { choice = p } }
    }
    .onLongPressGesture {
      guard let mine, onRemove != nil else { return }
      var still = Transaction()
      still.disablesAnimations = true
      withTransaction(still) { holding = .edit(mine) }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(name(p))
    .accessibilityIdentifier("paper-\(p.key)")
    .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
  }

  private var moreTile: some View {
    Button {
      withAnimation(PhoneWriting.onPhone ? Ease.glide(duration: 0.3) : Ease.outStrong(duration: expanded ? 0.18 : 0.26)) { expanded.toggle() }
    } label: {
      VStack(spacing: 4) {
        RoundedRectangle(cornerRadius: 8).fill(c.sunken)
          .frame(width: swatchSize.width, height: swatchSize.height)
          .overlay(Image(systemName: "chevron.down").font(.system(size: 15, weight: .semibold)).foregroundStyle(c.inkMuted).rotationEffect(.degrees(expanded ? 180 : 0)))
        Text(expanded ? L("fewer") : L("more")).font(TaliFont.body(10, .semibold)).foregroundStyle(c.inkMuted).lineLimit(1)
      }
      .padding(.vertical, 6)
      .frame(width: tileWidth)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain).contentShape(Rectangle())
    .accessibilityIdentifier("paper-more")
  }

  private func ownTile(_ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      VStack(spacing: 4) {
        RoundedRectangle(cornerRadius: 8).stroke(c.line, lineWidth: 1)
          .frame(width: swatchSize.width, height: swatchSize.height)
          .overlay(Image(systemName: "plus").font(.system(size: 16, weight: .medium)).foregroundStyle(c.accent))
        Text(L("your_own")).font(TaliFont.body(10, .semibold)).foregroundStyle(c.inkMuted).lineLimit(1)
      }
      .padding(.vertical, 6)
      .frame(width: tileWidth)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain).contentShape(Rectangle())
    .accessibilityIdentifier("paper-own")
  }
}

/// A one-line setting with a switch and a short explanation (Android's `ToggleRow`).
struct ToggleRow: View {
  var label: String
  @Binding var on: Bool
  var detail: String?
  @Environment(\.tali) private var c

  var body: some View {
    Toggle(isOn: $on) {
      VStack(alignment: .leading, spacing: 1) {
        Text(label).font(TaliType.bodyMedium).foregroundStyle(c.ink)
        if let detail { Text(detail).font(TaliType.bodySmall).foregroundStyle(c.inkMuted) }
      }
    }
    .tint(c.accent)
    .padding(.vertical, 6).padding(.horizontal, 4)
  }
}

/// How heavy a paper's lines are, as five named choices (Android's `LineWeightChoice`).
struct LineWeightChoice: View {
  @Binding var weight: Float
  var body: some View {
    let names = [L("thin"), L("normal"), L("bold"), L("bolder"), L("heavy")]
    Segmented(
      options: PaperWeight.choices, selected: Binding(get: { PaperWeight.nearest(weight) }, set: { weight = $0 }),
      label: { names[PaperWeight.choices.firstIndex(of: $0) ?? 1] })
  }
}

/// Takes exactly the width it's offered (its content's own width only when offered none), so what
/// the content would like never widens the card it sits in.
private struct OfferedWidth: ViewModifier {
  func body(content: Content) -> some View {
    OfferedWidthLayout { content }
  }
}

private struct OfferedWidthLayout: SwiftUI.Layout {
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let child = subviews.first?.sizeThatFits(proposal) ?? .zero
    return CGSize(width: proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? child.width, height: child.height)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
  }
}

/// Removing her own paper while notebooks use it (Android's `ReplacePaperDialog`): says how many
/// notebooks will lose it and shows every paper (and Your own, to make one there and then) to choose
/// what they get instead. Blank is chosen to start with.
/// What holding one of her papers shows: its card, or the card asking what its notebooks get instead.
private enum PaperHold: Identifiable {
  case edit(CustomPaper)
  case replace(CustomPaper)
  var id: String {
    switch self {
    case .edit(let p), .replace(let p): p.id
    }
  }
}

/// One of her papers held (Android's paper card from `PaperPicker`): everything about it, with
/// Delete among the buttons. It fades in over everything and fades out before going.
private struct EditPaperCover: View {
  var paper: CustomPaper
  /// No notebook uses it: Delete fades the card out and it goes; otherwise the next card takes over.
  var unused: Bool
  var onClose: () -> Void
  var onSave: (CustomPaper) -> Void
  var onDelete: () -> Void
  @State private var shown = false

  var body: some View {
    ZStack {
      if shown {
        DialogOverlay(onClose: { leave(onClose) }) {
          NewPaperCard(
            editing: paper, onSave: { p in leave { onSave(p) } }, onCancel: { leave(onClose) },
            onDelete: { if unused { leave(onDelete) } else { onDelete() } })
        }
      }
    }
    .onAppear { withAnimation(Ease.outStrong(duration: 0.24)) { shown = true } }
  }

  private func leave(_ then: @escaping () -> Void) {
    withAnimation(.easeOut(duration: 0.16)) { shown = false }
    Task { @MainActor in
      try? await Task.sleep(for: .seconds(0.17))
      then()
    }
  }
}

private struct ReplacePaperCard: View {
  var paper: CustomPaper
  var users: Int
  var dark: Bool
  var onClose: () -> Void
  var onConfirm: (PaperChoice) -> Void
  @Environment(\.tali) private var c
  @State private var replacement: PaperChoice = .style(.BLANK)
  @State private var making = false
  @State private var shown = false

  var body: some View {
    ZStack {
      if shown {
        if making {
          DialogOverlay(onClose: { withAnimation(.easeOut(duration: 0.16)) { making = false } }) {
            NewPaperCard(
              editing: nil,
              onSave: { p in
                PaperSettings.shared.add(p)
                replacement = .custom(p.id)
                withAnimation(.easeOut(duration: 0.16)) { making = false }
              }, onCancel: { withAnimation(.easeOut(duration: 0.16)) { making = false } })
          }
        } else {
          DialogOverlay(onClose: close) { card }
        }
      }
    }
    .onAppear { withAnimation(Ease.outStrong(duration: 0.24)) { shown = true } }
  }

  private var card: some View {
    DialogCard(width: 600) {
      Text(L("remove_n", paper.name)).font(TaliType.titleLarge).foregroundStyle(c.ink)
      Spacer().frame(height: 10)
      Text(users == 1 ? L("paper_used_by_one") : L("paper_used_by_n", users))
        .font(TaliType.bodyMedium).foregroundStyle(c.inkMuted).fixedSize(horizontal: false, vertical: true)
      Spacer().frame(height: 16)
      CardBody {
        PaperPicker(
          choice: $replacement, customs: PaperSettings.shared.customPapers.filter { $0.id != paper.id }, tileWidth: 74, perRow: 7, dark: dark,
          onAdd: { withAnimation(Ease.outStrong(duration: 0.24)) { making = true } }, startOpen: true)
      }
      Spacer().frame(height: 20)
      CardButtons {
        Button(L("cancel"), action: close).buttonStyle(QuietButtonStyle())
        Button(L("remove_and_change")) { leave { onConfirm(replacement) } }
          .buttonStyle(QuietButtonStyle(warning: true)).accessibilityIdentifier("replace-paper")
      }
    }
  }

  private func close() { leave(onClose) }

  /// Fades the card out, then lets the screen behind it go.
  private func leave(_ then: @escaping () -> Void) {
    withAnimation(.easeOut(duration: 0.16)) { shown = false }
    Task { @MainActor in
      try? await Task.sleep(for: .seconds(0.17))
      then()
    }
  }
}
