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

/// Where a carried card is let go: All notebooks (out of any folder) or a folder.
enum DropTarget: Equatable {
  case all
  case folder(String)

  var folderId: String? {
    if case .folder(let id) = self { return id }
    return nil
  }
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
  /// The drop target under the finger, lit up.
  private(set) var over: DropTarget?
  /// Lets go of [item] on [target]: true when it moved.
  @ObservationIgnored var onDrop: (LibraryDrag.Item, DropTarget) -> Bool = { _, _ in false }
  /// Whether [item] may go to [target] (not into itself, not where it already is).
  @ObservationIgnored var accepts: (LibraryDrag.Item, DropTarget) -> Bool = { _, _ in true }

  private struct Lane {
    weak var view: UIView?
    weak var scroll: UIScrollView?
    var spots: HoldSpots
    var target: (AnyHashable) -> DropTarget?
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
  func register(_ view: UIView, scroll: UIScrollView?, spots: HoldSpots, target: @escaping (AnyHashable) -> DropTarget?) {
    lists[ObjectIdentifier(view)] = Lane(view: view, scroll: scroll, spots: spots, target: target)
    lists = lists.filter { $0.value.view != nil }
  }

  /// The copy under the finger: a picture of the card in the window itself, moved with the
  /// window's own coordinates (the finger's). Drawn by SwiftUI in a layer over the library, the copy
  /// moved as if the device were upright on an iPhone or iPad held sideways (the owner, 6 Dec 2026,
  /// twice); in UIKit the finger and the copy can't disagree.
  @ObservationIgnored private var ghost: UIView?
  /// Whether the copy is the window's picture (the SwiftUI layer then draws nothing).
  private(set) var ghosted = false

  func start(_ item: LibraryDrag.Item, at p: CGPoint, card: CGRect, fromSidebar: Bool, look: UIView? = nil, in window: UIWindow? = nil) {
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
    dropGhost(animated: false)
    if let look, let window {
      let box = UIView(frame: CGRect(origin: .zero, size: card.size))
      box.isUserInteractionEnabled = false
      box.layer.shadowColor = UIColor.black.cgColor
      box.layer.shadowOpacity = 0.18
      box.layer.shadowRadius = 14
      box.layer.shadowOffset = CGSize(width: 0, height: 6)
      look.frame = box.bounds
      box.addSubview(look)
      box.center = CGPoint(x: p.x + grab.width, y: p.y + grab.height)
      box.alpha = 0
      window.addSubview(box)
      UIView.animate(withDuration: 0.16, delay: 0, options: [.curveEaseOut]) {
        box.alpha = 1
        box.transform = CGAffineTransform(scaleX: 1.03, y: 1.03)
      }
      ghost = box
      ghosted = true
    } else {
      ghosted = false
    }
    withAnimation(.easeOut(duration: 0.16)) { self.item = item }
    UIImpactFeedbackGenerator(style: .light).impactOccurred()
  }

  func move(to p: CGPoint) {
    at = p
    ghost?.center = CGPoint(x: p.x + grab.width, y: p.y + grab.height)
    guard let item else { return }
    let now = target(at: p).flatMap { accepts(item, $0) ? $0 : nil }
    if now != over {
      withAnimation(.spring(response: 0.28, dampingFraction: 0.7)) { over = now }
      if now != nil { UISelectionFeedbackGenerator().selectionChanged() }
    }
  }

  /// Lets go at [p]: dropped on what's under the finger, or put back.
  func end(at p: CGPoint?) {
    guard let item else { return }
    if let p { move(to: p) }
    let moved = over.map { onDrop(item, $0) } ?? false
    if moved { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    dropGhost(animated: true, quick: moved)
    withAnimation(.easeOut(duration: moved ? 0.14 : 0.2)) {
      self.item = nil
      over = nil
    }
  }

  private func dropGhost(animated: Bool, quick: Bool = false) {
    guard let box = ghost else { return }
    ghost = nil
    guard animated else { return box.removeFromSuperview() }
    UIView.animate(withDuration: quick ? 0.14 : 0.2, delay: 0, options: [.curveEaseOut], animations: {
      box.alpha = 0
      box.transform = .identity
    }, completion: { _ in box.removeFromSuperview() })
  }

  /// The drop target under [p] (in the window), in whichever list it's over.
  private func target(at p: CGPoint) -> DropTarget? {
    for spot in spots.values {
      guard let view = spot.view, view.window != nil else { continue }
      if view.bounds.contains(view.convert(p, from: nil)) { return spot.target }
    }
    for list in lists.values {
      guard let view = list.view, view.window != nil else { continue }
      // Only where the list shows: a card scrolled out of sight doesn't take drops.
      if let scroll = list.scroll, !scroll.bounds.contains(scroll.convert(p, from: nil)) { continue }
      let local = view.convert(p, from: nil)
      if let card = list.spots.card(at: local, allowed: { list.target($0) != nil }), let t = list.target(card) { return t }
    }
    return nil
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
      .scaleEffect(target ? 1.03 : 1)
      .animation(.spring(response: 0.28, dampingFraction: 0.7), value: target)
      .overlay {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
          .strokeBorder(c.accent, lineWidth: on ? 3 : 0)
          .shadow(color: c.accent.opacity(on ? 0.45 : 0), radius: 10)
          .allowsHitTesting(false)
      }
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

  var body: some View {
    ZStack(alignment: .topLeading) {
      AnchorView(anchor: anchor)
      if let item = carry.item, !carry.ghosted {
        // The finger is in the window's coordinates (UIKit's); turned into this layer's own by UIKit
        // too. SwiftUI's global space didn't match the window's on a phone or iPad held sideways,
        // so the copy moved as if the device were upright (the owner, 6 Dec 2026).
        let p = anchor.local(CGPoint(x: carry.at.x + carry.grab.width, y: carry.at.y + carry.grab.height))
        card(item)
          .frame(width: carry.size.width, height: carry.size.height)
          .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
          .position(x: p.x, y: p.y)
          .transition(.opacity)
          .allowsHitTesting(false)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .ignoresSafeArea()
    .allowsHitTesting(false)
  }
}

/// A plain UIKit view at the carry layer's top-left, to turn window points into the layer's own.
final class CarryAnchor {
  weak var view: UIView?

  func local(_ p: CGPoint) -> CGPoint {
    guard let view, view.window != nil else { return p }
    return view.convert(p, from: nil)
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
