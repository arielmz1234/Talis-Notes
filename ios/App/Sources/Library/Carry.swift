import SwiftUI
import TaliCore
import UIKit

/// Holding a notebook or folder in the library and carrying it to a folder (the owner, 6 Dec 2026,
/// after a friend's video of the iPhone's home screen): the hold opens the card's menu with the card
/// marked as picked where it is (no lift, no dimming: iOS's own menu does both, and they can't be
/// turned off); moving the finger on without lifting closes the menu and carries the card, a copy of
/// it following the finger, to drop on a folder tile, a folder in the side menu, or *All notebooks*
/// (out of its folder). The hold is the list's own (`holdsCards`), so carrying is too: the lists
/// that take drops are found under the finger by asking each one where the finger is in it now
/// (`UIView.convert`), which stays right however the lists have scrolled.
enum LibraryDrag {
  enum Item: Equatable {
    case notebook(String)
    case folder(String)
  }
}

/// Where a carried card is let go: All notebooks (out of any folder) or a folder; a folder carried to
/// another folder's edge goes beside it, among the folders in [parent], just before it or [after] it.
enum DropTarget: Equatable {
  case all
  case folder(String)
  case beside(String, after: Bool, parent: String?)

  /// The folder it ends up in.
  var folderId: String? {
    switch self {
    case .all: return nil
    case .folder(let id): return id
    case .beside(_, _, let parent): return parent
    }
  }
}

/// Which edges of a list's folders set a carried folder beside them: none, top and bottom (the side
/// menu's rows), or start and end (the grid's tiles). Android's `DropEdges`.
enum DropEdges {
  case none, row, tile

  /// The share of a row at its top and bottom that goes beside it.
  var share: CGFloat { 0.3 }
  /// A tile's middle puts a carried folder inside it: all but this share at either side, and at top
  /// and bottom; anywhere else round it (from the side, above or below) sets it beside.
  static let tileMiddle = CGSize(width: 0.22, height: 0.18)
  /// How far round a tile it reaches: half the grid's gap, so folders make way from any side.
  static let tileReach: CGFloat = 12
}

/// The card being carried, shared by the grid and the side menu.
@MainActor @Observable
final class LibraryCarry {
  /// What's being carried, nil when nothing is.
  private(set) var item: LibraryDrag.Item?
  /// Where it was picked up from: a side-menu row is carried as a tile as wide as the row.
  private(set) var fromSidebar = false
  /// The finger, in the window.
  private(set) var at: CGPoint = .zero
  /// From the finger to the card's middle, and the card's size, when it was picked up.
  private(set) var grab: CGSize = .zero
  private(set) var size: CGSize = .zero
  /// The carried copy's middle when it was last let go, in the window: a folder carried into the
  /// folder on screen glides from there into its place (`landsFrom`).
  @ObservationIgnored private(set) var landedAt: CGPoint = .zero
  /// The drop target under the finger, lit up.
  private(set) var over: DropTarget?
  /// Where the carried folder shows among the folders beside it while it's carried along them: they
  /// make way live (the owner, 10 Dec 2026; no line any more), and it lands there when let go. It
  /// stays put over its own place or the middle of another folder.
  private(set) var shuffle: DropTarget?
  /// A place the finger stopped by, waiting `shuffleWait` before the folders make way there, so a quick
  /// pass over a tile moves nothing (the owner: calmer).
  @ObservationIgnored private var pending: DropTarget?
  private static let shuffleWait = 0.22

  /// [folders] as shown while a folder is carried: the carried one in its new place among them.
  func shown(_ folders: [Folder]) -> [Folder] {
    guard case .folder(let id)? = item, case .beside(let neighbour, let after, let parent)? = shuffle,
      let f = folders.first(where: { $0.id == id })
    else { return folders }
    var rest = folders.filter { $0.id != id }
    guard let n = rest.firstIndex(where: { $0.id == neighbour }) else { return folders }
    var moved = f
    moved.parentId = parent
    rest.insert(moved, at: n + (after ? 1 : 0))
    return rest
  }
  /// The folder a folder sits in (nil at the top level), for a folder carried beside it.
  @ObservationIgnored var parentOf: (String) -> String? = { _ in nil }
  /// Lets go of [item] on [target]: true when it moved.
  @ObservationIgnored var onDrop: (LibraryDrag.Item, DropTarget) -> Bool = { _, _ in false }
  /// Whether [item] may go to [target] (not into itself, not where it already is).
  @ObservationIgnored var accepts: (LibraryDrag.Item, DropTarget) -> Bool = { _, _ in true }

  private struct Lane {
    weak var view: UIView?
    weak var scroll: UIScrollView?
    var spots: HoldSpots
    var target: (AnyHashable) -> DropTarget?
    var edges: DropEdges
    /// Whether a card's far edge also goes beside it: not a side-menu row with its folders unfolded
    /// under it (that's where they start).
    var afterOK: (AnyHashable) -> Bool
  }
  @ObservationIgnored private var lists: [ObjectIdentifier: Lane] = [:]
  /// Single rows that take drops (All notebooks), each its own view.
  private struct Spot {
    weak var view: UIView?
    var target: DropTarget
  }
  @ObservationIgnored private var spots: [ObjectIdentifier: Spot] = [:]

  func register(_ view: UIView, as target: DropTarget) {
    spots[ObjectIdentifier(view)] = Spot(view: view, target: target)
    spots = spots.filter { $0.value.view != nil }
  }

  /// A list whose cards can take drops: [target] names the drop target a card is, if any.
  func register(
    _ view: UIView, scroll: UIScrollView?, spots: HoldSpots, edges: DropEdges = .none, afterOK: @escaping (AnyHashable) -> Bool = { _ in true },
    target: @escaping (AnyHashable) -> DropTarget?
  ) {
    lists[ObjectIdentifier(view)] = Lane(view: view, scroll: scroll, spots: spots, target: target, edges: edges, afterOK: afterOK)
    lists = lists.filter { $0.value.view != nil }
  }

  func start(_ item: LibraryDrag.Item, at p: CGPoint, card: CGRect, fromSidebar: Bool) {
    self.fromSidebar = fromSidebar
    if fromSidebar {
      // A side-menu row is carried as that row, exactly its size (the owner: even a row-wide tile
      // looked big there), held where the finger took it.
      size = card.size
      grab = CGSize(width: card.midX - p.x, height: card.midY - p.y)
    } else {
      grab = CGSize(width: card.midX - p.x, height: card.midY - p.y)
      size = card.size
    }
    at = p
    over = nil
    shuffle = nil
    pending = nil
    withAnimation(.easeOut(duration: 0.16)) { self.item = item }
    UIImpactFeedbackGenerator(style: .light).impactOccurred()
  }

  func move(to p: CGPoint) {
    at = p
    guard let item else { return }
    let now = target(at: p, carrying: item)
    if now != over {
      withAnimation(.spring(response: 0.28, dampingFraction: 0.7)) { over = now }
      if now != nil { UISelectionFeedbackGenerator().selectionChanged() }
    }
    // By a folder's edge: the folders there make way for it, once the finger has stayed a moment.
    if case .beside = now, now != shuffle {
      if now != pending {
        pending = now
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.shuffleWait) { [weak self] in
          guard let self, self.item != nil, self.pending == now else { return }
          self.pending = nil
          withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { self.shuffle = now }
        }
      }
    } else {
      pending = nil
    }
  }

  /// Lets go at [p]: dropped on what's under the finger, or put back.
  func end(at p: CGPoint?) {
    guard let item else { return }
    if let p { move(to: p) }
    landedAt = CGPoint(x: at.x + grab.width, y: at.y + grab.height)
    // Let go over nothing (or its own place), it lands where it shows among its folders.
    let moved = (over ?? shuffle).map { onDrop(item, $0) } ?? false
    if moved { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    withAnimation(.easeOut(duration: moved ? 0.14 : 0.2)) {
      self.item = nil
      over = nil
      shuffle = nil
      pending = nil
    }
  }

  /// The drop target under [p] (in the window) that [item] may go to, in whichever list it's over,
  /// A folder by a folder's edge goes beside it.
  private func target(at p: CGPoint, carrying item: LibraryDrag.Item) -> DropTarget? {
    for spot in spots.values {
      guard let view = spot.view, view.window != nil else { continue }
      if view.bounds.contains(view.convert(p, from: view.window)) { return accepts(item, spot.target) ? spot.target : nil }
    }
    for list in lists.values {
      guard let view = list.view, view.window != nil else { continue }
      // Only where the list shows: a card scrolled out of sight doesn't take drops.
      if let scroll = list.scroll, !scroll.bounds.contains(scroll.convert(p, from: scroll.window)) { continue }
      let local = view.convert(p, from: view.window)
      let reach = list.edges == .tile ? DropEdges.tileReach : 6
      guard let card = list.spots.card(at: local, reach: reach, allowed: { list.target($0) != nil }), let t = list.target(card) else { continue }
      if case .folder = item, case .folder(let id) = t, list.edges == .tile, let r = list.spots.frame(of: card), r.width > 0, r.height > 0 {
        let rtl = view.effectiveUserInterfaceLayoutDirection == .rightToLeft
        var fx = (local.x - r.minX) / r.width
        if rtl { fx = 1 - fx }
        let fy = (local.y - r.minY) / r.height
        let m = DropEdges.tileMiddle
        let middle = fx >= m.width && fx <= 1 - m.width && fy >= m.height && fy <= 1 - m.height
        if !middle {
          let beside = rowBreak(list, by: card, carrying: item, after: fx > 0.5, upper: fy < 0.5, rtl: rtl) ?? DropTarget.beside(id, after: fx > 0.5, parent: parentOf(id))
          return accepts(item, beside) ? beside : nil
        }
        return accepts(item, t) ? t : nil
      }
      if case .folder = item, case .folder(let id) = t, list.edges != .none, let r = list.spots.frame(of: card), r.width > 0, r.height > 0 {
        let rtl = view.effectiveUserInterfaceLayoutDirection == .rightToLeft
        var along = list.edges == .row ? (local.y - r.minY) / r.height : (local.x - r.minX) / r.width
        if list.edges == .tile && rtl { along = 1 - along }
        let after: Bool? = along < list.edges.share ? false : along > 1 - list.edges.share && list.afterOK(card) ? true : nil
        if let after {
          let beside = DropTarget.beside(id, after: after, parent: parentOf(id))
          return accepts(item, beside) ? beside : nil
        }
      }
      return accepts(item, t) ? t : nil
    }
    return nil
  }
}

extension LibraryCarry {
  /// Where the grid's rows wrap, "after the last folder of a row" and "before the first of the next"
  /// are one place in the order, shown at the start of the lower row or the end of the upper one
  /// depending on where the carried folder came from. So by the first folder of a row the finger's
  /// height chooses (the owner, 10 Dec 2026): its upper half puts the carried folder at the end of the
  /// row above, its lower half at the start of this row; by the last folder of a row, its lower half
  /// the start of the row below, its upper half the end of this row. Android's `atRowBreak`. Nil
  /// anywhere else (just before or after the folder).
  private func rowBreak(_ list: Lane, by card: AnyHashable, carrying item: LibraryDrag.Item, after: Bool, upper: Bool, rtl: Bool) -> DropTarget? {
    guard case .folder(let carried) = item else { return nil }
    var tiles: [(id: String, frame: CGRect)] = []
    for t in list.spots.live(allowed: { list.target($0) != nil }) {
      if case .folder(let id)? = list.target(t.id) { tiles.append((id: id, frame: t.frame)) }
    }
    guard case .folder(let cardId)? = list.target(card) else { return nil }
    var rows: [[(id: String, frame: CGRect)]] = []
    for t in tiles.sorted(by: { $0.frame.minY < $1.frame.minY }) {
      if let first = rows.last?.first, abs(first.frame.minY - t.frame.minY) < t.frame.height / 2 { rows[rows.count - 1].append(t) } else { rows.append([t]) }
    }
    rows = rows.map { r in r.sorted { rtl ? $0.frame.minX > $1.frame.minX : $0.frame.minX < $1.frame.minX } }
    guard let ri = rows.firstIndex(where: { r in r.contains { $0.id == cardId } }) else { return nil }
    let row = rows[ri]
    let q: String
    if !after, row.first?.id == cardId, ri > 0 {
      q = upper ? rows[ri - 1].last!.id : cardId
    } else if after, row.last?.id == cardId, ri < rows.count - 1 {
      q = upper ? cardId : rows[ri + 1].first!.id
    } else {
      return nil
    }
    // The carried folder shows in q's place: before q if it comes from after it (or from elsewhere),
    // after q if it comes from before it (then q moves back one).
    let flat = rows.flatMap { $0 }.map(\.id)
    let from = flat.firstIndex(of: carried) ?? -1
    let at = flat.firstIndex(of: q) ?? 0
    return .beside(q, after: from >= 0 && from < at, parent: parentOf(q))
  }
}

extension EnvironmentValues {
  @Entry var libraryCarry: LibraryCarry? = nil
}

/// A card marked as picked while its hold menu is open (in place: no lift, no dimming), and faded
/// while a copy of it is carried; a folder lights up while something carried is over it.
struct HeldLook: ViewModifier {
  var held: Bool
  var carried = false
  var target = false
  var radius: CGFloat = 18
  @Environment(\.tali) private var c

  func body(content: Content) -> some View {
    let on = held || target
    content
      // Something carried over it: an accent wash under the outline, as a lit folder tile shows.
      .background {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
          .fill(c.accent.opacity(target ? 0.14 : 0))
          .allowsHitTesting(false)
      }
      .overlay {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
          .strokeBorder(c.accent, lineWidth: on ? 3 : 0)
          .allowsHitTesting(false)
      }
      // Wash and outline grow together, so nothing shows past the outline (no glow either).
      .scaleEffect(target ? 1.03 : 1)
      .animation(.spring(response: 0.28, dampingFraction: 0.7), value: target)
      .opacity(carried ? 0.35 : 1)
      .animation(.easeOut(duration: 0.16), value: on)
      .animation(.easeOut(duration: 0.16), value: carried)
  }
}

/// The copy of the carried card under the finger, over everything in the library.
struct CarryLayer<Card: View>: View {
  var carry: LibraryCarry
  @ViewBuilder var card: (LibraryDrag.Item) -> Card

  @State private var anchor = CarryAnchor()
  @Environment(\.layoutDirection) private var direction
  @Environment(\.tali) private var c

  var body: some View {
    ZStack(alignment: .topLeading) {
      AnchorView(anchor: anchor)
      if let item = carry.item {
        // The finger is in the window's coordinates (UIKit's); turned into this layer's own by UIKit
        // too. SwiftUI's global space didn't match the window's on a phone or iPad held sideways,
        // so the copy moved as if the device were upright (the owner, 6 Dec 2026).
        let p = anchor.local(CGPoint(x: carry.at.x + carry.grab.width, y: carry.at.y + carry.grab.height))
        card(item)
          .environment(\.layoutDirection, direction)
          .frame(width: carry.size.width, height: carry.size.height)
          .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
          .position(x: p.x, y: p.y)
          .transition(.opacity)
          .allowsHitTesting(false)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    // UIKit's points count from the left; in Hebrew or Arabic `.position` counts from the right,
    // so the copy moved the mirrored way to the finger (the owner, 8 Dec 2026).
    .environment(\.layoutDirection, .leftToRight)
    .ignoresSafeArea()
    .allowsHitTesting(false)
  }
}

/// A plain UIKit view at the carry layer's top-left, to turn window points into the layer's own.
final class CarryAnchor {
  weak var view: UIView?

  func local(_ p: CGPoint) -> CGPoint {
    guard let view, view.window != nil else { return p }
    return view.convert(p, from: view.window)
  }
}

private struct AnchorView: UIViewRepresentable {
  var anchor: CarryAnchor

  func makeUIView(context: Context) -> UIView {
    let v = UIView()
    v.isUserInteractionEnabled = false
    anchor.view = v
    return v
  }

  func updateUIView(_ v: UIView, context: Context) { anchor.view = v }
}

extension View {
  /// This row takes carried cards as [target].
  func carryDropSpot(_ target: DropTarget) -> some View { background(CarrySpot(target: target)) }
}

private struct CarrySpot: UIViewRepresentable {
  var target: DropTarget
  @Environment(\.libraryCarry) private var carry

  func makeUIView(context: Context) -> UIView {
    let v = UIView()
    v.isUserInteractionEnabled = false
    return v
  }

  func updateUIView(_ v: UIView, context: Context) { carry?.register(v, as: target) }
}

extension View {
  /// A tile just carried into the place on screen glides from where its carried copy was let go
  /// ([from], the copy's middle in the window) into its slot, above its neighbours, instead of
  /// arriving on a puff of mist as if it were new (the owner, 10 Dec 2026: a folder carried from the
  /// side menu into the folder shown beside it). [done] runs once it has landed.
  func landsFrom(_ from: CGPoint?, done: @escaping () -> Void) -> some View {
    modifier(LandsFrom(from: from, done: done))
  }
}

private struct LandsFrom: ViewModifier {
  var from: CGPoint?
  var done: () -> Void
  @State private var shift: CGSize = .zero
  @State private var placed = false
  @Environment(\.layoutDirection) private var direction

  func body(content: Content) -> some View {
    content
      .offset(shift)
      // Hidden for the frame or two before its place in the window is known, so it never shows in
      // its slot first.
      .opacity(from != nil && !placed ? 0 : 1)
      .zIndex(from != nil ? 1 : 0)
      .background(WindowFrameProbe { frame in land(frame) })
  }

  private func land(_ frame: CGRect) {
    guard let from, !placed, frame.width > 0 else { return }
    // Offsets mirror in Hebrew and Arabic; window points count from the left.
    let dx = (from.x - frame.midX) * (direction == .rightToLeft ? -1 : 1)
    var still = Transaction()
    still.disablesAnimations = true
    withTransaction(still) {
      shift = CGSize(width: dx, height: from.y - frame.midY)
      placed = true
    }
    DispatchQueue.main.async {
      withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) { shift = .zero }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { done() }
    }
  }
}

/// Reports its own frame in the window (UIKit's coordinates, right whichever way the device is held).
private struct WindowFrameProbe: UIViewRepresentable {
  var report: (CGRect) -> Void

  func makeUIView(context: Context) -> Probe {
    let v = Probe()
    v.isUserInteractionEnabled = false
    v.report = report
    return v
  }

  func updateUIView(_ v: Probe, context: Context) {
    v.report = report
    v.setNeedsLayout()
  }

  final class Probe: UIView {
    var report: ((CGRect) -> Void)?

    override func layoutSubviews() {
      super.layoutSubviews()
      guard window != nil else { return }
      let r = convert(bounds, to: nil)
      DispatchQueue.main.async { [weak self] in self?.report?(r) }
    }

    override func didMoveToWindow() {
      super.didMoveToWindow()
      setNeedsLayout()
    }
  }
}
