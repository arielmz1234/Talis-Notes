import PhotosUI
import SwiftUI
import TaliCore

/// The function being typed in the card: a new one, or ([itemId]) one already on the page.
@MainActor
@Observable
final class FunctionEdit {
  let itemId: String?
  /// The editor is plain: [tick] moves on with every key, so what shows follows it.
  @ObservationIgnored let editor: MathEditor
  var tick = 0
  var trouble: MathProblem?
  /// Numbers along its axes; a new one starts out as the last one was.
  var scale: Bool

  init(itemId: String? = nil, text: String = "", scale: Bool? = nil) {
    self.itemId = itemId
    self.scale = scale ?? UserDefaults.standard.bool(forKey: Self.scaleKey)
    editor = MathEditor(text)
  }

  private static let scaleKey = "functionScale"
  func keepScale() { if itemId == nil { UserDefaults.standard.set(scale, forKey: Self.scaleKey) } }
}

/// One key of the card's keyboard: what's written on it ([row], in `MathText`'s writing, or an SF
/// symbol) and what it does.
@MainActor
private struct FnKey {
  var row: MathRow
  var name: String
  var icon: String?
  /// What it's called, for keys with an icon.
  var nameKey: String?
  var draws = false
  /// Held down, it keeps going.
  var repeats = false
  var press: (MathEditor) -> Void = { _ in }

  init(_ sign: String, _ name: String? = nil, row: MathRow? = nil, press: @escaping (MathEditor) -> Void) {
    self.row = row ?? MathRow.of(sign)
    self.name = name ?? sign
    self.press = press
  }

  init(icon: String, nameKey: String, draws: Bool = false, repeats: Bool = false, press: @escaping (MathEditor) -> Void = { _ in }) {
    row = MathRow()
    name = nameKey
    self.icon = icon
    self.nameKey = nameKey
    self.draws = draws
    self.repeats = repeats
    self.press = press
  }

  var label: String { nameKey.map { L($0) } ?? name }

  static func typed(_ s: String) -> FnKey { FnKey(s) { $0.type(s) } }
  static func named(_ s: String) -> FnKey { FnKey(s) { $0.function(s) } }

  static let backspace = FnKey(icon: "delete.left", nameKey: "key_backspace", repeats: true) { $0.backspace() }
  static let left = FnKey(icon: "chevron.left", nameKey: "key_cursor_left", repeats: true) { $0.left() }
  static let right = FnKey(icon: "chevron.right", nameKey: "key_cursor_right", repeats: true) { $0.right() }
  static let draw = FnKey(icon: "checkmark", nameKey: "draw_function", draws: true)
  static let brackets = FnKey("(", "( )") { $0.brackets() }
  static let power = FnKey("x^{}", "xⁿ") { $0.power() }

  // Laid out like GeoGebra's math keyboard (the owner's pictures), without the keys that do nothing for a curve.
  static let numbersLeft: [[FnKey]] = [
    [typed("x"), typed("y"), typed("π"), typed("e")],
    [FnKey("x^{2}", "x²") { $0.power("2") }, power, FnKey("\\r{}{}", "√") { $0.piece(.root(index: nil)) }, FnKey("\\a{}", "|x|") { $0.piece(.abs()) }],
    [typed("<"), typed(">"), typed(","), FnKey("\\f{}{}", "a/b") { $0.piece(.fraction()) }],
    [typed("≤"), typed("≥"), brackets, typed(")")],
  ]
  static let numbersRight: [[FnKey]] = [
    [typed("7"), typed("8"), typed("9"), typed("×"), typed("÷")],
    [typed("4"), typed("5"), typed("6"), typed("+"), typed("−")],
    [typed("1"), typed("2"), typed("3"), typed("="), backspace],
    [typed("0"), typed("."), left, right, draw],
  ]
  static let functionsLeft: [[FnKey]] = [
    [named("sin"), named("cos"), named("tan")],
    [FnKey("asin", "sin⁻¹") { $0.function("asin") }, FnKey("acos", "cos⁻¹") { $0.function("acos") }, FnKey("atan", "tan⁻¹") { $0.function("atan") }],
    [named("ln"), FnKey("\\l{10}", "log₁₀") { $0.log("10") }, FnKey("\\l{}", "logₐ") { $0.log() }],
    [FnKey("e^{}", "eˣ") { $0.powerOf("e") }, FnKey("10^{}", "10ˣ") { $0.powerOf("10") }, FnKey("", "ⁿ√", row: MathRow.holding(.root(index: MathRow()))) { $0.piece(.root(index: MathRow())) }],
  ]
  static let functionsRight: [[FnKey]] = [
    [typed("x"), typed("%"), typed("!"), typed("°")],
    [named("cot"), named("sec"), named("csc"), typed("−")],
    [brackets, typed(")"), typed("+"), backspace],
    [power, left, right, draw],
  ]

  /// What a character typed on a real keyboard does.
  static func fromKeyboard(_ c: Character) -> FnKey? {
    switch c {
    case "(": return brackets
    case "-": return typed("−")
    case "*": return typed("×")
    case "/": return typed("÷")
    case "^": return power
    case "|": return FnKey("|") { $0.piece(.abs()) }
    default:
      let s = c.lowercased()
      return s.count == 1 && "abcdefghijklmnopqrstuvwxyz0123456789+=<>,.!%)π°".contains(s) ? typed(s) : nil
    }
  }
}

/// Typing a function (Android's `FunctionCard`): the function in real math writing (tap it to move
/// the cursor; powers, roots and fractions are small boxes to fill), what it will look like, and a
/// math keyboard of its own. *Draw* puts it on the page with its axes and the function above them.
struct FunctionCard: View {
  var edit: FunctionEdit
  var onClose: () -> Void
  var onDraw: (String) -> Void
  @Environment(\.tali) private var c
  @Environment(\.verticalSizeClass) private var heightClass
  @State private var tab = Tab.numbers
  @FocusState private var focused: Bool
  /// A function being read from a picture.
  @State private var photo: FunctionSource?
  @State private var picking = false
  @State private var picked: PhotosPickerItem?

  private enum Tab: Hashable {
    case numbers, functions

    var label: String {
      switch self {
      case .numbers: "123"
      case .functions: "f(x)"
      }
    }
  }

  private func act(_ key: FnKey) {
    if key.draws {
      let text = edit.editor.text
      if let problem = FunctionShape.problem(text) { edit.trouble = problem } else { onDraw(text) }
      return
    }
    key.press(edit.editor)
    edit.trouble = nil
    edit.tick += 1
  }

  var body: some View {
    let short = heightClass == .compact, phone = PhoneWriting.onPhone
    let fieldHeight: CGFloat = short ? 64 : phone ? 84 : 150
    VStack(alignment: .leading, spacing: 0) {
      if !short {
        HStack {
          Text(L(edit.itemId != nil ? "edit_function" : "your_own_function")).font(TaliType.titleLarge).foregroundStyle(c.ink)
          Spacer(minLength: 8)
          ScaleSwitch(edit: edit)
        }
        Spacer().frame(height: 8)
      }
      // The function and what it looks like: side by side, or on an upright phone one above the other.
      if phone && !short {
        FunctionField(edit: edit).frame(height: fieldHeight)
        TroubleLine(problem: edit.trouble)
        FunctionPreview(edit: edit).frame(height: 130)
      } else {
        HStack(spacing: 12) {
          FunctionField(edit: edit)
          FunctionPreview(edit: edit).frame(width: short ? 110 : 230)
        }
        .frame(height: fieldHeight)
        TroubleLine(problem: edit.trouble)
      }
      Spacer().frame(height: short ? 0 : 8)
      HStack(spacing: 8) {
        Segmented(options: [Tab.numbers, .functions], selected: $tab, label: \.label).frame(width: phone && !short ? 130 : short ? 150 : 190)
        // Read from a picture instead of typed.
        HStack(spacing: 0) {
          if CameraScreen.available || FunctionPhoto.sample {
            PhotoKey(icon: "camera", label: L("function_from_camera"), id: "function-camera") { photo = .camera }
          }
          PhotoKey(icon: "photo.on.rectangle", label: L("function_from_gallery"), id: "function-gallery") { picking = true }
        }
        Spacer(minLength: 8)
        if short {
          ScaleSwitch(edit: edit)
          Button(L("cancel"), action: onClose).buttonStyle(QuietButtonStyle())
          Button(L("draw_function")) { act(.draw) }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("function-draw")
        } else {
          Button(L("key_clear")) {
            edit.editor.clear()
            edit.trouble = nil
            edit.tick += 1
          }
          .buttonStyle(QuietButtonStyle())
        }
      }
      Spacer().frame(height: short ? 6 : 10)
      let height: CGFloat = short ? 38 : 46
      ZStack(alignment: .top) {
        switch tab {
        case .numbers: blocks(FnKey.numbersLeft, 4, FnKey.numbersRight, 5, height).transition(.opacity)
        case .functions: blocks(FnKey.functionsLeft, 4.5, FnKey.functionsRight, 4.5, height).transition(.opacity)
        }
      }
      if !short {
        Spacer().frame(height: 16)
        ButtonRow {
          Button(L("cancel"), action: onClose).buttonStyle(QuietButtonStyle())
          Button(L("draw_function")) { act(.draw) }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("function-draw")
        }
      }
    }
    .padding(short || phone ? 12 : 24)
    .frame(maxWidth: short ? 760 : 820)
    .cloudSurface(radius: 24, crown: .none, shadowDepth: 12, card: true)
    .environment(\.layoutDirection, .leftToRight)
    // A real keyboard types too.
    .focusable()
    .focusEffectDisabled()
    .focused($focused)
    .onKeyPress(phases: [.down, .repeat]) { press in
      let key: FnKey?
      switch press.key {
      case .delete: key = .backspace
      case .leftArrow: key = .left
      case .rightArrow: key = .right
      case .return: key = .draw
      case .escape:
        onClose()
        return .handled
      default: key = press.modifiers.isDisjoint(with: [.command, .control]) ? press.characters.first.flatMap(FnKey.fromKeyboard) : nil
      }
      guard let key else { return .ignored }
      act(key)
      return .handled
    }
    .onAppear { focused = true }
    .photosPicker(isPresented: $picking, selection: $picked, matching: .images)
    .onChange(of: picked) { _, item in
      guard let item else { return }
      picked = nil
      photo = .chosen(item)
    }
    .fullScreenCover(item: $photo, onDismiss: { focused = true }) { source in
      FunctionPhoto(source: source, onClose: { photo = nil }) { text in
        edit.editor.replace(text)
        edit.trouble = nil
        edit.tick += 1
        photo = nil
      }
    }
  }

  private func blocks(_ left: [[FnKey]], _ leftWeight: CGFloat, _ right: [[FnKey]], _ rightWeight: CGFloat, _ height: CGFloat) -> some View {
    ShareRow(weights: [leftWeight, rightWeight], gap: PhoneWriting.onPhone ? 8 : 16) {
      KeyBlock(rows: left, height: height, act: act)
      KeyBlock(rows: right, height: height, act: act)
    }
  }
}

/// Reads a function from a picture: one taken now, or one from the photo library.
private struct PhotoKey: View {
  var icon: String
  var label: String
  var id: String
  var action: () -> Void
  @Environment(\.tali) private var c

  var body: some View {
    Button(action: action) {
      Image(systemName: icon).font(.system(size: 20)).foregroundStyle(c.accent).frame(width: 44, height: 44).contentShape(Rectangle())
    }
    .buttonStyle(PressStyle(scale: 0.92))
    .accessibilityLabel(label)
    .accessibilityIdentifier(id)
  }
}

/// A function in its writing, as large as fits and centred.
struct WrittenFunction: View {
  var text: String
  var ink: Color

  var body: some View {
    let written = MathText.of(text)
    Canvas { ctx, size in
      let tall = CGFloat(written.above + written.below), across = CGFloat(written.width)
      let k = min(30, size.width / max(across, 0.5), size.height / tall)
      drawMath(ctx, written, MathPlace(x: (size.width - across * k) / 2, y: (size.height - tall * k) / 2 + CGFloat(written.above) * k, k: k), ink: ink, box: ink)
    }
    .accessibilityElement()
    .accessibilityLabel(text)
    .accessibilityIdentifier("function-read")
  }
}

/// What stops it from being drawn, said only when she presses Draw; it keeps its line, so the keys under it never move.
private struct TroubleLine: View {
  var problem: MathProblem?
  @Environment(\.tali) private var c
  @State private var last = ""

  private var words: String? {
    switch problem {
    case nil: nil
    case .empty: L("function_start")
    case .unfinished: L("function_unfinished")
    case .bracket: L("function_bracket")
    case .unknown(let letter): L("function_unknown_n", letter)
    case .equation: L("function_equation")
    case .nowhere: L("function_nowhere")
    }
  }

  var body: some View {
    Text(words ?? last).font(TaliType.bodySmall).foregroundStyle(c.danger).lineLimit(2)
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
      .opacity(words == nil ? 0 : 1)
      .animation(.easeOut(duration: words == nil ? 0.12 : 0.18), value: problem)
      .onChange(of: problem) { if let words { last = words } }
      .accessibilityIdentifier("function-trouble")
  }
}

/// Where a written function sits: [k] is a digit's height.
private struct MathPlace {
  var x: CGFloat
  var y: CGFloat
  var k: CGFloat

  func point(_ p: Pt) -> CGPoint { CGPoint(x: x + CGFloat(p.x) * k, y: y + CGFloat(p.y) * k) }

  /// As large as fits, up to a comfortable size, from the left and centred up and down.
  static func field(_ t: MathText, _ size: CGSize) -> MathPlace {
    let side: CGFloat = 18
    let tall = CGFloat(t.above + t.below)
    let k = max(min(30, (size.width - 2 * side) / CGFloat(max(t.width, 0.5)), (size.height - 16) / tall), 1)
    return MathPlace(x: side, y: (size.height - tall * k) / 2 + CGFloat(t.above) * k, k: k)
  }
}

private func drawMath(_ ctx: GraphicsContext, _ t: MathText, _ f: MathPlace, ink: Color, box: Color, weight: CGFloat = 0.085) {
  var path = Path()
  for l in t.lines where l.count > 1 { path.addLines(l.map(f.point)) }
  ctx.stroke(path, with: .color(ink), style: StrokeStyle(lineWidth: max(f.k * weight, 1.2), lineCap: .round, lineJoin: .round))
  for b in t.boxes {
    let at = f.point(Pt(b.left, b.top))
    let r = CGRect(x: at.x, y: at.y, width: CGFloat(b.width) * f.k, height: CGFloat(b.height) * f.k)
    ctx.stroke(Path(roundedRect: r, cornerRadius: 2), with: .color(box), style: StrokeStyle(lineWidth: 1.2, dash: [2, 2]))
  }
}

private struct FunctionField: View {
  var edit: FunctionEdit
  @Environment(\.tali) private var c

  var body: some View {
    let tick = edit.tick
    let editor = edit.editor
    let text = MathText.of(editor.root)
    GeometryReader { geo in
      let f = MathPlace.field(text, geo.size)
      ZStack(alignment: .topLeading) {
        Canvas { ctx, _ in drawMath(ctx, text, f, ink: c.ink, box: c.accent) }
        if let at = text.caret(editor.row, editor.index) {
          Capsule().fill(c.accent).frame(width: 2, height: CGFloat(at.bottom - at.top) * f.k)
            .position(f.point(Pt(at.x, (at.top + at.bottom) / 2)))
            .phaseAnimator([1.0, 0.0]) { v, shown in v.opacity(shown) } animation: { _ in .easeOut(duration: 0.08).delay(0.5) }
            // Solid again after every key.
            .id(tick)
        }
        if editor.root.isEmpty {
          Text(L("function_start")).font(TaliType.bodyMedium).foregroundStyle(c.inkFaint).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      }
      .contentShape(Rectangle())
      .onTapGesture { at in
        if let spot = text.nearest(Pt(Float((at.x - f.x) / f.k), Float((at.y - f.y) / f.k))) {
          editor.put(spot.row, spot.index)
          edit.tick += 1
        }
      }
    }
    .background(RoundedRectangle(cornerRadius: 16).fill(c.isDark ? c.sunken : c.paper))
    .clipShape(RoundedRectangle(cornerRadius: 16))
    .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(c.accent.opacity(0.45), lineWidth: 1.5))
    .accessibilityElement()
    .accessibilityLabel(editor.root.isEmpty ? L("function_start") : editor.text)
    .accessibilityIdentifier("function-field")
  }
}

/// Numbers along the axes, or not.
private struct ScaleSwitch: View {
  @Bindable var edit: FunctionEdit
  @Environment(\.tali) private var c

  var body: some View {
    Toggle(isOn: $edit.scale) { Text(L("function_scale")).font(TaliType.labelLarge).foregroundStyle(c.ink) }
      .toggleStyle(.switch).tint(c.accent).fixedSize()
      .accessibilityIdentifier("function-scale")
  }
}

/// The function as it will be drawn; while it's half typed, the last whole one stays, faded.
private struct FunctionPreview: View {
  var edit: FunctionEdit
  @Environment(\.tali) private var c
  @State private var axes: [[Pt]] = []
  @State private var marks: [[Pt]] = []
  @State private var curve: [[Pt]] = []
  @State private var whole = false

  var body: some View {
    Canvas { ctx, size in
      guard let box = TaliCore.Rect.around((axes + marks + curve).joined()) else { return }
      let room: CGFloat = 10
      let k = min((size.width - 2 * room) / CGFloat(max(box.width, 1)), (size.height - 2 * room) / CGFloat(max(box.height, 1)))
      let f = MathPlace(x: (size.width - CGFloat(box.width) * k) / 2 - CGFloat(box.left) * k, y: (size.height - CGFloat(box.height) * k) / 2 - CGFloat(box.top) * k, k: k)
      func stroke(_ lines: [[Pt]], _ color: Color, _ width: CGFloat) {
        var path = Path()
        for l in lines where l.count > 1 { path.addLines(l.map(f.point)) }
        ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
      }
      stroke(axes, c.inkFaint, 1.3)
      stroke(marks, c.inkMuted, 1.1)
      stroke(curve, c.accent, 2.2)
    }
    .opacity(whole ? 1 : 0.3)
    .animation(.easeOut(duration: 0.16), value: whole)
    .background(RoundedRectangle(cornerRadius: 16).fill(c.isDark ? c.sunken : c.paper))
    .clipShape(RoundedRectangle(cornerRadius: 16))
    .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(c.line, lineWidth: 1))
    .accessibilityHidden(true)
    .task(id: [edit.tick, edit.scale ? 1 : 0]) {
      let text = edit.editor.text, scale = edit.scale
      let drawn = await Task.detached(priority: .userInitiated) { () -> (axes: [[Pt]], marks: [[Pt]], curve: [[Pt]])? in
        FunctionShape.typed(text, center: .zero, width: 260, scale: scale).map { ($0.axesOnly(), $0.marks(1), $0.curve()) }
      }.value
      guard !Task.isCancelled else { return }
      if let drawn {
        axes = drawn.axes
        marks = drawn.marks
        curve = drawn.curve
      } else if text.isEmpty {
        axes = []
        marks = []
        curve = []
      }
      whole = drawn != nil
    }
  }
}

/// Views side by side sharing the width by [weights]; each as tall as it needs.
private struct ShareRow: SwiftUI.Layout {
  var weights: [CGFloat]
  var gap: CGFloat

  private func widths(_ full: CGFloat) -> [CGFloat] {
    let room = full - gap * CGFloat(weights.count - 1), total = weights.reduce(0, +)
    return weights.map { max(room * $0 / total, 0) }
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let full = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 640
    let heights = zip(subviews, widths(full)).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }
    return CGSize(width: full, height: heights.max() ?? 0)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    var x = bounds.minX
    for (v, w) in zip(subviews, widths(bounds.width)) {
      v.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: w, height: bounds.height))
      x += w + gap
    }
  }
}

/// Rows of keys sharing the width.
private struct KeyBlock: View {
  var rows: [[FnKey]]
  var height: CGFloat
  var act: (FnKey) -> Void

  var body: some View {
    let gap: CGFloat = PhoneWriting.onPhone ? 4 : 6
    VStack(spacing: gap) {
      ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
        ShareRow(weights: row.map { _ in 1 }, gap: gap) {
          ForEach(Array(row.enumerated()), id: \.offset) { _, key in KeyCap(key: key, act: act).frame(height: height) }
        }
      }
    }
  }
}

private struct KeyCap: View {
  var key: FnKey
  var act: (FnKey) -> Void
  @Environment(\.tali) private var c

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 11)
    // Keys that do something to the writing (delete, the cursor) are a shade apart from those that write.
    let wash = key.icon != nil ? (c.isDark ? c.accentSoft : mix(c.accentSoft, c.accent, 0.1)) : (c.isDark ? c.sunken : c.surface)
    Button {
      if !key.repeats { act(key) }
    } label: {
      ZStack {
        if key.draws { shape.fill(c.accentGradient) } else { shape.fill(wash) }
        if key.icon == nil, !c.isDark { shape.strokeBorder(c.line.opacity(0.7), lineWidth: 1) }
        if let icon = key.icon {
          Image(systemName: icon).font(.system(size: 18, weight: .medium)).foregroundStyle(key.draws ? c.onAccent : c.accent)
        } else {
          sign
        }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(KeyStyle(repeats: key.repeats) { act(key) })
    .accessibilityLabel(key.label)
    .accessibilityIdentifier("key-\(key.name)")
    .accessibilityAction { act(key) }
  }

  private var sign: some View {
    let text = MathText.of(key.row)
    return Canvas { ctx, size in
      let tall = CGFloat(text.above + text.below)
      let k = min(15, (size.width - 8) / CGFloat(text.width), (size.height - 10) / tall)
      // A row of plain keys shares one writing line; taller ones (a fraction) are centred by their own height.
      let plain = text.boxes.isEmpty && text.above <= 1.2
      let y = plain ? size.height / 2 + k * 0.42 : (size.height - tall * k) / 2 + CGFloat(text.above) * k
      drawMath(ctx, text, MathPlace(x: (size.width - CGFloat(text.width) * k) / 2, y: y, k: k), ink: c.ink, box: c.accent, weight: 0.1)
    }
  }
}

/// A key sinks as it's pressed; delete and the arrows act as the finger lands and, held down, keep going.
private struct KeyStyle: ButtonStyle {
  var repeats: Bool
  var run: () -> Void

  func makeBody(configuration: Configuration) -> some View {
    Held(repeats: repeats, run: run, pressed: configuration.isPressed, label: configuration.label)
  }

  private struct Held: View {
    var repeats: Bool
    var run: () -> Void
    var pressed: Bool
    var label: KeyStyle.Configuration.Label
    @State private var again: Task<Void, Never>?

    var body: some View {
      label.scaleEffect(pressed ? 0.94 : 1)
        .animation(.easeOut(duration: pressed ? 0.06 : 0.14), value: pressed)
        .contentShape(Rectangle())
        .onChange(of: pressed) { _, now in
          again?.cancel()
          guard repeats, now else { return }
          run()
          again = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(420))
            while !Task.isCancelled {
              run()
              try? await Task.sleep(for: .milliseconds(70))
            }
          }
        }
        .onDisappear { again?.cancel() }
    }
  }
}

// MARK: On the page

extension NoteCanvas.Coordinator {
  /// Puts the function she typed in the middle of what's on screen (on its page), drawn in the Shapes
  /// tool's style and picked up (Android's `insertFunction`).
  func insertFunction(_ text: String, scale: Bool) {
    guard let canvas else { return }
    var seen = visibleWorld
    seen.top += Float(parent.topClearance / max(canvas.zoomScale, 0.01))
    if paged {
      let page = layout.rect(min(max(layout.indexAt(seen.center.y), 0), pageCount - 1))
      let part = TaliCore.Rect(max(seen.left, page.left), max(seen.top, page.top), min(seen.right, page.right), min(seen.bottom, page.bottom))
      seen = part.width > 1 && part.height > 1 ? part : page
    }
    guard let f = FunctionShape.typed(text, center: seen.center, width: min(seen.width * 0.6, 640), scale: scale) else { return }
    selectShape(addShape(shapeLook.row(.function(f))))
  }

  /// The function in [id], typed again: same place, size and style.
  func retypeFunction(_ id: String, _ text: String, scale: Bool) {
    guard let old = shapes.first(where: { $0.id == id }), case let .function(f) = old.geometry, f.text != text || f.scale != scale, let again = f.retyped(text, scale: scale) else { return }
    var new = old
    new.geometry = .function(again)
    commit(remove: [.shape(old)], add: [.shape(new)])
    selectShape(new)
  }

  /// The function in [id], to type it again.
  func functionIn(_ id: String) -> FunctionShape? {
    guard case let .function(f)? = pickedShapeRows.first(where: { $0.id == id })?.geometry else { return nil }
    return f
  }
}
