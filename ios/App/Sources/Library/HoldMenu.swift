import SwiftUI
import UIKit
import TaliCore

/// A notebook's hold menu (Android's card menu): the app's own small card beside the notebook,
/// instead of the system's, which dimmed the screen and lifted a second copy of the card over the first.
/// In the Glass style it sits on iOS's own glass popover.
struct HoldMenu<Content: View, Side: View>: View {
  @ViewBuilder var content: Content
  /// What goes beside [content] when there isn't room for one column (the colours and Delete).
  @ViewBuilder var side: Side
  @Environment(\.tali) private var c
  /// The highlight that glides from row to row as the finger slides along the menu (`MenuSlide`).
  @Namespace private var glide
  /// A phone on its side: the menu goes in two columns side by side from the start.
  @Environment(\.verticalSizeClass) private var vertical
  /// How wide it may be, when what it opens beside leaves less than the usual width.
  @Environment(\.holdMenuRoom) private var room
  private var oneWide: CGFloat { min(280, room) }
  private var twoWide: (CGFloat, CGFloat) {
    let half = (room - 33) / 2
    return (min(240, half), min(272, half))
  }

  init(@ViewBuilder content: () -> Content, @ViewBuilder side: () -> Side) {
    self.content = content()
    self.side = side()
  }

  var body: some View {
    // The menu is never cut off (the owner, 6 Dec 2026: an iPhone on its side showed half of it,
    // scrolled): one column if it fits, else two side by side, else two with tighter rows. Scrolling
    // is only the last resort.
    // On a phone on its side the two columns come first: the one tall column fitted the screen but
    // not the room above a card in the bottom row, and the popover was cut at the top there (the
    // owner, 6 Dec 2026). Two short columns fit above, below or beside any card.
    ViewThatFits(in: .vertical) {
      if vertical == .compact, Side.self != EmptyView.self {
        wide(dense: false)
        wide(dense: true)
      }
      column(dense: false).frame(width: oneWide)
      if Side.self != EmptyView.self {
        wide(dense: false)
        wide(dense: true)
      }
      column(dense: true).frame(width: oneWide)
      ScrollView { column(dense: true) }.frame(width: oneWide)
    }
    // The popover asks for the menu's size with no room given, so ViewThatFits answered with the one
    // column's width and then laid the two columns into it: the actions slid off the left and the
    // colours were cut (the owner's iPhone on its side, 6 Dec 2026). Lay it out in the room the
    // window really has, and tell the popover that size.
    .modifier(InWindowRoom())
    .environment(\.tali, c)
    .presentationCompactAdaptation(.popover)
    .popoverSurface(c.surface, dark: c.isDark)
  }

  private func column(dense: Bool) -> some View {
    VStack(alignment: .leading, spacing: 0) { content; side }
      .padding(.horizontal, 8).padding(.vertical, dense ? 4 : 8)
      .environment(\.holdMenuDense, dense)
      .environment(\.holdMenuGroup, glide)
      .slidingHighlight(glide, selected: MenuSlide.shared.lit.map { AnyHashable($0) }, fill: .color(c.accentSoft), corner: 12)
  }

  private func wide(dense: Bool) -> some View {
    HStack(alignment: .top, spacing: 8) {
      VStack(alignment: .leading, spacing: 0) { content }.frame(width: twoWide.0)
      Rectangle().fill(c.line).frame(width: 1).padding(.vertical, 6)
      VStack(alignment: .leading, spacing: 0) { side }.frame(width: twoWide.1)
    }
    .fixedSize(horizontal: false, vertical: true)
    .padding(.horizontal, 8).padding(.vertical, dense ? 4 : 8)
    .environment(\.holdMenuDense, dense)
    .environment(\.holdMenuGroup, glide)
    .slidingHighlight(glide, selected: MenuSlide.shared.lit.map { AnyHashable($0) }, fill: .color(c.accentSoft), corner: 12)
  }
}

/// Lays its content out in the room the window has for a popover (less the safe area and the popover's
/// own margins and arrow), whatever size it's asked for, and reports the size that gives.
private struct InWindowRoom: ViewModifier {
  func body(content: Content) -> some View {
    RoomLayout(room: Self.room()) { content }
  }

  @MainActor static func room() -> CGSize {
    let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
    guard let window else { return CGSize(width: 600, height: 700) }
    let b = window.bounds.size, i = window.safeAreaInsets
    return CGSize(width: max(200, b.width - i.left - i.right - 32), height: max(160, b.height - i.top - i.bottom - 44))
  }
}

private struct RoomLayout: SwiftUI.Layout {
  var room: CGSize

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    guard let only = subviews.first else { return .zero }
    let size = only.sizeThatFits(ProposedViewSize(room))
    return CGSize(width: min(size.width, room.width), height: min(size.height, room.height))
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    guard let only = subviews.first else { return }
    only.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: ProposedViewSize(room))
  }
}

extension HoldMenu where Side == EmptyView {
  init(@ViewBuilder content: () -> Content) {
    self.init(content: content, side: { EmptyView() })
  }
}

extension EnvironmentValues {
  /// A hold menu laid out tight to fit a short screen: its rows are lower.
  @Entry var holdMenuDense = false
  @Entry var holdMenuRoom: CGFloat = 1000
}

/// Sliding along a hold menu with the finger still down from the hold, as iOS's own menus do: the
/// row under the finger lights up (the highlight glides between them), and lifting the finger there
/// chooses it. The list's hold (`holdsCards`) keeps the finger, so it tells this where it is; the
/// rows say where they are on the screen (`slideRow`).
@MainActor @Observable
final class MenuSlide {
  static let shared = MenuSlide()

  /// The row under the finger.
  private(set) var lit: String?

  private struct Row {
    /// Read through UIKit when asked (in the window's coordinates, as the finger is): SwiftUI's
    /// global frames didn't match the window's on a device held sideways.
    weak var view: UIView?
    var fallback: CGRect
    var action: () -> Void
    var frame: CGRect {
      guard let view, view.window != nil else { return fallback }
      return view.convert(view.bounds, to: view.window)
    }
  }
  @ObservationIgnored private var rows: [String: Row] = [:]

  func place(_ id: String, frame: CGRect, action: @escaping () -> Void) {
    rows[id] = Row(view: rows[id]?.view, fallback: frame, action: action)
  }

  func attach(_ id: String, view: UIView) {
    if rows[id] != nil { rows[id]?.view = view } else { rows[id] = Row(view: view, fallback: .null, action: {}) }
  }

  func remove(_ id: String) {
    rows[id] = nil
    if lit == id { lit = nil }
  }

  /// Whether [p] (in the window) is on the menu: a row, or between them.
  func onMenu(_ p: CGPoint) -> Bool {
    guard !rows.isEmpty else { return false }
    let all = rows.values.reduce(CGRect.null) { $0.union($1.frame) }
    return all.insetBy(dx: -10, dy: -10).contains(p)
  }

  /// Whether [p] has gone well off the menu: a finger that slid onto it and on past it carries the card.
  func leftMenu(_ p: CGPoint) -> Bool {
    guard !rows.isEmpty else { return false }
    let all = rows.values.reduce(CGRect.null) { $0.union($1.frame) }
    return !all.insetBy(dx: -40, dy: -40).contains(p)
  }

  func slide(to p: CGPoint) {
    let now = rows.first { $0.value.frame.contains(p) }?.key
    guard now != lit else { return }
    lit = now
    if now != nil { UISelectionFeedbackGenerator().selectionChanged() }
  }

  /// The finger lifted: the row under it is chosen.
  func release() {
    let id = lit
    lit = nil
    if let id, let row = rows[id] { row.action() }
  }

  func clear() { lit = nil }

  /// Whether a hold menu's rows are on screen.
  var shown: Bool { !rows.isEmpty }
}

extension EnvironmentValues {
  @Entry var holdMenuGroup: Namespace.ID? = nil
}

extension View {
  /// A hold menu's row (or colour) [id] that the finger can slide onto; lifting there does [action].
  func slideRow(_ id: String, action: @escaping () -> Void) -> some View { modifier(SlideRow(id: id, action: action)) }
}

private struct SlideRow: ViewModifier {
  let id: String
  let action: () -> Void
  @Environment(\.holdMenuGroup) private var group

  func body(content: Content) -> some View {
    let placed = content
      .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { MenuSlide.shared.place(id, frame: $0, action: action) }
      .background(SlideRowProbe(id: id))
      .onDisappear { MenuSlide.shared.remove(id) }
    if let group { placed.slidingOption(id, in: group) } else { placed }
  }
}

/// A plain UIKit view behind a hold menu's row, so `MenuSlide` can ask UIKit where the row is.
private struct SlideRowProbe: UIViewRepresentable {
  let id: String

  func makeUIView(context: Context) -> UIView {
    let v = UIView()
    v.isUserInteractionEnabled = false
    return v
  }

  func updateUIView(_ v: UIView, context: Context) {
    let id = id
    DispatchQueue.main.async { MenuSlide.shared.attach(id, view: v) }
  }
}

/// A popover's own background: left to the system (Liquid Glass) in the Glass style.
struct PopoverBackground: ViewModifier {
  var surface: Color
  var dark: Bool
  @AppStorage(GlassLook.key) private var glass = true
  @Environment(\.glassHere) private var glassHere
  @Environment(\.glassOverPage) private var overPage
  func body(content: Content) -> some View {
    // The popover takes the light or dark of the colours inside it (PopoverTint): in a notebook in
    // dark mode the bars are light, and Quick open's glass came out dark grey under their dark words
    // and pale grey dates (the owner, 8 Dec 2026).
    Group {
      if glass && glassHere && GlassLook.available {
        // Over a page the system's dark glass is too pale to read on (and an open one doesn't turn dark
        // with dark paper), so the menu's own colour lies over it, its arrow included.
        content.background((dark && overPage ? surface.opacity(0.9) : .clear).ignoresSafeArea())
      } else { content.presentationBackground(surface) }
    }
    .background(PopoverTint(color: UIColor(surface), dark: dark, solid: dark && overPage).frame(width: 0, height: 0))
  }
}

extension View {
  /// The popover's background: the system's glass in the Glass style, else [surface].
  func popoverSurface(_ surface: Color, dark: Bool) -> some View { modifier(PopoverBackground(surface: surface, dark: dark)) }
}

/// One action in a hold menu: an icon and its name; a warning one in red.
struct HoldMenuRow: View {
  var icon: String
  var label: String
  var warning = false
  /// Off: the row is there, faint, and does nothing.
  var enabled = true
  var action: () -> Void
  @Environment(\.tali) private var c
  @Environment(\.holdMenuDense) private var dense

  var body: some View {
    if enabled { row.slideRow(label, action: action) } else { row.opacity(0.4).disabled(true) }
  }

  private var row: some View {
    Button(action: action) {
      HStack(spacing: 12) {
        Image(systemName: icon).font(.system(size: 16)).foregroundStyle(warning ? c.danger : c.inkMuted).frame(width: 20)
        Text(label).font(TaliType.bodyMedium).foregroundStyle(warning ? c.danger : c.ink).lineLimit(1).minimumScaleFactor(0.75)
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 8).frame(minHeight: dense ? 34 : 42).contentShape(Rectangle())
    }
    .buttonStyle(HoldRowButtonStyle())
    .accessibilityLabel(label)
  }
}

struct HoldRowButtonStyle: ButtonStyle {
  @Environment(\.tali) private var c
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .background(RoundedRectangle(cornerRadius: 10).fill(configuration.isPressed ? c.accentSoft.opacity(0.7) : .clear))
  }
}

/// Whether the press that's ending was a hold: the tap that can still fire as the finger lifts after
/// a hold asks, and is dropped (it opened the notebook that was held, now and then). Also whether a
/// hold menu is open or has just closed: the tap outside that closes it only closes it, and doesn't go
/// on to open the notebook or folder under the finger (the owner, 2 Dec 2026).
@MainActor
enum HoldTracker {
  static var held = false
  private static var openMenus: Set<String> = []
  private static var closedAt = Date.distantPast

  /// A hold menu ([key]: which list's) opened or closed.
  static func menu(_ key: String, open: Bool) {
    if open {
      openMenus.insert(key)
    } else if openMenus.remove(key) != nil {
      closedAt = Date()
    }
  }

  /// A menu is open, or closed so recently that this tap is the one that closed it.
  static var menuInTheWay: Bool { !openMenus.isEmpty || Date().timeIntervalSince(closedAt) < 0.5 }

  /// True once after a hold, for the tap at the end of the same press; and for a tap that closed a menu.
  static func takeHold() -> Bool {
    defer { held = false }
    return held || menuInTheWay
  }
}

/// Holding a card in a scrolling list (Android's long press): one UIKit long press on the list's own
/// scroll view, which finds the card under the finger by where the cards are on screen. A hold
/// gesture on every card stopped the list from scrolling (SwiftUI's `LongPressGesture`, and UIKit
/// recognizers attached to the cards alike, the owner, 2 Dec 2026); one on the scroll view never
/// does: it waits 0.45 s, gives up as soon as the finger moves, and runs alongside the scroll.
///
/// Cards are placed in the list's own coordinates (`HoldSpots.space`, the scrolling content), and the
/// finger is read in the same ones. Places on the screen went stale: SwiftUI doesn't report a card's
/// place again as the list scrolls, so after any scroll a hold found the card that used to be under
/// the finger, or none (seen on the simulator, 3 Dec 2026: holding Lab report opened Exam revision's
/// menu). Places in the list only change when the list is laid out again, which is reported.
@MainActor
final class HoldSpots {
  /// The scrolling content's coordinate space, set by `holdsCards`.
  static let space = "hold-cards"

  /// Where each card is in the list (the scrolling content). Kept when a card's view goes: a lazy
  /// grid can bring a card's new view in before or after the old one leaves, and forgetting the place
  /// as the old one left lost a card that was still there (a hold on it did nothing, 2 Dec 2026).
  private var frames: [AnyHashable: CGRect] = [:]
  /// How many of each card's views are on screen; only those count for a hold. A card that's gone
  /// (another folder shown, scrolled away) kept its old place, and a hold there found it instead of
  /// the card now in that spot (the owner held a folder and got the notebook's menu).
  private var shown: [AnyHashable: Int] = [:]

  func placed(_ id: AnyHashable, _ r: CGRect) { frames[id] = r }
  /// Where [id] is in the list.
  func frame(of id: AnyHashable) -> CGRect? { frames[id] }
  func appeared(_ id: AnyHashable) { shown[id, default: 0] += 1 }
  func left(_ id: AnyHashable) {
    let n = (shown[id] ?? 1) - 1
    shown[id] = n <= 0 ? nil : n
  }

  /// The cards on screen that [allowed] takes, with where each is in the list.
  func live(allowed: (AnyHashable) -> Bool) -> [(id: AnyHashable, frame: CGRect)] {
    frames.filter { shown[$0.key] != nil && allowed($0.key) }.map { (id: $0.key, frame: $0.value) }
  }

  /// The card under [p] (the one whose middle is nearest, if two overlap); else the nearest within a
  /// few points when the finger is just off its edge. Only cards on screen, and only those [allowed]
  /// takes (the cards the list shows now).
  func card(at p: CGPoint, reach: CGFloat = 6, allowed: (AnyHashable) -> Bool = { _ in true }) -> AnyHashable? {
    let live = frames.filter { shown[$0.key] != nil && allowed($0.key) }
    func dist(_ r: CGRect) -> CGFloat { hypot(r.midX - p.x, r.midY - p.y) }
    if let hit = live.filter({ $0.value.contains(p) }).min(by: { dist($0.value) < dist($1.value) }) { return hit.key }
    return live.filter { $0.value.insetBy(dx: -reach, dy: -reach).contains(p) }.min { dist($0.value) < dist($1.value) }?.key
  }
}

extension View {
  /// This card can be held: [spots] knows where it is.
  func holdSpot(_ id: some Hashable, in spots: HoldSpots) -> some View {
    onGeometryChange(for: CGRect.self) { $0.frame(in: .named(HoldSpots.space)) } action: { spots.placed(AnyHashable(id), $0) }
      .onAppear { spots.appeared(AnyHashable(id)) }
      .onDisappear { spots.left(AnyHashable(id)) }
  }

  /// Put on the content of a scrolling list: holding one of its cards calls [onHold] with the card.
  /// [allowed] says which cards the list shows now.
  ///
  /// With [carry]: a held card that [carries] names can be carried on (`Carry.swift`), and the cards
  /// [drops] names take carried ones.
  func holdsCards(
    _ spots: HoldSpots, allowed: @escaping (AnyHashable) -> Bool = { _ in true },
    carry: LibraryCarry? = nil, fromSidebar: Bool = false,
    carries: @escaping (AnyHashable) -> LibraryDrag.Item? = { _ in nil },
    drops: @escaping (AnyHashable) -> DropTarget? = { _ in nil },
    edges: DropEdges = .none, afterOK: @escaping (AnyHashable) -> Bool = { _ in true },
    onCarry: @escaping () -> Void = {},
    onHold: @escaping (AnyHashable) -> Void
  ) -> some View {
    // The installer's view is exactly the content's size and place, so a point in it is a point in
    // the content's coordinate space.
    background(
      HoldInstaller(
        spots: spots, allowed: allowed, carry: carry, fromSidebar: fromSidebar, carries: carries, drops: drops, edges: edges, afterOK: afterOK,
        onCarry: onCarry, onHold: onHold
      )
      .allowsHitTesting(false)
    )
    .coordinateSpace(.named(HoldSpots.space))
  }
}

private struct HoldInstaller: UIViewRepresentable {
  var spots: HoldSpots
  var allowed: (AnyHashable) -> Bool
  var carry: LibraryCarry?
  var fromSidebar: Bool
  var carries: (AnyHashable) -> LibraryDrag.Item?
  var drops: (AnyHashable) -> DropTarget?
  var edges: DropEdges
  var afterOK: (AnyHashable) -> Bool
  var onCarry: () -> Void
  var onHold: (AnyHashable) -> Void

  func makeUIView(context: Context) -> Probe { Probe() }

  func updateUIView(_ v: Probe, context: Context) {
    v.spots = spots
    v.allowed = allowed
    v.carry = carry
    v.fromSidebar = fromSidebar
    v.carries = carries
    v.drops = drops
    v.edges = edges
    v.afterOK = afterOK
    v.onCarry = onCarry
    v.onHold = onHold
    v.install()
    v.registerDrops()
  }

  final class Probe: UIView, UIGestureRecognizerDelegate {
    var spots: HoldSpots?
    var allowed: (AnyHashable) -> Bool = { _ in true }
    var onHold: (AnyHashable) -> Void = { _ in }
    var carry: LibraryCarry?
    var fromSidebar = false
    var carries: (AnyHashable) -> LibraryDrag.Item? = { _ in nil }
    var drops: (AnyHashable) -> DropTarget? = { _ in nil }
    var edges = DropEdges.none
    var afterOK: (AnyHashable) -> Bool = { _ in true }
    var onCarry: () -> Void = {}
    private weak var scroll: UIScrollView?
    /// The card held, where the finger was then (in the window), and whether it's being carried.
    private var heldCard: AnyHashable?
    private var heldAt: CGPoint = .zero
    private var carrying = false
    /// The finger went onto the held card's menu: it slides along the rows, and never carries.
    private var sliding = false
    private var mayChoose = false
    private lazy var press: UILongPressGestureRecognizer = {
      let g = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
      g.minimumPressDuration = 0.45
      // A resting finger drifts a little on glass; a scroll still wins as soon as it really moves.
      g.allowableMovement = 14
      g.cancelsTouchesInView = false
      g.delaysTouchesBegan = false
      g.delaysTouchesEnded = false
      g.delegate = self
      return g
    }()

    override init(frame: CGRect) {
      super.init(frame: frame)
      isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
      super.didMoveToWindow()
      install()
    }

    // And whenever it's laid out again: SwiftUI can put the list in a new scroll view (another
    // shelf, search), and the hold stayed on the old one.
    override func layoutSubviews() {
      super.layoutSubviews()
      install()
    }

    override func didMoveToSuperview() {
      super.didMoveToSuperview()
      install()
    }

    /// On the nearest scroll view above this (the list's own), once.
    func install() {
      guard window != nil else { return }
      var v = superview
      while let s = v, !(s is UIScrollView) { v = s.superview }
      guard let list = v as? UIScrollView, list !== scroll else { return }
      scroll?.removeGestureRecognizer(press)
      list.addGestureRecognizer(press)
      scroll = list
      registerDrops()
    }

    func registerDrops() {
      guard let carry, let spots else { return }
      let drops = self.drops
      let afterOK = self.afterOK
      carry.register(self, scroll: scroll, spots: spots, edges: edges, afterOK: { afterOK($0) }) { drops($0) }
    }

    @objc private func held(_ g: UILongPressGestureRecognizer) {
      switch g.state {
      case .began:
        // Not while a menu is open: the press that closes it only closes it.
        guard !HoldTracker.menuInTheWay, let id = spots?.card(at: g.location(in: self), allowed: allowed) else { return }
        HoldTracker.held = true
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        heldCard = id
        heldAt = g.location(in: window)
        carrying = false
        sliding = false
        mayChoose = false
        MenuSlide.shared.clear()
        // The finger is the card's now: the list doesn't scroll under it.
        if let pan = scroll?.panGestureRecognizer, carries(id) != nil {
          pan.isEnabled = false
          pan.isEnabled = true
        }
        onHold(id)
      case .changed:
        guard heldCard != nil else { return }
        let p = g.location(in: window)
        // Only once the menu shows: the finger off it, or slid along it.
        if MenuSlide.shared.shown, !MenuSlide.shared.onMenu(p) || hypot(p.x - heldAt.x, p.y - heldAt.y) > 18 { mayChoose = true }
        if carrying {
          carry?.move(to: p)
        } else if sliding, MenuSlide.shared.leftMenu(p), let id = heldCard, let item = carries(id), let carry, let spots, let local = spots.frame(of: id) {
          // Slid onto the menu and on, well past it (the menu can sit between the card and a
          // folder): the card is carried after all.
          sliding = false
          MenuSlide.shared.clear()
          carrying = true
          onCarry()
          carry.start(item, at: heldAt, card: convert(local, to: window), fromSidebar: fromSidebar)
          carry.move(to: p)
        } else if !sliding, MenuSlide.shared.onMenu(p), !mayChoose, hypot(p.x - heldAt.x, p.y - heldAt.y) <= 18 {
          // A menu that opened under the still finger: lifting there must never choose the row
          // under it (Android, a phone on its side, chose Duplicate). It counts once the finger has
          // been off the menu, or slid along it.
          return
        } else if sliding || MenuSlide.shared.onMenu(p) {
          // Onto the menu: the row under the finger lights up, as in iOS's own menus.
          sliding = true
          MenuSlide.shared.slide(to: p)
        } else if let id = heldCard, let item = carries(id), let carry, let spots, let local = spots.frame(of: id) {
          // Moved off the card (not towards its menu, which sits right beside it): the menu goes
          // and the card is carried.
          let card = convert(local, to: window)
          guard !card.insetBy(dx: -24, dy: -24).contains(p), hypot(p.x - heldAt.x, p.y - heldAt.y) > 18 else { return }
          carrying = true
          onCarry()
          carry.start(item, at: heldAt, card: card, fromSidebar: fromSidebar)
          carry.move(to: p)
        }
      case .ended, .cancelled, .failed:
        if carrying { carry?.end(at: g.state == .ended ? g.location(in: window) : nil) }
        if sliding {
          if g.state == .ended { MenuSlide.shared.release() } else { MenuSlide.shared.clear() }
        }
        carrying = false
        sliding = false
        heldCard = nil
        // The tap that may fire as the held finger lifts has been told; a later tap is a tap.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { HoldTracker.held = false }
      default: break
      }
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
  }
}
