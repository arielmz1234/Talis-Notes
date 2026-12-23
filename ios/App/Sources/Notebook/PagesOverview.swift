import PencilKit
import SwiftUI
import TaliCore

/// Lets SwiftUI views ask the canvas for things it alone has (page pictures).
@MainActor
final class CanvasBridge {
  weak var coordinator: NoteCanvas.Coordinator?
  /// Called once the pages have been laid out again, so page pictures can be redrawn.
  var pagesChanged: () -> Void = {}
  /// Called once the pages have been laid out again: the voice memos beside them went with them.
  var memosMoved: () -> Void = {}

  /// The page strip's pages, kept in step with whatever is done to the notebook's.
  let strip = StripPages()

  func pageImage(_ i: Int, width: CGFloat) -> UIImage? { coordinator?.pageImage(i, width: width) }
  /// The same, drawn off the main thread, once the page on screen has been drawn.
  func pageImageLater(_ i: Int, width: CGFloat) async -> UIImage? { await coordinator?.pageImageLater(i, width: width) }
}

/// Draws the small pictures of pages, one after another.
actor PagePictures {
  static let shared = PagePictures()

  /// The page's layer, handed over to be drawn from here: it draws from its own copy of everything, under
  /// its lock, so any thread may ask it to.
  struct Source: @unchecked Sendable { let page: PagesLayer }

  func make(of r: CGRect, width: CGFloat, from source: Source) -> UIImage? {
    guard !Task.isCancelled else { return nil }
    return NoteCanvas.Coordinator.picture(of: r, width: width, from: source.page)
  }
}

extension NoteCanvas.Coordinator {
  /// Page [i] with its paper and writing, [width] points wide.
  func pageImage(_ i: Int, width: CGFloat) -> UIImage? {
    guard let pages else { return nil }
    return Self.picture(of: CGRect(layout.rect(i)), width: width, from: pages.pages)
  }

  /// [pageImage] for the strip and the overview's small pages: one at a time in the background, after
  /// the page on screen, so they never hold up the page or the pen. Nil while the notebook is still
  /// being read in (they're asked for again then).
  func pageImageLater(_ i: Int, width: CGFloat) async -> UIImage? {
    for _ in 0..<60 {
      guard pages?.tiles.busy == true, !Task.isCancelled else { break }
      try? await Task.sleep(for: .milliseconds(50))
    }
    guard filled, !Task.isCancelled, let source = pages.map({ PagePictures.Source(page: $0.pages) }) else { return nil }
    return await PagePictures.shared.make(of: CGRect(layout.rect(i)), width: width, from: source)
  }

  nonisolated static func picture(of r: CGRect, width: CGFloat, from page: PagesLayer) -> UIImage {
    let scale = width / r.width
    let size = CGSize(width: width, height: (r.height * scale).rounded())
    return UIGraphicsImageRenderer(size: size).image { ctx in
      let cg = ctx.cgContext
      cg.saveGState()
      cg.scaleBy(x: scale, y: scale)
      cg.translateBy(x: -r.minX, y: -r.minY)
      cg.clip(to: r)
      // The page draws the writing too.
      _ = page.paint(in: cg, scale: scale, pixels: abs(cg.ctm.a))
      cg.restoreGState()
    }
  }

  /// Deletes page [i] with everything on it; the pages after it move up (Android's `deletePage`).
  /// The only page is cleared instead.
  func deletePage(_ i: Int) { rearrangePages(Pages.withoutPages(pageCount, [i])) }

  /// Lays the pages out again as [order] (old page numbers, top to bottom) with everything on them
  /// (Android's `rearrangePages`): a page left out is deleted, one listed twice is copied, and
  /// `Pages.blank` is a new empty one. One undo step. With [stay] (the page strip) what's on screen
  /// stays where it is, though its page may have another number now.
  /// [stripMoved]: the strip shows the new order already.
  func rearrangePages(_ order: [Int], stay: Bool = false, stripMoved: Bool = false) {
    finishText()
    saveNow()
    let here = pageInView
    let down = stay ? order.firstIndex(of: here).map { $0 - here } ?? 0 : 0
    let before = (try? parent.db.items(of: parent.notebook.id)) ?? []
    var z = before.map(\.z).max() ?? 0
    let plan = layout.rearranged(before, count: pageCount, order: order, between: parent.settings.between, newId: { newId() }, nextZ: &z)
    let kept = Set(before.map(\.id))
    if !stripMoved {
      if stay, order.contains(here) { parent.bridge?.strip.keepOutline(on: here) }
      parent.bridge?.strip.rearrange(order)
    }
    // The page as it was stays up, moved with what's in view, until it's drawn afresh.
    if down != 0 { pages?.tiles.reset(shift: CGVector(dx: 0, dy: CGFloat(Float(down) * layout.pitch))) }
    replaceRows(
      remove: plan.removed, put: plan.written, count: plan.count,
      back: (remove: plan.written.map(\.id).filter { !kept.contains($0) }, put: before, count: pageCount))
    if down != 0, let canvas {
      canvas.setContentOffset(CGPoint(x: canvas.contentOffset.x, y: canvas.contentOffset.y + CGFloat(Float(down) * layout.pitch) * canvas.zoomScale), animated: false)
    }
    settleInside()
  }

  /// A new empty page straight after page [i], with the notebook's own paper and size; [go]: shown.
  func insertPage(after i: Int, go: Bool = true) {
    guard paged else { return }
    rearrangePages(Pages.withBlank(pageCount, after: min(max(i, 0), pageCount - 1)), stay: !go)
    if go { goToPage(i + 1) }
  }

  /// What was added to [which] pages: everything but a PDF's own page and voice memos (the owner:
  /// she deletes those herself).
  private func added(to which: Set<Int>) -> [PageItem] {
    guard paged else { return [] }
    let all = pageItems
    let home = PageHomes.of(all.map { $0.homeItem(in: layout, between: parent.settings.between) }, in: layout, count: pageCount)
    return all.filter { item in item.picture?.pdfPage != true && which.contains(home[item.id] ?? 0) }
  }

  func canClear(_ which: Set<Int>) -> Bool { !added(to: which).isEmpty }

  /// Takes off everything added to [which] pages; a PDF page or slide stays, and so do voice memos. One undo step.
  func clearPages(_ which: Set<Int>) {
    finishText()
    let gone = added(to: which)
    clearSelection()
    commit(remove: gone, add: [])
    parent.bridge?.strip.redrawAll()
  }

  /// The page in the middle of the screen, and all those showing.
  var pageInView: Int {
    guard let canvas else { return 0 }
    return min(max(layout.indexAt(Float((canvas.contentOffset.y + canvas.bounds.height / 2) / max(canvas.zoomScale, 0.01))), 0), max(pageCount - 1, 0))
  }

  var pagesInView: ClosedRange<Int> {
    guard let canvas, paged else { return 0...0 }
    let z = max(canvas.zoomScale, 0.01), last = max(pageCount - 1, 0)
    let first = min(max(layout.indexAt(Float(canvas.contentOffset.y / z)), 0), last)
    return first...max(first, min(layout.indexAt(Float((canvas.contentOffset.y + canvas.bounds.height) / z)), last))
  }

  private func replaceRows(remove: [String], put: [ItemRow], count: Int, back: (remove: [String], put: [ItemRow], count: Int)) {
    for id in remove { try? parent.db.removeItem(id) }
    for r in put { try? parent.db.put(r, in: parent.notebook.id) }
    pageCount = count
    persistPages()
    canvas?.undoManager?.registerUndo(withTarget: self) { coord in
      MainActor.assumeIsolated { coord.replaceRows(remove: back.remove, put: back.put, count: back.count, back: (remove, put, count)) }
    }
    clearSelection()
    load()
    touch()
    parent.bridge?.memosMoved()
    parent.bridge?.pagesChanged()
    parent.bridge?.strip.redrawAll()
  }
}

/// All the pages at a glance (Android's `PagesOverview`): tap one to look closer, then go to it or
/// delete it; hold one and drag it to move it (the others make way; picked pages in an unbroken run
/// move together); Select picks several to duplicate or delete together; a deleted page lifts away
/// on a puff; Add page at the end.
struct PagesOverview: View {
  var count: Int
  var current: Int
  /// The pages' width over height.
  var aspect: CGFloat
  var bridge: CanvasBridge
  var onGo: (Int) -> Void
  var onAdd: () -> Void
  /// The pages laid out again (old page numbers, top to bottom), and what to tell her.
  var onRearrange: ([Int], String) -> Void
  /// Takes everything added off these pages.
  var onClear: (Set<Int>) -> Void
  /// The page already picked as it opens (from the page strip).
  var startPicked: Int? = nil
  var onClose: () -> Void
  @Environment(\.tali) private var c
  @Environment(\.scenePhase) private var scenePhase
  @State private var peek: Int?
  /// The pages being asked about before they're cleared, and whether the picked ones have anything to clear.
  @State private var clearing: Set<Int>?
  @State private var clears = false
  @State private var confirming: Int?
  /// Pages picked to duplicate or delete; nil when not picking.
  @State private var picked: Set<Int>?
  @State private var deletingPicked = false
  /// The order while a page is being dragged, the one held, and the pages carried with it.
  @State private var order: [Int]?
  @State private var held: Int?
  @State private var carried: [Int] = []
  /// When the last hold let go (a tap ending it is ignored).
  @State private var heldUntil = Date.distantPast
  /// Where each page's tile is in the grid, where the finger is while holding one, and where on the tile it took hold.
  @State private var frames: [Int: CGRect] = [:]
  @State private var dragAt: CGPoint?
  /// Where on the held page the finger is; nil until the finger's place is known (the hold can end
  /// before the drag reports one), so the page never jumps to put its middle under the finger.
  @State private var grab: CGSize?
  /// Where the carried pages' tiles were when they were picked up: they're drawn floating under the
  /// finger from there, apart from the grid (see `floating`).
  @State private var liftedFrom: [Int: CGRect] = [:]
  /// Pages just let go, gliding into their new places; the notebook is laid out again after that.
  @State private var landing: PageLanding?
  /// Pages lifting away on a puff before they're deleted.
  @State private var leaving: Set<Int> = []
  /// Each page's latest picture, so after a move the tiles show the right page while new pictures are made.
  @State private var thumbs: [Int: UIImage] = [:]
  @State private var version = 0

  fileprivate static var columns: [GridItem] { [GridItem(.adaptive(minimum: UIScreen.main.bounds.width < 400 ? 112 : 132), spacing: 18)] }

  /// A drag let go outside the pages never drops, and SwiftUI doesn't say so: an order left over
  /// from it counts only while it still lists every page, and goes at the next tap.
  private var shown: [Int] {
    if let order, order.count == count { return order }
    return Array(0..<count)
  }

  var body: some View {
    ZStack {
      VStack(alignment: .leading, spacing: 14) {
        header
        ScrollViewReader { proxy in
        ScrollView {
          // 132 across, as on Android; on a narrow phone (an iPhone SE, 375) a little less, so two
          // columns still fit and a page isn't one giant tile.
          LazyVGrid(columns: Self.columns, spacing: 18) {
            ForEach(Array(shown.enumerated()), id: \.element) { at, i in
              PageTile(
                index: i, number: at + 1, aspect: aspect, selected: isCurrent(i, at: at), picking: picked != nil,
                picked: picked?.contains(i) == true, lifted: held != nil && landing == nil && carried.contains(i), picture: thumbs[i], bridge: bridge, version: version,
                onPicture: { thumbs[i] = $0 }
              ) {
                // The touch that ended a hold can still count as a tap: it mustn't undo the pick.
                if held != nil || Date().timeIntervalSince(heldUntil) < 0.5 { return }
                order = nil
                held = nil
                carried = []
                if var p = picked {
                  if p.contains(i) { p.remove(i) } else { p.insert(i) }
                  picked = p
                } else {
                  withAnimation(Ease.outStrong(duration: 0.24)) { peek = i }
                }
              }
              .puffBox(leaving: leaving.contains(i))
              .background(GeometryReader { g in Color.clear.preference(key: PageFrames.self, value: [i: g.frame(in: .named("pages-grid"))]) })
              // A carried page's own tile only keeps its place in the grid; it's drawn under the finger (see `floating`).
              // (Not quite 0: the tile is still the one being held.)
              .opacity(held != nil && carried.contains(i) ? 0.001 : 1)
            }
            if picked == nil { addTile }
          }
          .padding(4)
          .overlay(alignment: .topLeading) { floating }
          // Holding a page picks it (or, while picking, takes the unbroken run it's in); dragging then moves them.
          .background(
            PageHold(
              page: { p in landing == nil ? frames.first { $0.value.contains(p) }?.key : nil },
              onTake: { i, p, _ in if held == nil { take(i, at: p) } }, onMove: { p, _ in follow(p) }, onEnd: { _ in letGo() })
          )
          .coordinateSpace(name: "pages-grid")
          .onPreferenceChange(PageFrames.self) { frames = $0 }
        }
        .onAppear {
          // Opened from a page in the strip: that one is picked, and in sight.
          guard let i = startPicked else { return }
          picked = [i]
          DispatchQueue.main.async { proxy.scrollTo(i, anchor: .center) }
        }
        }
      }
      .padding(24)
      .frame(maxWidth: 900, maxHeight: .infinity)
      .cloudSurface(radius: 24, crown: .none, shadowDepth: 12, card: true)
      // While pages glide into place, touches wait (and don't fall through to the tint, which closes).
      .overlay { if landing != nil { Color.clear.contentShape(Rectangle()).onTapGesture {} } }
      .padding(24)
      if let i = peek {
        c.scrim.ignoresSafeArea().onTapGesture { withAnimation(.easeOut(duration: 0.16)) { peek = nil } }
        PagePeek(
          index: i, aspect: aspect, bridge: bridge,
          onAddAfter: {
            withAnimation(.easeOut(duration: 0.16)) { peek = nil }
            relay(Pages.withBlank(count, after: i), "")
          },
          onClear: { askToClear([i]) },
          onDelete: count > 1 ? { withAnimation(Ease.outStrong(duration: 0.22)) { confirming = i } } : nil,
          onGo: {
            onGo(i)
            onClose()
          }
        )
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
      }
      // Our own card, as on Android, not iOS's pop-over (the owner, 3 Dec 2026). No tint of its own:
      // the overview's stays as it is.
      if confirming != nil || deletingPicked || clearing != nil {
        DialogOverlay(dim: false, onClose: closeConfirm) { confirmCard }
          .zIndex(5)
      }
    }
    .puffLayerHost()
    .onChange(of: picked, initial: true) { _, now in clears = now.map { bridge.coordinator?.canClear($0) == true } ?? false }
    .onChange(of: count) { _, _ in
      landing?.done = true
      landing = nil
      picked = nil
      order = nil
      held = nil
      carried = []
    }
    .onAppear { bridge.pagesChanged = { version += 1 } }
    .onDisappear {
      bridge.pagesChanged = {}
      // Closed, or the app left, while pages were still gliding: they move all the same.
      if let l = landing { finishMove(l) }
    }
    .onChange(of: scenePhase) { _, phase in if phase != .active, let l = landing { finishMove(l) } }
  }

  /// The page she's on wears the accent. While pages land it's already marked at the place she'll be
  /// on once they've moved, so the mark doesn't hop.
  private func isCurrent(_ page: Int, at place: Int) -> Bool { picked == nil && (landing == nil ? page : place) == current }

  private func closeConfirm() {
    withAnimation(.easeOut(duration: 0.16)) {
      confirming = nil
      deletingPicked = false
      clearing = nil
    }
  }

  /// Are you sure? for the page being looked at, or for the pages picked.
  @ViewBuilder private var confirmCard: some View {
    if let which = clearing {
      ClearPagesCard(pages: which, onClose: closeConfirm) {
        closeConfirm()
        withAnimation(.easeOut(duration: 0.16)) { peek = nil }
        picked = nil
        onClear(which)
        version += 1
      }
    } else if let i = confirming {
      DeletePageCard(page: i, onClose: closeConfirm) {
        closeConfirm()
        puffAway([i], L("page_n_deleted_undo_brings_the", i + 1))
      }
    } else {
      ConfirmCard(
        title: pickedTitle,
        message: picked?.count == count ? L("everything_on_them_is_removed_and") : L("they_go_with_everything_on_them"),
        confirm: picked?.count == count ? L("clear_pages") : L("delete"), destructive: true, onClose: closeConfirm
      ) {
        let gone = picked ?? []
        let all = gone.count == count
        closeConfirm()
        picked = nil
        puffAway(gone, all ? L("pages_cleared_undo_brings_them_back") : gone.count == 1 ? L("page_deleted_undo_brings_it_back") : L("n_pages_deleted_undo_brings_them", gone.count))
      }
    }
  }

  private var pickedTitle: String {
    let n = picked?.count ?? 0
    return n == count ? L("clear_every_page") : n == 1 ? L("delete_1_page") : L("delete_n_pages", n)
  }

  /// The title beside its buttons; on a phone, the buttons under it.
  private var header: some View {
    ViewThatFits(in: .horizontal) {
      wideHeader(countInTitle: false)
      wideHeader(countInTitle: true)
      // Always as tall, so a page held to pick it stays under the finger.
      VStack(alignment: .leading, spacing: 10) {
        heading(countInTitle: true)
          .frame(maxWidth: .infinity, alignment: .leading)
          // Beside how many are picked: all or none, and Done.
          .overlay(alignment: .trailing) { if let chosen = picked { pickEnds(chosen).padding(.leading, 118).transition(.opacity) } }
        Group {
          if let chosen = picked {
            namedTools(chosen).transition(.opacity)
          } else {
            actions(counted: false).frame(maxWidth: .infinity, alignment: .trailing)
          }
        }
        .frame(height: 48)
      }
    }
    .animation(Ease.outStrong(duration: 0.22), value: picked != nil)
  }

  private func wideHeader(countInTitle: Bool) -> some View {
    HStack(alignment: .center) {
      heading(countInTitle: countInTitle)
      Spacer(minLength: 12)
      actions(counted: !countInTitle)
    }
  }

  /// Where the buttons leave no room for it, how many are picked takes the hint's place.
  private func heading(countInTitle: Bool) -> some View {
    let hint = (count == 1 ? L("t_1_page") : L("n_pages", count)) + L("tap_a_page_to_look_closer")
    return VStack(alignment: .leading, spacing: 2) {
      Text(L("pages")).font(TaliType.titleLarge).foregroundStyle(c.ink)
      if countInTitle, let n = picked?.count {
        Text(n == 1 ? L("t_1_selected") : L("n_selected", n)).font(TaliType.bodyMedium.weight(.semibold)).foregroundStyle(c.ink).fixedSize()
      } else {
        Text(picked != nil ? L("tap_pages_to_pick_them") : hint).font(TaliType.bodyMedium).foregroundStyle(c.inkMuted)
      }
    }
  }

  /// Select all or none, and Done, in words; where the longer words don't fit, "All" and "None".
  private func pickEnds(_ chosen: Set<Int>) -> some View {
    let all = chosen.count == count
    func ends(_ every: String, _ none: String) -> some View {
      HStack(spacing: 8) {
        Button { picked = all ? [] : Set(0..<count) } label: {
          // As wide as the longer of its two words, so nothing moves as it changes.
          ZStack {
            Text(every).hidden()
            Text(none).hidden()
            Text(all ? none : every)
          }
        }
        .buttonStyle(QuietButtonStyle(side: 12)).fixedSize()
        .accessibilityLabel(all ? L("select_none") : L("select_all"))
        Button(L("done")) { picked = nil }.buttonStyle(PrimaryButtonStyle(side: 14)).fixedSize()
      }
    }
    return ViewThatFits(in: .horizontal) {
      ends(L("select_all"), L("select_none"))
      ends(L("all_short"), L("none_short"))
    }
  }

  @ViewBuilder private func actions(counted: Bool) -> some View {
    if let chosen = picked {
      HStack(spacing: 10) {
        if counted {
          Text(chosen.count == 1 ? L("t_1_selected") : L("n_selected", chosen.count)).font(TaliType.titleMedium).foregroundStyle(c.ink).fixedSize()
        }
        Button(chosen.count == count ? L("select_none") : L("select_all")) { picked = chosen.count == count ? [] : Set(0..<count) }
          .buttonStyle(QuietButtonStyle()).fixedSize()
        pickedTools(chosen)
        Button(L("done")) { picked = nil }.buttonStyle(PrimaryButtonStyle()).fixedSize()
      }
      .transition(.opacity.combined(with: .offset(y: 8)))
    } else {
      HStack(spacing: 8) {
        if count > 1 { Button(L("select")) { picked = [] }.buttonStyle(QuietButtonStyle()).fixedSize().accessibilityIdentifier("pages-select") }
        Button(L("done"), action: onClose).buttonStyle(QuietButtonStyle()).fixedSize()
      }
      .transition(.opacity)
    }
  }

  // ---- What can be done to the pages picked

  private func addAfter(_ chosen: Set<Int>) {
    guard let i = chosen.first else { return }
    picked = nil
    relay(Pages.withBlank(count, after: i), "")
  }

  private func duplicate(_ chosen: Set<Int>) {
    picked = nil
    relay(Pages.withCopies(count, chosen), chosen.count == 1 ? L("page_duplicated") : L("n_pages_duplicated", chosen.count))
  }

  private func askToClear(_ chosen: Set<Int>) { withAnimation(Ease.outStrong(duration: 0.22)) { clearing = chosen } }
  private func askToDelete() { withAnimation(Ease.outStrong(duration: 0.22)) { deletingPicked = true } }

  /// Add after only while one page is picked; the only page can be cleared, not deleted.
  private func pickedTools(_ chosen: Set<Int>) -> some View {
    HStack(spacing: 0) {
      if chosen.count == 1 { ToolIcon(system: "doc.badge.plus", label: L("add_a_page_after")) { addAfter(chosen) } }
      ToolIcon(system: "doc.on.doc", label: L("duplicate"), enabled: !chosen.isEmpty) { duplicate(chosen) }
      ToolIcon(system: "eraser", label: L("clear_page"), enabled: clears) { askToClear(chosen) }
      if count > 1 { ToolIcon(system: "trash", label: L("delete"), enabled: !chosen.isEmpty, action: askToDelete) }
    }
    .padding(.horizontal, 4)
    .frame(minHeight: 44)
    .background(RoundedRectangle(cornerRadius: 16).fill(c.sunken.opacity(0.7)))
  }

  /// The same on a phone: a line of their own, each with its name under it.
  private func namedTools(_ chosen: Set<Int>) -> some View {
    HStack(spacing: 0) {
      if chosen.count == 1 { NamedTool(icon: "doc.badge.plus", label: L("add_after"), says: L("add_a_page_after")) { addAfter(chosen) } }
      NamedTool(icon: "doc.on.doc", label: L("duplicate"), enabled: !chosen.isEmpty) { duplicate(chosen) }
      NamedTool(icon: "eraser", label: L("clear_short"), says: L("clear_page"), enabled: clears) { askToClear(chosen) }
      if count > 1 { NamedTool(icon: "trash", label: L("delete"), enabled: !chosen.isEmpty, warning: true, action: askToDelete) }
    }
    .padding(.horizontal, 4)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(RoundedRectangle(cornerRadius: 16).fill(c.sunken.opacity(0.7)))
  }

  private var addTile: some View {
    Button(action: {
      onAdd()
      version += 1
    }) {
      VStack(spacing: 8) {
        RoundedRectangle(cornerRadius: 10).strokeBorder(c.inkFaint.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [8, 6]))
          .aspectRatio(aspect, contentMode: .fit)
          .overlay(Image(systemName: "plus").font(.system(size: 26)).foregroundStyle(c.accent))
        Text(L("add_page")).font(TaliType.labelLarge).foregroundStyle(c.inkMuted)
      }
    }
    .buttonStyle(PressStyle())
    .accessibilityLabel(L("add_a_page"))
  }

  /// The peek closes, the pages' tiles lift away on a puff together, then they go.
  private func puffAway(_ gone: Set<Int>, _ message: String) {
    withAnimation(.easeOut(duration: 0.16)) { peek = nil }
    leaving = gone
    let left = Pages.withoutPages(count, gone)
    Task { @MainActor in
      try? await Task.sleep(for: .seconds(PuffTiming.leave))
      leaving = []
      relay(left, message)
    }
  }

  /// The pages laid out as [order]; their pictures follow them to their new places.
  private func relay(_ order: [Int], _ message: String) {
    thumbs = Dictionary(uniqueKeysWithValues: order.enumerated().compactMap { at, page in thumbs[page].map { (at, $0) } })
    onRearrange(order, message)
    version += 1
  }

  /// Held long enough: the page is picked (Android's hold), and lifts with the pages it carries.
  private func take(_ i: Int, at p: CGPoint?) {
    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    if picked == nil || !(picked?.contains(i) ?? false) {
      withAnimation(Ease.outStrong(duration: 0.2)) { picked = (picked ?? []).union([i]) }
    }
    let run = Pages.carried(with: i, picked: picked)
    let all = run.contains(i) ? run : [i]
    liftedFrom = Dictionary(uniqueKeysWithValues: all.compactMap { page in frames[page].map { (page, $0) } })
    // At once, not eased in: the floating tiles take over from the grid's in the same frame.
    held = i
    carried = all
    order = Array(0..<count)
    let f = frames[i] ?? .zero
    grab = p.map { CGSize(width: $0.x - f.midX, height: $0.y - f.midY) }
    dragAt = p ?? CGPoint(x: f.midX, y: f.midY)
  }

  /// The held page follows the finger; passing over another page, the carried ones take its place.
  private func follow(_ p: CGPoint) {
    // The first place the finger is reported: that's where it holds the page.
    if grab == nil, let h = held, let f = liftedFrom[h] { grab = CGSize(width: p.x - f.midX, height: p.y - f.midY) }
    dragAt = p
    guard let o = order else { return }
    guard let target = frames.first(where: { !carried.contains($0.key) && $0.value.contains(p) })?.key else { return }
    let moved = Pages.moving(carried, in: o, onto: target)
    if moved != o { withAnimation(Ease.outStrong(duration: 0.22)) { order = moved } }
  }

  /// Let go: moved pages go to their new places; held without moving, the page just stays picked.
  private func letGo() {
    guard let h = held, landing == nil else { return }
    heldUntil = Date()
    if let o = order, o.count == count, o != Array(0..<count), let to = o.firstIndex(of: h) {
      let l = PageLanding(order: o, message: carried.count > 1 ? L("n_pages_moved", carried.count) : L("page_n_moved_to_n", h + 1, to + 1))
      withAnimation(Ease.outStrong(duration: PageLanding.glide)) {
        landing = l
        picked = nil
      }
      Task { @MainActor in
        try? await Task.sleep(for: .seconds(PageLanding.glide + PageLanding.rest))
        finishMove(l)
      }
    } else {
      dragAt = nil
      withAnimation(Ease.outStrong(duration: 0.2)) {
        order = nil
        held = nil
        carried = []
      }
    }
  }

  /// The carried pages, drawn over the grid exactly under the finger: the held one where it was
  /// taken hold of, the pages carried with it as far from it as they were, so they travel as one
  /// block (Android's `lift`). They used to be the grid's own tiles pushed over by how far the
  /// finger was from their slot; but as the other pages made way the slot moved, with an animation
  /// the push knew nothing of, and the page slid out from under the finger and back.
  @ViewBuilder private var floating: some View {
    if let h = held, let at = dragAt, let home = liftedFrom[h] {
      let grab = grab ?? CGSize(width: at.x - home.midX, height: at.y - home.midY)
      // How far the block is from where it was picked up: under the finger, then on its new place.
      let slot = frames[h] ?? home
      let by = landing == nil
        ? CGSize(width: at.x - grab.width - home.midX, height: at.y - grab.height - home.midY)
        : CGSize(width: slot.midX - home.midX, height: slot.midY - home.midY)
      ForEach(carried.filter { liftedFrom[$0] != nil }, id: \.self) { i in
        let f = liftedFrom[i] ?? home
        // Landing, each page goes to its own place (a row may break elsewhere than where they came from).
        let own = landing == nil ? nil : frames[i]
        let place = shown.firstIndex(of: i) ?? i
        PageTile(
          index: i, number: place + 1, aspect: aspect, selected: landing != nil && isCurrent(i, at: place), picking: picked != nil,
          picked: picked?.contains(i) == true, lifted: landing == nil, picture: thumbs[i], bridge: bridge, version: version, makesPicture: false,
          onPicture: { _ in }, action: {}
        )
        .frame(width: f.width, height: f.height)
        .position(x: own?.midX ?? f.midX + by.width, y: own?.midY ?? f.midY + by.height)
        .zIndex(i == h ? 2 : 1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
      }
    }
  }

  /// The pages let go have landed: they and everything on them move to where they were dropped.
  ///
  /// The tiles are keyed by page number, so once the new order is the pages' own, each tile takes
  /// the place of the page now at its number: done with no animation (the pictures were handed on
  /// first), nothing slides back. The notebook's own rearranging (saving and loading every item)
  /// holds the screen still for a moment, so it comes only once everything is at rest: there's
  /// nothing moving to stop (the owner, 4 Dec 2026). Happens once per drop, however it ends.
  private func finishMove(_ l: PageLanding) {
    guard !l.done else { return }
    l.done = true
    let o = l.order
    var still = Transaction()
    still.disablesAnimations = true
    withTransaction(still) {
      thumbs = Dictionary(uniqueKeysWithValues: o.enumerated().compactMap { at, page in thumbs[page].map { (at, $0) } })
      landing = nil
      order = nil
      held = nil
      carried = []
      dragAt = nil
    }
    // New pictures are made once the notebook says it has moved them (`pagesChanged`), never before.
    DispatchQueue.main.async { onRearrange(o, l.message) }
  }
}

/// The pages of a notebook, to pick which ones to export (Android's `ChoosePages`): the same card and
/// tiles as [PagesOverview], but a tap only picks. Done hands back what's picked.
struct ChoosePages: View {
  var count: Int
  var current: Int
  var aspect: CGFloat
  var bridge: CanvasBridge
  var already: Set<Int>
  var onClose: () -> Void
  var onChoose: (Set<Int>) -> Void
  @Environment(\.tali) private var c
  @State private var picked: Set<Int> = []
  @State private var thumbs: [Int: UIImage] = [:]

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      ViewThatFits(in: .horizontal) {
        HStack(alignment: .center) {
          title
          Spacer(minLength: 12)
          buttons(side: nil)
        }
        VStack(alignment: .leading, spacing: 10) {
          title
          buttons(side: 10).frame(maxWidth: .infinity, alignment: .trailing)
        }
      }
      ScrollViewReader { scroll in
        ScrollView {
          LazyVGrid(columns: PagesOverview.columns, spacing: 18) {
            ForEach(0..<count, id: \.self) { i in
              PageTile(
                index: i, number: i + 1, aspect: aspect, selected: false, picking: true, picked: picked.contains(i), lifted: false, picture: thumbs[i],
                bridge: bridge, version: 0, onPicture: { thumbs[i] = $0 }
              ) {
                if picked.contains(i) { picked.remove(i) } else { picked.insert(i) }
              }
            }
          }
          .padding(4)
        }
        .onAppear {
          picked = already
          scroll.scrollTo(already.min() ?? current, anchor: .top)
        }
      }
    }
    .padding(24)
    .frame(maxWidth: 900, maxHeight: .infinity)
    .cloudSurface(radius: 24, crown: .none, shadowDepth: 12, card: true)
    .padding(24)
  }

  private var title: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(L("pages_to_export")).font(TaliType.titleLarge).foregroundStyle(c.ink)
      Text(picked.isEmpty ? L("tap_pages_to_pick_them") : picked.count == 1 ? L("t_1_selected") : L("n_selected", picked.count))
        .font(TaliType.bodyMedium).foregroundStyle(c.inkMuted)
    }
  }

  private func buttons(side: CGFloat?) -> some View {
    let all = picked.count == count
    let quiet = side.map { QuietButtonStyle(side: $0) } ?? QuietButtonStyle()
    return HStack(spacing: 8) {
      Button { picked = all ? [] : Set(0..<count) } label: {
        // As wide as the longer of its two words, so nothing moves as it changes.
        ZStack {
          Text(L("select_all")).hidden()
          Text(L("select_none")).hidden()
          Text(all ? L("select_none") : L("select_all"))
        }
      }
      .buttonStyle(quiet).fixedSize()
      Button(L("cancel"), action: onClose).buttonStyle(quiet).fixedSize()
      Button(L("done")) { onChoose(picked) }.buttonStyle(PrimaryButtonStyle()).fixedSize().accessibilityIdentifier("choose-pages-done")
    }
  }
}

/// A drop on its way: the order the pages will have, and what to tell her. A class, so that whatever
/// ends it (the glide, closing the pages, leaving the app) sees whether it has been done already.
@MainActor
private final class PageLanding {
  static let glide = 0.22
  static let rest = 0.18
  let order: [Int]
  let message: String
  var done = false

  init(order: [Int], message: String) {
    self.order = order
    self.message = message
  }
}

/// Where each page's tile is, in the grid.
private struct PageFrames: PreferenceKey {
  static let defaultValue: [Int: CGRect] = [:]
  static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) { value.merge(nextValue()) { $1 } }
}

private struct PageTile: View {
  var index: Int
  var number: Int
  var aspect: CGFloat
  var selected: Bool
  var picking: Bool
  var picked: Bool
  /// Carried with the page being dragged: it lifts a little.
  var lifted: Bool
  var picture: UIImage?
  var bridge: CanvasBridge
  var version: Int
  /// Off for the copy that floats under the finger while a page is carried: it shows the picture it's given.
  var makesPicture = true
  var onPicture: (UIImage) -> Void
  var action: () -> Void
  @Environment(\.tali) private var c

  var body: some View {
    VStack(spacing: 8) {
        Color.white
          .aspectRatio(aspect, contentMode: .fit)
          .overlay { if let picture { Image(uiImage: picture).resizable().scaledToFill() } }
          .clipShape(RoundedRectangle(cornerRadius: 10))
          .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected || picked ? c.accent : c.line, lineWidth: selected || picked ? 2.5 : 1))
          .overlay(alignment: .topTrailing) {
            // While picking, a check circle in the corner: filled when picked.
            if picking {
              Circle().fill(picked ? c.accent : Color.white.opacity(0.9))
                .overlay(Circle().stroke(picked ? c.accent : c.inkFaint, lineWidth: 1.5))
                .overlay { if picked { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.white) } }
                .frame(width: 26, height: 26)
                .shadow(color: .black.opacity(0.15), radius: 3)
                .padding(8)
                .transition(.opacity.combined(with: .scale(scale: 0.7)))
            }
          }
          .shadow(color: c.accent.opacity(0.2), radius: (selected ? 10 : 5) + (lifted ? 14 : 0), y: 3)
          .scaleEffect(lifted ? 1.05 : 1)
        Text("\(number)").font(TaliType.labelLarge).foregroundStyle(selected ? c.onAccent : c.inkMuted)
          .padding(.horizontal, 10).padding(.vertical, 2)
          .background(RoundedRectangle(cornerRadius: 10).fill(selected ? c.accent : .clear))
      }
      .animation(.easeOut(duration: 0.15), value: picked)
      .animation(Ease.outStrong(duration: 0.2), value: picking)
      .animation(.easeOut(duration: 0.16), value: lifted)
    .contentShape(Rectangle())
    // A tap, not a Button: a Button's touch also fired after a hold that picked or moved the page.
    .onTapGesture(perform: action)
    .accessibilityElement(children: .ignore)
    .accessibilityAddTraits(.isButton)
    .accessibilityAction { action() }
    .accessibilityLabel(picking ? L("pick_page_n", number) : L("look_at_page_n", number))
    .accessibilityAddTraits(picked ? .isSelected : [])
    .task(id: version) { if makesPicture, let made = await bridge.pageImageLater(index, width: 240), !Task.isCancelled { onPicture(made) } }
  }
}

/// One page large over the dimmed overview (or, from the page strip, over the notebook), with what can
/// be done to it above it; only Go to page while just looking.
struct PagePeek: View {
  var index: Int
  var aspect: CGFloat
  var bridge: CanvasBridge
  var onAddAfter: (() -> Void)?
  var onClear: (() -> Void)?
  /// Nil for the only page.
  var onDelete: (() -> Void)?
  var onGo: () -> Void
  @State private var clears = false
  @Environment(\.tali) private var c
  @State private var image: UIImage?

  var body: some View {
    GeometryReader { geo in
      let w = min((geo.size.height - 72) * 0.92 * aspect, geo.size.width * 0.8)
      VStack(spacing: 10) {
        HStack {
          Text(L("page_n", index + 1)).font(TaliType.titleMedium).foregroundStyle(c.inkFaint)
          Spacer()
          if let onAddAfter { round("doc.badge.plus", L("add_a_page_after"), c.accent, onAddAfter) }
          if let onClear, clears { round("eraser", L("clear_page"), c.accent, onClear) }
          if let onDelete { round("trash", L("delete_page"), c.danger, onDelete) }
          round("arrow.up.right", L("go_to_page"), c.accent, onGo)
        }
        Color.white
          .aspectRatio(aspect, contentMode: .fit)
          .overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } }
          .clipShape(RoundedRectangle(cornerRadius: 14))
          .shadow(color: .black.opacity(0.25), radius: 24)
      }
      .frame(width: w)
      .frame(width: geo.size.width, height: geo.size.height)
    }
    .task {
      clears = bridge.coordinator?.canClear([index]) == true
      image = bridge.pageImage(index, width: 1100)
    }
  }

  private func round(_ icon: String, _ label: String, _ tint: Color, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: icon).font(.system(size: 18)).foregroundStyle(tint)
        .frame(width: 44, height: 44).background(Circle().fill(.white).shadow(color: .black.opacity(0.15), radius: 6))
    }
    .buttonStyle(PressStyle())
    .accessibilityLabel(label)
  }
}

/// Are you sure? before a page is deleted, or pages are cleared: from the pages and from the strip.
struct DeletePageCard: View {
  var page: Int
  var onClose: () -> Void
  var onConfirm: () -> Void

  var body: some View {
    ConfirmCard(
      title: L("delete_page_n", page + 1), message: L("the_page_and_everything_on_it"), confirm: L("delete_page"), destructive: true, onClose: onClose, onConfirm: onConfirm)
  }
}

struct ClearPagesCard: View {
  var pages: Set<Int>
  var onClose: () -> Void
  var onConfirm: () -> Void

  var body: some View {
    let one = pages.count == 1
    ConfirmCard(
      title: one ? L("clear_this_page") : L("clear_n_pages", pages.count), message: L("everything_you_added_is_removed"), confirm: one ? L("clear_page") : L("clear_pages"),
      destructive: true, onClose: onClose, onConfirm: onConfirm)
  }
}

/// A button on the phone's line of page tools: its icon with its name under it.
private struct NamedTool: View {
  var icon: String
  var label: String
  /// What it's called out loud, when the name on it is a short one.
  var says: String? = nil
  var enabled = true
  var warning = false
  var action: () -> Void
  @Environment(\.tali) private var c

  var body: some View {
    Button(action: action) {
      VStack(spacing: 3) {
        Image(systemName: icon).font(.system(size: 16)).frame(height: 20)
        Text(label).font(TaliType.labelSmall).lineLimit(1).minimumScaleFactor(0.7)
      }
      .foregroundStyle(warning ? c.danger : c.inkMuted)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .contentShape(Rectangle())
    }
    .buttonStyle(PressStyle())
    .opacity(enabled ? 1 : 0.4)
    .disabled(!enabled)
    .accessibilityLabel(says ?? label)
  }
}

/// The pages' hold, one for the whole grid, on the scroll view itself: scrolling wins as soon as the
/// finger really moves, and waits once a page is held. SwiftUI's own (a hold then a drag on every
/// page) kept the scroll view from scrolling at all, now and then, until something on the card
/// changed (the owner, 5 Dec 2026).
struct PageHold: UIViewRepresentable {
  /// The page under a point of the grid, if it can be held.
  var page: (CGPoint) -> Int?
  /// The finger's place in the pages, and in the window.
  var onTake: (Int, CGPoint, CGPoint) -> Void
  var onMove: (CGPoint, CGPoint) -> Void
  /// The finger lifted (false: something took it away).
  var onEnd: (Bool) -> Void
  /// Whether the pages scroll with the finger near their top or bottom now.
  var scrolls: () -> Bool = { true }
  /// The pages are buttons: a button's own touch kept the hold from ever starting, so it runs beside
  /// it (the button drops the tap that ends a hold, `HoldTracker`), and the list is told to let go.
  var besideButtons = false

  func makeUIView(context: Context) -> Probe { Probe() }

  func updateUIView(_ v: Probe, context: Context) {
    v.hold = self
    v.press.cancelsTouchesInView = !besideButtons
  }

  static func dismantleUIView(_ v: Probe, coordinator: ()) { v.leave() }

  final class Probe: UIView, UIGestureRecognizerDelegate {
    var hold: PageHold?
    private weak var scroll: UIScrollView?
    lazy var press: UILongPressGestureRecognizer = {
      let g = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
      g.minimumPressDuration = 0.4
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

    override func layoutSubviews() {
      super.layoutSubviews()
      install()
    }

    private func install() {
      guard window != nil else { return }
      var v = superview
      while let s = v, !(s is UIScrollView) { v = s.superview }
      guard let list = v as? UIScrollView, list !== scroll else { return }
      leave()
      list.addGestureRecognizer(press)
      scroll = list
    }

    func leave() {
      stopScrolling()
      scroll?.removeGestureRecognizer(press)
      scroll = nil
    }

    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
      g !== press || hold?.page(g.location(in: self)) != nil
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
      g === press && hold?.besideButtons == true && other !== scroll?.panGestureRecognizer
    }

    @objc private func held(_ g: UILongPressGestureRecognizer) {
      let p = g.location(in: self)
      switch g.state {
      case .began:
        if let i = hold?.page(p) {
          // The finger is the page's now: the list doesn't scroll under it.
          if hold?.besideButtons == true, let pan = scroll?.panGestureRecognizer {
            pan.isEnabled = false
            pan.isEnabled = true
          }
          hold?.onTake(i, p, g.location(in: window))
          startScrolling(from: g.location(in: nil))
        }
      case .changed:
        if !moved, let s = startedAt, hypot(g.location(in: nil).x - s.x, g.location(in: nil).y - s.y) >= 12 { moved = true }
        hold?.onMove(p, g.location(in: window))
      case .ended, .cancelled, .failed:
        stopScrolling()
        hold?.onEnd(g.state == .ended)
      default: break
      }
    }

    // With the finger near the top or bottom of the pages (or past them), they scroll along every
    // frame, faster the deeper in, while it rests there too (Android's grid does the same); only
    // once the page has really been moved, so holding one in the bottom row doesn't set it off.
    private var link: CADisplayLink?
    private var lastTick: CFTimeInterval = 0
    private var startedAt: CGPoint?
    private var moved = false

    private func startScrolling(from p: CGPoint) {
      stopScrolling()
      startedAt = p
      moved = false
      lastTick = 0
      let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
      l.add(to: .main, forMode: .common)
      link = l
    }

    private func stopScrolling() {
      link?.invalidate()
      link = nil
      startedAt = nil
    }

    @objc private func tick(_ l: CADisplayLink) {
      guard let list = scroll, press.state == .began || press.state == .changed else { return stopScrolling() }
      defer { lastTick = l.timestamp }
      guard moved, lastTick > 0, hold?.scrolls() == true else { return }
      let y = press.location(in: list).y - list.contentOffset.y
      let speed = EdgeScroll.pages(at: Float(y), height: Float(list.bounds.height))
      guard speed != 0 else { return }
      let dt = min(l.timestamp - lastTick, 0.032)
      let lowest = -list.adjustedContentInset.top
      let highest = max(lowest, list.contentSize.height - list.bounds.height + list.adjustedContentInset.bottom)
      let to = min(max(list.contentOffset.y + CGFloat(speed) * dt, lowest), highest)
      guard abs(to - list.contentOffset.y) > 0.01 else { return }
      list.contentOffset.y = to
      // The page stays under the finger as the grid moves, and the others make way under it.
      hold?.onMove(press.location(in: self), press.location(in: window))
    }
  }
}
