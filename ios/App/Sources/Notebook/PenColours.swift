import SwiftUI
import TaliCore

/// Her saved colours, kept between launches (Android's `savedColors`, and `highlighterColors`
/// for the highlighter's own palette). Views that read them redraw when they change.
@MainActor @Observable
final class Palettes {
  static let shared = Palettes()

  private(set) var saved: [UInt32]
  private(set) var highlighter: [UInt32]
  /// Android's app-wide number of toolbar colours: what a pen shows until it has its own number.
  let toolbarColors = 3

  private init() {
    PenStore.resetForTests()
    saved = Palettes.read("savedColors") ?? PenSlot.defaultColors
    highlighter = Palettes.read("highlighterColors") ?? PenSlot.defaultHighlighterColors
  }

  private static func read(_ key: String) -> [UInt32]? {
    (UserDefaults.standard.array(forKey: key) as? [Int])?.map { UInt32(truncatingIfNeeded: $0) }
  }

  func colors(for pen: PenSlot) -> [UInt32] { pen.type.isHighlighter ? highlighter : saved }

  func toolbarCount(for pen: PenSlot) -> Int { pen.toolbarColors ?? toolbarColors }

  /// Adds colours from a backup that she doesn't have yet, after hers.
  func merge(saved more: [UInt32], highlighter moreHighlighter: [UInt32]) {
    func joined(_ a: [UInt32], _ b: [UInt32]) -> [UInt32] {
      var out = a
      for c in b where !out.contains(c) { out.append(c) }
      return out
    }
    let s = joined(saved, more), h = joined(highlighter, moreHighlighter)
    if s != saved {
      saved = s
      UserDefaults.standard.set(saved.map { Int($0) }, forKey: "savedColors")
    }
    if h != highlighter {
      highlighter = h
      UserDefaults.standard.set(highlighter.map { Int($0) }, forKey: "highlighterColors")
    }
  }

  func edit(for pen: PenSlot, _ change: ([UInt32]) -> [UInt32]) {
    if pen.type.isHighlighter {
      highlighter = change(highlighter)
      UserDefaults.standard.set(highlighter.map { Int($0) }, forKey: "highlighterColors")
    } else {
      saved = change(saved)
      UserDefaults.standard.set(saved.map { Int($0) }, forKey: "savedColors")
    }
  }
}

/// Android's `ReorderableColors`: tap a colour to use it; hold one and drag it to a new place (the
/// others make room as it passes); hold one without moving for "Remove colour". A thin line after
/// the first [inToolbar] sets apart the ones beside the pens.
struct ReorderableColors: View {
  var colors: [UInt32]
  var selected: UInt32
  var inToolbar: Int
  var onPick: (UInt32) -> Void
  var onReorder: ([UInt32]) -> Void
  var onRemove: (UInt32) -> Void
  var onAdd: () -> Void

  @Environment(\.tali) private var c
  @State private var width: CGFloat = 0
  /// Set just after the first layout with the real width: until then the dots take their places
  /// without moving (sprung from a zero-width layout, they flew in from outside the card).
  @State private var settled = false
  /// While dragging, the order shown follows the finger; it's saved when she lets go.
  @State private var order: [UInt32] = []
  @State private var dragging: UInt32?
  @State private var dragAt = CGPoint.zero
  @State private var dragFrom = CGPoint.zero
  @State private var moved = false
  @State private var removeTarget: UInt32?

  private static let dot = CGFloat(SavedColours.Layout.dot)

  var body: some View {
    let shown = dragging == nil ? colors : order
    let layout = SavedColours.Layout(count: shown.count, inToolbar: inToolbar, width: Float(width))
    ZStack(alignment: .topLeading) {
      ForEach(Array(shown.enumerated()), id: \.element) { i, color in
        let lifted = dragging == color
        let home = CGPoint(x: CGFloat(layout.colors[i].x), y: CGFloat(layout.colors[i].y))
        let chosen = color | 0xFF00_0000 == selected | 0xFF00_0000
        ColorDotFace(color: Color(argb: color), selected: chosen)
          // Before it's moved to its place: after, it pointed at the first colour whichever was held.
          .popover(isPresented: Binding(get: { removeTarget == color }, set: { if !$0 { removeTarget = nil } })) {
            Button(L("remove_colour")) {
              removeTarget = nil
              onRemove(color)
            }
            .buttonStyle(QuietButtonStyle(warning: true))
            .padding(10)
            .presentationCompactAdaptation(.popover)
            .popoverSurface(c.surface, dark: c.isDark)
          }
          .scaleEffect(lifted ? 1.18 : 1)
          .offset(x: lifted ? dragAt.x - Self.dot / 2 : home.x, y: lifted ? dragAt.y - Self.dot / 2 : home.y)
          .zIndex(lifted ? 1 : 0)
          .animation(lifted || !settled ? nil : .spring(response: 0.28, dampingFraction: 0.82), value: home)
          .animation(.easeOut(duration: 0.16), value: lifted)
          .onTapGesture { onPick(color) }
          .gesture(holdAndDrag(color, home: home, layout: layout))
          .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
          .accessibilityLabel(L("colour"))
          .accessibilityIdentifier(String(format: "colour-%06X", color & 0xFF_FFFF))
      }
      if let at = layout.divider {
        RoundedRectangle(cornerRadius: 1).fill(c.accent.opacity(0.45)).frame(width: 2, height: 24)
          .frame(width: CGFloat(SavedColours.Layout.dividerWidth), height: Self.dot)
          .offset(x: CGFloat(at.x), y: CGFloat(at.y))
      }
      Button(action: onAdd) {
        ZStack {
          Circle().stroke(c.inkFaint, style: StrokeStyle(lineWidth: 1.5, dash: [4, 4])).frame(width: 26, height: 26)
          Image(systemName: "plus").font(.system(size: 14, weight: .semibold)).foregroundStyle(c.inkMuted)
        }
        .frame(width: Self.dot, height: Self.dot)
        .contentShape(Circle())
      }
      .buttonStyle(.plain).contentShape(Rectangle())
      .accessibilityLabel(L("add_a_colour"))
      .offset(x: CGFloat(layout.add.x), y: CGFloat(layout.add.y))
    }
    .frame(maxWidth: .infinity, minHeight: CGFloat(layout.height), maxHeight: CGFloat(layout.height), alignment: .topLeading)
    // They fade in where they belong, once there's a width to lay them out in.
    .opacity(width > 0 ? 1 : 0)
    .animation(.easeOut(duration: 0.18), value: width > 0)
    .background(GeometryReader { g in Color.clear.onAppear { measured(g.size.width) }.onChange(of: g.size.width) { _, w in measured(w) } })
    .coordinateSpace(name: "colours")
  }

  private func measured(_ w: CGFloat) {
    var t = Transaction()
    t.disablesAnimations = true
    withTransaction(t) { width = w }
    if w > 0, !settled { DispatchQueue.main.async { settled = true } }
  }

  private func holdAndDrag(_ color: UInt32, home: CGPoint, layout: SavedColours.Layout) -> some Gesture {
    LongPressGesture(minimumDuration: 0.4)
      .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named("colours")))
      .onChanged { value in
        guard case .second(true, let drag) = value else { return }
        if dragging == nil {
          order = colors
          dragging = color
          moved = false
          dragFrom = CGPoint(x: home.x + Self.dot / 2, y: home.y + Self.dot / 2)
          dragAt = dragFrom
          UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        guard let drag else { return }
        dragAt = CGPoint(x: dragFrom.x + drag.translation.width, y: dragFrom.y + drag.translation.height)
        moved = moved || hypot(drag.translation.width, drag.translation.height) > 2
        let centres = order.indices.map { CGPoint(x: CGFloat(layout.colors[$0].x) + Self.dot / 2, y: CGFloat(layout.colors[$0].y) + Self.dot / 2) }
        if let over = order.indices.min(by: { hypot(centres[$0].x - dragAt.x, centres[$0].y - dragAt.y) < hypot(centres[$1].x - dragAt.x, centres[$1].y - dragAt.y) }),
          order[over] != color, hypot(centres[over].x - dragAt.x, centres[over].y - dragAt.y) < 24
        {
          order = SavedColours.moving(color, onto: order[over], in: order)
        }
      }
      .onEnded { _ in
        guard dragging == color else { return }
        dragging = nil
        if moved { onReorder(order) } else { removeTarget = color }
      }
  }
}

struct ColorDotFace: View {
  var color: Color
  var selected: Bool
  var size: CGFloat = 30
  @Environment(\.tali) private var c

  var body: some View {
    Circle().fill(color).overlay(Circle().stroke(c.isDark ? Color.white.opacity(0.35) : Color.black.opacity(0.13), lineWidth: 1))
      .frame(width: size, height: size)
      .padding(4)
      // Drawn inside the dot's frame: stroked on its edge, half the ring stuck out, and the first
      // colour's was cut off at the panel's side (the owner, 3 Dec 2026).
      .overlay(Circle().strokeBorder(c.accent, lineWidth: 2).opacity(selected ? 1 : 0))
      .animation(.spring(response: 0.25, dampingFraction: 0.8), value: selected)
      .contentShape(Circle())
  }
}

/// Android's `ColorPicker`: a saturation and brightness square plus a hue strip, and the colour's code,
/// which can be typed too (`ColourCodeField`). [onChange] fires when she lets go of either, or once a
/// typed code is whole; [onSave] adds the colour to her palette.
struct ColourPicker: View {
  var initial: UInt32
  var onChange: (UInt32) -> Void
  var onSave: (UInt32) -> Void
  @State private var hue: Double
  @State private var saturation: Double
  @State private var brightness: Double
  /// The colour itself until the square or the strip is touched: going through hue and back can be a step off.
  @State private var exact: UInt32?
  @FocusState private var typing: Bool
  @Environment(\.tali) private var c

  init(initial: UInt32, onChange: @escaping (UInt32) -> Void, onSave: @escaping (UInt32) -> Void) {
    self.initial = initial
    self.onChange = onChange
    self.onSave = onSave
    let (h, s, b) = Self.parts(initial)
    _hue = State(initialValue: h)
    _saturation = State(initialValue: s)
    _brightness = State(initialValue: b)
    _exact = State(initialValue: initial | 0xFF00_0000)
  }

  private static func parts(_ colour: UInt32) -> (hue: Double, saturation: Double, brightness: Double) {
    var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    UIColor(argb: Int32(bitPattern: colour | 0xFF00_0000)).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
    return (Double(h), Double(s), Double(b))
  }

  private var current: UInt32 {
    exact ?? UInt32(bitPattern: UIColor(hue: hue, saturation: saturation, brightness: brightness, alpha: 1).argb)
  }

  /// Shows [colour] as it is. A grey has no hue of its own: the strip stays where it is.
  private func show(_ colour: UInt32) {
    let (h, s, b) = Self.parts(colour)
    if s > 0 { hue = h }
    saturation = s
    brightness = b
    exact = colour | 0xFF00_0000
  }

  /// The square or the strip is being dragged: it's what they say now, and the keyboard goes.
  private func dragged() {
    exact = nil
    typing = false
  }

  var body: some View {
    VStack(spacing: 0) {
      GeometryReader { g in
        ZStack(alignment: .topLeading) {
          Color(hue: hue, saturation: 1, brightness: 1)
          LinearGradient(colors: [.white, .white.opacity(0)], startPoint: .leading, endPoint: .trailing)
          LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(alignment: .topLeading) {
          Circle().stroke(Color.white, lineWidth: 2.5).frame(width: 18, height: 18)
            .overlay(Circle().stroke(Color.black.opacity(0.33), lineWidth: 1).frame(width: 21, height: 21))
            .offset(x: saturation * g.size.width - 9, y: (1 - brightness) * g.size.height - 9)
        }
        .contentShape(Rectangle())
        .accessibilityElement()
        .accessibilityLabel(L("colour"))
        .accessibilityIdentifier("colour-square")
        .gesture(
          // Only the picker redraws while she drags; the pen takes the colour when she lets go.
          // Handing every move to the pen rebuilt and saved the whole notebook screen each frame
          // and dropped most of them (the owner, 30 Nov 2026).
          DragGesture(minimumDistance: 0).onChanged { v in
            dragged()
            saturation = min(max(v.location.x / g.size.width, 0), 1)
            brightness = 1 - min(max(v.location.y / g.size.height, 0), 1)
          }
          .onEnded { _ in onChange(current) })
      }
      .frame(height: 150)
      Spacer().frame(height: 12)
      GeometryReader { g in
        LinearGradient(colors: stride(from: 0.0, through: 1.0, by: 1.0 / 6).map { Color(hue: $0, saturation: 1, brightness: 1) }, startPoint: .leading, endPoint: .trailing)
          .clipShape(Capsule())
          .overlay(alignment: .leading) {
            let r = g.size.height / 2 + 1
            Circle().stroke(Color.white, lineWidth: 3).frame(width: r * 2, height: r * 2)
              .offset(x: min(max(hue * g.size.width, g.size.height / 2), g.size.width - g.size.height / 2) - r)
          }
          .contentShape(Rectangle())
          .gesture(
            DragGesture(minimumDistance: 0).onChanged { v in
              dragged()
              hue = min(max(v.location.x / g.size.width, 0), 1)
            }
            .onEnded { _ in onChange(current) })
      }
      .frame(height: 22)
      Spacer().frame(height: 14)
      HStack(spacing: 12) {
        Circle().fill(Color(argb: current)).overlay(Circle().stroke(c.line, lineWidth: 1)).frame(width: 34, height: 34)
        ColourCodeField(colour: current, typing: $typing) { colour in
          show(colour)
          onChange(colour)
        }
        Spacer(minLength: 0)
        // Its words a little smaller where a phone's panel has no room for them (French).
        ViewThatFits(in: .horizontal) {
          Button(L("save_colour")) { onSave(current) }.buttonStyle(PrimaryButtonStyle())
          Button(L("save_colour")) { onSave(current) }.buttonStyle(PrimaryButtonStyle(side: 10, fills: true))
        }
        .layoutPriority(1)
        .accessibilityIdentifier("save-colour")
      }
      .background(ShownWhole(typing: typing))
    }
    // Another colour picked beside it (the palette, another pen): it shows that one.
    .onChange(of: initial) { _, colour in
      guard colour | 0xFF00_0000 != current else { return }
      typing = false
      show(colour)
    }
  }
}

/// The colour's code with a pencil beside it (Android's `ColorCodeField`): a tap opens the keyboard to
/// type or paste another. It takes the colour ([onColour]) as soon as the code is whole; one left
/// unfinished goes back to the colour in use.
struct ColourCodeField: View {
  var colour: UInt32
  var typing: FocusState<Bool>.Binding
  var onColour: (UInt32) -> Void
  @State private var text = ""
  @State private var bottom: CGFloat = 0
  @Environment(\.typedInPanel) private var typedIn
  @Environment(\.tali) private var c

  var body: some View {
    HStack(spacing: 0) {
      Text("#").foregroundStyle(c.inkMuted)
      TextField("", text: $text)
        .foregroundStyle(c.ink).tint(c.accent)
        .focused(typing)
        .keyboardType(.asciiCapable).textInputAutocapitalization(.characters).autocorrectionDisabled()
        .submitLabel(.done)
        .onSubmit {
          // Three characters are short for six (F0A is FF00AA), once she says she's done.
          if let short = ColourCode.colour(ColourCode.whole(text)), short != colour { onColour(short) }
          typing.wrappedValue = false
        }
        .frame(width: 66)
        // Until it's being typed in, the tap is the whole field's: it picks out the whole code (in the
        // text itself it would only put the cursor among the letters).
        .allowsHitTesting(typing.wrappedValue)
        .accessibilityLabel(L("colour_code"))
        .accessibilityIdentifier("colour-code")
      Image(systemName: "pencil").font(.system(size: 14, weight: .semibold)).foregroundStyle(c.accent)
        .padding(.leading, 6).accessibilityHidden(true)
    }
    .font(TaliType.titleSmall)
    .padding(.leading, 12).padding(.trailing, 10)
    .frame(height: 40)
    .background(RoundedRectangle(cornerRadius: 12).fill(c.accentSoft))
    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(c.accent, lineWidth: 1.5).opacity(typing.wrappedValue ? 1 : 0))
    .contentShape(Rectangle())
    .onTapGesture { if !typing.wrappedValue { typing.wrappedValue = true } }
    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(PanelSpace.name)).maxY } action: { bottom = $0 }
    .onChange(of: typing.wrappedValue ? bottom : nil) { _, now in typedIn(now) }
    .onDisappear { typedIn(nil) }
    .onChange(of: colour, initial: true) { _, now in if !typing.wrappedValue { text = ColourCode.of(now) } }
    .onChange(of: typing.wrappedValue) { _, on in if !on { text = ColourCode.of(colour) } }
    .onChange(of: text) { _, now in
      guard typing.wrappedValue else { return }
      let kept = ColourCode.typed(now)
      if kept != now {
        text = kept
      } else if let whole = ColourCode.colour(kept), whole != colour {
        onColour(whole)
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { note in
      guard let field = note.object as? UITextField, field.text == text else { return }
      // Named, so opening it again puts this in the place of the last one.
      field.addAction(UIAction(identifier: .init("colour-code")) { act in if let f = act.sender as? UITextField { keepCode(f) } }, for: .editingChanged)
      // After the tap that opened it, which would put the cursor at its end.
      DispatchQueue.main.async { if typing.wrappedValue { field.selectAll(nil) } }
    }
  }

  /// What isn't a code's goes from the field at once: taken out in the next pass of the view (`onChange`),
  /// a character typed right after it was lost ("#1" quickly left nothing).
  private func keepCode(_ field: UITextField) {
    guard field.markedTextRange == nil, let now = field.text else { return }
    let kept = ColourCode.typed(now)
    guard kept != now else { return }
    let before = field.selectedTextRange.map { field.offset(from: field.beginningOfDocument, to: $0.start) } ?? now.count
    let at = min(kept.count, ColourCode.typed(String(now.prefix(before))).count)
    field.text = kept
    if let place = field.position(from: field.beginningOfDocument, offset: at) { field.selectedTextRange = field.textRange(from: place, to: place) }
    text = kept
  }
}

extension EnvironmentValues {
  /// Tells the panel how far down it (its own points) the bottom of what's being typed in is; nil: nothing is.
  @Entry var typedInPanel: (CGFloat?) -> Void = { _ in }
}

/// Behind a tool's panel, where it lies when it isn't moved up: says how far down the panel the
/// keyboard starts, or nil while there's none (a small floating one is moved out of the way by hand).
struct KeyboardTop: UIViewRepresentable {
  var changed: (CGFloat?) -> Void

  func makeUIView(context: Context) -> Probe { Probe() }

  func updateUIView(_ v: Probe, context: Context) { v.changed = changed }

  final class Probe: UIView {
    var changed: (CGFloat?) -> Void = { _ in }

    override init(frame: CGRect) {
      super.init(frame: frame)
      isUserInteractionEnabled = false
      let centre = NotificationCenter.default
      for name in [UIResponder.keyboardWillShowNotification, UIResponder.keyboardDidShowNotification, UIResponder.keyboardDidChangeFrameNotification] {
        centre.addObserver(self, selector: #selector(moved(_:)), name: name, object: nil)
      }
      centre.addObserver(self, selector: #selector(hidden), name: UIResponder.keyboardWillHideNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func hidden() { changed(nil) }

    @objc private func moved(_ note: Notification) {
      guard let window, let end = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue else { return }
      let frame = window.convert(end, from: window.screen.coordinateSpace)
      let docked = frame.maxY >= window.bounds.maxY - 1 && frame.width >= window.bounds.width * 0.6 && frame.minY < window.bounds.maxY
      changed(docked ? convert(frame, from: nil).minY : nil)
    }
  }
}
