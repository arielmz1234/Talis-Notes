import Foundation

// A port of the Android app's `model/MathText.kt`: same letters, same numbers; keep the two in step.

/// A function written out in lines, like the lettering on a drawing: on the page above a custom
/// function's axes, on the Functions tiles, and in the card where it's typed. Being lines, it's drawn
/// with the shape's own pen and is the same on every device and in PDFs.
///
/// Sizes are in heights of a digit; y goes down from the line it's written on.
public struct MathText {
  public private(set) var width: Float
  /// How far it reaches above and below the line it's written on (both positive).
  public private(set) var above: Float
  public private(set) var below: Float
  public private(set) var lines: [[Pt]]
  /// The empty boxes still to fill.
  public private(set) var boxes: [Rect]
  public private(set) var carets: [Caret]

  /// A place the cursor can be: in [row], before its node [index].
  public struct Caret {
    public let row: MathRow
    public let index: Int
    public let x: Float
    public let top: Float
    public let bottom: Float
  }

  public func caret(_ row: MathRow, _ index: Int) -> Caret? { carets.first { $0.row === row && $0.index == index } }

  /// The cursor's place nearest to [p].
  public func nearest(_ p: Pt) -> Caret? {
    func far(_ c: Caret) -> Float {
      let dy = p.y < c.top ? c.top - p.y : (p.y > c.bottom ? p.y - c.bottom : 0)
      let dx = p.x - c.x
      // A small box (a power's) wins over the row round it when the finger is on it.
      return dx * dx + dy * dy * 4 + (c.bottom - c.top) * 0.01
    }
    return carets.min { far($0) < far($1) }
  }

  private func placed(_ dx: Float, _ dy: Float, _ s: Float) -> MathText {
    MathText(
      width: width * s, above: above * s - dy, below: below * s + dy,
      lines: lines.map { l in l.map { Pt($0.x * s + dx, $0.y * s + dy) } },
      boxes: boxes.map { Rect($0.left * s + dx, $0.top * s + dy, $0.right * s + dx, $0.bottom * s + dy) },
      carets: carets.map { Caret(row: $0.row, index: $0.index, x: $0.x * s + dx, top: $0.top * s + dy, bottom: $0.bottom * s + dy) })
  }

  /// A power is this big beside what it belongs to.
  private static let small: Float = 0.66
  private static let gap: Float = 0.14
  private static let box: Float = 0.62

  public static func of(_ text: String) -> MathText { of(MathRow.of(text)) }

  public static func of(_ row: MathRow) -> MathText {
    if row.isEmpty {
      let b = Rect(0, -box - 0.14, box * 0.86, 0)
      return MathText(width: b.width, above: 0.8, below: 0.1, lines: [], boxes: [b], carets: [Caret(row: row, index: 0, x: b.width / 2, top: -0.72, bottom: -0.04)])
    }
    var w = Writer(row: row)
    for i in row.nodes.indices { w.write(i) }
    w.x -= gap
    w.caret(row.nodes.count, w.x + gap * 0.8)
    var out = w.out
    out.width = w.x
    return out
  }

  /// A row being written out, left to right.
  private struct Writer {
    let row: MathRow
    var out = MathText(width: 0, above: 1, below: 0.1, lines: [], boxes: [], carets: [])
    var x: Float = 0
    /// How high what's just been written reaches: a power sits on its shoulder.
    var lastAbove: Float = 0

    init(row: MathRow) { self.row = row }

    mutating func add(_ t: MathText, _ at: Float, _ dy: Float = 0, _ s: Float = 1) {
      let q = t.placed(at, dy, s)
      out.lines += q.lines
      out.boxes += q.boxes
      out.carets += q.carets
      reach(q.above, q.below)
    }

    mutating func reach(_ above: Float, _ below: Float) {
      out.above = max(out.above, above)
      out.below = max(out.below, below)
    }

    mutating func caret(_ i: Int, _ at: Float) { out.carets.append(Caret(row: row, index: i, x: at, top: -1.04, bottom: 0.16)) }

    mutating func write(_ i: Int) {
      let n = row.nodes[i]
      let gap = MathText.gap
      if n.kind != .symbol { caret(i, x - gap / 2) }
      switch n.kind {
      case .symbol: symbol(i, n)
      case .power:
        let t = MathText.of(n.rows[0]), small = MathText.small
        // Its foot a little above the middle of what it raises.
        let lift = max(lastAbove, 0.66) - 0.24 + (t.below - 0.1) * small
        add(t, x, -lift, small)
        x += t.width * small + gap
        lastAbove = lift + t.above * small
      case .fraction:
        let top = MathText.of(n.rows[0]), bottom = MathText.of(n.rows[1])
        let s: Float = 0.82, mid: Float = -0.42
        let w = max(top.width, bottom.width) * s + 0.24
        x += 0.06
        add(top, x + (w - top.width * s) / 2, mid - 0.14 - top.below * s, s)
        add(bottom, x + (w - bottom.width * s) / 2, mid + 0.22 + bottom.above * s, s)
        out.lines.append([Pt(x, mid), Pt(x + w, mid)])
        x += w + gap + 0.06
        lastAbove = 0.14 - mid + (top.above + top.below) * s
      case .root, .nthRoot:
        let body = MathText.of(n.rows[n.rows.count - 1])
        let top = -(max(body.above, 1) + 0.2), bottom = max(body.below, 0.1)
        if n.kind == .nthRoot {
          let index = MathText.of(n.rows[0])
          let s: Float = 0.5
          add(index, x, -0.62 - index.below * s, s)
          x += max(index.width * s - 0.12, 0)
        }
        out.lines.append([Pt(x, -0.4), Pt(x + 0.12, -0.48), Pt(x + 0.3, bottom), Pt(x + 0.52, top), Pt(x + 0.72 + body.width, top)])
        reach(-top, bottom)
        add(body, x + 0.66)
        x += 0.72 + body.width + gap
        lastAbove = -top
      case .abs:
        let body = MathText.of(n.rows[0])
        let top = -max(body.above, 1) - 0.06, bottom = max(body.below, 0.1) + 0.04
        x += 0.06
        out.lines.append([Pt(x, top), Pt(x, bottom)])
        add(body, x + 0.2)
        x += 0.4 + body.width
        out.lines.append([Pt(x, top), Pt(x, bottom)])
        reach(-top, bottom)
        x += 0.06 + gap
        lastAbove = -top
      case .log:
        let name = MathText.word("log")
        add(name, x)
        x += name.width + gap * 0.7
        let base = MathText.of(n.rows[0])
        let s: Float = 0.56
        add(base, x, 0.3, s)
        x += base.width * s + gap
        lastAbove = 1
      }
    }

    private mutating func symbol(_ i: Int, _ n: MathNode) {
      let gap = MathText.gap
      let previous = i > 0 ? row.nodes[i - 1] : nil
      // Signs between two things get room; a minus in front of one doesn't.
      var room: Float = 0
      if MathText.spaced.contains(n.symbol), let p = previous, !(p.kind == .symbol && (MathText.spaced.contains(p.symbol) || p.symbol == "(" || p.symbol == ",")) { room = 0.22 }
      // "sin 2x" without brackets keeps its name apart from what follows; so does a comma.
      var apart = false
      if let p = previous, p.kind == .symbol { apart = (p.symbol.count > 1 && n.symbol != "(") || p.symbol == "," }
      x += room + (apart ? 0.24 : 0)
      caret(i, x - (i == 0 ? gap * 0.8 : (gap + room) / 2))
      let opens = n.symbol == "("
      if opens || n.symbol == ")", let tall = MathText.bracketReach(row, i), tall.above > 1.15 || tall.below > 0.3 {
        let w = 0.2 + 0.05 * (tall.above + tall.below)
        let top = -tall.above - 0.06, bottom = tall.below + 0.06
        let pull = Pt(-w * 0.25, top * 0.68 + bottom * 0.32), pull2 = Pt(-w * 0.25, top * 0.32 + bottom * 0.68)
        let bow = MathText.curve(Pt(w, top), pull, pull2, Pt(w, bottom))
        let left = x
        out.lines.append(bow.map { Pt(opens ? left + $0.x : left + w - $0.x, $0.y) })
        reach(-top, bottom)
        x += w + gap
        lastAbove = -top
      } else {
        let inverse = MathText.inverse[n.symbol]
        let word = MathText.word(inverse ?? n.symbol)
        add(word, x)
        x += word.width + gap
        if inverse != nil {
          // sin⁻¹, written as its key shows it.
          let up = MathText.word("−1")
          add(up, x - gap * 0.3, -0.55, 0.56)
          x += up.width * 0.56 + gap * 0.7
        }
        lastAbove = MathText.low.contains(n.symbol) ? 0.66 : 1
      }
      x += room
    }
  }

  private static let spaced: Set<String> = ["+", "−", "-", "×", "÷", "=", "<", ">", "≤", "≥", "·"]
  private static let low: Set<String> = ["x", "e", "π", "a", "c", "m", "n", "o", "r", "s", "u", "v", "w", "z", "y", "p", "q", "g"]
  private static let inverse = ["asin": "sin", "acos": "cos", "atan": "tan", "arcsin": "sin", "arccos": "cos", "arctan": "tan"]

  /// How far what's between the bracket at [at] and its other half reaches above and below; nil when there are only letters.
  private static func bracketReach(_ row: MathRow, _ at: Int) -> (above: Float, below: Float)? {
    let step = row.nodes[at].symbol == "(" ? 1 : -1
    var inside: [MathNode] = []
    var depth = 0
    var i = at
    while row.nodes.indices.contains(i) {
      let s = row.nodes[i].symbol
      if s == "(" { depth += 1 }
      if s == ")" { depth -= 1 }
      if depth == 0 { break }
      if i != at { inside.append(row.nodes[i]) }
      i += step
    }
    if inside.allSatisfy(\.rows.isEmpty) { return nil }
    let t = of(MathRow.borrowing(step > 0 ? inside : inside.reversed()))
    return (t.above, t.below)
  }

  private static func word(_ s: String) -> MathText {
    var lines: [[Pt]] = []
    var x: Float = 0
    for c in (s == "pi" ? "π" : s) {
      guard let g = glyphs[c == "-" ? "−" : c] else { continue }
      for l in g.lines { lines.append(l.map { Pt(x + $0.x, $0.y) }) }
      x += g.width + gap
    }
    return MathText(width: max(x - gap, 0), above: 1, below: 0.1, lines: lines, boxes: [], carets: [])
  }

  private static func curve(_ a: Pt, _ b: Pt, _ c: Pt, _ d: Pt, _ n: Int = 12) -> [Pt] {
    (0...n).map { i -> Pt in
      let t = Float(i) / Float(n), u = 1 - t
      let p = a * (u * u * u) + b * (3 * u * u * t)
      return p + c * (3 * u * t * t) + d * (t * t * t)
    }
  }

  private struct Glyph: Sendable {
    let width: Float
    let lines: [[Pt]]
  }

  private static let glyphs: [Character: Glyph] = written.mapValues(parse)

  /// A letter from its line in [written]: "width; …" in hundredths, y up, with M x y (the pen goes
  /// down), L x y, C (a curve: two pulls and an end) and A cx cy rx ry from to (part of an ellipse,
  /// in degrees).
  private static func parse(_ s: String) -> Glyph {
    let halves = s.split(separator: ";")
    let t = halves[1].split(separator: " ")
    var lines: [[Pt]] = []
    var i = 0
    func num() -> Float {
      i += 1
      return (Float(t[i]) ?? 0) / 100
    }
    func pt() -> Pt {
      let x = num()
      return Pt(x, -num())
    }
    while i < t.count {
      switch t[i] {
      case "M": lines.append([pt()])
      case "L":
        let p = pt()
        lines[lines.count - 1].append(p)
      case "C":
        let from = lines[lines.count - 1].last ?? .zero
        let p = pt(), q = pt(), end = pt()
        lines[lines.count - 1] += curve(from, p, q, end).dropFirst()
      case "A":
        let c = pt()
        let rx = num(), ry = num()
        let from = num() * 100, to = num() * 100
        let n = max(8, Int(abs(to - from) / 12))
        let arc = (0...n).map { k -> Pt in
          let a = (from + (to - from) * Float(k) / Float(n)) * .pi / 180
          return Pt(c.x + rx * cosf(a), c.y - ry * sinf(a))
        }
        // Carries on from the line before when it starts where that ended.
        if let last = lines.last?.last, last.dist(arc[0]) < 0.03 { lines[lines.count - 1] += arc.dropFirst() } else { lines.append(arc) }
      default: break
      }
      i += 1
    }
    return Glyph(width: (Float(halves[0]) ?? 0) / 100, lines: lines)
  }

  private static let written: [Character: String] = [
    "0": "58; A 29 50 29 50 90 450",
    "1": "32; M 2 80 L 26 100 L 26 0",
    "2": "56; A 28 72 26 28 165 -35 L 0 0 L 56 0",
    "3": "56; A 27 76 24 24 150 -90 A 27 26 29 26 90 -150",
    "4": "58; M 44 0 L 44 100 L 0 30 L 58 30",
    "5": "56; M 51 100 L 9 100 L 5 55 A 27 33 29 33 139 -145",
    "6": "56; M 46 100 C 20 90 0 62 0 32 A 28 32 28 32 180 540",
    "7": "54; M 0 100 L 54 100 L 18 0",
    "8": "56; A 28 76 23 24 -90 270 A 28 26 28 26 90 450",
    "9": "56; M 10 0 C 36 10 56 38 56 68 A 28 68 28 32 0 360",
    ".": "8; M 4 0 L 4 5",
    ",": "10; M 8 6 L 2 -18",
    "a": "50; A 25 33 25 33 0 360 M 50 66 L 50 0",
    "b": "50; M 0 100 L 0 0 M 50 33 A 25 33 25 33 0 360",
    "c": "46; A 27 33 27 33 48 312",
    "d": "50; A 25 33 25 33 0 360 M 50 100 L 50 0",
    "e": "50; M 1 36 L 49 36 A 25 33 25 33 6 318",
    "f": "32; M 32 97 C 20 103 12 95 12 80 L 12 0 M 0 62 L 28 62",
    "g": "50; A 25 33 25 33 0 360 M 50 66 L 50 -8 C 50 -36 14 -38 5 -22",
    "h": "46; M 0 100 L 0 0 M 0 38 C 2 74 46 78 46 42 L 46 0",
    "i": "6; M 3 66 L 3 0 M 3 88 L 3 93",
    "j": "16; M 13 66 L 13 -14 C 13 -30 4 -34 -2 -30 M 13 88 L 13 93",
    "k": "44; M 0 100 L 0 0 M 40 66 L 0 24 M 15 40 L 44 0",
    "l": "16; M 3 100 L 3 14 C 3 3 8 -1 16 1",
    "m": "72; M 0 66 L 0 0 M 0 40 C 2 74 36 76 36 44 L 36 0 M 36 40 C 38 74 72 76 72 44 L 72 0",
    "n": "46; M 0 66 L 0 0 M 0 38 C 2 74 46 78 46 42 L 46 0",
    "o": "54; A 27 33 27 33 90 450",
    "p": "50; M 0 66 L 0 -34 M 50 33 A 25 33 25 33 0 360",
    "q": "50; A 25 33 25 33 0 360 M 50 66 L 50 -34",
    "r": "30; M 0 66 L 0 0 M 0 38 C 4 58 14 68 30 64",
    "s": "42; M 39 56 C 30 70 2 70 2 50 C 2 31 42 36 42 16 C 42 -5 8 -5 0 11",
    "t": "32; M 13 90 L 13 16 C 13 1 22 -2 32 3 M 0 64 L 30 64",
    "u": "46; M 0 66 L 0 24 C 0 -10 44 -8 46 28 M 46 66 L 46 0",
    "v": "46; M 0 66 L 23 0 L 46 66",
    "w": "70; M 0 66 L 17 0 L 35 60 L 53 0 L 70 66",
    "x": "50; M 1 59 C 12 72 19 64 25 33 C 31 2 38 -6 50 8 M 49 64 C 38 66 31 50 25 33 C 19 16 12 0 0 2",
    "y": "46; M 0 66 L 24 4 M 46 66 L 16 -20 C 12 -32 4 -35 -2 -32",
    "z": "46; M 0 66 L 45 66 L 0 0 L 46 0",
    "π": "60; M 0 52 C 4 62 8 63 16 63 L 60 63 M 20 63 C 20 36 16 10 6 1 M 42 63 L 42 16 C 42 2 50 -2 58 5",
    "+": "54; M 0 42 L 54 42 M 27 15 L 27 69",
    "−": "50; M 0 42 L 50 42",
    "×": "44; M 1 21 L 43 63 M 1 63 L 43 21",
    "·": "8; M 4 40 L 4 45",
    "÷": "54; M 0 42 L 54 42 M 27 65 L 27 70 M 27 14 L 27 19",
    "/": "38; M 0 -8 L 38 106",
    "=": "54; M 0 54 L 54 54 M 0 30 L 54 30",
    "<": "50; M 50 70 L 2 42 L 50 14",
    ">": "50; M 0 70 L 48 42 L 0 14",
    "≤": "50; M 50 78 L 2 52 L 50 26 M 2 8 L 50 8",
    "≥": "50; M 0 78 L 48 52 L 0 26 M 0 8 L 48 8",
    "(": "22; M 22 110 C -5 76 -5 16 22 -18",
    ")": "22; M 0 110 C 27 76 27 16 0 -18",
    "!": "8; M 4 100 L 4 28 M 4 0 L 4 5",
    "%": "76; A 15 79 15 21 0 360 M 64 100 L 12 0 M 76 21 A 61 21 15 21 0 360",
    "°": "26; A 13 86 13 14 0 360",
  ]
}
