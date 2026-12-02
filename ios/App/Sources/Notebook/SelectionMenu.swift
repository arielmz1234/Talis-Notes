import SwiftUI
import TaliCore

/// The menu over what's picked up (Android's `SelectionMenu`). Folded it shows only the everyday
/// actions: Crop first for a picture, Copy, Cut, Duplicate, Draw a box around it, Delete. The arrow
/// adds the rest in the same row, right after itself: Colour, Thickness, to front, to back, the two
/// mirrors, lock or unlock, Edit text, Save as shape. The row scrolls sideways when the screen is
/// too narrow for it. Colour and Thickness each open one drop-down under the row, as wide as it.
struct SelectionMenu: View {
  var info: SelectionInfo
  /// The widest the menu may be (the screen less a gap each side).
  var maxWidth: CGFloat
  /// ⋯ adds the rest of the buttons in the same row, right after itself.
  @Binding var more: Bool
  var onSaveShape: () -> Void = {}
  var onCrop: () -> Void = {}
  var onCommand: (CanvasCommand) -> Void
  @Environment(\.tali) private var c
  /// Colour or Thickness, dropped down under the row (one at a time).
  @State private var extra: Extra?
  @State private var thickness: Float = 2.5

  enum Extra { case colour, thickness }

  static let button: CGFloat = 44
  /// The hairline and the arrow after the folded buttons.
  static let arrow: CGFloat = 35
  static let padding: CGFloat = 6

  /// How wide the folded buttons are (copy to the arrow): the menu is placed by it, so opening
  /// keeps its left side and the arrow where they were and grows to the right.
  static func foldedWidth(_ info: SelectionInfo) -> CGFloat { CGFloat(info.croppable ? 6 : 5) * button + arrow }

  private static func restCount(_ info: SelectionInfo) -> Int {
    5 + (!info.hasImage || info.count > 1 ? 1 : 0) + (info.lineSize != nil ? 1 : 0) + (info.textId != nil ? 1 : 0) + (info.hasDrawing ? 1 : 0)
  }

  /// How wide the menu shows its row: all of it, or as much as the screen has room for (it scrolls).
  static func shownWidth(_ info: SelectionInfo, more: Bool, maxWidth: CGFloat) -> CGFloat {
    min(foldedWidth(info) + (more ? CGFloat(restCount(info)) * button : 0), max(maxWidth - 2 * padding, 120))
  }

  private var rowWidth: CGFloat { Self.foldedWidth(info) + (more ? CGFloat(Self.restCount(info)) * Self.button : 0) }
  private var shownWidth: CGFloat { Self.shownWidth(info, more: more, maxWidth: maxWidth) }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Group {
        // The row scrolls sideways only when the screen is too narrow for it.
        if rowWidth > shownWidth {
          ScrollView(.horizontal, showsIndicators: false) { row }
            .frame(width: shownWidth, height: Self.button)
            .accessibilityIdentifier("selection-row")
        } else {
          row
        }
      }
      if more, let extra {
        Group {
          switch extra {
          case .colour: colours
          case .thickness: thicknessRow
          }
        }
        .frame(width: shownWidth)
        .padding(.top, 2).padding(.bottom, 4)
        .transition(.opacity)
      }
    }
    .padding(.horizontal, Self.padding).padding(.vertical, 4)
    .cloudSurface(radius: 22, crown: .softEdge)
    .onChange(of: info.count) { _, _ in
      more = false
      extra = nil
    }
    .onChange(of: info.lineSize, initial: true) { _, size in thickness = size ?? thickness }
  }

  private var row: some View {
    HStack(spacing: 0) {
      folded
      if more { rest.transition(.opacity) }
    }
    .frame(width: rowWidth, height: Self.button, alignment: .leading)
    .clipped()
  }

  private var folded: some View {
    HStack(spacing: 0) {
      // A picture: cropping first, as it's what's most often wanted right after adding one.
      if info.croppable { ToolIcon(system: "crop", label: L("crop"), action: onCrop).accessibilityIdentifier("selection-crop") }
      ToolIcon(system: "doc.on.doc", label: L("copy_hold_anywhere_to_paste_it")) { onCommand(.copySelection) }.accessibilityIdentifier("selection-copy")
      ToolIcon(system: "scissors", label: L("cut_hold_anywhere_to_paste_it")) { onCommand(.cutSelection) }.accessibilityIdentifier("selection-cut")
      ToolIcon(system: "plus.square.on.square", label: L("duplicate")) { onCommand(.duplicateSelection) }.accessibilityIdentifier("selection-duplicate")
      // A rectangle round it, drawn with the pen in use.
      ToolIcon(system: "square", label: L("draw_a_box_around_it")) { onCommand(.boxSelection) }.accessibilityIdentifier("selection-box")
      ToolIcon(system: "trash", label: L("delete")) { onCommand(.deleteSelection) }.accessibilityIdentifier("selection-delete")
      Rectangle().fill(c.line).frame(width: 1, height: 24).padding(.horizontal, 2)
      // Like the toolbar's chevron: > opens the rest to its right, and turns round into < to fold them away.
      Button {
        withAnimation(Ease.outStrong(duration: 0.22)) {
          more.toggle()
          extra = nil
        }
      } label: {
        Image(systemName: "chevron.right").font(.system(size: 15, weight: .semibold)).foregroundStyle(c.inkMuted)
          .rotationEffect(.degrees(more ? 180 : 0)).frame(width: 30, height: 44).contentShape(Rectangle())
      }
      .buttonStyle(.plain).contentShape(Rectangle())
      .accessibilityLabel(more ? L("fewer_options") : L("more_options"))
      .accessibilityIdentifier("selection-more")
    }
    .frame(width: Self.foldedWidth(info), alignment: .leading)
  }

  /// The rest of what the menu has, as plain buttons; colour and thickness each open their own row.
  private var rest: some View {
    HStack(spacing: 0) {
      if !info.hasImage || info.count > 1 { toggleIcon("paintpalette", L("colour"), .colour).accessibilityIdentifier("selection-colour") }
      if info.lineSize != nil { toggleIcon("lineweight", L("thickness"), .thickness).accessibilityIdentifier("selection-thickness") }
      // Material's flip-to-front and flip-to-back, as on Android.
      materialIcon(.flipToFront, L("bring_to_front")) { onCommand(.arrangeSelection(true)) }.accessibilityIdentifier("selection-front")
      materialIcon(.flipToBack, L("send_to_back")) { onCommand(.arrangeSelection(false)) }.accessibilityIdentifier("selection-back")
      // Writing and shapes flip; pictures and text keep facing the right way.
      drawnIcon(.mirrorLeftRight, L("mirror_left_to_right")) { onCommand(.mirrorSelection(true)) }.accessibilityIdentifier("selection-mirror-h")
      drawnIcon(.mirrorUpsideDown, L("mirror_upside_down")) { onCommand(.mirrorSelection(false)) }.accessibilityIdentifier("selection-mirror-v")
      // Locked things stay put: the lasso, taps and the eraser leave them alone.
      ToolIcon(system: info.locked ? "lock.open" : "lock", label: info.locked ? L("unlock") : L("lock_in_place")) { onCommand(.lockSelection) }
        .accessibilityIdentifier("selection-lock")
      if let id = info.textId {
        ToolIcon(system: "square.and.pencil", label: L("edit_text")) { onCommand(.editText(id)) }.accessibilityIdentifier("selection-edit-text")
      }
      if info.hasDrawing { ToolIcon(system: "sparkles", label: L("save_as_shape"), action: onSaveShape).accessibilityIdentifier("save-as-shape") }
    }
  }

  /// The selection's colour: the dots spread evenly across the menu's width, wrapping into
  /// lined-up columns only when they don't fit.
  private var colours: some View {
    let palette = Palettes.shared.saved
    let perRow = min(max(Int(shownWidth / 38), 1), max(palette.count, 1))
    let rows = stride(from: 0, to: palette.count, by: perRow).map { Array(palette[$0..<min($0 + perRow, palette.count)]) }
    return VStack(spacing: 0) {
      ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
        HStack(spacing: 0) {
          ForEach(row, id: \.self) { col in
            ColorDot(color: Color(argb: col), selected: info.color.map { $0 | 0xFF00_0000 == col | 0xFF00_0000 } ?? false, size: 28) { onCommand(.recolourSelection(col)) }
              .frame(maxWidth: .infinity)
              .accessibilityIdentifier("selection-colour-\(palette.firstIndex(of: col) ?? 0)")
          }
          // Keep the columns lined up on a shorter last row.
          ForEach(0..<(perRow - row.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity).frame(height: 1) }
        }
      }
    }
  }

  /// Thickness and line style of the writing and shapes picked up: side by side when the menu is
  /// wide enough, else one above the other. The drawing follows the slider as it moves; the change
  /// is saved (one undo step) when it's let go.
  private var thicknessRow: some View {
    let slider = HStack(spacing: 0) {
      StepSlider(value: Binding(get: { thickness }, set: { v in
        thickness = v
        onCommand(.previewThickness(v))
      }), range: 0.5...40, step: thicknessStep) {
        onCommand(.thickenSelection(thickness))
      }
      Text(thicknessLabel(thickness)).font(TaliType.titleSmall).foregroundStyle(c.ink).frame(width: 40).padding(.leading, 8)
    }
    let styles = CompactLineStylePicker(selected: info.line ?? "SOLID") { onCommand(.lineSelection($0)) }
    return Group {
      if info.line == nil {
        slider
      } else if shownWidth >= 500 {
        HStack(spacing: 8) {
          slider.frame(maxWidth: .infinity)
          styles.frame(maxWidth: .infinity)
        }
      } else {
        VStack(spacing: 2) {
          slider
          styles
        }
      }
    }
    .padding(.leading, 4)
  }

  private func toggleIcon(_ icon: String, _ label: String, _ kind: Extra) -> some View {
    Button {
      withAnimation(Ease.outStrong(duration: 0.2)) { extra = extra == kind ? nil : kind }
    } label: {
      Image(systemName: icon).font(.system(size: 19)).foregroundStyle(extra == kind ? c.accent : c.ink)
        .frame(width: 44, height: 44)
        .background { if extra == kind { RoundedRectangle(cornerRadius: 14).fill(c.accentSoft) } }
        .contentShape(Rectangle())
    }
    .buttonStyle(PressStyle(scale: 0.9))
    .accessibilityLabel(label)
  }

  private func materialIcon(_ icon: MaterialIcon, _ label: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      MaterialIconView(icon: icon, color: c.ink, size: 22).frame(width: 44, height: 44).contentShape(Rectangle())
    }
    .buttonStyle(PressStyle(scale: 0.9))
    .accessibilityLabel(label)
  }

  private func drawnIcon(_ kind: SelectIcon.Kind, _ label: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      SelectIcon(kind: kind, color: c.ink, size: 22).frame(width: 44, height: 44).contentShape(Rectangle())
    }
    .buttonStyle(PressStyle(scale: 0.9))
    .accessibilityLabel(label)
  }
}

/// The selection menu over the page (Android's `SelectionMenu` layout): above what's picked up if
/// there's room under the toolbars, else below it, else just inside its top edge. It's placed by the
/// width of its folded buttons, so opening keeps its left side and the arrow where they were and
/// grows to the right.
///
/// The menu is drawn by SwiftUI but placed by UIKit: the canvas moves it in the same frame it
/// scrolls or zooms the page (`SelectionPlace.rect`), as Android's menu is laid out in the same
/// frame as its canvas. Placed by SwiftUI, it came a frame late and its moves were eased with the
/// selection's updates, so it trailed the page and shook (the owner's video, 2 Dec 2026).
struct SelectionMenuLayer: View {
  var info: SelectionInfo
  var place: SelectionPlace
  var narrow: Bool
  /// The safe area under the screen's content, which this layer reaches past.
  var bottomInset: CGFloat = 0
  var onSaveShape: () -> Void = {}
  var onCrop: () -> Void = {}
  var onCommand: (CanvasCommand) -> Void

  var body: some View {
    GeometryReader { geo in
      let origin = geo.frame(in: .global).origin
      let rect = info.rect.offsetBy(dx: -origin.x, dy: -origin.y)
      // Where what's picked up is, for VoiceOver (the frame itself is drawn on the canvas).
      Color.clear.frame(width: max(rect.width, 1), height: max(rect.height, 1)).offset(x: rect.minX, y: rect.minY)
        .accessibilityElement().accessibilityLabel(info.rotatable ? L("drag_to_move_corner_dot_to") : L("drag_to_move_corner_dot_to_2"))
        .accessibilityIdentifier("selection-frame")
        .allowsHitTesting(false)
      SelectionMenuHost(
        info: info, place: place, narrow: narrow, bottomInset: bottomInset,
        onSaveShape: onSaveShape, onCrop: onCrop, onCommand: onCommand)
    }
  }
}

/// Holds the menu's SwiftUI view in a UIKit view the canvas can move without SwiftUI laying out.
private struct SelectionMenuHost: UIViewRepresentable {
  var info: SelectionInfo
  var place: SelectionPlace
  var narrow: Bool
  var bottomInset: CGFloat
  var onSaveShape: () -> Void
  var onCrop: () -> Void
  var onCommand: (CanvasCommand) -> Void

  func makeUIView(context: Context) -> SelectionMenuView {
    let v = SelectionMenuView()
    place.view = v
    return v
  }

  func updateUIView(_ v: SelectionMenuView, context: Context) {
    place.view = v
    place.info = info
    place.narrow = narrow
    place.bottomInset = bottomInset
    let maxWidth = max(v.bounds.width - 2 * SelectionPlace.gap, 0)
    v.host.rootView = AnyView(
      SelectionMenuContent(
        info: info, place: place, maxWidth: maxWidth > 0 ? maxWidth : 600,
        onSaveShape: onSaveShape, onCrop: onCrop, onCommand: onCommand)
      .environment(\.self, context.environment))
    place.apply()
  }

  static func dismantleUIView(_ v: SelectionMenuView, coordinator: ()) {
    v.place?.view = nil
  }
}

/// The menu itself, at the top-left of its host view, telling the placer how big it is.
private struct SelectionMenuContent: View {
  var info: SelectionInfo
  var place: SelectionPlace
  var maxWidth: CGFloat
  var onSaveShape: () -> Void
  var onCrop: () -> Void
  var onCommand: (CanvasCommand) -> Void
  @State private var more = false

  var body: some View {
    let width = SelectionMenu.shownWidth(info, more: more, maxWidth: maxWidth) + 2 * SelectionMenu.padding
    SelectionMenu(info: info, maxWidth: maxWidth, more: $more, onSaveShape: onSaveShape, onCrop: onCrop, onCommand: onCommand)
      .frame(width: width, alignment: .leading)
      .fixedSize(horizontal: false, vertical: true)
      .onGeometryChange(for: CGSize.self) { $0.size } action: { place.menuSize = $0 }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }
}

/// A see-through layer the size of the screen: only the menu takes touches.
final class SelectionMenuView: UIView {
  let host = UIHostingController(rootView: AnyView(EmptyView()))
  weak var place: SelectionPlace?

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .clear
    host.view.backgroundColor = .clear
    host.safeAreaRegions = []
    addSubview(host.view)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func layoutSubviews() {
    super.layoutSubviews()
    if host.view.bounds.size != bounds.size { host.view.bounds = CGRect(origin: .zero, size: bounds.size) }
    place?.apply()
  }

  /// Where the menu is now, in this view.
  var menuFrame: CGRect {
    let size = place?.menuSize ?? .zero
    let c = host.view.center
    return CGRect(x: c.x - bounds.width / 2, y: c.y - bounds.height / 2, width: size.width, height: size.height)
  }

  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    guard menuFrame.insetBy(dx: -4, dy: -4).contains(point) else { return nil }
    let hit = super.hitTest(point, with: event)
    return hit === self ? nil : hit
  }
}

/// Where what's picked up is on screen, and the menu placed by it. The canvas sets [rect] every
/// frame the page scrolls or zooms; the menu moves right then, in the same frame as the page.
final class SelectionPlace: ObservableObject {
  static let gap: CGFloat = 14
  /// What's picked up, in window coordinates.
  var rect: CGRect = .zero { didSet { if rect != oldValue { apply() } } }
  var menuSize: CGSize = .zero { didSet { if menuSize != oldValue { apply() } } }
  var info: SelectionInfo?
  var narrow = false
  var bottomInset: CGFloat = 0
  weak var view: SelectionMenuView? { didSet { view?.place = self } }

  func apply() {
    guard let view, let info, view.bounds.width > 0 else { return }
    let r = view.convert(rect.isEmpty ? info.rect : rect, from: nil)
    let size = view.bounds.size
    let gap = Self.gap
    let height = menuSize.height > 0 ? menuSize.height : 52
    let width = menuSize.width > 0 ? menuSize.width : SelectionMenu.foldedWidth(info) + 2 * SelectionMenu.padding
    let topLimit: CGFloat = narrow ? 196 : 128
    // On a narrow screen the menu reaches the page and zoom chips in the bottom corner, which lie
    // over it: it keeps above them. They sit inside the safe area; this layer reaches the screen's edge.
    let bottomLimit = size.height - height - gap - (narrow ? 44 + bottomInset : 0)
    let above = r.minY - height - gap
    // The rotate handle hangs under the selection: the menu, when it goes below, leaves room for it.
    let below = r.maxY + gap + (info.rotatable ? 48 : 0)
    let placed = above >= topLimit ? above : (below <= bottomLimit ? below : max(r.minY + gap, topLimit))
    let y = min(placed, max(bottomLimit, topLimit))
    let x = min(max(r.midX - (SelectionMenu.foldedWidth(info) + 2 * SelectionMenu.padding) / 2, gap), max(size.width - width - gap, gap))
    // Whole points, so the menu doesn't shimmer as it moves by fractions.
    let scale = view.window?.screen.scale ?? 2
    let px = (x * scale).rounded() / scale, py = (y * scale).rounded() / scale
    let center = CGPoint(x: px + size.width / 2, y: py + size.height / 2)
    guard view.host.view.center != center else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    view.host.view.center = center
    CATransaction.commit()
  }
}

/// "Paste" at the place she held (Android's `PasteBubble`): above it, or below it near the top.
struct PasteBubble: View {
  var at: CGPoint
  var onPaste: () -> Void
  @Environment(\.tali) private var c

  var body: some View {
    GeometryReader { geo in
      let origin = geo.frame(in: .global).origin
      let count = Clipboard.items.count
      let y = at.y - origin.y
      Button(action: onPaste) {
        Label(count == 1 ? L("paste") : L("paste_n_items", count), systemImage: "doc.on.clipboard").font(TaliType.labelLarge).foregroundStyle(c.ink)
          .padding(.horizontal, 16).frame(height: 44)
          .cloudSurface(radius: 22, crown: .little, shadowDepth: 5)
      }
      .buttonStyle(PressStyle())
      .accessibilityIdentifier("paste")
      .position(x: min(max(at.x - origin.x, 70), max(geo.size.width - 70, 70)), y: y - 44 >= 96 ? y - 44 : y + 44)
      .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .bottom)))
    }
  }
}

/// A short message near the bottom that fades after a few seconds (Android's hint).
struct HintPill: View {
  var text: String
  @Environment(\.tali) private var c

  var body: some View {
    Text(text).font(TaliType.bodyMedium).foregroundStyle(c.ink)
      .padding(.horizontal, 18).padding(.vertical, 11)
      .cloudSurface(radius: 20, crown: .center, shadowDepth: 5)
      .transition(.opacity.combined(with: .offset(y: 10)))
  }
}

