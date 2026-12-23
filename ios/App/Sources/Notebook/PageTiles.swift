import UIKit

/// Everything on the page (paper, pictures, fills, shapes, text and all the writing) drawn in one
/// stack, in square tiles off the main thread, the way Android's `TileCache` draws it.
///
/// Nothing is ever seen loading:
/// - A tile keeps showing what it showed until its new picture is ready, and the new pictures of
///   one change go up together, in one frame (`Group`). Something picked up leaves the page in the
///   same frame its carried copy shows; something put down shows on the page in the frame its
///   carried copy goes.
/// - Tiles are drawn for the zoom at hand, as sharp as the screen (steps of √2). Zooming, the tiles
///   already up are magnified or shrunk with the page until a whole screen of sharper ones is ready,
///   which then replaces them at once, while the fingers are still on the screen.
/// - A ring round the screen is drawn ahead at the same sharpness, and a wide area round it at a
///   quarter of it, so scrolling and zooming out find something already there.
/// - Under all of it, the whole notebook at one coarse level (`overview`, about 20 tiles), so a fast
///   zoom out never shows the page empty past the area drawn ahead: for a moment it's soft there,
///   then the sharp tiles replace it together (the owner's video, 9 Dec 2026: zoomed in, a quick
///   pinch out showed only the writing near where she'd been for ~0.2 s, the rest popping in).
@MainActor
final class PageTiles {
  /// Each tile is this many pixels square.
  nonisolated static let tilePixels = 512
  /// Levels: pixels per world unit is 2^(level/2).
  static let mostLevel = 10
  static let leastLevel = -16
  /// The wide, coarse level is this many levels under the one shown (a quarter as sharp).
  static let backstopBelow = 4
  /// How far round the screen tiles are drawn ahead, in screens on every side.
  static let ahead: CGFloat = 0.35
  static let backstopAhead: CGFloat = 1.5
  /// The whole notebook is kept at the sharpest level that needs at most this many tiles.
  static let overviewTiles = 20
  /// ...and never sharper than this level (1 pixel per world unit).
  static let overviewMost = 0
  /// A group of new pictures waits at most this long for its last one.
  static let longestWait: TimeInterval = 1.2

  /// On while the whole page changes: nothing goes up until [release], so the paper and the writing
  /// over it change in one frame (see `TileStack.invalidateWhole`). [readied] is told when it could.
  private(set) var held = false
  var readied: () -> Void = {}
  var allReady: Bool { groups.allSatisfy(satisfied) }
  var busy: Bool { !groups.isEmpty }

  func hold() { held = true }

  func release() {
    guard held else { return }
    held = false
    settle()
    // The tiles off screen, left out until now.
    schedule()
  }

  private struct Key: Hashable {
    var level: Int
    var x: Int
    var y: Int
  }

  private final class Tile {
    let layer = CALayer()
    var attached = false
    /// The version of the page the layer shows (-1: nothing yet).
    var shown = -1
    /// The newest picture drawn, not up yet, and the version it was drawn from.
    var picture: CGImage?
    var hasPicture = false
    var finished = -1
    /// The version it must show at least.
    var dirty: Int
    var running = false
    /// What changed (world units) since its newest picture: only that is painted again, over a copy
    /// of it. Nil: everything (no picture yet, or the whole page changed).
    var part: CGRect?

    /// Its newest picture, when it shows everything up to `finished`.
    var newest: CGImage? {
      guard finished >= 0 else { return nil }
      if hasPicture { return picture }
      guard shown == finished, let c = layer.contents else { return nil }
      return (c as! CGImage)
    }

    init(dirty: Int) {
      self.dirty = dirty
      layer.actions = ["contents": NSNull(), "position": NSNull(), "bounds": NSNull(), "hidden": NSNull(), "onOrderIn": NSNull(), "onOrderOut": NSNull(), "sublayers": NSNull()]
      layer.edgeAntialiasingMask = []
      layer.isOpaque = false
      layer.contentsGravity = .resize
    }
  }

  /// New pictures that go up together, and what's run in that same frame.
  private struct Group {
    var id: Int
    var waits: [Key: Int]
    var then: [() -> Void]
    var since: CFTimeInterval
    /// Shown at a new zoom: the tiles of other levels can go once it's up.
    var reveal: Int?
  }

  private weak var host: CALayer?
  private let painter: PagesLayer
  private var tiles: [Key: Tile] = [:]
  private var groups: [Group] = []
  private var groupIds = 0
  private var queue: [Key] = []
  private var running = 0
  private let workers = max(2, min(4, ProcessInfo.processInfo.activeProcessorCount - 1))
  /// Layers of a page drawn before the notebook was loaded again, kept up until the new ones are.
  private var doomed: [CALayer] = []
  /// Run once the page loaded again is up.
  private var revealThen: [() -> Void] = []
  /// While erasing: only the tiles on screen are drawn again, so the ones under the eraser don't wait
  /// behind the ring round the screen and the coarse level (60-150 of them an erase, 30 Nov 2026).
  /// The rest are drawn once it's over.
  var onScreenOnly = false {
    didSet { if oldValue, !onScreenOnly { schedule() } }
  }
  private var world = CGSize(width: 1, height: 1)
  private(set) var visible = CGRect.null
  private var screen: CGFloat = 2
  private(set) var target = 0
  private var keep: Set<Key> = []
  private var shownTarget: Int?
  /// The level the whole notebook is kept at (see `overviewTiles`), for the world it was worked out for.
  private var overview = PageTiles.overviewMost
  private var overviewWorld = CGSize.zero

  /// Which part of the page these tiles draw (see `TileStack`).
  let layer: PagesLayer.Part

  init(host: CALayer, painter: PagesLayer, layer: PagesLayer.Part = .all) {
    self.host = host
    self.painter = painter
    self.layer = layer
  }

  /// The pictures up at the zoom shown over [area] (world units), with where each sits: what's on
  /// screen there right now.
  func shown(over area: CGRect) -> [(rect: CGRect, image: Any)] {
    tiles.compactMap { k, t in
      guard k.level == target, t.attached, let c = t.layer.contents, rect(k).intersects(area) else { return nil }
      return (rect(k), c)
    }
  }

  // MARK: Geometry

  static func scale(_ level: Int) -> CGFloat { pow(2, CGFloat(level) / 2) }
  static func span(_ level: Int) -> CGFloat { CGFloat(tilePixels) / scale(level) }

  private func rect(_ k: Key) -> CGRect {
    let s = Self.span(k.level)
    return CGRect(x: CGFloat(k.x) * s, y: CGFloat(k.y) * s, width: s, height: s)
  }

  private func keys(_ level: Int, in area: CGRect) -> [Key] {
    let a = area.intersection(CGRect(origin: .zero, size: world))
    guard !a.isNull, a.width > 0, a.height > 0 else { return [] }
    let s = Self.span(level)
    let x0 = Int(floor(a.minX / s)), x1 = Int(ceil(a.maxX / s)) - 1
    let y0 = Int(floor(a.minY / s)), y1 = Int(ceil(a.maxY / s)) - 1
    guard x1 >= x0, y1 >= y0 else { return [] }
    var out: [Key] = []
    out.reserveCapacity((x1 - x0 + 1) * (y1 - y0 + 1))
    for y in y0...y1 {
      for x in x0...x1 { out.append(Key(level: level, x: x, y: y)) }
    }
    return out
  }

  /// The sharpest level at which the whole of [world] takes at most `overviewTiles` tiles.
  private static func overviewLevel(for world: CGSize) -> Int {
    var l = overviewMost
    while l > leastLevel {
      let s = span(l)
      if (world.width / s).rounded(.up) * (world.height / s).rounded(.up) <= CGFloat(overviewTiles) { break }
      l -= 1
    }
    return l
  }

  /// Whether [k] is one of the whole notebook's coarse tiles, and of no other use at this zoom.
  private func onlyOverview(_ k: Key) -> Bool {
    k.level == overview && k.level != target && k.level != target - Self.backstopBelow
  }

  /// The level for [pixels] per world unit: never softer than the screen, and kept a while as the
  /// zoom moves back and forth over a step.
  private func level(for pixels: CGFloat) -> Int {
    let raw = 2 * log2(max(pixels, 0.0001))
    if shownTarget != nil, raw <= CGFloat(target) + 0.02, raw > CGFloat(target) - 1.3 { return target }
    return min(max(Int((raw - 0.02).rounded(.up)), Self.leastLevel), Self.mostLevel)
  }

  // MARK: What's seen

  /// The page is [world] big, the screen shows [visible] (world units) at [zoom] on a screen of
  /// [screen] pixels per point.
  func setView(world: CGSize, visible: CGRect, zoom: CGFloat, screen: CGFloat) {
    if world != self.world {
      let grew = world.width >= self.world.width && world.height >= self.world.height
      let old = self.world
      self.world = world
      // Tiles at the old edges were drawn up to it only.
      if grew {
        invalidate(CGRect(x: 0, y: old.height - 1, width: world.width, height: world.height))
        invalidate(CGRect(x: old.width - 1, y: 0, width: world.width, height: world.height))
      } else {
        invalidate(nil)
      }
    }
    self.visible = visible
    self.screen = screen
    guard !visible.isNull, visible.width > 0, visible.height > 0 else { return }
    let newTarget = level(for: zoom * screen)
    let changed = newTarget != target || shownTarget == nil
    target = newTarget
    let backstop = target - Self.backstopBelow
    let seen = keys(target, in: visible)
    let near = keys(target, in: visible.insetBy(dx: -visible.width * Self.ahead, dy: -visible.height * Self.ahead))
    let wide = keys(backstop, in: visible.insetBy(dx: -visible.width * Self.backstopAhead, dy: -visible.height * Self.backstopAhead))
    if world != overviewWorld {
      overviewWorld = world
      overview = Self.overviewLevel(for: world)
    }
    let whole = keys(overview, in: CGRect(origin: .zero, size: world))
    keep = Set(near).union(wide).union(whole)
    let version = painter.version
    for k in keep where tiles[k] == nil { tiles[k] = Tile(dirty: version) }
    // Tiles no longer wanted go: those not up at once, those up once they're off screen or a
    // whole screen at the new zoom is up over them (`reveal`).
    for (k, t) in tiles where !keep.contains(k) {
      if t.attached, k.level != target, k.level != backstop, rect(k).intersects(visible) { continue }
      drop(k)
    }
    // What comes on screen goes up together: at a new zoom the whole screen, scrolling whatever is new.
    let waiting = Set(groups.flatMap(\.waits.keys))
    var reveal: [Key: Int] = [:]
    for k in seen {
      guard let t = tiles[k], t.shown < t.dirty else { continue }
      if !changed, waiting.contains(k) { continue }
      reveal[k] = t.dirty
    }
    if changed || !reveal.isEmpty {
      addGroup(reveal, then: [], reveal: target)
    }
    schedule()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    hideCovered()
    CATransaction.commit()
  }

  /// What's under [area] (world units; nil: everywhere) is drawn again. It stays as it was on
  /// screen until the new pictures are all ready.
  func invalidate(_ area: CGRect?) {
    FrameMeter.shared.noteCaller("invalidate")
    let version = painter.version
    var waits: [Key: Int] = [:]
    // With room round it: a tile repaints only this part, and anything drawn a little past what it
    // reported (a wide pen, an outline) would stay behind.
    let grown = area?.insetBy(dx: -12, dy: -12)
    for (k, t) in tiles {
      guard grown.map({ rect(k).intersects($0) }) ?? true else { continue }
      t.dirty = version
      if let grown, t.part != nil {
        t.part = t.part!.union(rect(k).intersection(grown))
      } else {
        t.part = nil
      }
      if !keep.contains(k), !t.attached {
        drop(k)
        continue
      }
      // While only the screen is drawn (an eraser sweep), the coarse tiles aren't drawn at all: a
      // change waiting for them too waited out `longestWait` every time, so what the eraser took
      // stayed on the page a second or more (under a highlight, where nothing covers it meanwhile,
      // until the eraser lifted, 1 Dec 2026).
      if onScreenOnly, k.level != target { continue }
      // The whole notebook's coarse tiles are redrawn in the background and go up when ready: only
      // seen where nothing sharper is up, they never hold a change back.
      if onlyOverview(k) { continue }
      // The whole page changes: the coarse tiles hold a page's worth of writing each, and where the
      // sharp ones are up nothing of them shows, so they follow in their own time.
      if area == nil, k.level != target, shownTarget == target { continue }
      if rect(k).intersects(visible), t.attached || k.level == target { waits[k] = version }
    }
    if !waits.isEmpty { addGroup(waits, then: [], reveal: nil) }
    schedule()
  }

  /// Runs [f] in the frame the page shows every change asked for so far (now, if it already does).
  func whenShown(_ f: @escaping () -> Void) {
    var waits: [Key: Int] = [:]
    for g in groups {
      for (k, v) in g.waits { waits[k] = max(waits[k] ?? v, v) }
    }
    // Loaded again and the new tiles not up yet: it waits for them.
    if !doomed.isEmpty, !groups.contains(where: { $0.reveal != nil }) {
      revealThen.append(f)
      return
    }
    if waits.isEmpty {
      f()
      return
    }
    addGroup(waits, then: [f], reveal: nil)
  }

  /// Everything is drawn afresh (the notebook was loaded again). What's up now stays until the new
  /// tiles are, moved by [shift] (world units) if the writing moved under the view.
  func reset(shift: CGVector = .zero) {
    revealThen += groups.flatMap(\.then)
    groups = []
    queue = []
    if shift != .zero {
      for l in doomed { l.frame = l.frame.offsetBy(dx: shift.dx, dy: shift.dy) }
    }
    for (_, t) in tiles where t.attached {
      if shift != .zero { t.layer.frame = t.layer.frame.offsetBy(dx: shift.dx, dy: shift.dy) }
      doomed.append(t.layer)
    }
    tiles = [:]
    shownTarget = nil
    held = false
  }

  // MARK: Groups

  private func addGroup(_ waits: [Key: Int], then: [() -> Void], reveal: Int?) {
    groupIds += 1
    let id = groupIds
    groups.append(Group(id: id, waits: waits, then: then, since: CACurrentMediaTime(), reveal: reveal))
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.longestWait + 0.05) { [weak self] in self?.settle() }
    if waits.isEmpty { settle() }
  }

  private func satisfied(_ g: Group) -> Bool {
    g.waits.allSatisfy { k, v in (tiles[k]?.finished ?? .max) >= v }
  }

  /// Puts up every group whose pictures are all ready (or that has waited long enough), each with
  /// what it runs, in one frame.
  private func settle() {
    if held {
      if allReady { readied() }
      return
    }
    let now = CACurrentMediaTime()
    var due: [Group] = []
    groups.removeAll { g in
      // A reveal waits for the screen to be covered at the zoom it was made for; a newer zoom's takes over.
      let ok = satisfied(g) || now - g.since > Self.longestWait
      if ok { due.append(g) }
      return ok
    }
    guard !due.isEmpty else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for g in due {
      for k in g.waits.keys { put(k) }
    }
    var then = due.flatMap(\.then)
    if due.contains(where: { $0.reveal == target }) {
      shownTarget = target
      cull()
      then += revealThen
      revealThen = []
    }
    for f in then { f() }
    hideCovered()
    CATransaction.commit()
  }

  /// See-through tiles (the writing's, over the paper): a tile of another zoom is hidden wherever the
  /// tiles of the zoom shown cover it on screen. Opaque tiles hid the coarse ones behind them; the
  /// writing's let them show through, so a blurry, older copy of the writing showed under the sharp
  /// one (strokes looking worse once kept, moved writing still at its old place, erased lines back
  /// until the sweep ended: 30 Nov 2026). Shown again while the sharp ones aren't up (a quick scroll).
  ///
  /// Each spot on screen shows one level only: the best one up there (the zoom shown, then the
  /// nearest to it, sharper first). See-through ink (a shape's fill, a highlight) drawn by two levels
  /// at once looked darker: in bands where a coarse tile showed beside sharp ones, and all over for a
  /// few frames each time the zoom crossed into a new level, when the last level's tiles and the
  /// coarse ones under them both showed until the new ones were up (the owner, 2 Dec 2026).
  private func hideCovered() {
    guard layer == .content else { return }
    let goal = target
    func rank(_ l: Int) -> Int { l == goal ? 0 : abs(l - goal) * 2 + (l > goal ? 0 : 1) }
    let up = tiles.compactMap { k, t -> (rect: CGRect, rank: Int)? in
      guard t.attached, t.shown >= 0 else { return nil }
      let r = rect(k)
      return r.intersects(visible) ? (r, rank(k.level)) : nil
    }
    for (k, t) in tiles where t.attached {
      let r = rect(k)
      let onScreen = r.intersection(visible)
      let mine = rank(k.level)
      let over = onScreen.isNull ? [] : up.filter { $0.rank < mine && $0.rect.intersects(onScreen) }.map(\.rect)
      var shown: CGPath?
      if onScreen.isNull {
        shown = nil
      } else if over.isEmpty {
        shown = CGPath(rect: r, transform: nil)
      } else if over.contains(where: { $0.contains(onScreen) }) {
        shown = nil
      } else {
        let better = CGMutablePath()
        better.addRects(over)
        let rest = CGPath(rect: onScreen, transform: nil).subtracting(better.normalized())
        shown = rest.isEmpty || rest.boundingBoxOfPath.width < 0.01 || rest.boundingBoxOfPath.height < 0.01 ? nil : rest
      }
      let hidden = shown == nil
      if t.layer.isHidden != hidden { t.layer.isHidden = hidden }
      if hidden || over.isEmpty {
        if t.layer.mask != nil { t.layer.mask = nil }
        continue
      }
      var toTile = CGAffineTransform(translationX: -r.minX, y: -r.minY)
      let mask = (t.layer.mask as? CAShapeLayer) ?? CAShapeLayer()
      mask.frame = CGRect(origin: .zero, size: r.size)
      mask.path = shown?.copy(using: &toTile)
      if t.layer.mask !== mask { t.layer.mask = mask }
    }
  }

  /// Tiles of other zooms go once the screen is covered at this one (the coarse one round it stays).
  private func cull() {
    let backstop = target - Self.backstopBelow
    for (k, t) in tiles where t.attached && k.level != target && k.level != backstop && k.level != overview {
      drop(k)
    }
    for l in doomed { l.removeFromSuperlayer() }
    doomed = []
  }

  /// Shows tile [k]'s newest picture.
  private func put(_ k: Key) {
    guard let t = tiles[k], t.hasPicture else { return }
    t.layer.contents = t.picture
    t.shown = t.finished
    t.picture = nil
    t.hasPicture = false
    if !t.attached, let host {
      t.layer.frame = rect(k)
      // The writing's tiles over the paper's, each set finest on top.
      t.layer.zPosition = CGFloat(k.level) - (layer == .backdrop ? 200 : 100)
      host.addSublayer(t.layer)
      t.attached = true
    }
  }

  private struct Job: @unchecked Sendable {
    var key: Key
    var area: CGRect
    var base: CGImage?
    var part: CGRect?
  }

  /// Several tiles at once, on all the cores; the caller waits for them.
  nonisolated private static func draw(_ jobs: [Job], _ painter: PagesLayer, scale: CGFloat, points: CGFloat, layer: PagesLayer.Part) -> [(CGImage?, Int)] {
    var made = [(CGImage?, Int)](repeating: (nil, 0), count: jobs.count)
    made.withUnsafeMutableBufferPointer { b in
      // Each writes only its own place.
      nonisolated(unsafe) let places = b
      DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
        let j = jobs[i]
        places[i] = draw(painter, j.area, scale: scale, points: points, base: j.base, part: j.part, layer: layer)
      }
    }
    return made
  }

  /// On while something is being lifted off the page: what it leaves behind is drawn by `drawNow` a
  /// moment later. Started in the background first, those tiles were drawn twice, and whole.
  var waitsForNow = false {
    didSet { if oldValue, !waitsForNow { schedule() } }
  }

  /// Draws now, on the main thread, the on-screen tiles of the zoom shown over [area] (world units)
  /// and puts them up. For a pick-up: the carried copy can show in the same frame, the page no longer
  /// showing what it carries. Waiting for them in the queue hid the copy for 170-190 ms on an iPad
  /// Pro 10.5 (30 Nov 2026), half of a quick move. A few tiles, drawn on all the cores at once.
  func drawNow(_ area: CGRect) {
    let grown = area.insetBy(dx: -12, dy: -12)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    let scale = Self.scale(target), points = scale / max(screen, 1), painter = self.painter, which = layer
    let jobs = tiles.compactMap { k, t -> Job? in
      guard k.level == target, t.attached, rect(k).intersects(grown), rect(k).intersects(visible) else { return nil }
      // Being drawn in the background too: drawn whole here, as that picture's part isn't in the
      // newest one yet (a partial repaint over it left bits of erased writing on the page).
      // The area asked for is always painted again, whatever the tile has been told so far (a pick-up
      // asks before the page has said what left it: painting only what it knew left the picked-up
      // writing on the page while it was carried, 30 Nov 2026).
      let partial = !t.running && t.part != nil
      let part = partial ? t.part!.union(rect(k).intersection(grown)) : nil
      return Job(key: k, area: rect(k), base: partial ? t.newest : nil, part: part)
    }
    let made = Self.draw(jobs, painter, scale: scale, points: points, layer: which)
    for (job, (image, version)) in zip(jobs, made) {
      let k = job.key
      guard let t = tiles[k] else { continue }
      t.part = .null
      if version > t.finished {
        t.finished = version
        t.picture = image
        t.hasPicture = true
      }
      put(k)
    }
    hideCovered()
    CATransaction.commit()
    settle()
  }

  private func drop(_ k: Key) {
    guard let t = tiles.removeValue(forKey: k) else { return }
    if t.attached { t.layer.removeFromSuperlayer() }
  }

  // MARK: Drawing

  /// Orders what's to be drawn: what's on screen at the zoom shown first, nearest the middle first,
  /// then the ring round it, then the coarse level.
  private func schedule() {
    if waitsForNow { return }
    let mid = CGPoint(x: visible.midX, y: visible.midY)
    let waiting = Set(groups.flatMap(\.waits.keys))
    let pdf = layer == .backdrop && !painter.pdfPages.isEmpty
    func rank(_ k: Key) -> CGFloat {
      let r = rect(k)
      let d = hypot(r.midX - mid.x, r.midY - mid.y) / max(visible.width, 1)
      var base: CGFloat = 0
      if k.level != target { base += 100 }
      if !r.intersects(visible) { base += 10 }
      if waiting.contains(k) { base -= 50 }
      // A quick scroll through a PDF: where nothing shows yet, the coarse tile comes first (one or two
      // cover the screen), so there's never white to wait on.
      if pdf, k.level != target, r.intersects(visible), tiles[k]?.shown == -1 { base = -200 }
      return base + d
    }
    queue = tiles.compactMap { k, t in
      guard !t.running, t.finished < t.dirty else { return nil }
      // The whole page is changing: only what it waits for, so it's there the sooner.
      if held, !waiting.contains(k) { return nil }
      if onScreenOnly, k.level != target || !rect(k).intersects(visible) { return nil }
      return k
    }.sorted { rank($0) < rank($1) }
    pump()
  }

  private func pump() {
    while running < workers, !queue.isEmpty {
      let k = queue.removeFirst()
      guard let t = tiles[k], !t.running, t.finished < t.dirty else { continue }
      t.running = true
      running += 1
      let area = rect(k)
      let scale = Self.scale(k.level)
      let points = scale / max(screen, 1)
      let painter = self.painter
      let which = layer
      let empty = !area.intersects(CGRect(origin: .zero, size: world))
      // Only the part that changed, over its newest picture, when there's one.
      nonisolated(unsafe) let base = t.part == nil ? nil : t.newest
      let part = t.part
      t.part = .null
      // The version this picture stands for is the page's now: anything changed while it's drawn
      // marks the tile again (its part kept), so no change is lost under a partial repaint.
      let asOf = painter.version
      nonisolated(unsafe) let tile = t
      let asked = CACurrentMediaTime()
      DispatchQueue.global(qos: .userInitiated).async {
        let d0 = CACurrentMediaTime()
        let (image, _) = empty ? (nil, asOf) : Self.draw(painter, area, scale: scale, points: points, base: base, part: part, layer: which)
        let version = asOf
        let drew = CACurrentMediaTime() - d0
        nonisolated(unsafe) let done = image
        DispatchQueue.main.async { [weak self] in
          FrameMeter.shared.noteTile(draw: drew, wait: CACurrentMediaTime() - asked)
          self?.finished(k, tile, done, version)
        }
      }
    }
  }

  private func finished(_ k: Key, _ t: Tile, _ image: CGImage?, _ version: Int) {
    running -= 1
    t.running = false
    guard tiles[k] === t else { return pump() }
    if version > t.finished {
      t.finished = version
      t.picture = image
      t.hasPicture = true
    }
    // Not waited on by anything: up at once (off screen, or drawn ahead).
    let waited = groups.contains { $0.waits[k] != nil }
    if !waited {
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      put(k)
      hideCovered()
      CATransaction.commit()
    }
    settle()
    if t.finished < t.dirty, !queue.contains(k) { queue.insert(k, at: 0) }
    pump()
  }

  /// One tile: [area] (world units) at [scale] pixels a unit.
  /// [base], [part]: only [part] (world units) is painted again, over a copy of [base] (the tile's
  /// newest picture). Erasing a letter repaints a letter's worth, not 512 pixels square of everything.
  nonisolated private static func draw(_ painter: PagesLayer, _ area: CGRect, scale: CGFloat, points: CGFloat, base: CGImage? = nil, part: CGRect? = nil, layer: PagesLayer.Part = .all) -> (CGImage?, Int) {
    let px = tilePixels
    // Nothing over the paper here: no picture (most of the writing's tiles), saving its memory.
    if layer == .content, !painter.hasContent(in: area.insetBy(dx: -2, dy: -2)) { return (nil, painter.version) }
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
      let cg = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return (nil, painter.version) }
    var clip = area
    if let base, let part {
      // Nothing changed: the picture as it is (a newer version number all the same).
      if part.isNull { return (base, painter.version) }
      cg.draw(base, in: CGRect(x: 0, y: 0, width: px, height: px))
      // Out to whole pixels, so no half-cleared pixel is left at its edge.
      let x0 = floor((part.minX - area.minX) * scale) - 1, y0 = floor((part.minY - area.minY) * scale) - 1
      let x1 = ceil((part.maxX - area.minX) * scale) + 1, y1 = ceil((part.maxY - area.minY) * scale) + 1
      clip = area.intersection(CGRect(x: area.minX + x0 / scale, y: area.minY + y0 / scale, width: (x1 - x0) / scale, height: (y1 - y0) / scale))
      if clip.isNull { return (base, painter.version) }
    }
    // y down, as UIKit draws.
    cg.translateBy(x: 0, y: CGFloat(px))
    cg.scaleBy(x: 1, y: -1)
    cg.scaleBy(x: scale, y: scale)
    cg.translateBy(x: -area.minX, y: -area.minY)
    cg.clip(to: clip)
    if base != nil { cg.clear(clip) }
    let version = painter.paint(in: cg, scale: points, pdf: .picture, part: layer, pixels: scale)
    return (cg.makeImage(), version)
  }
}
