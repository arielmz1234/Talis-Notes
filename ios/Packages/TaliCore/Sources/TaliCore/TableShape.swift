import Foundation

/// A table: columns [cols] wide and rows [rows] tall, in its own frame from its top-left corner, put
/// on the page by [place]. The filled cells' colours are in [fills], row by row (0 = no fill; empty
/// when nothing is filled).
///
/// Its dots, in this order: one for each column's right-hand line, along the top; one for each row's
/// bottom line, down the left side; then the two + dots, in the middle of the right side and of the
/// bottom. A line inside the table moves between its neighbours and an outside one makes the last
/// column or row bigger or smaller, so nothing else in the table moves away from what's written in
/// it. A + dot pulled outwards adds columns or rows there and pushed back in takes them away.
///
/// Merged cells are [merges]: each a rectangle of cells, `[row, column, rows, columns]`, drawn as one
/// cell (the lines inside it hidden, one fill). The eraser rubbed along a line inside the table merges
/// the cells either side (`rubbed`, `mergedAcross`); a straight line drawn along a hidden line splits
/// the merged cell there again (`splitAlong`). Merges are always rectangles: merging two cells that
/// would leave another shape takes in whatever makes it a rectangle, as spreadsheets do.
/// Android's TableShape.kt has the same rules.
public struct TableShape: Hashable, Sendable {
  public var place: Affine
  public var cols: [Float]
  public var rows: [Float]
  public var fills: [Int32]
  public var merges: [[Int]]

  public init(place: Affine, cols: [Float], rows: [Float], fills: [Int32] = [], merges: [[Int]] = []) {
    self.place = place
    self.cols = cols
    self.rows = rows
    self.fills = fills
    self.merges = merges
  }

  /// The most columns, or rows, a table can have.
  public static let most = 30
  /// What a new table starts with, each way.
  static let start = 3
  /// The narrowest a column, or the lowest a row, can be made (page units, about 1.5 mm).
  static let leastCell: Float = 10
  /// How close to its neighbour's size a column or row settles on it, as a share of that size.
  private static let evenShare: Float = 0.05
  /// A move counts as along a line while it goes sideways at most this share of how far it goes along (about 30 degrees).
  private static let along: Float = 0.58
  /// How much of a stretch of line the eraser has to go along to merge (a share of it)…
  private static let rubShare: Float = 0.6
  /// …but never more than this (page units, about 1 cm), so long cells merge as readily.
  private static let rubMost: Float = 60
  /// How much of a merged cell a line drawn along a hidden line has to cross to split it.
  private static let splitShare: Float = 0.6

  static func inBox(_ l: Float, _ t: Float, _ w: Float, _ h: Float) -> TableShape {
    TableShape(
      place: .translate(l, t), cols: Array(repeating: w / Float(start), count: start), rows: Array(repeating: h / Float(start), count: start))
  }

  public var width: Float { cols.reduce(0, +) }
  public var height: Float { rows.reduce(0, +) }
  public var addColumns: Int { cols.count + rows.count }
  public var addRows: Int { cols.count + rows.count + 1 }
  /// The middle of it, on the page.
  public var middle: Pt { at(width / 2, height / 2) }

  private func at(_ x: Float, _ y: Float) -> Pt { place.apply(Pt(x, y)) }

  /// [p] in the table's own frame; nil when it's squashed flat.
  private func local(_ p: Pt) -> Pt? {
    let det = place.a * place.d - place.b * place.c
    if abs(det) < 1e-9 { return nil }
    let x = p.x - place.tx, y = p.y - place.ty
    return Pt((place.d * x - place.c * y) / det, (place.a * y - place.b * x) / det)
  }

  /// Where each column's or row's far line is.
  private static func lines(_ sizes: [Float]) -> [Float] {
    var sum: Float = 0
    return sizes.map {
      sum += $0
      return sum
    }
  }

  /// The outside first (one closed line, so its corners are sharp), then the lines inside it.
  func paths() -> [[Pt]] {
    let w = width, h = height
    var out: [[Pt]] = [[at(0, 0), at(w, 0), at(w, h), at(0, h), at(0, 0)]]
    let xs = Self.edges(cols), ys = Self.edges(rows)
    // Each line inside, in stretches where no merged cell hides it.
    for i in 0..<(cols.count - 1) {
      for (a, b) in Self.runs(rows.count, { !hidesColumnLine(i, $0) }) { out.append([at(xs[i + 1], ys[a]), at(xs[i + 1], ys[b])]) }
    }
    for i in 0..<(rows.count - 1) {
      for (a, b) in Self.runs(cols.count, { !hidesRowLine(i, $0) }) { out.append([at(xs[a], ys[i + 1]), at(xs[b], ys[i + 1])]) }
    }
    return out
  }

  /// The table's outside, on the page: its four corners.
  public func corners() -> [Pt] { [at(0, 0), at(width, 0), at(width, height), at(0, height)] }

  /// The merged cell holding row [r], column [c] as `[row, column, rows, columns]`; a cell of its own is 1 × 1.
  public func region(_ r: Int, _ c: Int) -> [Int] { merges.first { Self.inside($0, r, c) } ?? [r, c, 1, 1] }

  /// Whether the line between columns [i] and i + 1 is hidden in row [r] (inside a merged cell).
  public func hidesColumnLine(_ i: Int, _ r: Int) -> Bool { merges.contains { Self.inside($0, r, i) && Self.inside($0, r, i + 1) } }

  /// Whether the line between rows [i] and i + 1 is hidden in column [c].
  public func hidesRowLine(_ i: Int, _ c: Int) -> Bool { merges.contains { Self.inside($0, i, c) && Self.inside($0, i + 1, c) } }

  /// The eraser moved from [a] to [b] (page units) with [reach] each side: for each stretch of a line
  /// inside the table it went *along* (within about 30 degrees of the line, close to it all the way),
  /// how far along it, in the table's own units. Crossing a line counts for nothing, so rubbing out
  /// writing in a cell never merges it. Keys are `"v:i:r"` (the line after column i, in row r) and
  /// `"h:i:c"` (the line under row i, in column c).
  public func rubbed(_ a: Pt, _ b: Pt, reach: Float) -> [String: Float] {
    guard let p = local(a), let q = local(b) else { return [:] }
    let near = reach / max(place.scaleFactor, 1e-3)
    let dx = q.x - p.x, dy = q.y - p.y
    if (dx * dx + dy * dy).squareRoot() < 1e-3 { return [:] }
    var out: [String: Float] = [:]
    let xs = Self.edges(cols), ys = Self.edges(rows)
    // Along a column line: mostly up and down.
    if abs(dx) <= abs(dy) * Self.along {
      for i in 0..<(cols.count - 1) {
        let x = xs[i + 1]
        if abs(p.x - x) > near || abs(q.x - x) > near { continue }
        for r in rows.indices where !hidesColumnLine(i, r) {
          let got = Self.overlap(min(p.y, q.y), max(p.y, q.y), ys[r], ys[r + 1])
          if got > 0 { out["v:\(i):\(r)"] = got }
        }
      }
    }
    if abs(dy) <= abs(dx) * Self.along {
      for i in 0..<(rows.count - 1) {
        let y = ys[i + 1]
        if abs(p.y - y) > near || abs(q.y - y) > near { continue }
        for c in cols.indices where !hidesRowLine(i, c) {
          let got = Self.overlap(min(p.x, q.x), max(p.x, q.x), xs[c], xs[c + 1])
          if got > 0 { out["h:\(i):\(c)"] = got }
        }
      }
    }
    return out
  }

  /// How far the eraser has to go along the stretch [key] (table units) before it merges the cells either side.
  public func rubNeeded(_ key: String) -> Float {
    let parts = key.split(separator: ":").map(String.init)
    guard parts.count == 3, let j = Int(parts[2]) else { return .infinity }
    let sizes = parts[0] == "v" ? rows : cols
    let size = sizes.indices.contains(j) ? sizes[j] : 0
    return min(size * Self.rubShare, Self.rubMost / max(place.scaleFactor, 1e-3))
  }

  /// The cells either side of the stretch [key] merged into one rectangle (nil if it's already hidden or isn't a line inside).
  public func mergedAcross(_ key: String) -> TableShape? {
    let parts = key.split(separator: ":").map(String.init)
    guard parts.count == 3, let i = Int(parts[1]), let j = Int(parts[2]) else { return nil }
    if parts[0] == "v" {
      guard i >= 0, i < cols.count - 1, rows.indices.contains(j), !hidesColumnLine(i, j) else { return nil }
      return merged(region(j, i), region(j, i + 1))
    }
    if parts[0] == "h" {
      guard i >= 0, i < rows.count - 1, cols.indices.contains(j), !hidesRowLine(i, j) else { return nil }
      return merged(region(i, j), region(i + 1, j))
    }
    return nil
  }

  /// [x] and [y] merged, with whatever else it takes to make one rectangle.
  private func merged(_ x: [Int], _ y: [Int]) -> TableShape {
    var r0 = min(x[0], y[0]), c0 = min(x[1], y[1])
    var r1 = max(x[0] + x[2], y[0] + y[2]), c1 = max(x[1] + x[3], y[1] + y[3])
    // Grow until no merged cell sticks out of it.
    while let out = merges.first(where: { m in
      m[0] < r1 && m[0] + m[2] > r0 && m[1] < c1 && m[1] + m[3] > c0 && (m[0] < r0 || m[1] < c0 || m[0] + m[2] > r1 || m[1] + m[3] > c1)
    }) {
      r0 = min(r0, out[0])
      c0 = min(c0, out[1])
      r1 = max(r1, out[0] + out[2])
      c1 = max(c1, out[1] + out[3])
    }
    let kept = merges.filter { m in !(m[0] >= r0 && m[1] >= c0 && m[0] + m[2] <= r1 && m[1] + m[3] <= c1) }
    // One colour for the whole cell: its top-left's, or the first colour in it.
    var colour = fill(r0, c0)
    if colour == 0 { colour = (r0..<r1).lazy.flatMap { r in (c0..<c1).map { self.fill(r, $0) } }.first { $0 != 0 } ?? 0 }
    let cells: [Int32] = (0..<(rows.count * cols.count)).map { k in
      let r = k / cols.count, c = k % cols.count
      return (r0..<r1).contains(r) && (c0..<c1).contains(c) ? colour : fill(r, c)
    }
    var t = self
    t.merges = kept + [[r0, c0, r1 - r0, c1 - c0]]
    t.fills = Self.tidy(cells)
    return t
  }

  /// A straight line drawn along [pts] (page units) that runs along a hidden line inside a merged
  /// cell, most of the way across it, splits that cell there; nil if it doesn't. [reach]: how far
  /// from the hidden line the drawing may wander, in page units.
  public func splitAlong(_ pts: [Pt], reach: Float) -> TableShape? {
    guard !merges.isEmpty, pts.count >= 2 else { return nil }
    let q = pts.compactMap(local)
    guard q.count == pts.count else { return nil }
    let near = reach / max(place.scaleFactor, 1e-3)
    let xs = Self.edges(cols), ys = Self.edges(rows)
    let minX = q.map(\.x).min()!, maxX = q.map(\.x).max()!
    let minY = q.map(\.y).min()!, maxY = q.map(\.y).max()!
    for (k, m) in merges.enumerated() {
      let top = ys[m[0]], bottom = ys[m[0] + m[2]], left = xs[m[1]], right = xs[m[1] + m[3]]
      var rest = merges
      rest.remove(at: k)
      // Up and down: the column lines inside it.
      for c in (m[1] + 1)..<(m[1] + m[3]) {
        let x = xs[c]
        if q.allSatisfy({ abs($0.x - x) <= near }) && Self.overlap(minY, maxY, top, bottom) >= (bottom - top) * Self.splitShare {
          var t = self
          t.merges = rest + [[m[0], m[1], m[2], c - m[1]], [m[0], c, m[2], m[1] + m[3] - c]].filter { $0[2] * $0[3] > 1 }
          return t
        }
      }
      for r in (m[0] + 1)..<(m[0] + m[2]) {
        let y = ys[r]
        if q.allSatisfy({ abs($0.y - y) <= near }) && Self.overlap(minX, maxX, left, right) >= (right - left) * Self.splitShare {
          var t = self
          t.merges = rest + [[m[0], m[1], r - m[0], m[3]], [r, m[1], m[0] + m[2] - r, m[3]]].filter { $0[2] * $0[3] > 1 }
          return t
        }
      }
    }
    return nil
  }

  func transformed(_ m: Affine) -> TableShape {
    var t = self
    t.place = place.then(m)
    return t
  }

  func handles() -> [Pt] {
    Self.lines(cols).map { at($0, 0) } + Self.lines(rows).map { at(0, $0) } + [at(width, height / 2), at(width / 2, height)]
  }

  func withHandle(_ index: Int, _ p: Pt) -> TableShape { dragged(index, to: p, even: false) }

  /// Dot [index] dragged to [p]; with [even], a line settles where the column or row gets as big as the one beside it.
  public func dragged(_ index: Int, to p: Pt, even: Bool) -> TableShape {
    guard index >= 0, let q = local(p) else { return self }
    let least = Self.leastCell / max(place.scaleFactor, 1e-3)
    var t = self
    if index < cols.count {
      t.cols = Self.moved(cols, index, q.x, least, even)
    } else if index < addColumns {
      t.rows = Self.moved(rows, index - cols.count, q.y, least, even)
    } else if index == addColumns {
      return resized(rows.count, Self.counted(cols, q.x))
    } else if index == addRows {
      return resized(Self.counted(rows, q.y), cols.count)
    }
    return t
  }

  /// The line dot [index] moves along the table's edge: where its column or row starts, and [p]
  /// brought onto it. Nil for the + dots.
  func track(_ index: Int, _ p: Pt) -> (from: Pt, to: Pt)? {
    guard index >= 0, index < addColumns, let q = local(p) else { return nil }
    if index < cols.count { return (at(cols.prefix(index).reduce(0, +), 0), at(q.x, 0)) }
    return (at(0, rows.prefix(index - cols.count).reduce(0, +)), at(0, q.y))
  }

  /// With [r] rows and [c] columns: new ones go after the last and are as big as it, and the last
  /// ones go when there are fewer. A new cell takes the colour of its row (or column) when all of it
  /// is that colour, so a coloured heading row carries on over a new column.
  public func resized(_ r: Int, _ c: Int) -> TableShape {
    let nr = min(max(r, 1), Self.most), nc = min(max(c, 1), Self.most)
    if nr == rows.count && nc == cols.count { return self }
    func same(_ colours: [Int32]) -> Int32 { colours.first.flatMap { f in colours.allSatisfy { $0 == f } ? f : nil } ?? 0 }
    var cells = rows.indices.map { y in cols.indices.map { fill(y, $0) } }
    cells = cells.map { nc <= $0.count ? Array($0.prefix(nc)) : $0 + Array(repeating: same($0), count: nc - $0.count) }
    if nr <= cells.count {
      cells = Array(cells.prefix(nr))
    } else {
      let next = (0..<nc).map { x in same(cells.map { $0[x] }) }
      cells += Array(repeating: next, count: nr - cells.count)
    }
    // Merged cells keep what's left of them; a cell left on its own isn't a merge any more.
    let left: [[Int]] = merges.compactMap { m in
      if m[0] >= nr || m[1] >= nc { return nil }
      let kept = [m[0], m[1], min(m[2], nr - m[0]), min(m[3], nc - m[1])]
      return kept[2] * kept[3] > 1 ? kept : nil
    }
    return TableShape(place: place, cols: Self.sized(cols, nc), rows: Self.sized(rows, nr), fills: Self.tidy(cells.flatMap { $0 }), merges: left)
  }

  /// The colour of the cell in row [r], column [c]; 0 when it has none.
  public func fill(_ r: Int, _ c: Int) -> Int32 {
    let i = r * cols.count + c
    return fills.indices.contains(i) ? fills[i] : 0
  }

  /// The cell under [p], or nil outside the table.
  public func cell(at p: Pt) -> (row: Int, col: Int)? {
    guard let q = local(p), q.x >= 0, q.y >= 0, let c = Self.lines(cols).firstIndex(where: { q.x < $0 }),
      let r = Self.lines(rows).firstIndex(where: { q.y < $0 })
    else { return nil }
    let m = region(r, c)
    return (m[0], m[1])
  }

  /// The cell in row [r], column [c] filled with [color] (nil takes its fill away).
  public func filled(_ r: Int, _ c: Int, _ color: Int32?) -> TableShape {
    // A merged cell is coloured whole.
    let m = region(r, c)
    var t = self
    t.fills = Self.tidy(
      (0..<(rows.count * cols.count)).map { i in
        let y = i / cols.count, x = i % cols.count
        return (m[0]..<(m[0] + m[2])).contains(y) && (m[1]..<(m[1] + m[3])).contains(x) ? color ?? 0 : (fills.indices.contains(i) ? fills[i] : 0)
      })
    return t
  }

  /// The filled cells: each one's outline on the page and its colour.
  public func areas() -> [(outline: [Pt], color: Int32)] {
    if fills.isEmpty { return [] }
    let xs = [0] + Self.lines(cols), ys = [0] + Self.lines(rows)
    var out: [(outline: [Pt], color: Int32)] = []
    for r in rows.indices {
      for c in cols.indices {
        // A merged cell once, from its top-left corner.
        let m = region(r, c)
        if m[0] != r || m[1] != c { continue }
        let f = fill(r, c)
        let r1 = r + m[2], c1 = c + m[3]
        if f != 0 { out.append(([at(xs[c], ys[r]), at(xs[c1], ys[r]), at(xs[c1], ys[r1]), at(xs[c], ys[r1])], f)) }
      }
    }
    return out
  }

  /// 0 then where each line is.
  private static func edges(_ sizes: [Float]) -> [Float] { [0] + lines(sizes) }

  private static func inside(_ m: [Int], _ r: Int, _ c: Int) -> Bool { r >= m[0] && r < m[0] + m[2] && c >= m[1] && c < m[1] + m[3] }

  private static func overlap(_ a0: Float, _ a1: Float, _ b0: Float, _ b1: Float) -> Float { max(0, min(a1, b1) - max(a0, b0)) }

  /// The stretches [from, to) of 0..<[n] where [shows] holds.
  private static func runs(_ n: Int, _ shows: (Int) -> Bool) -> [(Int, Int)] {
    var out: [(Int, Int)] = []
    var start = -1
    for k in 0...n {
      let on = k < n && shows(k)
      if on && start < 0 { start = k }
      if !on && start >= 0 {
        out.append((start, k))
        start = -1
      }
    }
    return out
  }

  private static func tidy(_ fills: [Int32]) -> [Int32] { fills.allSatisfy { $0 == 0 } ? [] : fills }

  private static func sized(_ sizes: [Float], _ n: Int) -> [Float] {
    n <= sizes.count ? Array(sizes.prefix(n)) : sizes + Array(repeating: sizes[sizes.count - 1], count: n - sizes.count)
  }

  private static func moved(_ sizes: [Float], _ i: Int, _ to: Float, _ least: Float, _ even: Bool) -> [Float] {
    let start = sizes.prefix(i).reduce(0, +)
    var out = sizes
    if i == sizes.count - 1 {
      var size = max(to - start, min(least, sizes[i]))
      if even, i > 0, abs(size - sizes[i - 1]) < sizes[i - 1] * evenShare { size = sizes[i - 1] }
      out[i] = size
      return out
    }
    // Between its neighbours: one grows by what the other gives up.
    let both = sizes[i] + sizes[i + 1]
    let edge = min(least, min(sizes[i], sizes[i + 1]))
    var size = min(max(to - start, edge), both - edge)
    if even, abs(size - both / 2) < both / 2 * evenShare { size = both / 2 }
    out[i] = size
    out[i + 1] = both - size
    return out
  }

  /// How many columns (or rows) there are with the far side pulled to [to]: one more for each of the
  /// last one's size, one fewer once past the middle of one.
  private static func counted(_ sizes: [Float], _ to: Float) -> Int {
    let far = sizes.reduce(0, +), last = sizes[sizes.count - 1]
    if to >= far { return min(sizes.count + Int(javaRound(min((to - far) / last, Float(most)))), most) }
    var n = sizes.count, end = far
    while n > 1, to < end - sizes[n - 1] / 2 {
      end -= sizes[n - 1]
      n -= 1
    }
    return n
  }

  /// Which of its dots ([dots]: on screen) show: lines closer together than [room] step back, every
  /// other one or more, the outside ones and the + dots always staying.
  func shown(_ dots: [Pt], room: Float) -> [Int] {
    var out: [Int] = []
    for group in [0..<cols.count, cols.count..<addColumns] {
      guard let outside = group.last else { continue }
      var last = dots[outside]
      out.append(outside)
      for i in group.dropLast().reversed() where dots[i].dist(last) >= room {
        out.append(i)
        last = dots[i]
      }
    }
    return out + [addColumns, addRows]
  }

  init?(json o: [String: Any]) {
    func sizes(_ k: String) -> [Float] { ((o[k] as? [Any]) ?? []).map { ($0 as? NSNumber)?.floatValue ?? 0 } }
    let c = sizes("cols"), r = sizes("rows")
    if c.isEmpty || r.isEmpty { return nil }
    let merges = ((o["merges"] as? [Any]) ?? []).compactMap { m -> [Int]? in
      let v = ((m as? [Any]) ?? []).map { ($0 as? NSNumber)?.intValue ?? 0 }
      // Only whole rectangles inside the table.
      guard v.count == 4, v[0] >= 0, v[1] >= 0, v[2] >= 1, v[3] >= 1, v[0] + v[2] <= r.count, v[1] + v[3] <= c.count else { return nil }
      return v
    }
    self.init(
      place: Affine(stored: o["place"]), cols: c, rows: r, fills: ((o["fills"] as? [Any]) ?? []).map { ($0 as? NSNumber)?.int32Value ?? 0 }, merges: merges)
  }

  var json: [String: Any] {
    func num(_ x: Float) -> Double { Double("\(x)") ?? Double(x) }
    var o: [String: Any] = ["type": "table", "place": place.stored, "cols": cols.map(num), "rows": rows.map(num)]
    if !fills.isEmpty { o["fills"] = fills.map { Int($0) } }
    if !merges.isEmpty { o["merges"] = merges }
    return o
  }
}

extension ShapeRow {
  /// What's painted under its lines: a closed shape's own fill, or a table's filled cells.
  public var filledAreas: [(outline: [Pt], color: Int32)] {
    if let table { return table.areas() }
    guard let fill, geometry.closed, let outline = geometry.paths(size).first, outline.count > 2 else { return [] }
    return [(outline, fill)]
  }

  /// The table this is, if it's one.
  public var table: TableShape? {
    if case let .table(t) = geometry { return t }
    return nil
  }
}
