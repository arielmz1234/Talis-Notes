import Foundation

// A port of the Android app's `model/FunctionShape.kt`: same ids, numbers and stored form; keep the
// two in step.

/// A function's curve (Android's `FunctionShape`, stored as "function"): one of the subject's own
/// ([FunctionKind], just the curve), or one she typed ([custom], with its axes and the function
/// written above). Its frame has x = y = 0 at the origin: one unit is [kx] wide and [ky] tall,
/// [place] puts it on the page, and [v] holds how far along x it's drawn (and, for tan, how tall).
/// Pulling its stretch dot shows more of x and whatever y that needs, at the same scale; the curve is
/// worked out again, never stretched as a picture. With [scale], the axes carry numbers ([AxisScale])
/// as far apart as they need to be readable: pulled longer or made bigger, more of them come in.
public struct FunctionShape: Hashable, Sendable {
  public static let custom = "custom"

  public var fn: String
  public var place: Affine
  public var kx: Float
  public var ky: Float
  public var v: [Float]
  public var text = ""
  public var scale = false

  public init(fn: String, place: Affine, kx: Float, ky: Float, v: [Float], text: String = "", scale: Bool = false) {
    self.fn = fn
    self.place = place
    self.kx = kx
    self.ky = ky
    self.v = v
    self.text = text
    self.scale = scale
  }

  public var isCustom: Bool { fn == Self.custom }

  private var kind: FunctionKind? { FunctionKind(rawValue: fn) }

  private func v(_ i: Int, _ d: Float) -> Float { v.indices.contains(i) ? v[i] : d }

  /// How far it's drawn along x, in its own units (both ways, or one way for a root or a logarithm).
  private var reach: Float { v(0, 1) }

  private var size: Float { max(place.scaleFactor, 1e-3) }

  /// What's drawn, in units: along x and along y.
  fileprivate struct Window: Sendable {
    var x0: Double, x1: Double, y0: Double, y1: Double
  }

  fileprivate struct Drawn: Sendable {
    var window: Window
    var curve: [[Pt]]
  }

  /// The curves worked out lately: one is asked for again and again while it's drawn, picked up and snapped to.
  private final class Memory: @unchecked Sendable {
    private let lock = NSLock()
    private var known: [FunctionShape: Drawn] = [:]

    func drawn(_ s: FunctionShape) -> Drawn {
      lock.lock()
      let hit = known[s]
      lock.unlock()
      if let hit { return hit }
      let made = s.traced()
      lock.lock()
      if known.count >= 64 { known.removeAll() }
      known[s] = made
      lock.unlock()
      return made
    }
  }

  private static let memory = Memory()

  private var drawn: Drawn { Self.memory.drawn(self) }

  private func traced() -> Drawn {
    let w: Window
    let f: (Double) -> Double
    if let kind {
      w = kind.window(Double(reach), unit: abs(ky), tall: v(1, 0))
      f = kind.value
    } else if case let .success(typed) = MathReader.read(text) {
      w = Self.window(typed, Double(reach), Double(kx) / Double(abs(ky)))
      f = typed.at
    } else {
      return Drawn(window: Window(x0: -1, x1: 1, y0: -1, y1: 1), curve: [])
    }
    let runs = FunctionCurve.trace(f, x0: w.x0, x1: w.x1, y0: w.y0, y1: w.y1, kx: Double(kx), ky: Double(ky), fine: 0.12 / Double(size))
    return Drawn(window: w, curve: runs.map { $0.map(place.apply) })
  }

  /// The curve itself, on the page, in one piece or (tan, 1/x) several.
  public func curve() -> [[Pt]] { drawn.curve }

  /// How far the axes go on past what's drawn; with numbers, far enough that the last one is clear of the arrowhead.
  private func beyond(_ penSize: Float) -> Float { scale ? max(26, penSize * 9) : max(14, penSize * 5) }

  /// The axes as lines from tail to tip, on the page.
  private func axes(_ penSize: Float) -> [(Pt, Pt)] {
    if !isCustom { return [] }
    let w = drawn.window
    let over = beyond(penSize) / size
    func at(_ x: Double, _ y: Double, _ dx: Float = 0, _ dy: Float = 0) -> Pt {
      place.apply(Pt(Float(x * Double(kx)) + dx, -Float(y * Double(ky)) + dy))
    }
    return [(at(w.x0, 0), at(w.x1, 0, over)), (at(0, w.y0), at(0, w.y1, 0, -over))]
  }

  /// Just the axes and their heads (the typing card's preview).
  public func axesOnly() -> [[Pt]] { axes(1).flatMap { [[$0.0, $0.1]] + Arrow.head($0.0, $0.1, 1) } }

  /// The numbers along the axes, each with its mark across the axis; none without [scale].
  public func marks(_ penSize: Float) -> [[Pt]] {
    if !isCustom || !scale { return [] }
    let w = drawn.window
    let letter = max(Self.mark, penSize * 5.5) / size
    let half = max(4, penSize * 1.6) / size
    let flip: Float = place.mirrors ? -1 : 1
    var out: [[Pt]] = []

    func write(_ t: MathText, _ left: Float, _ base: Float) {
      let middle = left + t.width * letter / 2
      for l in t.lines {
        out.append(l.map { p -> Pt in
          let along = left + p.x * letter - middle
          return place.apply(Pt(middle + along * flip, base + p.y * letter))
        })
      }
    }

    for m in AxisScale.marks(w.x0, w.x1, unit: Double(kx), turns: AxisScale.turns(text), room: { $0.width * letter + letter * 0.85 }) {
      let x = Float(m.at * Double(kx))
      out.append([place.apply(Pt(x, -half)), place.apply(Pt(x, half))])
      write(m.text, x - m.text.width * letter / 2, half + letter * 1.35)
    }
    for m in AxisScale.marks(w.y0, w.y1, unit: Double(abs(ky)), turns: false, room: { _ in letter * 2.1 }) {
      let y = -Float(m.at * Double(ky))
      out.append([place.apply(Pt(-half, y)), place.apply(Pt(half, y))])
      write(m.text, -half - letter * 0.5 - m.text.width * letter, y + letter * 0.5)
    }
    return out
  }

  /// The axes, their numbers and the function written above them: always solid, whatever the curve's line style.
  public func around(_ penSize: Float) -> [[Pt]] {
    if !isCustom { return [] }
    var out: [[Pt]] = []
    for (tail, tip) in axes(penSize) {
      out.append([tail, tip])
      out += Arrow.head(tail, tip, penSize)
    }
    out += marks(penSize)
    // Written as big as her pen needs to stay readable, turned and placed with the axes.
    let letter = max(Self.title, penSize * 8) / size
    let title = MathText.of(text)
    let w = drawn.window
    let over = (beyond(penSize) + max(16, penSize * 4)) / size
    let middle = Float((w.x0 + w.x1) / 2 * Double(kx))
    let x = middle - title.width * letter / 2
    let y = -Float(w.y1 * Double(ky)) - over - title.below * letter
    // Mirrored, the writing keeps the right way round.
    let flip: Float = place.mirrors ? -1 : 1
    for l in title.lines {
      out.append(l.map { p -> Pt in
        let along = x + p.x * letter - middle
        return place.apply(Pt(middle + along * flip, y + p.y * letter))
      })
    }
    return out
  }

  // A function this version doesn't know draws nothing, but still has a place.
  public func paths(_ penSize: Float) -> [[Pt]] { curve() + around(penSize) }

  public func transformed(_ m: Affine) -> FunctionShape {
    var out = self
    out.place = place.then(m)
    return out
  }

  // MARK: Dots

  private func dot(_ x: Double, _ y: Double) -> Pt { place.apply(Pt(Float(x * Double(kx)), -Float(y * Double(ky)))) }

  /// The stretch dot first (more of x); sin, cos and tan then have their height and their wavelength.
  public func handles() -> [Pt] {
    guard let k = kind else {
      let w = drawn.window
      // On the x axis, at the end that has the curve.
      return isCustom ? [dot(stretchesLeft ? w.x0 : w.x1, 0)] : []
    }
    let end = k.end(Double(reach))
    let stretch = dot(end, k.endHeight(end))
    guard let wave = k.wave else { return [stretch] }
    return [stretch, dot(wave.peak, wave.peakHeight), dot(wave.mark, wave.markHeight)]
  }

  /// A typed function that only exists left of 0 (√−x) grows that way.
  private var stretchesLeft: Bool {
    let w = drawn.window
    return -w.x0 > w.x1
  }

  public func withHandle(_ index: Int, _ p: Pt) -> FunctionShape {
    guard let local = place.inverse()?.apply(p) else { return self }
    let k = kind
    var out = self
    if index == 0 {
      let left = k?.growsLeft ?? stretchesLeft
      let along = (left ? -local.x : local.x) / kx
      out.v = [min(max(along, k?.least ?? Self.customLeast), k?.most ?? Self.customMost)] + v.dropFirst()
      return out
    }
    guard let k, let wave = k.wave else { return self }
    if index == 1 {
      // Taller or flatter; pulled past the axis, it turns over.
      let tall = -local.y / Float(wave.peakHeight)
      out.ky = abs(tall) < Self.leastHeight ? (tall < 0 ? -Self.leastHeight : Self.leastHeight) : tall
      return out
    }
    // A longer or shorter wave in the same length: at least one whole drawing of it stays.
    let length = reach * kx
    let widest = length / k.least
    let wide = min(max(local.x / Float(wave.mark), min(Self.leastWave, widest)), widest)
    out.kx = wide
    out.v = [length / wide] + v.dropFirst()
    return out
  }

  /// What snaps: the curve's ends, its axes and where they cross (never the writing).
  var snapParts: [ShapeGeometry] {
    curve().map { .poly(points: $0, closed: false) } + axes(1).map { .line(a: $0.0, b: $0.1, arrowStart: false, arrowEnd: false, ticks: false) }
  }

  /// This one with [text] (and [scale]) instead, typed again: its origin stays where it was, turned and sized as it
  /// was, and it reaches as far along x as before unless the new function starts out differently.
  public func retyped(_ text: String, scale: Bool? = nil) -> FunctionShape? {
    guard var made = Self.typed(text, center: .zero, width: 100, scale: scale ?? self.scale) else { return nil }
    var before: Double?
    if case let .success(f) = MathReader.read(self.text) { before = Self.start(f) }
    let same = before.map { abs($0 - Double(made.reach)) < 1e-3 } ?? false
    let to = same ? reach : made.reach
    let unit = kx * reach / to
    made.ky = unit * made.ky / made.kx
    made.kx = unit
    made.place = place
    made.v = [to]
    return made
  }

  /// How tall the written function's digits are, at least.
  private static let title: Float = 22
  /// How tall the axes' numbers are, at least.
  private static let mark: Float = 13
  private static let leastHeight: Float = 6
  private static let leastWave: Float = 3
  private static let customLeast: Float = 1
  private static let customMost: Float = 200

  /// What stops [text] from being drawn, or nil when it can be.
  public static func problem(_ text: String) -> MathProblem? {
    switch MathReader.read(text) {
    case let .failure(p): p
    case let .success(f): start(f) == nil ? .nowhere : nil
    }
  }

  /// How far along x a typed function starts out: −5..5 (a whole wave or so for sin and the like), further if it only starts there.
  private static func start(_ f: MathFunction) -> Double? {
    let first: Double = f.isTrig ? 2 * .pi : 5
    return [first, 20, 100].first { x in samples(f, -x, x).filter(\.isFinite).count >= 3 }
  }

  private static func samples(_ f: MathFunction, _ from: Double, _ to: Double) -> [Double] {
    (0...240).map { f.at(from + (to - from) * Double($0) / 240) }
  }

  /// [text] drawn about [width] wide with its box centred on [center]; nil if it can't be drawn.
  public static func typed(_ text: String, center: Pt, width: Float, scale: Bool = false) -> FunctionShape? {
    guard case let .success(f) = MathReader.read(text), let x = start(f) else { return nil }
    let kx = width / (2 * Float(x))
    var shape = FunctionShape(fn: custom, place: .identity, kx: kx, ky: kx * Float(rise(f, x, scale)), v: [Float(x)], text: text, scale: scale)
    guard let box = Rect.around(shape.paths(2.4).joined()) else { return nil }
    shape.place = .translate(center.x - box.center.x, center.y - box.center.y)
    return shape
  }

  /// How much taller a unit of y is than one of x: the same, unless the curve would then hardly rise or be almost all off the top.
  /// With a [scale] to read it by, the whole curve shows however high it goes (x⁵ up to 3125), as long as it doesn't run off to infinity on the way.
  private static func rise(_ f: MathFunction, _ x: Double, _ scale: Bool) -> Double {
    let v = samples(f, -x, x).filter(\.isFinite)
    guard let least = v.min(), let most = v.max() else { return 1 }
    let span = max(most, 0) - min(least, 0)
    if span <= 2 * x { return span > 1e-9 ? max(1, 0.8 * x / span) : 1 }
    let top = max(abs(least), abs(most))
    if scale, top <= highest {
      // Looked at closer, a curve that runs off somewhere gets much higher there; one that doesn't stays.
      let closer = (0...4000).map { abs(f.at(-x + x * Double($0) / 2000)) }.filter(\.isFinite).max() ?? top
      if closer < top * 1.5 { return min(1, x / top) }
    }
    if Double(v.filter { abs($0) <= x }.count) >= Double(v.count) * 0.15 { return 1 }
    return x / v.map { abs($0) }.sorted()[Int(Double(v.count) * 0.9)]
  }

  /// Past this (e to a big power) the whole curve would be a flat line and a wall.
  private static let highest = 1e9

  /// The top of [g]'s one hump between [from] and [to].
  private static func peak(_ from: Double, _ to: Double, _ g: (Double) -> Double) -> Double {
    var a = from, b = to
    for _ in 0..<30 {
      let m = a + (b - a) / 3, n = b - (b - a) / 3
      if g(m) < g(n) { a = m } else { b = n }
    }
    let top = g((a + b) / 2)
    return top.isFinite ? top : g(from)
  }

  /// What's shown of [f] drawn [reach] along x, with a unit of x [flat] times a unit of y: never taller than it's wide, and always with both axes.
  private static func window(_ f: MathFunction, _ reach: Double, _ flat: Double) -> Window {
    let v = samples(f, -reach, reach)
    let left = v[0..<120].contains { $0.isFinite }, right = v[121...240].contains { $0.isFinite }
    let most = reach * flat
    let seen = v.filter(\.isFinite)
    let step = 2 * reach / 240
    var lowest = min(seen.min() ?? 0, 0), highest = max(seen.max() ?? 0, 0)
    // A peak usually falls between two samples: found exactly, or its tip would be cut off.
    for i in 1..<240 {
      let a = v[i - 1], b = v[i], c = v[i + 1]
      if !(a.isFinite && b.isFinite && c.isFinite) { continue }
      let x = -reach + step * Double(i)
      if b >= a, b >= c, b < most { highest = max(highest, peak(x - step, x + step) { f.at($0) }) }
      if b <= a, b <= c, b > -most { lowest = min(lowest, -peak(x - step, x + step) { -f.at($0) }) }
    }
    var y0 = max(lowest, -most), y1 = min(highest, most)
    // Enough of the y axis to see it's one.
    if y1 - y0 < most * 0.3 { y1 = y0 + most * 0.3 }
    if y0 > -most * 0.1 { y0 = -most * 0.1 }
    return Window(x0: left ? -reach : -0.12 * reach, x1: right ? reach : 0.12 * reach, y0: y0, y1: y1)
  }

  // MARK: JSON (kotlinx's form: defaults left out)

  init?(json o: [String: Any]) {
    guard let fn = o["fn"] as? String else { return nil }
    func f(_ v: Any?, _ d: Float) -> Float { (v as? NSNumber)?.floatValue ?? d }
    self.init(
      fn: fn, place: Affine(stored: o["place"]), kx: f(o["kx"], 1), ky: f(o["ky"], 1),
      v: ((o["v"] as? [Any]) ?? []).map { f($0, 0) }, text: (o["text"] as? String) ?? "", scale: (o["scale"] as? Bool) ?? false)
  }

  var json: [String: Any] {
    func num(_ x: Float) -> Double { Double("\(x)") ?? Double(x) }
    var o: [String: Any] = ["type": "function", "fn": fn, "place": place.stored, "kx": num(kx), "ky": num(ky), "v": v.map(num)]
    if !text.isEmpty { o["text"] = text }
    if scale { o["scale"] = true }
    return o
  }
}

/// The numbers along a function's axes: round ones (1, 2 or 5 and zeros), or parts of π for sin and the like.
enum AxisScale {
  struct Mark {
    var at: Double
    var text: MathText
  }

  /// Whether [text]'s x is best counted in parts of π: it has a sin or the like, and not of degrees.
  static func turns(_ text: String) -> Bool {
    guard !text.contains("°"), case let .success(f) = MathReader.read(text) else { return false }
    return f.isTrig
  }

  /// The marks between [from] and [to] (never at 0, where the axes cross), with a unit [unit] long on
  /// the page: the closest round step at which each has the [room] its number needs.
  static func marks(_ from: Double, _ to: Double, unit: Double, turns: Bool, room: (MathText) -> Float) -> [Mark] {
    func tried(_ step: Double, _ name: (Int) -> String) -> [Mark]? {
      if step * unit < leastRoom || (to - from) / step > 400 { return nil }
      let first = Int((from / step - 1e-6).rounded(.up)), last = Int((to / step + 1e-6).rounded(.down))
      if first > last { return [] }
      let marks = (first...last).filter { $0 != 0 }.map { Mark(at: Double($0) * step, text: MathText.of(name($0))) }
      return marks.allSatisfy { Double(room($0.text)) <= step * unit } ? marks : nil
    }
    if turns {
      for parts in [4, 2] { if let m = tried(.pi / Double(parts), { turn($0, parts) }) { return m } }
      for k in [1, 2, 5, 10, 20, 50] { if let m = tried(.pi * Double(k), { turn($0 * k, 1) }) { return m } }
      return []
    }
    // 1, 2, 5, 10, 20… (and tenths and so on under them), from about where they'd fit.
    let start = Int(log10(leastRoom / unit).rounded(.down))
    for p in start...(start + 8) {
      for k in [1, 2, 5] { if let m = tried(Double(k) * pow(10, Double(p)), { round($0 * k, p) }) { return m } }
    }
    return []
  }

  private static let leastRoom = 8.0

  /// [n] × 10^[p], written out; a very large or small one as a power of ten.
  static func round(_ n: Int, _ p: Int) -> String {
    let sign = n < 0 ? "−" : ""
    var digits = abs(n), power = p
    while digits != 0, digits % 10 == 0 {
      digits /= 10
      power += 1
    }
    let s = "\(digits)", long = s.count + power
    if power >= 0, long <= 7 { return sign + s + String(repeating: "0", count: power) }
    if power < 0, power >= -4 {
      let padded = String(repeating: "0", count: max(0, 1 - power - s.count)) + s
      return sign + String(padded.dropLast(-power)) + "." + String(padded.suffix(-power))
    }
    // 1.5×10⁸: one digit before the point.
    let ten = "10^{" + (long < 1 ? "−" : "") + "\(abs(long - 1))}"
    if digits == 1 { return sign + ten }
    let rest = s.count > 1 ? "." + String(s.dropFirst()) : ""
    return sign + String(s.prefix(1)) + rest + "×" + ten
  }

  /// [n]/[parts] of π: π/2, −3π/4, 2π.
  static func turn(_ n: Int, _ parts: Int) -> String {
    var top = abs(n), under = parts
    while under > 1, top % 2 == 0 {
      top /= 2
      under /= 2
    }
    return (n < 0 ? "−" : "") + (top == 1 ? "" : "\(top)") + "π" + (under > 1 ? "/\(under)" : "")
  }
}

/// Where a wave's dots sit, in units: its height at [peak], its length at [mark].
struct Wave {
  let peak: Double, peakHeight: Double, mark: Double, markHeight: Double
}

/// The functions in the Functions subject. Each starts [start] along x and can be pulled from
/// [least] to [most]: the steep ones stop where they'd run off any page.
public enum FunctionKind: String, CaseIterable, Sendable {
  case square = "fn-x2"
  case cube = "fn-x3"
  case fourth = "fn-x4"
  case root = "fn-sqrt"
  case sin = "fn-sin"
  case cos = "fn-cos"
  case tan = "fn-tan"
  case log = "fn-log"
  case ln = "fn-ln"
  case exp = "fn-exp"
  case expDown = "fn-exp-down"
  case inverse = "fn-inverse"

  public var id: String { rawValue }

  /// As it's written on its tile ([MathText]).
  public var sign: String {
    switch self {
    case .square: "x^{2}"
    case .cube: "x^{3}"
    case .fourth: "x^{4}"
    case .root: "\\r{}{x}"
    case .sin: "sin"
    case .cos: "cos"
    case .tan: "tan"
    case .log: "log"
    case .ln: "ln"
    case .exp: "e^{x}"
    case .expDown: "e^{−x}"
    case .inverse: "\\f{1}{x}"
    }
  }

  /// As it's read out.
  public var label: String {
    switch self {
    case .square: "x²"
    case .cube: "x³"
    case .fourth: "x⁴"
    case .root: "√x"
    case .exp: "eˣ"
    case .expDown: "e⁻ˣ"
    case .inverse: "1/x"
    default: sign
    }
  }

  private static let turn = Float(2 * Double.pi)

  private var range: (start: Float, least: Float, most: Float) {
    let turn = Self.turn
    switch self {
    case .square: return (2, 0.5, 5)
    case .cube: return (1.6, 0.5, 3)
    case .fourth: return (1.4, 0.5, 2.4)
    case .root: return (4, 0.5, 200)
    case .sin, .cos: return (turn, turn, 60 * turn)
    case .tan: return (0.75 * turn, 0.75 * turn, 60 * turn)
    case .log: return (10, 1.5, 1000)
    case .ln: return (6, 1.5, 400)
    case .exp, .expDown: return (2, 0.5, 20)
    case .inverse: return (4, 1, 60)
    }
  }

  var start: Float { range.start }
  var least: Float { range.least }
  var most: Float { range.most }

  func value(_ x: Double) -> Double {
    switch self {
    case .square: return x * x
    case .cube: return x * x * x
    case .fourth: return x * x * x * x
    case .root: return x.squareRoot()
    case .sin: return Foundation.sin(x)
    case .cos: return Foundation.cos(x)
    case .tan: return Foundation.tan(x)
    case .log: return x > 0 ? Foundation.log10(x) : .nan
    case .ln: return x > 0 ? Foundation.log(x) : .nan
    case .exp: return Foundation.exp(x)
    case .expDown: return Foundation.exp(-x)
    case .inverse: return x == 0 ? .nan : 1 / x
    }
  }

  /// Grows to the left (eˣ: its right end is the steep one).
  var growsLeft: Bool { self == .exp }

  var wave: Wave? {
    switch self {
    case .sin: Wave(peak: .pi / 2, peakHeight: 1, mark: 1.5 * .pi, markHeight: -1)
    case .cos: Wave(peak: 0, peakHeight: 1, mark: .pi, markHeight: -1)
    case .tan: Wave(peak: .pi / 4, peakHeight: 1, mark: .pi, markHeight: 0)
    default: nil
    }
  }

  /// What's drawn when it reaches [reach] along x. [unit] is how tall a unit of y is and [tall] how tall tan is drawn.
  fileprivate func window(_ reach: Double, unit: Float, tall: Float) -> FunctionShape.Window {
    typealias W = FunctionShape.Window
    switch self {
    case .square, .fourth: return W(x0: -reach, x1: reach, y0: 0, y1: value(reach))
    case .cube: return W(x0: -reach, x1: reach, y0: value(-reach), y1: value(reach))
    case .root: return W(x0: 0, x1: reach, y0: 0, y1: value(reach))
    case .sin, .cos: return W(x0: -reach, x1: reach, y0: -1, y1: 1)
    case .tan:
      let h = Double(max(tall, unit * 1.2) / unit)
      return W(x0: -reach, x1: reach, y0: -h, y1: h)
    case .log: return W(x0: 0, x1: reach, y0: -1.2, y1: value(reach))
    case .ln: return W(x0: 0, x1: reach, y0: -2.5, y1: value(reach))
    case .exp:
      let r = min(reach, Self.steepest)
      return W(x0: -reach, x1: r, y0: 0, y1: value(r))
    case .expDown:
      let r = min(reach, Self.steepest)
      return W(x0: -r, x1: reach, y0: 0, y1: value(-r))
    case .inverse: return W(x0: -reach, x1: reach, y0: -4, y1: 4)
    }
  }

  /// Where its stretch dot is along x: the curve's end.
  func end(_ reach: Double) -> Double { growsLeft ? -reach : reach }

  /// How high its stretch dot sits: on the curve's end (tan runs off there: on the axis).
  func endHeight(_ x: Double) -> Double { self == .tan ? 0 : value(x) }

  /// Drawn in the box dragged from [p0] to [p1].
  public func create(_ p0: Pt, _ p1: Pt) -> FunctionShape {
    let l = min(p0.x, p1.x), t = min(p0.y, p1.y)
    let w = max(abs(p1.x - p0.x), Self.leastSize), h = max(abs(p1.y - p0.y), Self.leastSize)
    let box = window(Double(start), unit: 1, tall: Self.tanTall)
    let kx = w / Float(box.x1 - box.x0), ky = h / Float(box.y1 - box.y0)
    let place = Affine.translate(l - Float(box.x0 * Double(kx)), t + Float(box.y1 * Double(ky)))
    return FunctionShape(fn: id, place: place, kx: kx, ky: ky, v: self == .tan ? [start, h / 2] : [start])
  }

  /// Its tile: the function's name, written out.
  public var icon: ShapeGeometry { Self.written(sign) }

  private static let leastSize: Float = 24
  /// tan starts out four times as tall as it is an eighth of a turn along.
  private static let tanTall: Float = 4
  /// eˣ is drawn up to x = 3 (about 20) on its steep side.
  private static let steepest = 3.0

  /// [text] as a drawing, for a tile.
  public static func written(_ text: String) -> ShapeGeometry {
    .group(MathText.of(text).lines.map { l in .poly(points: l.map { $0 * 40 }, closed: false) })
  }
}

/// Draws a function as lines: smooth where it bends, stopped where it leaves the window, broken where it jumps.
enum FunctionCurve {
  /// [f] from [x0] to [x1], kept between [y0] and [y1], as runs of points (y down) with a unit of x
  /// [kx] wide and one of y [ky] tall. No point of the curve is further than [fine] from the lines.
  static func trace(_ f: (Double) -> Double, x0: Double, x1: Double, y0: Double, y1: Double, kx: Double, ky: Double, fine: Double) -> [[Pt]] {
    var runs: [[Pt]] = []
    var run: [Pt] = []
    let tall = abs(y1 - y0)
    // A hair of room, so a curve that just touches the edge isn't cut by rounding.
    let low = y0 - tall * 1e-6, high = y1 + tall * 1e-6

    func shown(_ y: Double) -> Bool { y >= low && y <= high }
    func end() {
      if run.count > 1 { runs.append(run) }
      run = []
    }
    func add(_ x: Double, _ y: Double) {
      let p = Pt(Float(x * kx), -Float(y * ky))
      if let last = run.last, last.dist(p) <= 1e-4 { return }
      run.append(p)
    }

    /// Between a shown place [a] and one that isn't, where the curve leaves: on the window's edge, or at its last value.
    func leaving(_ a: Double, _ b: Double) -> (Double, Double) {
      var inside = a, outside = b
      for _ in 0..<44 {
        let m = (inside + outside) / 2
        if shown(f(m)) { inside = m } else { outside = m }
      }
      let out = f(outside), y = f(inside)
      if out > high, high - y < tall * 0.05 { return (inside, y1) }
      if out < low, y - low < tall * 0.05 { return (inside, y0) }
      return (inside, y)
    }

    func between(_ a: Double, _ ya: Double, _ b: Double, _ yb: Double, _ depth: Int) {
      let m = (a + b) / 2
      let ym = f(m)
      let sa = shown(ya), sb = shown(yb)
      if sa && sb {
        if shown(ym) {
          // How far the middle is from the straight line between the two.
          let dx = (b - a) * kx, dy = (yb - ya) * ky
          let cross: Double = (ym - ya) * ky * dx - (m - a) * kx * dy
          if abs(cross) / max((dx * dx + dy * dy).squareRoot(), 1e-9) <= fine {
            add(b, yb)
            return
          }
        }
        if depth == 0 {
          // Still apart this close together: it jumps there.
          if abs(yb - ya) > tall * 0.02 || !shown(ym) { end() }
          add(b, yb)
          return
        }
        between(a, ya, m, ym, depth - 1)
        between(m, ym, b, yb, depth - 1)
        return
      }
      if sa || sb {
        if depth > 4 {
          between(a, ya, m, ym, depth - 1)
          between(m, ym, b, yb, depth - 1)
          return
        }
        if sa {
          let (x, y) = leaving(a, b)
          add(x, y)
          end()
        } else {
          end()
          let (x, y) = leaving(b, a)
          add(x, y)
          add(b, yb)
        }
        return
      }
      // Neither end shows: it may still cross the window in between.
      let crosses = (ya > high) != (yb > high) && ya.isFinite && yb.isFinite
      if depth > 0, shown(ym) || crosses {
        between(a, ya, m, ym, depth - 1)
        between(m, ym, b, yb, depth - 1)
      }
    }

    let steps = Int(min(max((x1 - x0) * kx / 4, 96), 900))
    var x = x0
    var y = f(x)
    if shown(y) { add(x, y) }
    for i in 1...steps {
      let nx = x0 + (x1 - x0) * Double(i) / Double(steps)
      let ny = f(nx)
      between(x, y, nx, ny, 12)
      x = nx
      y = ny
    }
    end()
    return runs
  }
}
