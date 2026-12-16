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
/// Android's TableShape.kt has the same rules.
public struct TableShape: Hashable, Sendable {
  public var place: Affine
  public var cols: [Float]
  public var rows: [Float]
  public var fills: [Int32]

  public init(place: Affine, cols: [Float], rows: [Float], fills: [Int32] = []) {
    self.place = place
    self.cols = cols
    self.rows = rows
    self.fills = fills
  }

  /// The most columns, or rows, a table can have.
  public static let most = 30
  /// What a new table starts with, each way.
  static let start = 3
  /// The narrowest a column, or the lowest a row, can be made (page units, about 1.5 mm).
  static let leastCell: Float = 10
  /// How close to its neighbour's size a column or row settles on it, as a share of that size.
  private static let evenShare: Float = 0.05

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
    for x in Self.lines(cols).dropLast() { out.append([at(x, 0), at(x, h)]) }
    for y in Self.lines(rows).dropLast() { out.append([at(0, y), at(w, y)]) }
    return out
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
    return TableShape(place: place, cols: Self.sized(cols, nc), rows: Self.sized(rows, nr), fills: Self.tidy(cells.flatMap { $0 }))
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
    return (r, c)
  }

  /// The cell in row [r], column [c] filled with [color] (nil takes its fill away).
  public func filled(_ r: Int, _ c: Int, _ color: Int32?) -> TableShape {
    var t = self
    t.fills = Self.tidy(
      (0..<(rows.count * cols.count)).map { i in i == r * cols.count + c ? color ?? 0 : (fills.indices.contains(i) ? fills[i] : 0) })
    return t
  }

  /// The filled cells: each one's outline on the page and its colour.
  public func areas() -> [(outline: [Pt], color: Int32)] {
    if fills.isEmpty { return [] }
    let xs = [0] + Self.lines(cols), ys = [0] + Self.lines(rows)
    var out: [(outline: [Pt], color: Int32)] = []
    for r in rows.indices {
      for c in cols.indices {
        let f = fill(r, c)
        if f != 0 { out.append(([at(xs[c], ys[r]), at(xs[c + 1], ys[r]), at(xs[c + 1], ys[r + 1]), at(xs[c], ys[r + 1])], f)) }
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
    self.init(place: Affine(stored: o["place"]), cols: c, rows: r, fills: ((o["fills"] as? [Any]) ?? []).map { ($0 as? NSNumber)?.int32Value ?? 0 })
  }

  var json: [String: Any] {
    func num(_ x: Float) -> Double { Double("\(x)") ?? Double(x) }
    var o: [String: Any] = ["type": "table", "place": place.stored, "cols": cols.map(num), "rows": rows.map(num)]
    if !fills.isEmpty { o["fills"] = fills.map { Int($0) } }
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
