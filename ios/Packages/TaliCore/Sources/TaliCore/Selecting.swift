import Foundation

// The rules of picking things up, ported from the Android app's canvas (`lockSelection`, `withFills`,
// `loopCloses`, `arrangeSelection`, `mirrorSelection`, `takeScreenshot`) and its item classes
// (`CanvasItem.kt`). Keep them in step.

/// A stroke's lock, kept in the pen column as Android's `ItemCodec` keeps it: "PEN/STYLE/SQUARE/LOCKED".
public enum InkTags {
  public static let locked = "LOCKED"

  public static func isLocked(_ tags: [String]) -> Bool { tags.contains(locked) }

  /// [tags] with the lock on or off; it goes after the line style and the square tip, before the group.
  public static func with(_ tags: [String], locked on: Bool) -> [String] {
    var rest = tags.filter { $0 != locked }
    if on { rest.insert(locked, at: rest.firstIndex { $0.hasPrefix(groupPrefix) } ?? rest.count) }
    return rest
  }

  /// A grouped stroke's tag: "G=" and the group's id, last of all (Android's `ItemCodec`).
  static let groupPrefix = "G="

  public static func group(_ tags: [String]) -> String? {
    tags.first { $0.hasPrefix(groupPrefix) }.map { String($0.dropFirst(groupPrefix.count)) }
  }

  public static func with(_ tags: [String], group: String?) -> [String] {
    tags.filter { !$0.hasPrefix(groupPrefix) } + (group.map { [groupPrefix + $0] } ?? [])
  }
}

/// Things made one object with *Group* in the selection menu (Android's `CanvasItem.group`, `whole`
/// and `groupOf`): everything with the same group is picked up, moved, copied and locked together.
public enum ItemGroups {
  public struct Member: Sendable, Equatable {
    public var id: String
    public var group: String?
    public var locked: Bool

    public init(id: String, group: String?, locked: Bool = false) {
      self.id = id
      self.group = group
      self.locked = locked
    }
  }

  /// [ids] with everything that moves as one with them: their groups, and fills with their outlines
  /// ([withFills]). A fill can bring in another group's things, so it goes round until nothing joins.
  /// Locked things stay behind unless [pickLocked].
  public static func whole(_ ids: [String], members: [Member], pickLocked: Bool, withFills: ([String]) -> [String]) -> [String] {
    var now = withFills(ids)
    for _ in 0..<4 {
      let inside = Set(now)
      let groups = Set(members.filter { inside.contains($0.id) }.compactMap(\.group))
      let more = members.filter { m in m.group.map(groups.contains) == true && !inside.contains(m.id) && (!m.locked || pickLocked) }
      if more.isEmpty { return now }
      now = withFills(now + more.map(\.id))
    }
    return now
  }

  /// The one group all of these are (area fills going along with it aside), or nil.
  public static func shared(_ items: [(group: String?, fill: Bool)]) -> String? {
    guard items.count >= 2 else { return nil }
    let groups = Set(items.filter { !($0.group == nil && $0.fill) }.map(\.group))
    return groups.count == 1 ? groups.first ?? nil : nil
  }
}

extension Lasso {
  /// Free form picks up what the pen passes within this far of, on screen (Android's `FREE_SELECT_DP`).
  public static let freeReach: Float = 10
  /// A free-form path that ends this near its start, on screen, is a loop (Android's `LOOP_CLOSE_DP`).
  public static let loopClose: Float = 40
  /// A lasso shorter than this on screen is a tap.
  public static let tapLength: Float = 12

  /// Whether a free-form path goes round something (it then picks up what's inside too).
  public static func loopCloses(_ path: [Pt], zoom: Float) -> Bool { freeLoop(path, zoom: zoom) != nil }

  /// How far round a quick, open free-form loop must go to count as circling (60%).
  public static let minSweep: Double = 0.6

  /// Free form: the loop a traced [path] makes, or nil when it doesn't go round anything (Android's
  /// `Lasso.freeLoop`). It counts when its ends meet or, drawn quickly and left open, when it goes at
  /// least [minSweep] of the way round: the rest of the circle is then filled in along the circle it
  /// was following, so what's inside is picked as if she'd closed it. A line, a zigzag or an S
  /// makes no loop.
  public static func freeLoop(_ path: [Pt], zoom: Float) -> [Pt]? {
    guard path.count >= 8, let first = path.first, let last = path.last, Geo.pathLength(path) * zoom > 3 * loopClose else { return nil }
    if first.dist(last) * zoom < loopClose { return path }
    guard let (c, radius) = fitCircle(path), radius.isFinite, radius > 0 else { return nil }
    func angle(_ p: Pt) -> Double { atan2(Double(p.y - c.y), Double(p.x - c.x)) }
    func step(_ a: Double, _ b: Double) -> Double {
      var d = b - a
      while d > .pi { d -= 2 * .pi }
      while d < -.pi { d += 2 * .pi }
      return d
    }
    var sweep = 0.0
    for i in 1..<path.count { sweep += step(angle(path[i - 1]), angle(path[i])) }
    let dir: Double = sweep >= 0 ? 1 : -1
    var back = 0.0
    for i in 1..<path.count {
      let d = step(angle(path[i - 1]), angle(path[i]))
      if d * dir < 0 { back -= d * dir }
    }
    let turned = abs(sweep)
    guard turned >= minSweep * 2 * .pi, back <= turned * 0.35 else { return nil }
    let off = path.reduce(0.0) { $0 + Double(abs($1.dist(c) - radius)) } / Double(path.count)
    guard off <= Double(radius) * 0.45 else { return nil }
    if turned >= 2 * .pi { return path }
    let missing = 2 * .pi - turned
    let from = angle(last)
    let r0 = last.dist(c), r1 = first.dist(c)
    let steps = max(4, Int(missing / (.pi / 24)))
    var out = path
    for k in 1..<steps {
      let t = Double(k) / Double(steps)
      let a = from + dir * missing * t
      let r = r0 + (r1 - r0) * Float(t)
      out.append(Pt(c.x + r * Float(cos(a)), c.y + r * Float(sin(a))))
    }
    return out
  }

  /// The circle that best follows [pts] (least squares, Kåsa's method): its centre and radius.
  static func fitCircle(_ pts: [Pt]) -> (Pt, Float)? {
    let n = Double(pts.count)
    let mx = pts.reduce(0.0) { $0 + Double($1.x) } / n
    let my = pts.reduce(0.0) { $0 + Double($1.y) } / n
    var suu = 0.0, svv = 0.0, suv = 0.0, suuu = 0.0, svvv = 0.0, suvv = 0.0, svuu = 0.0
    for p in pts {
      let u = Double(p.x) - mx, v = Double(p.y) - my
      suu += u * u; svv += v * v; suv += u * v
      suuu += u * u * u; svvv += v * v * v; suvv += u * v * v; svuu += v * u * u
    }
    let det = suu * svv - suv * suv
    guard abs(det) > 1e-9 else { return nil }
    let b1 = 0.5 * (suuu + suvv), b2 = 0.5 * (svvv + svuu)
    let uc = (b1 * svv - b2 * suv) / det
    let vc = (suu * b2 - suv * b1) / det
    let r = (uc * uc + vc * vc + (suu + svv) / n).squareRoot()
    return (Pt(Float(uc + mx), Float(vc + my)), Float(r))
  }
}

extension ShapeRow {
  /// Moved, scaled, turned or mirrored by [m]: its line scales with it, and it comes out unlocked
  /// (Android's `ShapeItem.transformed`).
  public func transformed(_ m: Affine) -> ShapeRow {
    var s = self
    s.geometry = geometry.transformed(m)
    s.size = max(size * m.scaleFactor, 0.5)
    s.locked = false
    return s
  }

  /// Another colour; a see-through shape stays as see-through. It comes out unlocked, as on Android.
  public func recolored(_ argb: Int32) -> ShapeRow {
    var s = self
    let alpha = UInt32(bitPattern: color) >> 24
    s.color = (1...0xFE).contains(alpha) ? Int32(bitPattern: (UInt32(bitPattern: argb) & 0x00FF_FFFF) | (UInt32(bitPattern: color) & 0xFF00_0000)) : argb
    s.locked = false
    return s
  }
}

extension PictureRow {
  /// An area fill: a picture of the filled area, kept with the lines outlining it ([walls]).
  public var isFill: Bool { file.hasPrefix(FillRow.prefix) }

  /// Moved or resized by [m]: the corners of its box carried over (it never turns). It keeps its lock.
  public func transformed(_ m: Affine) -> PictureRow {
    let a = m.apply(Pt(rect.left, rect.top)), b = m.apply(Pt(rect.right, rect.bottom))
    var p = self
    p.rect = Rect(min(a.x, b.x), min(a.y, b.y), max(a.x, b.x), max(a.y, b.y))
    return p
  }

  /// Drawn mirrored in place (an area fill flipping with its outline).
  public func flipped(horizontal: Bool) -> PictureRow {
    var p = self
    if horizontal { p.flipX.toggle() } else { p.flipY.toggle() }
    return p
  }

  /// Mirrored with a selection by [m]: it moves to its mirrored place and flips, pictures and area
  /// fills alike (pictures used to keep facing the right way, so one picked up alone didn't change;
  /// the owner wants them mirrored, 9 Dec 2026). A PDF page never moves.
  public func mirrored(_ m: Affine, horizontal: Bool) -> PictureRow {
    if pdfPage { return self }
    let c = rect.center, to = m.apply(c)
    return transformed(.translate(to.x - c.x, to.y - c.y)).flipped(horizontal: horizontal)
  }

  /// Among the writing by its place in the stack ([on]), or behind all of it like paper.
  public func inFront(_ on: Bool, z: Int64) -> PictureRow {
    var p = self
    p.front = on
    p.z = z
    return p
  }

  /// A copy under [id] at [z]: unlocked, outlining [walls] (the copies of what the original outlined).
  public func copy(id: String, z: Int64, walls: [String]) -> PictureRow {
    var p = self
    p.id = id
    p.z = z
    p.locked = false
    p.walls = walls
    return p
  }
}

/// A fill and the drawing around it move as one (Android's `withFills`).
public enum FillGroup {
  public struct Fill: Sendable, Equatable {
    public var id: String
    public var walls: [String]
    public var locked: Bool

    public init(id: String, walls: [String], locked: Bool = false) {
      self.id = id
      self.walls = walls
      self.locked = locked
    }
  }

  /// [ids] with every area fill outlined by something in it, and every outline stroke of any fill in
  /// it (so a box drawn in four strokes comes along whole). Only fills that know their outline group
  /// with it; writing inside the filled area isn't part of it. [isLocked] says whether an item is
  /// locked, or nil when it's gone; locked fills and lines stay behind unless [pickLocked].
  public static func with(_ ids: [String], fills: [Fill], isLocked: (String) -> Bool?, pickLocked: Bool) -> [String] {
    let known = fills.filter { !$0.walls.isEmpty && (!$0.locked || pickLocked) }
    if known.isEmpty || ids.isEmpty { return ids }
    var group = ids
    var inGroup = Set(ids)
    func add(_ id: String) -> Bool {
      guard inGroup.insert(id).inserted else { return false }
      group.append(id)
      return true
    }
    var changed = true
    var rounds = 0
    while changed && rounds < 4 {
      rounds += 1
      changed = false
      for f in known where inGroup.contains(f.id) || f.walls.contains(where: inGroup.contains) {
        if add(f.id) { changed = true }
        for wall in f.walls {
          guard let locked = isLocked(wall), !locked || pickLocked else { continue }
          if add(wall) { changed = true }
        }
      }
    }
    return group
  }

  /// The outlines of copied fills: each copy outlines the copies of what the original outlined.
  public static func copiedWalls(_ walls: [String], ids: [String: String]) -> [String] { walls.compactMap { ids[$0] } }

  /// What a fill outlines once the eraser has passed (Android's `finishErase`): the lines of [walls]
  /// that are left, and every piece cut from one of them ([pieces]: a piece's id to the id of the
  /// line it was cut from), so a cut outline still travels with its fill. Nil when the eraser
  /// touched none of its lines.
  public static func wallsAfterErasing(_ walls: [String], gone: Set<String>, pieces: [String: String]) -> [String]? {
    guard walls.contains(where: gone.contains) else { return nil }
    let outline = Set(walls)
    return (walls.filter { !gone.contains($0) } + pieces.filter { outline.contains($0.value) }.keys).sorted()
  }
}

/// Bring to front and Send to back (Android's `arrangeSelection`).
public enum Arrange {
  public struct Item: Sendable, Equatable {
    public var id: String
    public var z: Int64
    /// A picture is behind all writing until it's brought forward ([front]).
    public var picture: Bool
    public var front: Bool
    /// Where it lies on the page (needed to know which pictures something sent back goes under).
    public var box: Rect?
    /// An imported PDF's page: it is the paper, nothing ever goes under it.
    public var page: Bool

    public init(id: String, z: Int64, picture: Bool = false, front: Bool = false, box: Rect? = nil, page: Bool = false) {
      self.id = id
      self.z = z
      self.picture = picture
      self.front = front
      self.box = box
      self.page = page
    }

    var behind: Bool { picture && !front }
  }

  /// Where each item that moves goes in the stack, or nil when the picked items are there already.
  /// The picked items keep their own order. [others] is everything else on the page; [top] the
  /// highest place in use.
  ///
  /// Sent to the back, writing, shapes and text go under the pictures they lie on too, even ones
  /// sent behind the writing before: those pictures come forward into the stack, just above what
  /// was sent back and below everything else, so they look the same except that they now cover it.
  public static func plan(_ picked: [Item], others: [Item], toFront: Bool, top: Int64) -> [(id: String, z: Int64, front: Bool)]? {
    let sel = picked.sorted { $0.z < $1.z }
    guard let lowest = sel.first, let highest = sel.last else { return nil }
    if toFront {
      if !sel.contains(where: \.behind) && !others.contains(where: { $0.z > lowest.z && !$0.behind }) { return nil }
      return sel.enumerated().map { i, item in (item.id, top + 1 + Int64(i), true) }
    }
    // Pictures behind the writing that what's sent back (other than pictures) lies on.
    let boxes = sel.filter { !$0.picture }.compactMap(\.box)
    let risers = others.filter { o in
      o.behind && !o.page && o.box.map { b in boxes.contains { $0.intersects(b) } } == true
    }.sorted { $0.z < $1.z }
    if risers.isEmpty && !sel.contains(where: { $0.picture && $0.front }) && !others.contains(where: { $0.z < highest.z && !$0.page }) {
      return nil
    }
    let bottom = (picked + others).filter { !$0.page }.map(\.z).min() ?? 0
    let lifted = risers.enumerated().map { i, item in (item.id, bottom - Int64(risers.count) + Int64(i), true) }
    let base = bottom - Int64(risers.count) - Int64(sel.count)
    return sel.enumerated().map { i, item in (item.id, base + Int64(i), false) } + lifted
  }
}

/// The screenshot lasso (Android's `takeScreenshot`).
public enum ScreenshotLasso {
  static let maxPixels: Float = 16_000_000

  /// Whether [area] is too small on screen to be worth a picture.
  public static func tooSmall(_ area: Rect, zoom: Float) -> Bool { area.width * zoom < 16 || area.height * zoom < 16 }

  /// Pixels per world unit: at least twice the screen's sharpness, up to about 16 million pixels.
  public static func pixelsPerUnit(_ area: Rect, zoom: Float, screenScale: Float) -> Float {
    min(max(zoom * screenScale, 2 * screenScale), (maxPixels / max(area.width * area.height, 1)).squareRoot())
  }
}

extension TextRow {
  /// How narrow and how wide a text box can be dragged, and how tall it can be set (Android's
  /// `MIN_TEXT_WIDTH`, `MAX_TEXT_WIDTH`, `MAX_TEXT_HEIGHT`).
  public static let minWidth: Float = 60
  public static let maxWidth: Float = 2400
  public static let maxHeight: Float = 4000

  /// One side of the box as a rectangle's: 0 left, 1 right (the width, the other side staying put),
  /// 2 top, 3 bottom (the height; never shorter than the text when dragged from the top). [content]
  /// is how tall the box is now and [text] how tall its text; [d] how far the dot has been dragged.
  public func withSide(_ side: Int, draggedBy d: Pt, content: Float, text: Float) -> TextRow {
    var t = self
    switch side {
    case 0:
      t.width = min(max(width - d.x, Self.minWidth), Self.maxWidth)
      t.x = x + (width - t.width)
    case 1:
      t.width = min(max(width + d.x, Self.minWidth), Self.maxWidth)
    case 2:
      t.height = min(max(content - d.y, text), Self.maxHeight)
      t.y = y + (content - t.height)
    default:
      t.height = min(max(content + d.y, 0), Self.maxHeight)
    }
    return t
  }

  /// The corner chip: the corner follows the finger, the text keeps its size.
  public func withCorner(draggedBy d: Pt, content: Float) -> TextRow {
    var t = self
    t.width = min(max(width + d.x, Self.minWidth), Self.maxWidth)
    t.height = min(max(content + d.y, 0), Self.maxHeight)
    return t
  }
}
