import Foundation

// A port of the Android app's `model/MathInput.kt`: a typed function, read and edited. Saved text,
// rules and numbers are the same; keep the two in step.

/// A function as it's typed in the function card: rows of symbols, with powers, fractions, roots and
/// the like holding rows of their own (the small boxes). Saved as plain text ([text]): symbols as
/// they are, `^{…}` a power, `\f{…}{…}` a fraction, `\r{…}{…}` a root (its index, then what's under
/// it), `\a{…}` an absolute value, `\l{…}` a logarithm's base.
public final class MathRow {
  public fileprivate(set) var nodes: [MathNode] = []

  /// What this row is inside of; nil for the whole function.
  public fileprivate(set) weak var owner: MathNode?

  public init() {}

  public var isEmpty: Bool { nodes.isEmpty }

  fileprivate func insert(_ node: MathNode, at i: Int) {
    node.home = self
    nodes.insert(node, at: i)
  }

  public var text: String { nodes.map(\.text).joined() }

  /// The same nodes in a row of their own, only to be measured (they still belong to theirs).
  static func borrowing(_ nodes: [MathNode]) -> MathRow {
    let r = MathRow()
    r.nodes = nodes
    return r
  }

  /// The row [text] was saved from (anything broken off at its end is closed).
  public static func of(_ text: String) -> MathRow {
    var reader = Reader(s: Array(text))
    return reader.row()
  }

  /// A row of just [nodes] (a key's picture).
  public static func holding(_ nodes: MathNode...) -> MathRow {
    let r = MathRow()
    for n in nodes { r.insert(n, at: r.nodes.count) }
    return r
  }

  private struct Reader {
    let s: [Character]
    var i = 0

    init(s: [Character]) { self.s = s }

    private func starts(with name: String) -> Bool { s[i...].starts(with: name) }

    mutating func row() -> MathRow {
      let out = MathRow()
      while i < s.count {
        let c = s[i]
        if c == "}" { break }
        var node: MathNode?
        if c == "^" {
          i += 1
          node = .power(box())
        } else if c == "\\", i + 1 < s.count {
          let kind = s[i + 1]
          i += 2
          switch kind {
          case "f":
            let num = box()
            node = .fraction(num, box())
          case "r":
            let index = box()
            node = .root(index: index.isEmpty ? nil : index, box())
          case "a": node = .abs(box())
          case "l": node = .log(box())
          default: break
          }
        } else if c == "\\" || c == "{" {
          i += 1
        } else {
          // A whole name ("sin") is one symbol, so Backspace takes it away whole.
          let sym = MathName.long.first { starts(with: $0) } ?? String(c)
          i += sym.count
          node = .symbol(sym)
        }
        if let node { out.insert(node, at: out.nodes.count) }
      }
      return out
    }

    private mutating func box() -> MathRow {
      if i < s.count, s[i] == "{" { i += 1 }
      let r = row()
      if i < s.count, s[i] == "}" { i += 1 }
      return r
    }
  }
}

/// One thing in a row: a symbol ("x", "3", "sin", "+"), or a piece with boxes ([rows]) of its own.
public final class MathNode {
  public enum Kind: Sendable { case symbol, power, fraction, root, nthRoot, abs, log }

  public let kind: Kind
  public let symbol: String
  public let rows: [MathRow]
  public fileprivate(set) weak var home: MathRow?

  private init(_ kind: Kind, _ symbol: String, _ rows: [MathRow]) {
    self.kind = kind
    self.symbol = symbol
    self.rows = rows
    for r in rows { r.owner = self }
  }

  public var text: String {
    switch kind {
    case .symbol: symbol
    case .power: "^{\(rows[0].text)}"
    case .fraction: "\\f{\(rows[0].text)}{\(rows[1].text)}"
    case .root: "\\r{}{\(rows[0].text)}"
    case .nthRoot: "\\r{\(rows[0].text)}{\(rows[1].text)}"
    case .abs: "\\a{\(rows[0].text)}"
    case .log: "\\l{\(rows[0].text)}"
    }
  }

  public static func symbol(_ s: String) -> MathNode { MathNode(.symbol, s, []) }
  public static func power(_ exponent: MathRow = MathRow()) -> MathNode { MathNode(.power, "", [exponent]) }
  public static func fraction(_ num: MathRow = MathRow(), _ den: MathRow = MathRow()) -> MathNode { MathNode(.fraction, "", [num, den]) }
  /// A square root, or with an [index] (its own box) any other root.
  public static func root(index: MathRow?, _ body: MathRow = MathRow()) -> MathNode {
    if let index { return MathNode(.nthRoot, "", [index, body]) }
    return MathNode(.root, "", [body])
  }
  public static func abs(_ body: MathRow = MathRow()) -> MathNode { MathNode(.abs, "", [body]) }
  public static func log(_ base: MathRow = MathRow()) -> MathNode { MathNode(.log, "", [base]) }

  fileprivate var first: Character { symbol.first ?? " " }
  fileprivate var isDigit: Bool { kind == .symbol && (("0"..."9").contains(first) || symbol == ".") }
  fileprivate var isLetter: Bool { kind == .symbol && ("a"..."z").contains(first) }
}

/// The names a function can be written with.
public enum MathName {
  /// Each name's function; several spellings share one.
  private static let functions: [String: String] = [
    "arcsin": "asin", "arccos": "acos", "arctan": "atan", "cosec": "csc", "sinh": "sinh", "cosh": "cosh", "tanh": "tanh",
    "asin": "asin", "acos": "acos", "atan": "atan", "sqrt": "sqrt", "sin": "sin", "cos": "cos", "tan": "tan", "cot": "cot",
    "sec": "sec", "csc": "csc", "log": "log", "abs": "abs", "exp": "exp", "ln": "ln", "lg": "log",
  ]

  /// Names of two letters or more, longest first.
  static let long: [String] = (Array(functions.keys) + ["pi"]).sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }

  static func function(_ name: String) -> String? { functions[name] }

  static func isTrig(_ name: String) -> Bool { ["sin", "cos", "tan", "cot", "sec", "csc"].contains(name) }
}

/// What stops a typed function from being drawn.
public enum MathProblem: Error, Equatable, Sendable {
  /// Nothing typed yet.
  case empty
  /// Something's missing: an empty box, a + with nothing after it, an empty pair of brackets.
  case unfinished
  /// A bracket without its other half.
  case bracket
  /// A letter that isn't x, e, π or a function's name.
  case unknown(String)
  /// An equation that isn't "y = …".
  case equation
  /// It has no value anywhere near the middle of the axes.
  case nowhere
}

/// A function of x. Where it has no value (a root of a negative number, say) it's NaN.
public struct MathFunction: Sendable {
  private let body: Expr
  private let limits: [Expr]
  public let isTrig: Bool
  /// A number to a power with x in it (eˣ, 2^(−x)).
  public let isExponential: Bool

  fileprivate init(_ body: Expr, _ limits: [Expr]) {
    self.body = body
    self.limits = limits
    isTrig = body.any {
      if case let .call(name, _) = $0 { return MathName.isTrig(name) }
      return false
    }
    isExponential = body.any {
      switch $0 {
      case let .pow(a, b, _): b.hasX && !a.hasX
      case let .call("exp", a): a.hasX
      default: false
      }
    }
  }

  public func at(_ x: Double) -> Double {
    for l in limits where l.value(x) != 1 { return .nan }
    let y = body.value(x)
    return y.isInfinite ? .nan : y
  }
}

private indirect enum Expr: Sendable {
  case x
  case num(Double)
  case neg(Expr)
  /// One of + − × ÷.
  case two(Character, Expr, Expr)
  /// [steady]: a power that doesn't change with x; an odd root of a negative number is then a real one.
  case pow(Expr, Expr, steady: Bool)
  case call(String, Expr)
  case log(base: Expr, Expr)
  /// a < b ≤ c …: 1 where it's true.
  case chain([Expr], [String])

  private var parts: [Expr] {
    switch self {
    case .x, .num: []
    case let .neg(a), let .call(_, a): [a]
    case let .two(_, a, b): [a, b]
    case let .pow(a, b, _): [a, b]
    case let .log(b, a): [b, a]
    case let .chain(terms, _): terms
    }
  }

  func any(_ test: (Expr) -> Bool) -> Bool { test(self) || parts.contains { $0.any(test) } }

  var hasX: Bool {
    any {
      if case .x = $0 { return true }
      return false
    }
  }

  static func power(_ a: Expr, _ b: Expr) -> Expr { .pow(a, b, steady: !b.hasX) }

  func value(_ x: Double) -> Double {
    switch self {
    case .x: return x
    case let .num(n): return n
    case let .neg(a): return -a.value(x)
    case let .two(op, a, b):
      let p = a.value(x), q = b.value(x)
      switch op {
      case "+": return p + q
      case "−": return p - q
      case "×": return p * q
      default: return p / q
      }
    case let .pow(a, b, steady):
      let p = a.value(x), q = b.value(x)
      return steady ? Expr.realPower(p, q) : Foundation.pow(p, q)
    case let .call(name, a): return Expr.apply(name, a.value(x))
    case let .log(base, a):
      let b = base.value(x), v = a.value(x)
      return b > 0 && b != 1 && v > 0 ? Foundation.log(v) / Foundation.log(b) : .nan
    case let .chain(terms, signs):
      let v = terms.map { $0.value(x) }
      for (i, s) in signs.enumerated() {
        let ok: Bool
        switch s {
        case "<": ok = v[i] < v[i + 1]
        case ">": ok = v[i] > v[i + 1]
        case "≤": ok = v[i] <= v[i + 1]
        default: ok = v[i] >= v[i + 1]
        }
        if !ok { return 0 }
      }
      return 1
    }
  }

  private static func apply(_ name: String, _ v: Double) -> Double {
    switch name {
    case "sin": return sin(v)
    case "cos": return cos(v)
    case "tan": return tan(v)
    case "cot": return 1 / tan(v)
    case "sec": return 1 / cos(v)
    case "csc": return 1 / sin(v)
    case "asin": return asin(v)
    case "acos": return acos(v)
    case "atan": return atan(v)
    case "sinh": return sinh(v)
    case "cosh": return cosh(v)
    case "tanh": return tanh(v)
    case "ln": return v > 0 ? Foundation.log(v) : .nan
    case "log": return v > 0 ? Foundation.log(v) / Foundation.log(10.0) : .nan
    case "exp": return exp(v)
    case "sqrt": return v.squareRoot()
    case "abs": return Swift.abs(v)
    case "!": return factorial(v)
    default: return .nan
    }
  }

  /// [a] to the [b]; a negative number's cube root (or any odd root) is the real one, as in class.
  static func realPower(_ a: Double, _ b: Double) -> Double {
    if a >= 0 || b == b.rounded(.down) { return Foundation.pow(a, b) }
    var q = 3.0
    while q <= 99 {
      let p = b * q
      let whole = p.rounded(.toNearestOrEven)
      if Swift.abs(p - whole) < 1e-9 {
        let even = whole.truncatingRemainder(dividingBy: 2) == 0
        return Foundation.pow(Swift.abs(a), b) * (even ? 1 : -1)
      }
      q += 2
    }
    return .nan
  }

  /// v! for any number (the gamma function between whole ones), by Lanczos' formula.
  static func factorial(_ v: Double) -> Double {
    let whole = v == v.rounded(.down)
    if v < 0, whole { return .nan }
    if v < -0.5 { return .pi / (sin(.pi * (v + 1)) * factorial(-v - 1)) }
    var sum = 0.99999999999980993
    for (i, c) in lanczos.enumerated() { sum += c / (v + Double(i) + 1) }
    let t = v + 7.5
    let root: Double = (2 * Double.pi).squareRoot()
    let out: Double = root * Foundation.pow(t, v + 0.5) * exp(-t) * sum
    return whole && v < 20 ? out.rounded(.toNearestOrEven) : out
  }

  private static let lanczos: [Double] = [
    676.5203681218851, -1259.1392167224028, 771.32342877765313, -176.61502916214059, 12.507343278686905, -0.13857109526572012, 9.9843695780195716e-6, 1.5056327351493116e-7,
  ]
}

/// Reads a typed function ([MathRow]) into one that can be worked out.
public enum MathReader {
  fileprivate enum Token {
    case num(Double)
    case name(String)
    case sign(String)
    case piece(MathNode)
  }

  public static func read(_ text: String) -> Result<MathFunction, MathProblem> { read(MathRow.of(text)) }

  public static func read(_ row: MathRow) -> Result<MathFunction, MathProblem> {
    do {
      return .success(try whole(row))
    } catch let p as MathProblem {
      return .failure(p)
    } catch {
      return .failure(.unfinished)
    }
  }

  private static func whole(_ row: MathRow) throws -> MathFunction {
    if row.isEmpty { throw MathProblem.empty }
    var tokens = try self.tokens(row)
    func isSign(_ t: Token, _ s: String) -> Bool {
      if case let .sign(v) = t { return v == s }
      return false
    }
    // "y = …" or "f(x) = …": what's after it is the function.
    if let equals = tokens.firstIndex(where: { isSign($0, "=") }) {
      let head = tokens[..<equals].map { t -> String in
        switch t {
        case let .name(s), let .sign(s): s
        default: "?"
        }
      }.joined()
      if !["y", "f(x)", "y(x)"].contains(head) { throw MathProblem.equation }
      tokens = Array(tokens[(equals + 1)...])
    }
    if tokens.isEmpty { throw MathProblem.unfinished }
    for t in tokens {
      if isSign(t, "=") { throw MathProblem.equation }
      if case .name("y") = t { throw MathProblem.equation }
    }
    // After commas, where it's drawn: "x², x > 0".
    var parts: [[Token]] = [[]]
    var depth = 0
    for t in tokens {
      if isSign(t, "(") { depth += 1 }
      if isSign(t, ")") { depth -= 1 }
      if isSign(t, ","), depth == 0 { parts.append([]) } else { parts[parts.count - 1].append(t) }
    }
    var first = Parser(parts[0])
    let body = try first.all()
    let limits = try parts.dropFirst().map { part -> Expr in
      var p = Parser(part)
      return try p.limit()
    }
    return MathFunction(body, limits)
  }

  /// A row inside a piece: a power, half a fraction…
  private static func inner(_ row: MathRow) throws -> Expr {
    if row.isEmpty { throw MathProblem.unfinished }
    var p = Parser(try tokens(row))
    return try p.all()
  }

  private static func tokens(_ row: MathRow) throws -> [Token] {
    var out: [Token] = []
    let nodes = row.nodes
    var i = 0
    while i < nodes.count {
      let n = nodes[i]
      if n.kind != .symbol {
        out.append(.piece(n))
        i += 1
      } else if n.isDigit {
        var number = ""
        while i < nodes.count, nodes[i].isDigit {
          number += nodes[i].symbol
          i += 1
        }
        out.append(.num(try self.number(number)))
      } else if n.isLetter {
        var word = ""
        while i < nodes.count, nodes[i].isLetter {
          word += nodes[i].symbol
          i += 1
        }
        // Letters run together ("xsinx"): the longest name at each place.
        var rest = Substring(word)
        while let c = rest.first {
          let name = MathName.long.first { rest.hasPrefix($0) } ?? String(c)
          if name.count == 1, !["x", "y", "e", "f"].contains(name) { throw MathProblem.unknown(name) }
          out.append(.name(name))
          rest = rest.dropFirst(name.count)
        }
      } else {
        out.append(n.symbol == "π" ? .name("pi") : .sign(n.symbol == "-" ? "−" : n.symbol))
        i += 1
      }
    }
    return out
  }

  /// "3", "3.5", ".5" and "3."; not "." or "1.2.3".
  private static func number(_ s: String) throws -> Double {
    let dots = s.filter { $0 == "." }.count
    guard dots <= 1, s.count > dots, let v = Double("0" + s + (s.hasSuffix(".") ? "0" : "")) else { throw MathProblem.unfinished }
    return v
  }

  private struct Parser {
    let t: [Token]
    var i = 0

    init(_ t: [Token]) { self.t = t }

    private var next: Token? { i < t.count ? t[i] : nil }

    private var sign: String? {
      if case let .sign(s)? = next { return s }
      return nil
    }

    private var stopped: MathProblem { sign == ")" ? .bracket : .unfinished }

    mutating func all() throws -> Expr {
      if t.isEmpty { throw MathProblem.unfinished }
      let e = try sum()
      if i < t.count { throw stopped }
      return e
    }

    mutating func limit() throws -> Expr {
      if t.isEmpty { throw MathProblem.unfinished }
      var terms = [try sum()]
      var signs: [String] = []
      while let s = sign, ["<", ">", "≤", "≥"].contains(s) {
        signs.append(s)
        i += 1
        terms.append(try sum())
      }
      if signs.isEmpty || i < t.count { throw stopped }
      return .chain(terms, signs)
    }

    private mutating func sum() throws -> Expr {
      var e = try product()
      while let s = sign, s == "+" || s == "−" {
        i += 1
        e = .two(Character(s), e, try product())
      }
      return e
    }

    private mutating func product() throws -> Expr {
      var e = try signed()
      while true {
        if let s = sign, ["×", "÷", "/", "·"].contains(s) {
          i += 1
          e = .two(s == "÷" || s == "/" ? "÷" : "×", e, try signed())
        } else if startsValue {
          e = .two("×", e, try power())
        } else {
          return e
        }
      }
    }

    private var startsValue: Bool {
      switch next {
      case nil: false
      case let .sign(s)?: s == "("
      case let .piece(n)?: n.kind != .power
      default: true
      }
    }

    private mutating func signed() throws -> Expr {
      if sign == "−" {
        i += 1
        return .neg(try signed())
      }
      if sign == "+" {
        i += 1
        return try signed()
      }
      return try power()
    }

    /// A value and the powers, !, % and ° after it.
    private mutating func power() throws -> Expr {
      var e = try value()
      while let n = next {
        switch n {
        case let .piece(node) where node.kind == .power: e = .power(e, try inner(node.rows[0]))
        case .sign("!"): e = .call("!", e)
        case .sign("%"): e = .two("÷", e, .num(100))
        case .sign("°"): e = .two("×", e, .num(.pi / 180))
        default: return e
        }
        i += 1
      }
      return e
    }

    private mutating func value() throws -> Expr {
      guard let n = next else { throw MathProblem.unfinished }
      i += 1
      switch n {
      case let .num(v): return .num(v)
      case .name("x"): return .x
      case .name("e"): return .num(M_E)
      case .name("pi"): return .num(.pi)
      case let .name(s):
        guard let f = MathName.function(s) else { throw MathProblem.unknown(s) }
        return try call(f)
      case .sign("("): return try bracketed()
      case let .sign(s):
        var emptyPair = false
        if s == ")", i >= 2, case .sign("(") = t[i - 2] { emptyPair = true }
        throw s == ")" && !emptyPair ? MathProblem.bracket : MathProblem.unfinished
      case let .piece(node):
        let rows = node.rows
        switch node.kind {
        case .fraction: return .two("÷", try inner(rows[0]), try inner(rows[1]))
        case .root: return .call("sqrt", try inner(rows[0]))
        case .nthRoot: return .power(try inner(rows[1]), .two("÷", .num(1), try inner(rows[0])))
        case .abs: return .call("abs", try inner(rows[0]))
        case .log:
          let base = try inner(rows[0])
          return try applied { .log(base: base, $0) }
        case .symbol, .power: throw MathProblem.unfinished
        }
      }
    }

    /// What's in a pair of brackets, the first already read.
    private mutating func bracketed() throws -> Expr {
      let e = try sum()
      if sign != ")" { throw i >= t.count ? MathProblem.bracket : MathProblem.unfinished }
      i += 1
      return e
    }

    private mutating func call(_ name: String) throws -> Expr {
      // sin⁻¹(x) is the inverse, not 1 over it.
      if case let .piece(node)? = next, node.kind == .power, ["−1", "-1"].contains(node.rows[0].text), ["sin", "cos", "tan"].contains(name) {
        i += 1
        return try applied { .call("a" + name, $0) }
      }
      return try applied { .call(name, $0) }
    }

    /// What a function is of: "(…)", or without brackets what's multiplied right after it (sin 2x).
    /// A power before that (sin²x) is the whole's.
    private mutating func applied(_ make: (Expr) -> Expr) throws -> Expr {
      var exponent: Expr?
      if case let .piece(node)? = next, node.kind == .power {
        exponent = try inner(node.rows[0])
        i += 1
      }
      let e: Expr
      if sign == "(" {
        i += 1
        e = make(try bracketed())
      } else {
        var of = try power()
        while startsValue, !startsFunction, sign != "(" { of = .two("×", of, try power()) }
        e = make(of)
      }
      if let exponent { return .power(e, exponent) }
      return e
    }

    private var startsFunction: Bool {
      switch next {
      case let .name(s)?: MathName.function(s) != nil
      case let .piece(n)?: n.kind == .log
      default: false
      }
    }
  }
}

/// The function card's typing: the function so far and where the cursor is.
public final class MathEditor {
  public let root: MathRow

  /// The cursor: in [row], before its node [index].
  public private(set) var row: MathRow
  public private(set) var index: Int

  public init(_ text: String = "") {
    root = MathRow.of(text)
    row = root
    index = root.nodes.count
  }

  public var text: String { root.text }

  public func put(_ row: MathRow, _ index: Int) {
    self.row = row
    self.index = min(max(index, 0), row.nodes.count)
  }

  private var before: MathNode? { index > 0 ? row.nodes[index - 1] : nil }
  private var after: MathNode? { index < row.nodes.count ? row.nodes[index] : nil }

  private func add(_ node: MathNode) {
    row.insert(node, at: index)
    index += 1
  }

  /// A key that types [s] as it is. A closing bracket already there is stepped over.
  public func type(_ s: String) {
    if s == ")", after?.symbol == ")" { index += 1 } else { add(.symbol(s)) }
  }

  /// A function's name with its brackets, the cursor between them.
  public func function(_ name: String) {
    add(.symbol(name))
    brackets()
  }

  public func brackets() {
    add(.symbol("("))
    add(.symbol(")"))
    index -= 1
  }

  /// A piece with boxes: the cursor goes into its first empty one, or after it.
  public func piece(_ node: MathNode) {
    add(node)
    if let empty = node.rows.first(where: \.isEmpty) { put(empty, 0) }
  }

  /// A power of what's before the cursor; with nothing there to raise, of x.
  public func power(_ exponent: String = "") {
    if !endsValue(before) { add(.symbol("x")) }
    piece(.power(MathRow.of(exponent)))
  }

  /// [number] to the power of a box to fill (eˣ, 10ˣ).
  public func powerOf(_ number: String) {
    for c in number { add(.symbol(String(c))) }
    piece(.power())
  }

  /// A logarithm with its [base] (empty: its box to fill first) and its brackets.
  public func log(_ base: String = "") {
    let node = MathNode.log(MathRow.of(base))
    add(node)
    brackets()
    if base.isEmpty { put(node.rows[0], 0) }
  }

  private func endsValue(_ n: MathNode?) -> Bool {
    guard let n else { return false }
    if n.kind != .symbol { return n.kind != .log }
    return n.isDigit || n.isLetter || ["π", ")", "!", "%", "°"].contains(n.symbol)
  }

  public func backspace() {
    guard let b = before else {
      // At the start of a box: an empty piece goes; otherwise on to the box before this one, or out of the piece.
      guard let piece = row.owner, let home = piece.home, let k = piece.rows.firstIndex(where: { $0 === row }) else { return }
      if k > 0, piece.rows.contains(where: { !$0.isEmpty }) {
        put(piece.rows[k - 1], piece.rows[k - 1].nodes.count)
        return
      }
      guard let at = home.nodes.firstIndex(where: { $0 === piece }) else { return }
      if piece.rows.allSatisfy(\.isEmpty) { home.nodes.remove(at: at) }
      put(home, at)
      return
    }
    if b.rows.contains(where: { !$0.isEmpty }), let last = b.rows.last {
      // Into a piece with something in it, to take that away bit by bit.
      put(last, last.nodes.count)
      return
    }
    row.nodes.remove(at: index - 1)
    index -= 1
    if b.symbol == "(", after?.symbol == ")" { row.nodes.remove(at: index) }
  }

  public func clear() {
    root.nodes.removeAll()
    put(root, 0)
  }

  /// Puts [text] in place of everything, the cursor at its end.
  public func replace(_ text: String) {
    clear()
    for node in MathRow.of(text).nodes { add(node) }
  }

  public func right() {
    guard let a = after else {
      guard let piece = row.owner, let k = piece.rows.firstIndex(where: { $0 === row }) else { return }
      if k + 1 < piece.rows.count {
        put(piece.rows[k + 1], 0)
      } else if let home = piece.home, let at = home.nodes.firstIndex(where: { $0 === piece }) {
        put(home, at + 1)
      }
      return
    }
    if let first = a.rows.first { put(first, 0) } else { index += 1 }
  }

  public func left() {
    guard let b = before else {
      guard let piece = row.owner, let k = piece.rows.firstIndex(where: { $0 === row }) else { return }
      if k > 0 {
        put(piece.rows[k - 1], piece.rows[k - 1].nodes.count)
      } else if let home = piece.home, let at = home.nodes.firstIndex(where: { $0 === piece }) {
        put(home, at)
      }
      return
    }
    if let last = b.rows.last { put(last, last.nodes.count) } else { index -= 1 }
  }
}
