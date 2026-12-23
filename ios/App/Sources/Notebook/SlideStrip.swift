import SwiftUI
import TaliCore

/// The strip of pages down the left of a notebook with pages, a PDF, slides or pictures (Android's
/// `SlideStrip`): every page small, the one in view ringed, tap one to glide to it. While writing
/// ([actions]), holding a page opens its menu, holding and moving on carries it to another place, and
/// the last tile adds a page. About 15% of a tablet's width, the pages fitted
/// beside it ([room]). Slid away to the left (or its ‹), it leaves a small tab at the edge that
/// brings it back (tap, or pull it out); it follows the finger and settles with a strong ease-out,
/// quicker leaving than arriving. Open or closed is kept for next time, apart for notebooks (closed at
/// first), files (open at first) and files of one page (closed at first). On a phone it starts closed,
/// floats over the page and closes after a page is chosen.
struct SlideStrip: View {
  var count: Int
  var current: Int
  var kind: DocKind
  var aspect: CGFloat
  var phone: Bool
  var bridge: CanvasBridge
  /// What can be done to a page, or nil while just looking.
  var actions: StripActions?
  var onLook: (Int) -> Void
  var onOpenInPages: (Int) -> Void
  var onGo: (Int) -> Void
  /// The room it takes on the left (points), 0 when closed or floating.
  @Binding var room: CGFloat
  /// Where the strip shows on screen (window points): the panel while it's out, the small tab while
  /// it's away. The eye's mist plays there; this view itself fills the screen, and its frame put
  /// mist over everything (the owner, 1 Dec 2026).
  var onFrame: ((CGRect) -> Void)? = nil
  /// Where open or closed is kept.
  private var openKey: String { kind == .notebook ? "stripOpenNotebook" : count == 1 ? "stripOpenSingle" : "stripOpen" }
  private var stripOpen: Bool { UserDefaults.standard.object(forKey: openKey) as? Bool ?? (openKey == "stripOpen") }
  @State private var panelRect = CGRect.null
  @State private var tabRect = CGRect.null
  @State private var shown: CGFloat = -1
  @State private var drag: CGFloat = 0
  /// The strip's width, as last laid out.
  @State private var stripW: CGFloat = 160
  @Environment(\.tali) private var c

  /// Where the eye's mist plays over the open strip: a line as thick as a toolbar down the screen's
  /// edge beside it, so it's as quiet as the toolbars' (the owner, 1 Dec 2026: a mist over the strip
  /// itself was too much, even over just its top).
  static func mistSpot(_ panel: CGRect) -> CGRect {
    CGRect(x: max(panel.minX - edge, 0), y: panel.minY, width: 52, height: panel.height)
  }

  static let edge: CGFloat = 12
  static let gap: CGFloat = 8

  var body: some View {
    GeometryReader { geo in
      let w = phone ? min(max(geo.size.width * 0.34, 104), 150) : min(max(geo.size.width * 0.15, 132), 212)
      let full = w + Self.edge * 2
      let p = min(max((shown < 0 ? 0 : shown) + drag / full, 0), 1)
      ZStack(alignment: .leading) {
        // The tab left at the edge while the strip is away.
        tab
          .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
            tabRect = $0
            if p <= 0.5 { onFrame?($0) }
          }
          .opacity(Double(min(max(1 - p * 1.6, 0), 1)))
          .offset(x: -p * 24)
          .frame(maxHeight: .infinity)
          .gesture(dragGesture(full))
          .allowsHitTesting(p < 0.5)
        panel(width: w)
          .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
            panelRect = Self.mistSpot($0)
            if p > 0.5 { onFrame?(panelRect) }
          }
          .padding(.leading, Self.edge)
          .offset(x: -(1 - p) * full)
          .opacity(Double(min(p * 1.4, 1)))
          .gesture(dragGesture(full))
          .allowsHitTesting(p > 0.5)
      }
      .onAppear {
        stripW = w
        if shown < 0 { shown = (!phone && stripOpen) ? 1 : 0 }
        room = shown == 1 && !phone ? w + Self.edge + Self.gap : 0
      }
      .onChange(of: geo.size.width) { _, _ in
        stripW = w
        room = shown == 1 && !phone ? w + Self.edge + Self.gap : 0
      }
      .onChange(of: p > 0.5) { _, out in onFrame?(out ? panelRect : tabRect) }
      .onDisappear { room = 0 }
    }
    // A deleted page's mist drifts over the strip's edges instead of being cut off by its list.
    .puffLayerHost()
  }

  private func settle(_ open: Bool, width w: CGFloat) {
    if !phone { UserDefaults.standard.set(open, forKey: openKey) }
    room = open && !phone ? w + Self.edge + Self.gap : 0
    withAnimation(Ease.outStrong(duration: open ? 0.26 : 0.2)) {
      shown = open ? 1 : 0
      drag = 0
    }
  }

  private func dragGesture(_ full: CGFloat) -> some Gesture {
    DragGesture(minimumDistance: 10)
      .onChanged { v in
        // A held page moves the page, never the strip.
        guard !HoldTracker.held, abs(v.translation.width) > abs(v.translation.height) else { return }
        drag = v.translation.width
      }
      .onEnded { v in
        guard drag != 0 else { return }
        let p = (shown < 0 ? 0 : shown) + v.translation.width / full
        let speed = v.predictedEndTranslation.width - v.translation.width
        let open = abs(speed) > 60 ? speed > 0 : p > 0.5
        settle(open, width: full - Self.edge * 2)
      }
  }

  private var tab: some View {
    Button {
      settle(true, width: stripW)
    } label: {
      VStack(spacing: 2) {
        Image(systemName: "chevron.right").font(.system(size: 16, weight: .semibold)).foregroundStyle(c.accent)
        Text("\(current + 1)").font(TaliType.labelSmall).foregroundStyle(c.inkMuted)
      }
      .frame(width: 30, height: 86)
      .cloudSurface(radius: 14, shadowDepth: 5)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(L("show_pages"))
    .accessibilityIdentifier("strip-tab")
  }

  private func panel(width w: CGFloat) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 0) {
        VStack(alignment: .leading, spacing: 0) {
          Text(L(kind == .slides ? "slides" : "pages")).font(TaliType.titleSmall).foregroundStyle(c.ink).lineLimit(1).minimumScaleFactor(0.62)
          Text("\(current + 1) / \(count)").font(TaliType.labelSmall).foregroundStyle(c.inkFaint).lineLimit(1)
        }
        Spacer(minLength: 4)
        Button {
          settle(false, width: w)
        } label: {
          Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold)).foregroundStyle(c.inkMuted).frame(width: 40, height: 40)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("hide_pages"))
        .accessibilityIdentifier("strip-hide")
      }
      .padding(.leading, 14).padding(.trailing, 4).padding(.top, 6)
      StripList(
        count: count, current: current, aspect: aspect, width: w, awake: shown == 1 || drag != 0, bridge: bridge, actions: actions, onLook: onLook,
        onOpenInPages: onOpenInPages
      ) { i in
        onGo(i)
        if phone { settle(false, width: w) }
      }
    }
    .frame(width: w)
    .frame(maxHeight: .infinity)
    .cloudSurface(radius: 20, shadowDepth: 7)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("slide-strip")
  }
}

/// What the page strip can do to a page (0 is the first).
struct StripActions {
  var onClear: (Int) -> Void
  var onDelete: (Int) -> Void
  var onHint: (String) -> Void
}

/// The strip's pages: each keeps its identity and its picture as pages are added, moved and taken
/// away round it (Android's `Slot`), so the others glide to their places instead of being drawn again.
@MainActor @Observable
final class StripPages {
  struct Slot: Identifiable, Equatable {
    let id: Int
    /// Bumped when what's on the page changes, so its picture is made again.
    var version = 0
    /// Its picture is wanted at once (the page changed under it), not once she's stopped writing.
    var soon = true
    /// Deleted: it's turning into mist, and goes when that has cleared.
    var leaving = false
  }

  private(set) var slots: [Slot] = []
  @ObservationIgnored private var next = 0
  /// The version each picture shows. Pictures are kept, so a row scrolled back into view shows at once.
  @ObservationIgnored private var drawn: [Int: Int] = [:]
  @ObservationIgnored private let pictures: NSCache<NSNumber, UIImage> = {
    let c = NSCache<NSNumber, UIImage>()
    c.countLimit = 160
    return c
  }()

  private func make() -> Slot {
    next += 1
    return Slot(id: next)
  }

  /// Pages added at the end, or gone, elsewhere (pulling for one, an undo).
  func sync(_ count: Int) {
    guard slots.count != count else { return }
    if slots.count > count { slots.removeLast(slots.count - count) }
    while slots.count < count { slots.append(make()) }
  }

  /// The page turning into mist, and what deletes it for real.
  @ObservationIgnored private var going: (id: Int, delete: (Int) -> Void)?

  /// Page [i] turns into mist where it is; then [delete] takes it out of the notebook.
  func vanish(_ i: Int, delete: @escaping (Int) -> Void) {
    finishVanishing()
    guard slots.indices.contains(i) else { return delete(i) }
    let id = slots[i].id
    slots[i].leaving = true
    going = (id, delete)
    Task { @MainActor [weak self] in
      try? await Task.sleep(for: .seconds(PuffTiming.leave))
      if self?.going?.id == id { self?.finishVanishing() }
    }
  }

  /// The mist has cleared, or the strip is closing under it: the page goes now. Once per page.
  func finishVanishing() {
    guard let g = going else { return }
    going = nil
    if slots.count > 1, let i = slots.firstIndex(where: { $0.id == g.id }) { g.delete(i) }
  }

  /// The pages are laid out as [order] (old page numbers, `Pages.blank` a new one); not [animated]
  /// when they're shown that way already.
  func rearrange(_ order: [Int], animated: Bool = true) {
    var used: Set<Int> = []
    let now = (order.isEmpty ? [Pages.blank] : order).map { p -> Slot in
      guard slots.indices.contains(p) else { return make() }
      let s = slots[p]
      if used.insert(s.id).inserted { return s }
      let copy = make()
      if let had = picture(s.id) { pictures.setObject(had, forKey: copy.id as NSNumber) }
      return copy
    }
    if animated { withAnimation(Ease.outStrong(duration: 0.22)) { slots = now } } else { slots = now }
  }

  /// Something changed on [pages] (written on): their pictures follow once she stops for a moment.
  func edited(_ pages: ClosedRange<Int>) {
    for i in pages where slots.indices.contains(i) {
      slots[i].version += 1
      slots[i].soon = false
    }
  }

  func redrawAll() {
    for i in slots.indices {
      slots[i].version += 1
      slots[i].soon = true
    }
  }

  /// The page she's on (its slot) while the pages are laid out anew: its number changes a moment before
  /// the notebook says which page is in view, and the outline jumped to its neighbour for that moment
  /// (the owner, 23 Dec 2026).
  private(set) var outlined: Int?
  @ObservationIgnored private var outlineTicket = 0

  /// Page [i] keeps the outline through the change that's about to come.
  func keepOutline(on i: Int) {
    guard slots.indices.contains(i) else { return }
    outlineTicket += 1
    let ticket = outlineTicket
    outlined = slots[i].id
    Task { @MainActor [weak self] in
      try? await Task.sleep(for: .milliseconds(400))
      if let self, self.outlineTicket == ticket { self.outlined = nil }
    }
  }

  func picture(_ id: Int) -> UIImage? { pictures.object(forKey: id as NSNumber) }
  func isDrawn(_ s: Slot) -> Bool { drawn[s.id] == s.version && picture(s.id) != nil }
  func keep(_ image: UIImage, for s: Slot) {
    pictures.setObject(image, forKey: s.id as NSNumber)
    drawn[s.id] = s.version
  }
}

/// The strip's scrolling pages, with the hold's menu and carrying a page to another place.
///
/// Every row is as tall as the next, so where each page is follows from its number: nothing has to be
/// measured while they make way.
private struct StripList: View {
  var count: Int
  var current: Int
  var aspect: CGFloat
  var width: CGFloat
  /// The strip is out (its pictures are only made then).
  var awake: Bool
  var bridge: CanvasBridge
  var actions: StripActions?
  var onLook: (Int) -> Void
  var onOpenInPages: (Int) -> Void
  var onGo: (Int) -> Void

  /// The page whose menu is open, and whether anything on it can be cleared.
  @State private var menu: Int?
  @State private var clears = false
  /// The page held (by its slot), where the finger was then (in the window), and what it's doing.
  @State private var held: Int?
  @State private var heldAt: CGPoint = .zero
  @State private var mode = Mode.waiting
  @State private var mayChoose = false
  /// While a page is carried: the slots in the order they show, the finger's place down the pages, and
  /// how far under the page's top it holds it.
  @State private var order: [Int]?
  @State private var fingerY: CGFloat = 0
  @State private var grab: CGFloat = 0
  @State private var landing = false
  /// Until then the strip doesn't follow the page in view (a page was just dropped by hand).
  @State private var stillUntil = Date.distantPast
  @Environment(\.tali) private var c
  @Environment(\.scenePhase) private var scenePhase

  /// A finger holding a page waits by it, slides along its menu, or carries it.
  private enum Mode { case waiting, sliding, carrying }

  private var strip: StripPages { bridge.strip }
  /// Room for the first page to lift without its top being cut off.
  private static let top: CGFloat = 10
  private static let gap: CGFloat = 10
  private var rowHeight: CGFloat { max((width - 18 - StripPage.numberRoom) / max(aspect, 0.05), 22) }
  private var step: CGFloat { rowHeight + Self.gap }

  private var shown: [StripPages.Slot] {
    let all = strip.slots
    guard let order, order.count == all.count else { return all }
    let byId = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    let moved = order.compactMap { byId[$0] }
    return moved.count == all.count ? moved : all
  }

  private func page(of id: Int) -> Int? { strip.slots.firstIndex { $0.id == id } }

  var body: some View {
    let pages = shown
    ScrollViewReader { proxy in
      ScrollView(.vertical, showsIndicators: false) {
        LazyVStack(spacing: Self.gap) {
          ForEach(Array(pages.enumerated()), id: \.element.id) { at, s in
            row(s, at: at)
              // The carried page's own row only keeps its place; it's drawn under the finger.
              .opacity(carries(s.id) ? 0.001 : 1)
              // Lifted, it's over its neighbours.
              .zIndex(menu == s.id ? 1 : 0)
              .popover(isPresented: Binding(get: { menu == s.id }, set: { if !$0, menu == s.id { menu = nil } }), arrowEdge: .leading) { pageMenu(s) }
              .id(s.id)
          }
          if actions != nil { addTile }
        }
        .padding(.leading, 6).padding(.trailing, 12).padding(.top, Self.top).padding(.bottom, 14)
        .overlay(alignment: .topLeading) { floating(pages) }
        .background(
          PageHold(
            page: { p in
              guard held == nil, !HoldTracker.menuInTheWay else { return nil }
              return place(at: p.y)
            }, onTake: take, onMove: follow, onEnd: letGo, scrolls: { mode == .carrying && !landing }, besideButtons: true))
      }
      .onChange(of: count, initial: true) { _, n in
        strip.sync(n)
        if order != nil, order?.count != n { drop() }
      }
      // The page in view stays in view in the strip.
      .onChange(of: current) { _, now in
        guard held == nil, Date() > stillUntil else { return }
        if let s = near(now) { withAnimation(Ease.outStrong(duration: 0.26)) { proxy.scrollTo(s, anchor: .top) } }
      }
      .onAppear { DispatchQueue.main.async { if let s = near(current) { proxy.scrollTo(s, anchor: .top) } } }
    }
    .onChange(of: menu) { _, now in HoldTracker.menu("strip", open: now != nil) }
    .onChange(of: scenePhase) { _, phase in
      guard phase != .active else { return }
      finish()
      strip.finishVanishing()
    }
    .onDisappear {
      // Closed, hidden or left while a page was still landing or vanishing: it's done all the same.
      finish()
      strip.finishVanishing()
      HoldTracker.menu("strip", open: false)
    }
  }

  private func near(_ page: Int) -> Int? {
    let i = max(page - 1, 0)
    return strip.slots.indices.contains(i) ? strip.slots[i].id : nil
  }

  private func row(_ s: StripPages.Slot, at: Int, lifted: Bool = false) -> some View {
    StripPage(
      slot: s, number: at + 1, height: rowHeight, selected: strip.outlined.map { $0 == s.id } ?? (page(of: s.id) == current), lifted: lifted || menu == s.id, awake: awake, bridge: bridge
    ) {
      // The touch that ended a hold, or closed the menu, isn't a tap.
      if HoldTracker.takeHold() || held != nil { return }
      if let i = page(of: s.id) { onGo(i) }
    }
    .frame(height: rowHeight)
  }

  // ---- The hold and what comes of it

  private func place(at y: CGFloat) -> Int? {
    let i = Int(((y - Self.top) / step).rounded(.down))
    guard y >= Self.top, strip.slots.indices.contains(i), y - Self.top - CGFloat(i) * step <= rowHeight else { return nil }
    return i
  }

  private func carries(_ id: Int) -> Bool { held == id && mode == .carrying }

  private func take(_ i: Int, at p: CGPoint, window: CGPoint) {
    guard strip.slots.indices.contains(i) else { return }
    HoldTracker.held = true
    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    MenuSlide.shared.clear()
    held = strip.slots[i].id
    heldAt = window
    mode = .waiting
    mayChoose = false
    landing = false
    grab = p.y - Self.top - CGFloat(i) * step
    fingerY = p.y
    clears = actions != nil && bridge.coordinator?.canClear([i]) == true
    menu = held
  }

  /// The finger moved: onto the menu it slides from row to row; up or down, it carries the page.
  private func follow(_ p: CGPoint, _ w: CGPoint) {
    guard let held, !landing else { return }
    switch mode {
    case .carrying:
      fingerY = p.y
      makeWay(held)
    case .sliding:
      MenuSlide.shared.slide(to: w)
    case .waiting:
      let gone = hypot(w.x - heldAt.x, w.y - heldAt.y) > 18
      let onMenu = MenuSlide.shared.onMenu(w)
      // A menu that opened under a still finger never chooses as it lifts.
      if MenuSlide.shared.shown, !onMenu || gone { mayChoose = true }
      if onMenu {
        guard mayChoose else { return }
        mode = .sliding
        MenuSlide.shared.slide(to: w)
      } else if gone, actions != nil, count > 1, w.x - heldAt.x <= abs(w.y - heldAt.y) * 0.7 {
        // Sideways is on its way to the menu, which is beside the page.
        menu = nil
        fingerY = p.y
        order = strip.slots.map(\.id)
        mode = .carrying
        makeWay(held)
      }
    }
  }

  private func makeWay(_ id: Int) {
    guard var o = order, let from = o.firstIndex(of: id) else { return }
    let middle = fingerY - grab + rowHeight / 2
    let to = min(max(Int(((middle - Self.top) / step).rounded(.down)), 0), o.count - 1)
    guard to != from else { return }
    o.remove(at: from)
    o.insert(id, at: to)
    withAnimation(Ease.outStrong(duration: 0.22)) { order = o }
  }

  private func letGo(_ lifted: Bool) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { HoldTracker.held = false }
    switch mode {
    case .sliding:
      if lifted { MenuSlide.shared.release() } else { MenuSlide.shared.clear() }
      held = nil
      mode = .waiting
    case .waiting:
      held = nil
    case .carrying:
      withAnimation(Ease.outStrong(duration: 0.22)) { landing = true }
      Task { @MainActor in
        // Laying the notebook out holds the screen still for a moment: once everything's at rest.
        try? await Task.sleep(for: .milliseconds(340))
        finish()
      }
    }
  }

  /// The carried page is in its place: now the notebook is laid out that way too. Once per drop.
  private func finish() {
    guard mode == .carrying, let id = held, let was = page(of: id), let o = order, o.count == strip.slots.count, let now = o.firstIndex(of: id) else { return drop() }
    let pages = o.compactMap(page(of:))
    let moves = was != now && pages.count == count
    stillUntil = Date().addingTimeInterval(0.6)
    // The strip takes the new order as its own in the same step, with no animation: the old order
    // showing for a moment made the pages move a second time (the owner, 23 Dec 2026).
    var still = Transaction()
    still.disablesAnimations = true
    withTransaction(still) {
      if moves { strip.keepOutline(on: current) }
      if moves { strip.rearrange(pages, animated: false) }
      drop()
    }
    guard moves else { return }
    bridge.coordinator?.rearrangePages(pages, stay: true, stripMoved: true)
    actions?.onHint(L("page_n_moved_to_n", was + 1, now + 1))
  }

  private func drop() {
    order = nil
    held = nil
    landing = false
    mode = .waiting
  }

  /// The carried page, over the others: under the finger, then gliding into its place.
  @ViewBuilder private func floating(_ pages: [StripPages.Slot]) -> some View {
    if mode == .carrying, let held, let at = pages.firstIndex(where: { $0.id == held }) {
      row(pages[at], at: at, lifted: !landing)
        .padding(.leading, 6).padding(.trailing, 12)
        .offset(y: landing ? Self.top + CGFloat(at) * step : fingerY - grab)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
  }

  // ---- The menu

  private func pageMenu(_ s: StripPages.Slot) -> some View {
    /// The menu closes first; what's chosen may open a card of its own.
    func item(_ icon: String, _ words: String, warning: Bool = false, enabled: Bool = true, _ act: @escaping (Int) -> Void) -> some View {
      HoldMenuRow(icon: icon, label: L(words), warning: warning, enabled: enabled) {
        menu = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { if let i = page(of: s.id) { act(i) } }
      }
    }
    return HoldMenu {
      item("plus.magnifyingglass", "look_closer", onLook)
      if let actions {
        item("doc.badge.plus", "add_a_page_after") { bridge.coordinator?.insertPage(after: $0) }
        item("doc.on.doc", "duplicate") {
          bridge.coordinator?.rearrangePages(Pages.withCopies(count, [$0]), stay: true)
          actions.onHint(L("page_duplicated"))
        }
      }
    } side: {
      item("square.grid.2x2", "open_in_pages", onOpenInPages)
      if let actions {
        // A page with nothing added to it has nothing to clear: the row is there, faint.
        item("eraser", "clear_page", enabled: clears, actions.onClear)
        if count > 1 {
          Rectangle().fill(c.line).frame(height: 1).padding(.horizontal, 8).padding(.vertical, 4)
          item("trash", "delete_page", warning: true, actions.onDelete)
        }
      }
    }
    .environment(\.tali, c)
    .environment(\.holdMenuRoom, menuRoom)
  }

  /// The room beside the strip, less the menu's arrow and margins.
  private var menuRoom: CGFloat {
    guard let w = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return 280 }
    return max(w.bounds.width - w.safeAreaInsets.left - w.safeAreaInsets.right - width - 44, 180)
  }

  /// At the end, a page with a plus: a new page there.
  private var addTile: some View {
    Button {
      if held == nil, !HoldTracker.takeHold() { bridge.coordinator?.insertPage(after: count - 1) }
    } label: {
      RoundedRectangle(cornerRadius: 8).strokeBorder(c.inkFaint.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
        .overlay(Image(systemName: "plus").font(.system(size: 20)).foregroundStyle(c.accent))
        .contentShape(Rectangle())
        .padding(.leading, StripPage.numberRoom)
        .frame(height: rowHeight)
    }
    .buttonStyle(StripPress())
    .accessibilityLabel(L("add_a_page"))
    .accessibilityIdentifier("strip-add")
  }
}

private struct StripPage: View {
  var slot: StripPages.Slot
  var number: Int
  var height: CGFloat
  var selected: Bool
  /// Held, with its menu open or carried: it lifts off the strip, so it's clear which page it is. The
  /// outline only ever means the page in view.
  var lifted: Bool
  var awake: Bool
  var bridge: CanvasBridge
  var action: () -> Void
  @State private var picture: UIImage?
  @Environment(\.tali) private var c

  static let numberRoom: CGFloat = 30

  private struct Wanted: Equatable {
    var version: Int
    var awake: Bool
  }

  var body: some View {
    Button(action: action) {
      HStack(alignment: .top, spacing: 0) {
        Text("\(number)").font(TaliType.labelMedium).foregroundStyle(selected ? c.accent : c.inkFaint).lineLimit(1).minimumScaleFactor(0.7)
          .frame(width: 24, alignment: .trailing).padding(.trailing, 6).padding(.top, 2)
          .opacity(slot.leaving ? 0 : 1).animation(Ease.outStrong(duration: PuffTiming.elementLeave), value: slot.leaving)
        Color(uiColor: bridge.coordinator?.parent.settings.paper.paperColor ?? .white)
          .overlay { if let shows = picture ?? bridge.strip.picture(slot.id) { Image(uiImage: shows).resizable().scaledToFill() } }
          .frame(height: height)
          .clipShape(RoundedRectangle(cornerRadius: 8))
          .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected ? c.accent : c.line, lineWidth: selected ? 2.5 : 1))
          // Only the page in view casts a soft shadow: one on every row was drawn off screen for each
          // as the strip scrolled.
          .shadow(color: c.accent.opacity(lifted ? 0.42 : selected ? 0.18 : 0), radius: lifted ? 11 : selected ? 6 : 0, y: lifted ? 6 : 1)
          .scaleEffect(lifted ? 1.07 : 1)
          .animation(Ease.outStrong(duration: 0.22), value: lifted)
          .animation(Ease.outStrong(duration: 0.18), value: selected)
          .puffBox(leaving: slot.leaving)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(StripPress())
    .accessibilityLabel(L("look_at_page_n", number))
    .accessibilityIdentifier("strip-page-\(number - 1)")
    .task(id: Wanted(version: slot.version, awake: awake)) {
      let strip = bridge.strip
      guard awake else { return }
      if strip.isDrawn(slot) {
        picture = strip.picture(slot.id)
        return
      }
      // Rows flying past in a fast scroll are gone before this: only the ones she stops on are drawn.
      // A page being written on waits until she stops for a moment, so drawing it never holds up the pen.
      try? await Task.sleep(for: .milliseconds(slot.soon || strip.picture(slot.id) == nil ? 90 : 1200))
      guard !Task.isCancelled, let i = strip.slots.firstIndex(where: { $0.id == slot.id }) else { return }
      if let made = await bridge.pageImageLater(i, width: 240), !Task.isCancelled {
        strip.keep(made, for: slot)
        picture = made
      }
    }
  }
}

/// Pressed in a little, quickly, back a touch slower.
private struct StripPress: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed ? 0.96 : 1)
      .animation(Ease.outStrong(duration: configuration.isPressed ? 0.09 : 0.16), value: configuration.isPressed)
  }
}
