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
///
/// Most reach as far left as right. A wave (sin, or a typed one with it) is drawn from [from] on and
/// only gets longer at its right end; an exponential has a dot at each end, for that end alone. Ones
/// drawn before that have no [from]: they look as they did until a dot is pulled.
public struct FunctionShape: Hashable, Sendable {
  public static let custom = "custom"

  public var fn: String
  public var place: Affine
  public var kx: Float
  public var ky: Float
  public var v: [Float]
  public var text = ""
  public var scale = false
  public var from: Float?

  public init(fn: String, place: Affine, kx: Float, ky: Float, v: [Float], text: String = "", scale: Bool = false, from: Float? = nil) {
    self.fn = fn
    self.place = place
    self.kx = kx
    self.ky = ky
    self.v = v
    self.text = text
    self.scale = scale
    self.from = from
  }

  public var isCustom: Bool { fn == Self.custom }

  private var kind: FunctionKind? { FunctionKind(rawValue: fn) }

  private func v(_ i: Int, _ d: Float) -> Float { v.indices.contains(i) ? v[i] : d }

  /// How far it's drawn along x, in its own units: its right end (as far left too, unless [from] says otherwise).
  private var reach: Float { v(0, 1) }

  /// How a typed function is drawn; nil for one of the subject's own.
  private var plan: Plan? { isCustom ? drawn.plan : nil }

  private var grows: Grows { kind?.grows ?? plan?.grows ?? .alike }

  /// Where the curve starts and ends along x.
  private var left: Double {
    if let from { return Double(from) }
    return kind?.oldSpan(Double(reach)).from ?? -Double(reach)
  }

  private var right: Double {
    if from != nil { return Double(reach) }
    return kind?.oldSpan(Double(reach)).to ?? Double(reach)
  }

  private var size: Float { max(place.scaleFactor, 1e-3) }

  /// What's drawn, in units: along x and along y.
  fileprivate struct Window: Sendable {
    var x0: Double, x1: Double, y0: Double, y1: Double
  }

  fileprivate struct Drawn: Sendable {
    var window: Window
    var curve: [[Pt]]
    var plan: Plan?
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
    var start: Double
    var plan: Plan?
    let f: (Double) -> Double
    if let kind {
      w = kind.window(left, right, unit: abs(ky), tall: v(1, 0))
      start = w.x0
      f = kind.value
    } else if case let .success(typed) = MathReader.read(text) {
      plan = Self.plan(typed)
      w = Self.window(typed, plan, left, right, alike: from == nil, Double(kx) / Double(abs(ky)))
      // (A wave's x axis starts a little before the wave does.)
      start = max(w.x0, left)
      f = typed.at
    } else {
      return Drawn(window: Window(x0: -1, x1: 1, y0: -1, y1: 1), curve: [])
    }
    let runs = FunctionCurve.trace(f, x0: start, x1: w.x1, y0: w.y0, y1: w.y1, kx: Double(kx), ky: Double(ky), fine: 0.12 / Double(size))
    return Drawn(window: w, curve: runs.map { $0.map(place.apply) }, plan: plan)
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

  /// What a dot does: the right end, the left end, how far 1/x runs up (and down) beside the axis, a
  /// wave's height and its wavelength.
  private enum Role { case end, start, rise, height, length }

  /// The stretch dot first (more of x). An exponential has one at its other end too, 1/x one at the
  /// top of its steep side; sin, cos and tan
  /// have their height, and their wavelength where there's room.
  private var roles: [Role] {
    let k = kind
    if k == nil, !isCustom { return [] }
    if grows == .each { return [.end, .start] }
    if k == .inverse { return [.end, .rise] }
    guard let wave = k?.wave else { return [.end] }
    return right >= wave.mark + Self.waveRoom ? [.end, .height, .length] : [.end, .height]
  }

  public func handles() -> [Pt] { roles.map(spot) }

  private func spot(_ role: Role) -> Pt {
    // A typed one's are on the x axis; one that only exists left of 0 has it there.
    guard let k = kind else { return dot(role == .start || stretchesLeft ? left : right, 0) }
    switch role {
    case .end: return dot(right, k.endHeight(right))
    case .start: return dot(left, k.endHeight(left))
    case .rise: return dot(1 / drawn.window.y1, drawn.window.y1)
    case .height:
      let x = heightAt(k.wave)
      return dot(x, k.value(x))
    case .length: return dot(k.wave?.mark ?? right, k.wave?.markHeight ?? 0)
    }
  }

  /// Where a wave's height dot is along x: on its top, or halfway up when the curve ends there (a quarter of sin).
  private func heightAt(_ wave: Wave?) -> Double {
    let peak = wave?.peak ?? 0
    return right - peak < 0.6 ? peak / 2 : peak
  }

  /// A typed function that only exists left of 0 (√−x) grows that way.
  private var stretchesLeft: Bool {
    if grows != .alike { return false }
    let w = drawn.window
    return -w.x0 > w.x1
  }

  public func withHandle(_ index: Int, _ p: Pt) -> FunctionShape {
    guard let local = place.inverse()?.apply(p), roles.indices.contains(index) else { return self }
    let k = kind
    let along = local.x / kx
    var out = self
    func reaching(_ x: Float, _ least: Float, _ most: Float) { out.v = [min(max(x, least), most)] + v.dropFirst() }
    switch roles[index] {
    case .end:
      switch grows {
      case .alike:
        reaching(stretchesLeft ? -along : along, k?.least ?? Self.customLeast, k?.most ?? Self.customMost)
      case .right:
        let cycle = plan?.cycle ?? 2 * .pi
        let least = k?.least ?? Float(cycle / ((plan?.from ?? 0) < 0 ? 2 : 4))
        reaching(along, least, k?.most ?? max(Self.customMost, Float(60 * cycle)))
        out.from = Float(left)
      case .each:
        reaching(along, k?.least ?? Self.customLeast, k.map { $0.risesRight ? Self.steepest : $0.most } ?? Self.customMost)
        out.from = Float(left)
      }
    case .start:
      out.v = [Float(right)] + v.dropFirst()
      out.from = -min(max(-along, k?.least ?? Self.customLeast), k.map { $0.risesRight ? $0.most : Self.steepest } ?? Self.customMost)
    case .rise:
      out.v = [reach, min(max(-local.y / ky, Self.leastRise), Self.mostRise)]
    case .height:
      guard let k else { return self }
      // Taller or flatter; pulled past the axis, it turns over.
      let tall = -local.y / Float(k.value(heightAt(k.wave)))
      out.ky = abs(tall) < Self.leastHeight ? (tall < 0 ? -Self.leastHeight : Self.leastHeight) : tall
    case .length:
      guard let wave = k?.wave else { return self }
      // A longer or shorter wave in the same length, as long as the dot itself stays on it.
      let length = Float(right) * kx
      let widest = length / Float(wave.mark + Self.waveRoom)
      let wide = min(max(local.x / Float(wave.mark), min(Self.leastWave, widest)), widest)
      out.kx = wide
      out.v = [length / wide] + v.dropFirst()
    }
    return out
  }

  // MARK: Snapping

  /// How finely a dragged dot's way is looked at, either side of the pen (an even number).
  private static let pathPieces = 64
  /// A curve is at most about this many pieces for snapping, and more bends than this aren't places to meet.
  private static let mostPieces = 300
  private static let mostTurns = 40

  /// What snaps: the curve itself, its ends and its highest and lowest places, the origin, and the
  /// axes (never the writing).
  func snaps() -> SnapFeatures {
    let back = place.inverse()
    let curve = curve()
    var points: [Pt] = []
    var turns: [Pt] = []
    for run in curve {
      guard let first = run.first, let last = run.last else { continue }
      points += [first, last]
      guard let back else { continue }
      var rising = 0
      for i in run.indices.dropFirst() {
        let d = back.apply(run[i]).y - back.apply(run[i - 1]).y
        let way = abs(d) < 1e-4 ? 0 : (d > 0 ? 1 : -1)
        if way == 0 { continue }
        if rising != 0, way != rising { turns.append(run[i - 1]) }
        rising = way
      }
    }
    // As few straight pieces as still lie on the curve: a long wave would otherwise be thousands.
    var rough: Float = 0.15
    var runs = curve.map { Geo.simplify($0, rough) }
    while runs.reduce(0, { $0 + $1.count }) > Self.mostPieces, rough < 3 {
      rough *= 2
      runs = curve.map { Geo.simplify($0, rough) }
    }
    // So many pieces (a long tan): only where the whole of it begins and ends.
    if points.count > Self.mostTurns { points = [points[0], points[points.count - 1]] }
    if turns.count <= Self.mostTurns { points += turns }
    points.append(place.apply(Pt(0, 0)))
    var segments: [(a: Pt, b: Pt)] = runs.flatMap { r in r.indices.dropLast().map { (a: r[$0], b: r[$0 + 1]) } }
    var outline = curve.flatMap { $0 }
    for axis in axes(1) {
      points += [axis.0, axis.1]
      outline += [axis.0, axis.1]
      segments.append((a: axis.0, b: axis.1))
    }
    return SnapFeatures(points: points, segments: segments, box: Rect.around(outline))
  }

  /// Dot [index] dragged to [raw]. The dot only follows the pen along the curve (or one way), so it's
  /// where the dot itself gets to that locks on: the curve's end onto a line it reaches, or lined up
  /// with other shapes.
  func dragging(_ index: Int, to raw: Pt, _ targets: [SnapFeatures], _ s: SnapSession) -> (shape: FunctionShape, guides: [SnapGuide]) {
    let free = withHandle(index, raw)
    let roles = roles
    if targets.isEmpty || !roles.indices.contains(index) { return (free, []) }
    let role = roles[index]
    let way = (place.apply(role == .height || role == .rise ? Pt(0, 1) : Pt(1, 0)) - place.apply(Pt(0, 0))).normalized()
    func pen(_ i: Float) -> Pt { raw + way * ((i / Float(Self.pathPieces) - 0.5) * 2 * s.reach) }
    // A typed one's dot is on the x axis: no need to work the whole curve out again.
    let typed = kind == nil
    let atLeft = role == .start || (typed && stretchesLeft)
    let path = (0...Self.pathPieces).map { i -> Pt in
      let moved = withHandle(index, pen(Float(i)))
      return typed ? moved.dot(atLeft ? moved.left : moved.right, 0) : moved.spot(role)
    }
    guard let found = Snap.alongPath(path, at: path[Self.pathPieces / 2], pen: 2 * s.reach / Float(Self.pathPieces), targets, s) else { return (free, []) }
    return (withHandle(index, pen(found.along)), found.guides)
  }

  /// This one with [text] (and [scale]) instead, typed again: its origin stays where it was, turned and sized as it
  /// was, and it reaches as far along x as before unless the new function starts out differently.
  public func retyped(_ text: String, scale: Bool? = nil) -> FunctionShape? {
    guard var made = Self.typed(text, center: .zero, width: 100, scale: scale ?? self.scale) else { return nil }
    var same = false
    if let before = plan, let now = made.plan {
      same = before.grows == now.grows && abs(before.from - now.from) < 1e-3 && abs(before.to - now.to) < 1e-3
    }
    let unit = same ? kx : kx * Float((right - left) / (made.right - made.left))
    made.ky = unit * made.ky / made.kx
    made.kx = unit
    made.place = place
    if same {
      made.v = [reach]
      made.from = from
    }
    return made
  }

  /// How tall the written function's digits are, at least.
  private static let title: Float = 22
  /// How tall the axes' numbers are, at least.
  private static let mark: Float = 13
  private static let leastHeight: Float = 6
  private static let leastWave: Float = 3
  /// A wave's wavelength dot needs the curve to go on this far past it (an eighth of a turn).
  private static let waveRoom = Double.pi / 4
  /// eˣ stops here (about 55) on its steep side, however far it's pulled.
  private static let steepest: Float = 4
  /// How far up 1/x can be pulled, in units.
  private static let leastRise: Float = 2
  private static let mostRise: Float = 60
  private static let customLeast: Float = 1
  private static let customMost: Float = 200

  /// What stops [text] from being drawn, or nil when it can be.
  public static func problem(_ text: String) -> MathProblem? {
    switch MathReader.read(text) {
    case let .failure(p): p
    case let .success(f): plan(f) == nil ? .nowhere : nil
    }
  }

  /// How a typed function starts out, from [from] to [to], and which ends then grow. [cycle] is one turn of a wave, the whole of it when it [repeats].
  fileprivate struct Plan: Sendable {
    var grows: Grows, from: Double, to: Double
    var cycle = 0.0, repeats = false
  }

  /// One cycle for sin and the like; −5..5 for the rest, further if it only starts there. Nil: it has no value anywhere near.
  private static func plan(_ f: MathFunction) -> Plan? {
    if f.isTrig {
      let found = cycle(f)
      let cycle = found ?? 2 * .pi
      func steep(_ x: Double) -> Bool {
        let y = f.at(x)
        return !y.isFinite || abs(y) > 1e6
      }
      // tan runs off in the middle of 0..π: its one whole piece is around 0.
      let from = steep(cycle / 2) && !steep(0) ? -cycle / 2 : 0
      if samples(f, from, from + cycle).filter(\.isFinite).count >= 3 {
        return Plan(grows: .right, from: from, to: from + cycle, cycle: cycle, repeats: found != nil)
      }
    }
    let first: Double = f.isTrig ? 2 * .pi : 5
    guard let x = [first, 20, 100].first(where: { x in samples(f, -x, x).filter(\.isFinite).count >= 3 }) else { return nil }
    var each = false
    if f.isExponential {
      let v = samples(f, -x, x)
      each = v[0..<120].contains { $0.isFinite } && v[121...240].contains { $0.isFinite }
    }
    return Plan(grows: each ? .each : .alike, from: -x, to: x)
  }

  /// How long [f] takes to repeat: a share or a few times of 2π, 2 (sin πx) or 360 (degrees). Nil when it doesn't.
  private static func cycle(_ f: MathFunction) -> Double? {
    let at: [Double] = (0..<40).map { 0.137 + Double($0) * 0.7731 }
    let v = at.map { f.at($0) }
    let seen = v.filter(\.isFinite)
    guard seen.count >= 3, let top = seen.max(), let low = seen.min(), top - low >= 1e-9 else { return nil }
    var lengths: [Double] = []
    for b in [2 * Double.pi, 2, 360] {
      for n in 2...40 { lengths.append(b / Double(n)) }
      for n in 1...4 { lengths.append(b * Double(n)) }
    }
    func repeats(_ c: Double) -> Bool {
      for i in at.indices {
        let y = f.at(at[i] + c)
        if v[i].isFinite && y.isFinite {
          if abs(y - v[i]) > 1e-6 * (1 + abs(y)) { return false }
        } else if v[i].isFinite != y.isFinite {
          return false
        }
      }
      return true
    }
    return lengths.sorted().first(where: repeats)
  }

  private static func samples(_ f: MathFunction, _ from: Double, _ to: Double) -> [Double] {
    (0...240).map { f.at(from + (to - from) * Double($0) / 240) }
  }

  /// [text] drawn about [width] wide with its box centred on [center]; nil if it can't be drawn.
  public static func typed(_ text: String, center: Pt, width: Float, scale: Bool = false) -> FunctionShape? {
    guard case let .success(f) = MathReader.read(text), let p = plan(f) else { return nil }
    let kx = width / Float(p.to - p.from)
    var shape = FunctionShape(
      fn: custom, place: .identity, kx: kx, ky: kx * Float(rise(f, p, scale)), v: [Float(p.to)], text: text, scale: scale,
      from: p.grows == .alike ? nil : Float(p.from))
    guard let box = Rect.around(shape.paths(2.4).joined()) else { return nil }
    shape.place = .translate(center.x - box.center.x, center.y - box.center.y)
    return shape
  }

  /// How much taller a unit of y is than one of x: the same, unless the curve would then hardly rise or be almost all off the top.
  /// With a [scale] to read it by, the whole curve shows however high it goes (x⁵ up to 3125), as long as it doesn't run off to infinity on the way; a wave always does.
  private static func rise(_ f: MathFunction, _ p: Plan, _ scale: Bool) -> Double {
    let x = (p.to - p.from) / 2
    let v = samples(f, p.from, p.to).filter(\.isFinite)
    guard let least = v.min(), let most = v.max() else { return 1 }
    let span = max(most, 0) - min(least, 0)
    if span <= 2 * x { return span > 1e-9 ? max(1, 0.8 * x / span) : 1 }
    let top = max(abs(least), abs(most))
    if scale || p.grows == .right, top <= highest {
      // Looked at closer, a curve that runs off somewhere gets much higher there; one that doesn't stays.
      let closer = (0...4000).map { abs(f.at(p.from + x * Double($0) / 2000)) }.filter(\.isFinite).max() ?? top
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

  /// What's shown of [f] drawn from [from] to [to], with a unit of x [flat] times a unit of y: never much
  /// taller than it's wide, and always with both axes. [alike]: as far left as right. Lengthening one end
  /// never changes how the other one looks.
  private static func window(_ f: MathFunction, _ plan: Plan?, _ from: Double, _ to: Double, alike: Bool, _ flat: Double) -> Window {
    let far = max(-from, to)
    let grows = alike ? .alike : plan?.grows ?? .alike
    let cycle = plan?.cycle ?? 0, repeats = plan?.repeats ?? false
    // A wave that repeats is as tall however many cycles of it there are.
    let until = grows == .right && repeats ? min(to, from + cycle) : to
    let v = samples(f, from, until)
    let step = (until - from) / 240
    func x(_ i: Int) -> Double { from + step * Double(i) }
    var x0 = from, x1 = to
    if grows == .right {
      x0 = min(from, -0.12 * cycle)
    } else {
      if !v.indices.contains(where: { x($0) < -step / 2 && v[$0].isFinite }) { x0 = -0.12 * far }
      if !v.indices.contains(where: { x($0) > step / 2 && v[$0].isFinite }) { x1 = 0.12 * far }
    }
    var tall = far
    switch grows {
    case .alike: break
    // (tan never stops rising: a little less of it.)
    case .right: tall = repeats ? ((plan?.from ?? 0) < 0 ? 0.75 * cycle : cycle) : max(far, cycle)
    case .each:
      // The steep end says how high it goes.
      func high(_ x: Double) -> Double {
        let y = f.at(x)
        return y.isFinite ? abs(y) : .greatestFiniteMagnitude
      }
      if high(to) > 1.5 * high(from) { tall = to } else if high(from) > 1.5 * high(to) { tall = -from }
    }
    let most = tall * flat
    let seen = v.filter(\.isFinite)
    var lowest = min(seen.min() ?? 0, 0), highest = max(seen.max() ?? 0, 0)
    // A peak usually falls between two samples: found exactly, or its tip would be cut off.
    for i in 1..<240 {
      let a = v[i - 1], b = v[i], c = v[i + 1]
      if !(a.isFinite && b.isFinite && c.isFinite) { continue }
      let at = x(i)
      if b >= a, b >= c, b < most { highest = max(highest, peak(at - step, at + step) { f.at($0) }) }
      if b <= a, b <= c, b > -most { lowest = min(lowest, -peak(at - step, at + step) { -f.at($0) }) }
    }
    var y0 = max(lowest, -most), y1 = min(highest, most)
    // Enough of the y axis to see it's one.
    if y1 - y0 < most * 0.3 { y1 = y0 + most * 0.3 }
    if y0 > -most * 0.1 { y0 = -most * 0.1 }
    return Window(x0: x0, x1: x1, y0: y0, y1: y1)
  }

  // MARK: JSON (kotlinx's form: defaults left out)

  init?(json o: [String: Any]) {
    guard let fn = o["fn"] as? String else { return nil }
    func f(_ v: Any?, _ d: Float) -> Float { (v as? NSNumber)?.floatValue ?? d }
    self.init(
      fn: fn, place: Affine(stored: o["place"]), kx: f(o["kx"], 1), ky: f(o["ky"], 1),
      v: ((o["v"] as? [Any]) ?? []).map { f($0, 0) }, text: (o["text"] as? String) ?? "", scale: (o["scale"] as? Bool) ?? false,
      from: (o["from"] as? NSNumber)?.floatValue)
  }

  var json: [String: Any] {
    func num(_ x: Float) -> Double { Double("\(x)") ?? Double(x) }
    var o: [String: Any] = ["type": "function", "fn": fn, "place": place.stored, "kx": num(kx), "ky": num(ky), "v": v.map(num)]
    if !text.isEmpty { o["text"] = text }
    if scale { o["scale"] = true }
    if let from { o["from"] = num(from) }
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

/// Which way a function gets longer: both ways alike, only at its right end (a wave), or each end by its own dot (an exponential).
enum Grows: Sendable { case alike, right, each }

/// Where a wave's dots sit, in units: its height at [peak], its length at [mark].
struct Wave {
  let peak: Double, mark: Double, markHeight: Double
}

/// The functions in the Functions subject. Each starts out to [start] along x (from [from], or as far
/// left) and can be pulled from [least] to [most]: the steep ones stop where they'd run off any page.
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
    case .sin, .cos: return (turn, turn / 4, 60 * turn)
    case .tan: return (turn / 4, turn / 4, 60 * turn)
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

  var grows: Grows {
    switch self {
    case .sin, .cos, .tan: .right
    case .exp, .expDown: .each
    default: .alike
    }
  }

  /// Where it starts out on the left; nil for as far as on the right.
  var from: Float? {
    switch self {
    case .sin, .cos: 0
    case .tan: -Self.turn / 4
    case .exp, .expDown: -2
    default: nil
    }
  }

  /// eˣ (its right end is the steep one), not e⁻ˣ.
  var risesRight: Bool { self == .exp }

  /// From where to where one drawn before it had a [from] goes, reaching [reach].
  func oldSpan(_ reach: Double) -> (from: Double, to: Double) {
    switch self {
    case .exp: (-reach, min(reach, Self.oldSteepest))
    case .expDown: (-min(reach, Self.oldSteepest), reach)
    default: (-reach, reach)
    }
  }

  var wave: Wave? {
    switch self {
    case .sin: Wave(peak: .pi / 2, mark: 1.5 * .pi, markHeight: -1)
    case .cos: Wave(peak: 0, mark: .pi, markHeight: -1)
    case .tan: Wave(peak: .pi / 4, mark: .pi, markHeight: 0)
    default: nil
    }
  }

  /// What's drawn from [from] to [reach] along x. [unit] is how tall a unit of y is and [tall] how tall tan is drawn.
  fileprivate func window(_ from: Double, _ reach: Double, unit: Float, tall: Float) -> FunctionShape.Window {
    typealias W = FunctionShape.Window
    switch self {
    case .square, .fourth: return W(x0: -reach, x1: reach, y0: 0, y1: value(reach))
    case .cube: return W(x0: -reach, x1: reach, y0: value(-reach), y1: value(reach))
    case .root: return W(x0: 0, x1: reach, y0: 0, y1: value(reach))
    case .sin, .cos: return W(x0: from, x1: reach, y0: -1, y1: 1)
    case .tan:
      let h = Double(max(tall, unit * 1.2) / unit)
      return W(x0: from, x1: reach, y0: -h, y1: h)
    case .log: return W(x0: 0, x1: reach, y0: -1.2, y1: value(reach))
    case .ln: return W(x0: 0, x1: reach, y0: -2.5, y1: value(reach))
    case .exp: return W(x0: from, x1: reach, y0: 0, y1: value(reach))
    case .expDown: return W(x0: from, x1: reach, y0: 0, y1: value(from))
    case .inverse:
      // (In units; 0 until its dot is pulled.)
      let h = tall > 0 ? Double(tall) : 4
      return W(x0: -reach, x1: reach, y0: -h, y1: h)
    }
  }

  /// How high its stretch dot sits: on the curve's end (tan runs off there: on the axis).
  func endHeight(_ x: Double) -> Double { self == .tan ? 0 : value(x) }

  /// Drawn in the box dragged from [p0] to [p1].
  public func create(_ p0: Pt, _ p1: Pt) -> FunctionShape {
    let l = min(p0.x, p1.x), t = min(p0.y, p1.y)
    let w = max(abs(p1.x - p0.x), Self.leastSize), h = max(abs(p1.y - p0.y), Self.leastSize)
    let box = window(Double(from ?? -start), Double(start), unit: 1, tall: Self.tanTall)
    let kx = w / Float(box.x1 - box.x0), ky = h / Float(box.y1 - box.y0)
    let place = Affine.translate(l - Float(box.x0 * Double(kx)), t + Float(box.y1 * Double(ky)))
    return FunctionShape(fn: id, place: place, kx: kx, ky: ky, v: self == .tan ? [start, h / 2] : [start], from: from)
  }

  /// Its tile: the function's name, written out.
  public var icon: ShapeGeometry { Self.written(sign) }

  private static let leastSize: Float = 24
  /// tan starts out four times as tall as it is an eighth of a turn along.
  private static let tanTall: Float = 4
  /// eˣ used to be drawn up to x = 3 at most on its steep side.
  private static let oldSteepest = 3.0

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
