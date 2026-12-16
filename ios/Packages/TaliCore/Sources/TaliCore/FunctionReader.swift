import Foundation

/// A picture in grey, 0 (black) to 255.
public struct Grey: Sendable {
  public var values: [Float]
  public var width: Int
  public var height: Int

  public init(_ values: [Float], _ width: Int, _ height: Int) {
    self.values = values
    self.width = width
    self.height = height
  }
}

/// Reads a written or printed function in a picture: the picture is made even (shadows and the paper's
/// own grey taken out), the network finds each symbol with its place, the line it's written on and its
/// size (`FunctionNet`), and from those places the function is put together in the function card's own
/// text: what's small and raised is a power, what's over and under a bar a fraction, what's under a
/// root's bar in the root. If that can't be a function, the likeliest one near it that can is taken.
///
/// Android has the same in `FunctionReader.kt`: keep the two in step.
public struct FunctionReader: Sendable {
  private let net: FunctionNet

  public init(_ net: FunctionNet) { self.net = net }

  /// One symbol found: what it is, how sure, what else it could be; its sides, the line it's written on and a digit's height there.
  final class Symbol {
    let name: String
    let sure: Double
    let others: [(name: String, sure: Double)]
    var left: Double, top: Double, right: Double, bottom: Double, line: Double, size: Double
    /// What's over a bar or under a root, and what's under the bar.
    var first: [Symbol] = []
    var second: [Symbol] = []

    init(_ name: String, _ sure: Double, _ others: [(name: String, sure: Double)], left: Double, top: Double, right: Double, bottom: Double, line: Double, size: Double) {
      self.name = name
      self.sure = sure
      self.others = others
      self.left = left
      self.top = top
      self.right = right
      self.bottom = bottom
      self.line = line
      self.size = size
    }

    var x: Double { (left + right) / 2 }
    var y: Double { (top + bottom) / 2 }
    var width: Double { right - left }
    var holds: Bool { name == FunctionReader.bar || name == FunctionReader.root }

    func copy(_ name: String? = nil) -> Symbol {
      Symbol(name ?? self.name, sure, others, left: left, top: top, right: right, bottom: bottom, line: line, size: size)
    }
  }

  /// The function in [picture], as the card's text; nil when nothing's there.
  public func read(_ picture: Grey) -> String? {
    guard let (text, sure) = said(picture) else { return nil }
    // Something that isn't writing gives a few unsure signs that say nothing.
    return sure < Self.sure && !Self.fits(text) ? nil : text
  }

  /// What [picture] says, and how sure the symbols are on the whole.
  private func said(_ picture: Grey) -> (String, Double)? {
    func sure(_ of: [Symbol]) -> Double { of.map(\.sure).reduce(0, +) / Double(of.count) }
    let w = picture.width, h = picture.height
    let s = min(Self.wide / Double(w), Self.high / Double(h), 4)
    let first = look(picture, s)
    if first.isEmpty { return nil }
    let one = (Self.reading(first), sure(first))
    // A second, closer look at just the writing, at the size it reads best.
    let size = first.map(\.size).sorted()[first.count / 2]
    let l = max(0, Int(first.map(\.left).min()! - 0.3 * size))
    let t = max(0, Int(first.map(\.top).min()! - 0.3 * size))
    let r = min(w, Int((first.map(\.right).max()! + 0.3 * size).rounded(.up)))
    let b = min(h, Int((first.map(\.bottom).max()! + 0.3 * size).rounded(.up)))
    if r - l < 4 || b - t < 4 { return one }
    let s2 = min(Self.wide / Double(r - l), Self.high / Double(b - t), Self.best / size)
    if abs(log(s2 / s)) < 0.12 && Double(r - l) > 0.9 * Double(w) { return one }
    var part: [Float] = []
    part.reserveCapacity((r - l) * (b - t))
    for y in t..<b { part.append(contentsOf: picture.values[(y * w + l)..<(y * w + r)]) }
    let second = look(Grey(part, r - l, b - t), s2)
    if second.isEmpty { return one }
    let two = (Self.reading(second), sure(second))
    return !two.0.isEmpty && (Self.fits(two.0) || !Self.fits(one.0)) ? two : one
  }

  /// Where the writing nearest the middle of a whole [picture] is, in parts of it; nil when none's found.
  public func find(_ picture: Grey) -> Rect? {
    let pw = Double(picture.width), ph = Double(picture.height)
    let found = look(picture, min(1, Self.findSide / max(pw, ph))).filter { $0.sure > 0.4 }
    // Put together what's near each other.
    var group = Array(found.indices)
    func of(_ i: Int) -> Int {
      var k = i
      while group[k] != k { k = group[k] }
      return k
    }
    for i in found.indices {
      for j in 0..<i {
        let a = found[i], b = found[j]
        let m = min(a.size, b.size) * 1.2
        if a.left - m < b.right && b.left - m < a.right && a.top - m * 0.5 < b.bottom && b.top - m * 0.5 < a.bottom { group[of(i)] = of(j) }
      }
    }
    func worth(_ g: [Symbol]) -> Double {
      let gx = (g.map(\.left).min()! + g.map(\.right).max()!) / 2, gy = (g.map(\.top).min()! + g.map(\.bottom).max()!) / 2
      return min(g.map(\.sure).reduce(0, +), 12) / (1 + 4 * hypot((gx - pw / 2) / pw, (gy - ph / 2) / ph))
    }
    let groups = Dictionary(grouping: found.indices, by: of).sorted { $0.key < $1.key }.map { $0.value.map { found[$0] } }.filter { $0.count > 1 }
    guard let best = groups.max(by: { worth($0) < worth($1) }) else { return nil }
    let room = best.map(\.size).sorted()[best.count / 2] * 0.6
    func part(_ v: Double, _ of: Double) -> Float { Float(min(max(v / of, 0), 1)) }
    return Rect(
      part(best.map(\.left).min()! - room, pw), part(best.map(\.top).min()! - room, ph),
      part(best.map(\.right).max()! + room, pw), part(best.map(\.bottom).max()! + room, ph))
  }

  // MARK: Looking

  /// The symbols in [g] seen at [s] times its size, in [g]'s own pixels.
  private func look(_ g: Grey, _ s: Double) -> [Symbol] {
    let small = Self.even(Self.resized(g, max(8, Int((Double(g.width) * s).rounded())), max(8, Int((Double(g.height) * s).rounded()))))
    let w = (small.width + 31) / 32 * 32, h = (small.height + 31) / 32 * 32
    var ink = Grey([Float](repeating: 0, count: w * h), w, h)
    for y in 0..<small.height {
      for x in 0..<small.width { ink.values[y * w + x] = small.values[y * small.width + x] }
    }
    let out = Self.symbols(net.look(ink.values, width: w, height: h), ink)
    for o in out {
      o.left /= s
      o.top /= s
      o.right /= s
      o.bottom /= s
      o.line /= s
      o.size /= s
    }
    return out
  }

  private static func symbols(_ seen: FunctionNet.Seen, _ ink: Grey) -> [Symbol] {
    let cls = seen.symbols
    let h = cls.height, w = cls.width
    var best = [Float](repeating: 0, count: h * w)
    for c in 0..<cls.channels {
      for i in 0..<(h * w) { best[i] = max(best[i], cls.values[c * h * w + i]) }
    }
    var out: [Symbol] = []
    var near = [Float](repeating: 0, count: cls.channels)
    for y in 0..<h {
      for x in 0..<w {
        let p = best[y * w + x]
        if p < least { continue }
        let ys = max(0, y - 1)...min(h - 1, y + 1), xs = max(0, x - 1)...min(w - 1, x + 1)
        if ys.contains(where: { v in xs.contains { u in best[v * w + u] > p } }) { continue }
        // What it is, and what else it could be (that may be strongest a step away).
        var first = 0
        for c in 0..<cls.channels {
          if cls.values[(c * h + y) * w + x] > cls.values[(first * h + y) * w + x] { first = c }
          var m: Float = 0
          for v in ys { for u in xs { m = max(m, cls.values[(c * h + v) * w + u]) } }
          near[c] = m
        }
        let ranked = near.indices.sorted { near[$0] != near[$1] ? near[$0] > near[$1] : $0 < $1 }
        let others = ranked.prefix(4).filter { $0 != first && near[$0] > 0.015 }.map { (name: FunctionNet.symbols[$0], sure: Double(near[$0])) }
        func place(_ k: Int) -> Double { Double(seen.places.values[(k * h + y) * w + x]) }
        let px = (Double(x) + 0.5) * Double(FunctionNet.stride), py = (Double(y) + 0.5) * Double(FunctionNet.stride)
        let size = exp(min(6, place(5)))
        out.append(
          Symbol(
            FunctionNet.symbols[first], Double(p), others,
            left: px - exp(min(7, place(0))), top: py - exp(min(6, place(1))), right: px + exp(min(7, place(2))), bottom: py + exp(min(6, place(3))),
            line: py + place(4) * size, size: size))
      }
    }
    out = steady(out) { $0.sure > $1.sure }
    var keep: [Symbol] = []
    for s in out where !keep.contains(where: { same(s, $0) }) { keep.append(s) }
    // Letters seen inside a name that was read whole.
    let names = keep.filter { words.contains($0.name) }
    func insideAName(_ s: Symbol) -> Bool {
      names.contains { w in
        guard w !== s, !words.contains(s.name) || s.width < w.width, w.sure > s.sure * 0.6 else { return false }
        return s.x > w.left - 0.1 * w.size && s.x < w.right + 0.05 * w.size && s.y > w.top && s.y < w.bottom && s.size > 0.6 * w.size
      }
    }
    let kept = keep.filter { $0.holds || !insideAName($0) }
    for s in kept where s.holds || s.name == "−" { follow(s, ink, keep) }
    return kept
  }

  /// Sorted, keeping the order of equals (as Kotlin's sort does).
  private static func steady<T>(_ list: [T], _ before: (T, T) -> Bool) -> [T] {
    list.enumerated().sorted { a, b in before(a.element, b.element) || (!before(b.element, a.element) && a.offset < b.offset) }.map(\.element)
  }

  /// Two readings of one piece of ink.
  private static func same(_ a: Symbol, _ b: Symbol) -> Bool {
    let iw = min(a.right, b.right) - max(a.left, b.left), ih = min(a.bottom, b.bottom) - max(a.top, b.top)
    if iw <= 0 || ih <= 0 { return false }
    let both = iw * ih
    let one = a.width * (a.bottom - a.top), two = b.width * (b.bottom - b.top)
    if both / (one + two - both) > 0.5 { return true }
    if a.holds || b.holds { return false }
    let size = min(a.size, b.size)
    return abs(a.x - b.x) < 0.16 * size && abs(a.y - b.y) < 0.2 * size && both > 0.6 * min(one, two)
  }

  /// Where a bar ends, and a root's, is read off the ink: the network only knows roughly.
  private static func follow(_ s: Symbol, _ ink: Grey, _ all: [Symbol]) {
    let h = ink.height, w = ink.width
    let isRoot = s.name == root
    let x0 = isRoot ? Int(s.left * 0.35 + s.right * 0.65) : Int(s.x)
    let y0 = isRoot ? s.top + 0.06 * s.size : s.y
    let reach = max(3, Int(0.22 * s.size))
    func dark(_ x: Int, _ y: Int) -> Bool { ink.values[y * w + x] > 0.4 }

    /// The middle of the ink nearest [y] in column [x], at most [span] away.
    func at(_ x: Int, _ y: Double, _ span: Double) -> Double? {
      let a = max(0, Int(y - span)), b = min(h - 1, Int(y + span))
      guard a <= b else { return nil }
      var found = -1
      var d = 1e9
      for v in a...b where dark(x, v) && abs(Double(v) + 0.5 - y) < d {
        d = abs(Double(v) + 0.5 - y)
        found = v
      }
      if found < 0 { return nil }
      var up = found, down = found
      while up > 0 && dark(x, up - 1) && found - up < reach { up -= 1 }
      while down < h - 1 && dark(x, down + 1) && down - found < reach { down += 1 }
      return Double(up + down + 1) / 2
    }

    var start: (x: Int, y: Double)?
    var k = 0
    while start == nil && k < Int(max(4, s.width / 4)) {
      for x in [x0 + k, x0 - k] where x >= 0 && x < w && start == nil {
        if let y = at(x, y0, Double(reach)) { start = (x, y) }
      }
      k += 2
    }
    guard let start else { return }
    func end(_ step: Int) -> Int {
      var x = start.x
      var y = start.y
      var last = x
      var miss = 0
      while x + step >= 0 && x + step < w {
        x += step
        guard let v = at(x, y, 2.5) else {
          miss += 1
          if miss > 3 { break }
          continue
        }
        miss = 0
        y += min(max(v - y, -0.8), 0.8) * 0.7
        last = x
      }
      return last
    }
    var l = Double(end(-1)), r = Double(end(1)) + 1
    if isRoot {
      if r > s.left + 0.5 * s.size && abs(r - s.right) < max(0.9 * s.size, 0.45 * s.width) { s.right = r }
    } else {
      // A sign beside the bar that touches it isn't part of it.
      for o in all where o !== s && beside.contains(o.name) && abs(o.y - s.y) <= 0.3 * s.size && o.width <= s.width {
        if o.x < s.left + 0.25 * s.size { l = max(l, o.right) } else if o.x > s.right - 0.25 * s.size { r = min(r, o.left) }
      }
      if r - l > 0.5 * s.width && r - l < 2.2 * s.width {
        let x = s.x
        s.left = min(x, l)
        s.right = max(x, r)
      }
    }
  }

  // MARK: Putting it together

  /// A row being written: the main one, or ([kind]) a power's or a logarithm's base.
  private struct Level {
    var line: Double
    var size: Double
    var kind: String
    var out: [String] = []
  }

  private static func fits(_ text: String) -> Bool {
    if case .success = MathReader.read(text) { return true }
    return false
  }

  /// What [symbols] say, and if that can't be a function, the likeliest change that makes it one.
  static func reading(_ symbols: [Symbol]) -> String {
    let first = text(symbols)
    if fits(first) { return first }
    struct Change {
      var cost: Double
      var of: Symbol
      var to: String?
    }
    var changes: [Change] = []
    for s in symbols {
      for o in s.others { changes.append(Change(cost: log(s.sure / o.sure), of: s, to: o.name)) }
      // Perhaps it's nothing at all.
      if s.sure < 0.55 { changes.append(Change(cost: 0.6 + 2.5 * max(0, s.sure - 0.3) / 0.25, of: s, to: nil)) }
    }
    changes = steady(changes) { $0.cost < $1.cost }
    var tries = changes.prefix(24).map { [$0] }
    let few = Array(changes.prefix(9))
    for i in few.indices {
      for j in few.indices where j > i && few[i].of !== few[j].of { tries.append([few[i], few[j]]) }
    }
    tries = steady(tries) { a, b in a.reduce(0) { $0 + $1.cost } < b.reduce(0) { $0 + $1.cost } }
    for t in tries {
      let changed = symbols.compactMap { s -> Symbol? in
        guard let c = t.first(where: { $0.of === s }) else { return s }
        return c.to.map { s.copy($0) }
      }
      let said = text(changed)
      if fits(said) { return said }
    }
    return first
  }

  private static func text(_ found: [Symbol]) -> String {
    let symbols = found.map { $0.copy() }
    let holders = steady(symbols.filter(\.holds)) { $0.width < $1.width }
    var top: [Symbol] = []
    for s in symbols {
      var home = false
      for k in holders where k !== s && !(s.holds && k.width <= s.width) {
        let place = side(k, s, symbols, holders)
        if place == 0 { continue }
        if place == 1 { k.first.append(s) } else { k.second.append(s) }
        home = true
        break
      }
      if !home { top.append(s) }
    }
    return tidy(row(top), main: true)
  }

  /// Whether [s] is above or below the bar [k], not past its ends.
  private static func over(_ k: Symbol, _ s: Symbol) -> Bool {
    if s.x > k.left - 0.12 * k.size && s.x < k.right + 0.12 * k.size { return true }
    return min(s.right, k.right) - max(s.left, k.left) > 0.45 * s.width
  }

  /// 1: over the bar [k], or under the root; 2: under the bar; 0: neither.
  private static func side(_ k: Symbol, _ s: Symbol, _ symbols: [Symbol], _ holders: [Symbol]) -> Int {
    if k.name == root {
      let across = s.x > k.left + min(0.2 * k.size, 0.2 * k.width) && s.x < k.right + 0.08 * k.size
      let down = s.y > k.top - 0.1 * k.size && s.y < k.bottom + 0.25 * k.size
      return across && down && s.right > k.left + 0.35 * k.size && s.right < k.right + 0.6 * s.width ? 1 : 0
    }
    let y = k.y
    if !over(k, s) || s.name == "," { return 0 }
    // Beside the bar, not over or under it.
    if signs.contains(s.name) && abs(s.y - y) < 0.16 * k.size { return 0 }
    if brackets.contains(s.name) && min(y - s.top, s.bottom - y) > 0.3 * k.size { return 0 }
    let up = s.y < y
    // A wider bar (or a root's) between them keeps it.
    for o in holders where o !== k && o !== s && o.width > k.width && s.x > o.left && s.x < o.right {
      let line = o.name == bar ? o.y : o.top
      if min(s.y, y) < line && line < max(s.y, y) { return 0 }
    }
    // Reached from the bar without a jump: by itself, or over what's nearer.
    var edge = y
    for o in steady(symbols.filter { $0 !== k && over(k, $0) && $0.name != "," && ($0.y < y) == up }, { abs($0.y - y) < abs($1.y - y) }) {
      let gap = up ? edge - o.bottom : o.top - edge
      if gap > 0.75 * k.size { return 0 }
      edge = up ? min(edge, o.top) : max(edge, o.bottom)
      if o === s { return up ? 1 : 2 }
    }
    return 0
  }

  private static func row(_ found: [Symbol]) -> [String] {
    if found.isEmpty { return [] }
    func start(_ s: Symbol) -> Double { s.holds || words.contains(s.name) ? s.left : max(s.left, s.x - 0.25 * s.size) }
    var symbols = steady(found) { start($0) < start($1) }
    // A root's index: small, up at its hook.
    var indexes: [ObjectIdentifier: [Symbol]] = [:]
    var gone: Set<ObjectIdentifier> = []
    for k in symbols where k.name == root {
      let small = symbols.filter { s in
        guard s !== k, !s.holds, s.size < 0.78 * k.size, s.line < k.line - 0.2 * k.size else { return false }
        return s.x > k.left - 0.9 * k.size && s.x < k.left + 0.45 * k.size
      }
      func touches(_ s: Symbol) -> Bool { s.right > k.left - 0.16 * k.size }
      let index = small.filter { s in touches(s) || small.contains { touches($0) && $0.left - s.right < 0.3 * k.size } }
      if !index.isEmpty {
        indexes[ObjectIdentifier(k)] = index
        gone.formUnion(index.map { ObjectIdentifier($0) })
      }
    }
    symbols = symbols.filter { !gone.contains(ObjectIdentifier($0)) }
    var levels: [Level] = []
    func close() {
      let l = levels.removeLast()
      levels[levels.count - 1].out.append(l.kind + "{" + tidy(l.out, main: false) + "}")
    }
    var previous: Symbol?
    for s in symbols {
      if levels.isEmpty {
        levels.append(Level(line: s.line, size: s.size, kind: ""))
      } else {
        var at = 0
        var up = ""
        var cost = 1e9
        for (i, l) in levels.enumerated() {
          if i > 0 && s.name == "," { break }
          let dy = (s.line - l.line) / l.size, q = log(s.size / l.size)
          var v = 5 * dy * dy + 2.2 * q * q
          if i < levels.count - 1 && signs.contains(s.name) { v += 0.05 }
          if l.kind == "_" && s.name == "(" { v += 1 }
          if v < cost {
            cost = v
            at = i
          }
        }
        let l = levels[levels.count - 1]
        if let previous, raisable(l.out), !neverFirst.contains(s.name) {
          let lift = (l.line - s.line) / l.size
          let q = log(s.size / l.size) + 0.42
          let want = max(0.62, (l.line - previous.top) / l.size - 0.35)
          let off = max(0, abs(lift - want) - 0.12)
          var v = 3.2 * off * off + 2.2 * q * q
          if lift > 0.18 && v < cost {
            cost = v
            up = "^"
          }
          if l.out.last == "log" {
            let low = max(0, abs(lift + 0.27) - 0.1)
            v = 4 * low * low + 2.2 * q * q
            if lift < -0.05 && v < cost { up = "_" }
          }
        }
        if up.isEmpty {
          while levels.count > at + 1 { close() }
        } else {
          levels.append(Level(line: s.line, size: s.size, kind: up))
        }
      }
      let n = levels.count - 1
      if !tiny.contains(s.name) {
        // The line drifts along a tilted page.
        levels[n].line = levels[n].line * 0.35 + s.line * 0.65
        levels[n].size = levels[n].size * 0.7 + s.size * 0.3
      }
      levels[n].out.append(piece(s, indexes[ObjectIdentifier(s)]))
      previous = s
    }
    while levels.count > 1 { close() }
    return levels[0].out
  }

  /// Whether a power can sit on what was last written.
  private static func raisable(_ out: [String]) -> Bool {
    guard let c = out.last, let end = c.last else { return false }
    return !signs.contains(String(end)) && c != "(" && c != "," && c != "." && !c.hasPrefix("^")
  }

  private static func piece(_ s: Symbol, _ index: [Symbol]?) -> String {
    switch s.name {
    case bar:
      let a = tidy(row(s.first), main: false), b = tidy(row(s.second), main: false)
      if !a.isEmpty && !b.isEmpty { return "\\f{\(a)}{\(b)}" }
      return !a.isEmpty ? a : (!b.isEmpty ? b : "−")
    case root:
      return "\\r{" + (index.map { tidy(row($0), main: false) } ?? "") + "}{" + tidy(row(s.first), main: false) + "}"
    default: return s.name
    }
  }

  static let bar = "frac"
  static let root = "√"
  private static let least: Float = 0.3

  /// Less sure than this on average, and not a function: there's no function in the picture.
  private static let sure = 0.7

  /// The size the network was trained at, and how tall a digit reads best.
  private static let wide = 640.0
  private static let high = 160.0
  private static let best = 56.0

  /// How large a whole photo is looked at to find the writing in it.
  private static let findSide = 800.0

  private static let words: Set<String> = ["sin", "cos", "tan", "cot", "sec", "csc", "ln", "log", "arc", "exp"]
  private static let trig: Set<String> = ["sin", "cos", "tan"]
  private static let signs: Set<String> = ["+", "−", "=", "×", "·", "÷", "/", "<", ">", "≤", "≥"]
  private static let beside: Set<String> = ["+", "=", "−", "·", "×", "÷"]
  private static let brackets: Set<String> = ["(", ")", "|"]
  private static let neverFirst: Set<String> = ["+", "=", "×", "÷", "/", "<", ">", "≤", "≥", ",", ")", "·", "%", "°", "!"]
  private static let tiny: Set<String> = ["·", ".", ",", "°"]

  /// Pieces to the card's own text.
  static func tidy(_ pieces: [String], main: Bool) -> String {
    var out = pieces
    if main, out.count > 2, ["x", "y", "4", "9", "g"].contains(out[0]), out[1] == "=" { out[0] = "y" }
    // Only x goes into these functions: a y further on is a quickly written x.
    let led = main && out.count > 1 && out[0] == "y" && out[1] == "="
    for i in out.indices where out[i] == "y" && !(led && i == 0) { out[i] = "x" }
    // The card knows f(x).
    if main, out.count > 4, ["g", "h"].contains(out[0]), Array(out[1..<5]) == ["(", "x", ")", "="] { out[0] = "f" }
    // Upright lines in pairs are an absolute value.
    var bars = out.indices.filter { out[$0] == "|" }
    if bars.count % 2 == 1 { out[bars.removeLast()] = "1" }
    for i in stride(from: bars.count - 2, through: 0, by: -2) {
      let a = bars[i], b = bars[i + 1]
      let inner = out[(a + 1)..<b].joined()
      if !inner.isEmpty { out.replaceSubrange(a...b, with: ["\\a{\(inner)}"]) }
    }
    var i = 0
    while i < out.count {
      let c = out[i]
      let next = i + 1 < out.count ? out[i + 1] : nil
      if c == "arc", let n = next, trig.contains(n) {
        out[i] = "a" + n
        out.remove(at: i + 1)
      } else if trig.contains(c), next == "^{−1}" {
        out[i] = "a" + c
        out.remove(at: i + 1)
      } else if c == "log", let n = next, n.hasPrefix("_{") {
        out[i] = "\\l" + n.dropFirst()
        out.remove(at: i + 1)
      } else if c.hasPrefix("_{") {
        out[i] = String(c.dropFirst(2).dropLast())
      } else if c == ".", !(next.map { $0.count == 1 && $0.first!.isNumber } ?? false) {
        out[i] = "·"
      }
      i += 1
    }
    if out.last == "·" { out.removeLast() }
    return out.joined()
  }

  // MARK: The picture

  /// How much each of [n] old pixels gives each of [m] new ones: their average going down, straight lines between them going up.
  private static func shares(_ n: Int, _ m: Int) -> [(from: Int, part: [Float])] {
    let s = Double(n) / Double(m)
    return (0..<m).map { i in
      if s >= 1 {
        let a = Double(i) * s, b = Double(i + 1) * s
        let from = Int(a), to = min(n, Int(b.rounded(.up)))
        return (from, (0..<max(1, to - from)).map { k in Float((min(b, Double(from + k) + 1) - max(a, Double(from + k))) / s) })
      }
      let c = min(max((Double(i) + 0.5) * s - 0.5, 0), Double(n) - 1)
      let k = Int(c)
      let f = Float(c - Double(k))
      return k + 1 < n ? (k, [1 - f, f]) : (k, [1])
    }
  }

  static func resized(_ g: Grey, _ width: Int, _ height: Int) -> Grey {
    let across = shares(g.width, width), down = shares(g.height, height)
    var lines = [Float](repeating: 0, count: width * g.height)
    var out = [Float](repeating: 0, count: width * height)
    g.values.withUnsafeBufferPointer { v in
      lines.withUnsafeMutableBufferPointer { l in
        for (x, share) in across.enumerated() {
          for (k, p) in share.part.enumerated() {
            for y in 0..<g.height { l[y * width + x] += v[y * g.width + share.from + k] * p }
          }
        }
        out.withUnsafeMutableBufferPointer { o in
          for (y, share) in down.enumerated() {
            for (k, p) in share.part.enumerated() {
              let from = (share.from + k) * width
              for x in 0..<width { o[y * width + x] += l[from + x] * p }
            }
          }
        }
      }
    }
    return Grey(out, width, height)
  }

  /// Paper to 0, the darkest writing to 1, shadows gone; light writing on a dark board turned round.
  static func even(_ g: Grey) -> Grey {
    let w = g.width, h = g.height
    let sorted = g.values.sorted()
    let middle = (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
    let v = middle < 100 ? g.values.map { 255 - $0 } : g.values
    let gw = (w + cell - 1) / cell, gh = (h + cell - 1) / cell
    var paper = [Float](repeating: 0, count: gw * gh)
    for cy in 0..<gh {
      for cx in 0..<gw {
        var part: [Float] = []
        let x0 = cx * cell, x1 = min(w, x0 + cell)
        for y in (cy * cell)..<min(h, (cy + 1) * cell) { part.append(contentsOf: v[(y * w + x0)..<(y * w + x1)]) }
        part.sort()
        paper[cy * gw + cx] = part[Int(Double(part.count) * 0.8)]
      }
    }
    // A cell that's nearly all writing takes its neighbours' paper.
    for largest in [true, false] {
      let from = paper
      for i in paper.indices {
        var out: Float = 0
        for dy in -1...1 {
          for dx in -1...1 {
            let p = from[min(max(i / gw + dy, 0), gh - 1) * gw + min(max(i % gw + dx, 0), gw - 1)]
            out = largest ? max(out, p) : out + p / 9
          }
        }
        paper[i] = out
      }
    }
    var ink = [Float](repeating: 0, count: w * h)
    for y in 0..<h {
      let fy = min(max((Float(y) + 0.5) / Float(cell) - 0.5, 0), Float(gh) - 1)
      let y0 = Int(fy)
      let y1 = min(y0 + 1, gh - 1)
      let ty = fy - Float(y0)
      for x in 0..<w {
        let fx = min(max((Float(x) + 0.5) / Float(cell) - 0.5, 0), Float(gw) - 1)
        let x0 = Int(fx)
        let x1 = min(x0 + 1, gw - 1)
        let tx = fx - Float(x0)
        let above = paper[y0 * gw + x0] * (1 - tx) + paper[y0 * gw + x1] * tx
        let below = paper[y1 * gw + x0] * (1 - tx) + paper[y1 * gw + x1] * tx
        let p = above * (1 - ty) + below * ty
        ink[y * w + x] = min(max(1 - v[y * w + x] / max(p, 1), 0), 1)
      }
    }
    let top = max(ink.sorted()[Int(Double(ink.count) * 0.985)], 0.12)
    for i in ink.indices { ink[i] = min(1, ink[i] / top) }
    return Grey(ink, w, h)
  }

  private static let cell = 16
}
