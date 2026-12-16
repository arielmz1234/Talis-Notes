package com.tali.notes.model

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.asin
import kotlin.math.atan
import kotlin.math.cos
import kotlin.math.cosh
import kotlin.math.exp
import kotlin.math.floor
import kotlin.math.ln
import kotlin.math.pow
import kotlin.math.round
import kotlin.math.sin
import kotlin.math.sinh
import kotlin.math.sqrt
import kotlin.math.tan
import kotlin.math.tanh

/**
 * A function as it's typed in the function card: rows of symbols, with powers, fractions, roots and
 * the like holding rows of their own (the small boxes). Saved as plain text ([MathRow.text]):
 * symbols as they are, `^{…}` a power, `\f{…}{…}` a fraction, `\r{…}{…}` a root (its index, then
 * what's under it), `\a{…}` an absolute value, `\l{…}` a logarithm's base.
 *
 * The iPad app has the same in `MathInput.swift`: keep the two in step.
 */
class MathRow {
  val nodes = mutableListOf<MathNode>()

  /** What this row is inside of; null for the whole function. */
  var owner: MathNode? = null

  val isEmpty: Boolean
    get() = nodes.isEmpty()

  fun insert(at: Int, node: MathNode) {
    node.home = this
    nodes.add(at, node)
  }

  fun text(): String = nodes.joinToString("") { it.text() }

  companion object {
    /** The row [text] was saved from (anything broken off at its end is closed). */
    fun of(text: String): MathRow = Reader(text).row()
  }

  private class Reader(val s: String) {
    var i = 0

    fun row(): MathRow {
      val out = MathRow()
      while (i < s.length) {
        val c = s[i]
        if (c == '}') break
        val node =
          when {
            c == '^' -> {
              i++
              MathNode.power(box())
            }
            c == '\\' && i + 1 < s.length -> {
              val kind = s[i + 1]
              i += 2
              when (kind) {
                'f' -> box().let { num -> MathNode.fraction(num, box()) }
                'r' -> box().let { index -> MathNode.root(index.takeIf { !it.isEmpty }, box()) }
                'a' -> MathNode.abs(box())
                'l' -> MathNode.log(box())
                else -> null
              }
            }
            c == '\\' || c == '{' -> {
              i++
              null
            }
            else -> {
              // A whole name ("sin") is one symbol, so Backspace takes it away whole.
              val sym = MathName.long.firstOrNull { s.startsWith(it, i) } ?: c.toString()
              i += sym.length
              MathNode.symbol(sym)
            }
          }
        if (node != null) out.insert(out.nodes.size, node)
      }
      return out
    }

    private fun box(): MathRow {
      if (i < s.length && s[i] == '{') i++
      val r = row()
      if (i < s.length && s[i] == '}') i++
      return r
    }
  }
}

/** One thing in a row: a symbol ("x", "3", "sin", "+"), or a piece with boxes ([rows]) of its own. */
class MathNode private constructor(val kind: Kind, val symbol: String, val rows: List<MathRow>) {
  enum class Kind { SYMBOL, POWER, FRACTION, ROOT, NTH_ROOT, ABS, LOG }

  var home: MathRow? = null

  init {
    rows.forEach { it.owner = this }
  }

  fun text(): String =
    when (kind) {
      Kind.SYMBOL -> symbol
      Kind.POWER -> "^{${rows[0].text()}}"
      Kind.FRACTION -> "\\f{${rows[0].text()}}{${rows[1].text()}}"
      Kind.ROOT -> "\\r{}{${rows[0].text()}}"
      Kind.NTH_ROOT -> "\\r{${rows[0].text()}}{${rows[1].text()}}"
      Kind.ABS -> "\\a{${rows[0].text()}}"
      Kind.LOG -> "\\l{${rows[0].text()}}"
    }

  companion object {
    fun symbol(s: String) = MathNode(Kind.SYMBOL, s, emptyList())

    fun power(exponent: MathRow = MathRow()) = MathNode(Kind.POWER, "", listOf(exponent))

    fun fraction(num: MathRow = MathRow(), den: MathRow = MathRow()) = MathNode(Kind.FRACTION, "", listOf(num, den))

    /** A square root, or with an [index] (its own box) any other root. */
    fun root(index: MathRow?, body: MathRow = MathRow()) = if (index == null) MathNode(Kind.ROOT, "", listOf(body)) else MathNode(Kind.NTH_ROOT, "", listOf(index, body))

    fun abs(body: MathRow = MathRow()) = MathNode(Kind.ABS, "", listOf(body))

    fun log(base: MathRow = MathRow()) = MathNode(Kind.LOG, "", listOf(base))
  }
}

/** The names a function can be written with. */
object MathName {
  /** Each name's function; several spellings share one. */
  private val functions =
    mapOf(
      "arcsin" to "asin", "arccos" to "acos", "arctan" to "atan", "cosec" to "csc", "sinh" to "sinh", "cosh" to "cosh", "tanh" to "tanh",
      "asin" to "asin", "acos" to "acos", "atan" to "atan", "sqrt" to "sqrt", "sin" to "sin", "cos" to "cos", "tan" to "tan", "cot" to "cot",
      "sec" to "sec", "csc" to "csc", "log" to "log", "abs" to "abs", "exp" to "exp", "ln" to "ln", "lg" to "log",
    )

  /** Names of two letters or more, longest first. */
  val long: List<String> = (functions.keys + "pi").sortedWith(compareByDescending<String> { it.length }.thenBy { it })

  fun function(name: String): String? = functions[name]

  fun isTrig(name: String) = name in setOf("sin", "cos", "tan", "cot", "sec", "csc")
}

/** What stops a typed function from being drawn. */
enum class MathProblem {
  /** Nothing typed yet. */
  EMPTY,

  /** Something's missing: an empty box, a + with nothing after it, an empty pair of brackets. */
  UNFINISHED,

  /** A bracket without its other half. */
  BRACKET,

  /** A letter that isn't x, e, π or a function's name ([MathParse.detail] is the letter). */
  UNKNOWN,

  /** An equation that isn't "y = …". */
  EQUATION,

  /** It has no value anywhere near the middle of the axes. */
  NOWHERE,
}

/** A function that can be worked out, or what's wrong with it. */
class MathParse(val function: MathFunction?, val problem: MathProblem?, val detail: String = "")

/** A function of x. Where it has no value (a root of a negative number, say) it's NaN. */
class MathFunction internal constructor(private val body: Expr, private val limits: List<Expr>) {
  val isTrig: Boolean = body.any { it is Expr.Call && MathName.isTrig(it.name) }

  /** A number to a power with x in it (eˣ, 2^(−x)). */
  val isExponential: Boolean =
    body.any { e ->
      when (e) {
        is Expr.Pow -> e.b.any { it === Expr.X } && !e.a.any { it === Expr.X }
        is Expr.Call -> e.name == "exp" && e.a.any { it === Expr.X }
        else -> false
      }
    }

  fun at(x: Double): Double {
    if (limits.any { it.value(x) != 1.0 }) return Double.NaN
    val y = body.value(x)
    return if (y.isInfinite()) Double.NaN else y
  }
}

internal sealed class Expr {
  abstract fun value(x: Double): Double

  open val parts: List<Expr>
    get() = emptyList()

  fun any(test: (Expr) -> Boolean): Boolean = test(this) || parts.any { it.any(test) }

  object X : Expr() {
    override fun value(x: Double) = x
  }

  class Num(val n: Double) : Expr() {
    override fun value(x: Double) = n
  }

  class Neg(val a: Expr) : Expr() {
    override val parts = listOf(a)

    override fun value(x: Double) = -a.value(x)
  }

  /** [op] is one of + − × ÷. */
  class Two(val op: Char, val a: Expr, val b: Expr) : Expr() {
    override val parts = listOf(a, b)

    override fun value(x: Double): Double {
      val p = a.value(x)
      val q = b.value(x)
      return when (op) {
        '+' -> p + q
        '−' -> p - q
        '×' -> p * q
        else -> p / q
      }
    }
  }

  class Pow(val a: Expr, val b: Expr) : Expr() {
    override val parts = listOf(a, b)

    /** A power that doesn't change with x: an odd root of a negative number is then a real one. */
    private val steady = !b.any { it === X }

    override fun value(x: Double): Double {
      val p = a.value(x)
      val q = b.value(x)
      return if (steady) realPower(p, q) else p.pow(q)
    }
  }

  class Call(val name: String, val a: Expr) : Expr() {
    override val parts = listOf(a)

    override fun value(x: Double): Double {
      val v = a.value(x)
      return when (name) {
        "sin" -> sin(v)
        "cos" -> cos(v)
        "tan" -> tan(v)
        "cot" -> 1.0 / tan(v)
        "sec" -> 1.0 / cos(v)
        "csc" -> 1.0 / sin(v)
        "asin" -> asin(v)
        "acos" -> acos(v)
        "atan" -> atan(v)
        "sinh" -> sinh(v)
        "cosh" -> cosh(v)
        "tanh" -> tanh(v)
        "ln" -> if (v > 0) ln(v) else Double.NaN
        "log" -> if (v > 0) ln(v) / ln(10.0) else Double.NaN
        "exp" -> exp(v)
        "sqrt" -> sqrt(v)
        "abs" -> abs(v)
        "!" -> factorial(v)
        else -> Double.NaN
      }
    }
  }

  class Log(val base: Expr, val a: Expr) : Expr() {
    override val parts = listOf(base, a)

    override fun value(x: Double): Double {
      val b = base.value(x)
      val v = a.value(x)
      return if (b > 0 && b != 1.0 && v > 0) ln(v) / ln(b) else Double.NaN
    }
  }

  /** a < b ≤ c …: 1 where it's true. */
  class Chain(val terms: List<Expr>, val signs: List<String>) : Expr() {
    override val parts = terms

    override fun value(x: Double): Double {
      val v = terms.map { it.value(x) }
      val ok =
        signs.withIndex().all { (i, s) ->
          when (s) {
            "<" -> v[i] < v[i + 1]
            ">" -> v[i] > v[i + 1]
            "≤" -> v[i] <= v[i + 1]
            else -> v[i] >= v[i + 1]
          }
        }
      return if (ok) 1.0 else 0.0
    }
  }

  companion object {
    /** [a] to the [b]; a negative number's cube root (or any odd root) is the real one, as in class. */
    fun realPower(a: Double, b: Double): Double {
      if (a >= 0 || b == floor(b)) return a.pow(b)
      var q = 3
      while (q <= 99) {
        val p = b * q
        if (abs(p - round(p)) < 1e-9) return abs(a).pow(b) * (if (round(p) % 2.0 == 0.0) 1.0 else -1.0)
        q += 2
      }
      return Double.NaN
    }

    /** v! for any number (the gamma function between whole ones), by Lanczos' formula. */
    fun factorial(v: Double): Double {
      if (v < 0 && v == floor(v)) return Double.NaN
      if (v < -0.5) return PI / (sin(PI * (v + 1)) * factorial(-v - 1))
      var sum = 0.99999999999980993
      LANCZOS.forEachIndexed { i, c -> sum += c / (v + i + 1) }
      val t = v + 7.5
      val out = sqrt(2 * PI) * t.pow(v + 0.5) * exp(-t) * sum
      return if (v == floor(v) && v < 20) round(out) else out
    }

    private val LANCZOS = listOf(676.5203681218851, -1259.1392167224028, 771.32342877765313, -176.61502916214059, 12.507343278686905, -0.13857109526572012, 9.9843695780195716e-6, 1.5056327351493116e-7)
  }
}

/** Reads a typed function ([MathRow]) into one that can be worked out. */
object MathReader {
  private class Trouble(val problem: MathProblem, val detail: String = "") : Exception()

  private sealed class Token {
    class Num(val n: Double) : Token()

    class Name(val s: String) : Token()

    class Sign(val s: String) : Token()

    class Piece(val node: MathNode) : Token()
  }

  fun read(text: String): MathParse = read(MathRow.of(text))

  fun read(row: MathRow): MathParse =
    try {
      MathParse(whole(row), null)
    } catch (t: Trouble) {
      MathParse(null, t.problem, t.detail)
    }

  private fun whole(row: MathRow): MathFunction {
    if (row.isEmpty) throw Trouble(MathProblem.EMPTY)
    var tokens = tokens(row)
    // "y = …" or "f(x) = …": what's after it is the function.
    val equals = tokens.indexOfFirst { it is Token.Sign && it.s == "=" }
    if (equals >= 0) {
      val head = tokens.take(equals).joinToString("") { t -> if (t is Token.Name) t.s else if (t is Token.Sign) t.s else "?" }
      if (head != "y" && head != "f(x)" && head != "y(x)") throw Trouble(MathProblem.EQUATION)
      tokens = tokens.drop(equals + 1)
    }
    if (tokens.isEmpty()) throw Trouble(MathProblem.UNFINISHED)
    if (tokens.any { (it is Token.Sign && it.s == "=") || (it is Token.Name && it.s == "y") }) throw Trouble(MathProblem.EQUATION)
    // After commas, where it's drawn: "x², x > 0".
    val parts = mutableListOf(mutableListOf<Token>())
    var depth = 0
    for (t in tokens) {
      if (t is Token.Sign && t.s == "(") depth++
      if (t is Token.Sign && t.s == ")") depth--
      if (t is Token.Sign && t.s == "," && depth == 0) parts.add(mutableListOf()) else parts.last().add(t)
    }
    val body = Parser(parts[0]).all()
    return MathFunction(body, parts.drop(1).map { Parser(it).limit() })
  }

  /** A row inside a piece: a power, half a fraction… */
  private fun inner(row: MathRow): Expr {
    if (row.isEmpty) throw Trouble(MathProblem.UNFINISHED)
    return Parser(tokens(row)).all()
  }

  private fun tokens(row: MathRow): List<Token> {
    val out = mutableListOf<Token>()
    val nodes = row.nodes
    fun digit(n: MathNode) = n.kind == MathNode.Kind.SYMBOL && (n.symbol[0] in '0'..'9' || n.symbol == ".")
    fun letter(n: MathNode) = n.kind == MathNode.Kind.SYMBOL && n.symbol[0] in 'a'..'z'
    var i = 0
    while (i < nodes.size) {
      val n = nodes[i]
      when {
        n.kind != MathNode.Kind.SYMBOL -> {
          out += Token.Piece(n)
          i++
        }
        digit(n) -> {
          val number = StringBuilder()
          while (i < nodes.size && digit(nodes[i])) number.append(nodes[i++].symbol)
          out += Token.Num(number.toString().toDoubleOrNull() ?: throw Trouble(MathProblem.UNFINISHED))
        }
        letter(n) -> {
          val word = StringBuilder()
          while (i < nodes.size && letter(nodes[i])) word.append(nodes[i++].symbol)
          // Letters run together ("xsinx"): the longest name at each place.
          var k = 0
          while (k < word.length) {
            val name = MathName.long.firstOrNull { word.startsWith(it, k) } ?: word[k].toString()
            if (name.length == 1 && name !in setOf("x", "y", "e", "f")) throw Trouble(MathProblem.UNKNOWN, name)
            out += Token.Name(name)
            k += name.length
          }
        }
        else -> {
          out += if (n.symbol == "π") Token.Name("pi") else Token.Sign(if (n.symbol == "-") "−" else n.symbol)
          i++
        }
      }
    }
    return out
  }

  private class Parser(val t: List<Token>) {
    var i = 0

    private val sign: String?
      get() = (t.getOrNull(i) as? Token.Sign)?.s

    fun all(): Expr {
      if (t.isEmpty()) throw Trouble(MathProblem.UNFINISHED)
      val e = sum()
      if (i < t.size) throw Trouble(if (sign == ")") MathProblem.BRACKET else MathProblem.UNFINISHED)
      return e
    }

    fun limit(): Expr {
      if (t.isEmpty()) throw Trouble(MathProblem.UNFINISHED)
      val terms = mutableListOf(sum())
      val signs = mutableListOf<String>()
      while (sign in COMPARE) {
        signs += sign!!
        i++
        terms += sum()
      }
      if (signs.isEmpty() || i < t.size) throw Trouble(if (sign == ")") MathProblem.BRACKET else MathProblem.UNFINISHED)
      return Expr.Chain(terms, signs)
    }

    private fun sum(): Expr {
      var e = product()
      while (sign == "+" || sign == "−") {
        val op = sign!![0]
        i++
        e = Expr.Two(op, e, product())
      }
      return e
    }

    private fun product(): Expr {
      var e = signed()
      while (true) {
        if (sign == "×" || sign == "÷" || sign == "/" || sign == "·") {
          val divide = sign == "÷" || sign == "/"
          i++
          e = Expr.Two(if (divide) '÷' else '×', e, signed())
        } else if (startsValue()) e = Expr.Two('×', e, power())
        else return e
      }
    }

    private fun startsValue(): Boolean =
      when (val next = t.getOrNull(i)) {
        null -> false
        is Token.Sign -> next.s == "("
        is Token.Piece -> next.node.kind != MathNode.Kind.POWER
        else -> true
      }

    private fun signed(): Expr {
      if (sign == "−") {
        i++
        return Expr.Neg(signed())
      }
      if (sign == "+") {
        i++
        return signed()
      }
      return power()
    }

    /** A value and the powers, !, % and ° after it. */
    private fun power(): Expr {
      var e = value()
      while (true) {
        val next = t.getOrNull(i)
        e =
          when {
            next is Token.Piece && next.node.kind == MathNode.Kind.POWER -> Expr.Pow(e, inner(next.node.rows[0]))
            next is Token.Sign && next.s == "!" -> Expr.Call("!", e)
            next is Token.Sign && next.s == "%" -> Expr.Two('÷', e, Expr.Num(100.0))
            next is Token.Sign && next.s == "°" -> Expr.Two('×', e, Expr.Num(PI / 180))
            else -> return e
          }
        i++
      }
    }

    private fun value(): Expr {
      val next = t.getOrNull(i) ?: throw Trouble(MathProblem.UNFINISHED)
      i++
      return when (next) {
        is Token.Num -> Expr.Num(next.n)
        is Token.Name ->
          when (next.s) {
            "x" -> Expr.X
            "e" -> Expr.Num(Math.E)
            "pi" -> Expr.Num(PI)
            else -> call(MathName.function(next.s) ?: throw Trouble(MathProblem.UNKNOWN, next.s))
          }
        is Token.Sign -> {
          if (next.s == "(") bracketed()
          else {
            val emptyPair = next.s == ")" && (t.getOrNull(i - 2) as? Token.Sign)?.s == "("
            throw Trouble(if (next.s == ")" && !emptyPair) MathProblem.BRACKET else MathProblem.UNFINISHED)
          }
        }
        is Token.Piece -> {
          val rows = next.node.rows
          when (next.node.kind) {
            MathNode.Kind.FRACTION -> Expr.Two('÷', inner(rows[0]), inner(rows[1]))
            MathNode.Kind.ROOT -> Expr.Call("sqrt", inner(rows[0]))
            MathNode.Kind.NTH_ROOT -> Expr.Pow(inner(rows[1]), Expr.Two('÷', Expr.Num(1.0), inner(rows[0])))
            MathNode.Kind.ABS -> Expr.Call("abs", inner(rows[0]))
            MathNode.Kind.LOG -> {
              val base = inner(rows[0])
              applied { Expr.Log(base, it) }
            }
            else -> throw Trouble(MathProblem.UNFINISHED)
          }
        }
      }
    }

    /** What's in a pair of brackets, the first already read. */
    private fun bracketed(): Expr {
      val e = sum()
      if (sign != ")") throw Trouble(if (i >= t.size) MathProblem.BRACKET else MathProblem.UNFINISHED)
      i++
      return e
    }

    private fun call(name: String): Expr {
      // sin⁻¹(x) is the inverse, not 1 over it.
      val next = t.getOrNull(i)
      if (next is Token.Piece && next.node.kind == MathNode.Kind.POWER && next.node.rows[0].text().replace('-', '−') == "−1" && name in setOf("sin", "cos", "tan")) {
        i++
        return applied { Expr.Call("a$name", it) }
      }
      return applied { Expr.Call(name, it) }
    }

    /** What a function is of: "(…)", or without brackets what's multiplied right after it (sin 2x). A power before that (sin²x) is the whole's. */
    private fun applied(make: (Expr) -> Expr): Expr {
      var exponent: Expr? = null
      val next = t.getOrNull(i)
      if (next is Token.Piece && next.node.kind == MathNode.Kind.POWER) {
        exponent = inner(next.node.rows[0])
        i++
      }
      val e: Expr
      if (sign == "(") {
        i++
        e = make(bracketed())
      } else {
        var of = power()
        while (startsValue() && !startsFunction() && sign != "(") of = Expr.Two('×', of, power())
        e = make(of)
      }
      return if (exponent != null) Expr.Pow(e, exponent) else e
    }

    private fun startsFunction(): Boolean {
      val next = t.getOrNull(i)
      return (next is Token.Name && MathName.function(next.s) != null) || (next is Token.Piece && next.node.kind == MathNode.Kind.LOG)
    }
  }

  private val COMPARE = setOf("<", ">", "≤", "≥")
}

/** The function card's typing: the function so far and where the cursor is. */
class MathEditor(text: String = "") {
  val root: MathRow = MathRow.of(text)

  /** The cursor: in [row], before its node [index]. */
  var row: MathRow = root
    private set

  var index: Int = root.nodes.size
    private set

  val text: String
    get() = root.text()

  fun put(row: MathRow, index: Int) {
    this.row = row
    this.index = index.coerceIn(0, row.nodes.size)
  }

  private val before: MathNode?
    get() = row.nodes.getOrNull(index - 1)

  private val after: MathNode?
    get() = row.nodes.getOrNull(index)

  private fun add(node: MathNode) {
    row.insert(index, node)
    index++
  }

  /** A key that types [s] as it is. A closing bracket already there is stepped over. */
  fun type(s: String) {
    if (s == ")" && after?.symbol == ")") index++ else add(MathNode.symbol(s))
  }

  /** A function's name with its brackets, the cursor between them. */
  fun function(name: String) {
    add(MathNode.symbol(name))
    brackets()
  }

  fun brackets() {
    add(MathNode.symbol("("))
    add(MathNode.symbol(")"))
    index--
  }

  /** A piece with boxes: the cursor goes into its first empty one, or after it. */
  fun piece(node: MathNode) {
    add(node)
    node.rows.firstOrNull { it.isEmpty }?.let { put(it, 0) }
  }

  /** A power of what's before the cursor; with nothing there to raise, of x. */
  fun power(exponent: String = "") {
    if (!endsValue(before)) add(MathNode.symbol("x"))
    piece(MathNode.power(MathRow.of(exponent)))
  }

  /** [number] to the power of a box to fill (eˣ, 10ˣ). */
  fun powerOf(number: String) {
    number.forEach { add(MathNode.symbol(it.toString())) }
    piece(MathNode.power())
  }

  /** A logarithm with its [base] (empty: its box to fill first) and its brackets. */
  fun log(base: String = "") {
    val node = MathNode.log(MathRow.of(base))
    add(node)
    brackets()
    if (base.isEmpty()) put(node.rows[0], 0)
  }

  private fun endsValue(n: MathNode?): Boolean =
    when {
      n == null -> false
      n.kind != MathNode.Kind.SYMBOL -> n.kind != MathNode.Kind.LOG
      else -> n.symbol[0] in '0'..'9' || n.symbol[0] in 'a'..'z' || n.symbol in setOf(".", "π", ")", "!", "%", "°")
    }

  fun backspace() {
    val b = before
    if (b == null) {
      // At the start of a box: an empty piece goes; otherwise on to the box before this one, or out of the piece.
      val piece = row.owner ?: return
      val home = piece.home ?: return
      val k = piece.rows.indexOf(row)
      if (k > 0 && piece.rows.any { !it.isEmpty }) {
        put(piece.rows[k - 1], piece.rows[k - 1].nodes.size)
        return
      }
      val at = home.nodes.indexOf(piece)
      if (piece.rows.all { it.isEmpty }) home.nodes.removeAt(at)
      put(home, at)
      return
    }
    if (b.rows.any { !it.isEmpty }) {
      // Into a piece with something in it, to take that away bit by bit.
      val last = b.rows.last()
      put(last, last.nodes.size)
      return
    }
    row.nodes.removeAt(index - 1)
    index--
    if (b.symbol == "(" && after?.symbol == ")") row.nodes.removeAt(index)
  }

  fun clear() {
    root.nodes.clear()
    put(root, 0)
  }

  /** Puts [text] in place of everything, the cursor at its end. */
  fun replace(text: String) {
    clear()
    MathRow.of(text).nodes.forEach { add(it) }
  }

  fun right() {
    val a = after
    if (a == null) {
      val piece = row.owner ?: return
      val k = piece.rows.indexOf(row)
      if (k + 1 < piece.rows.size) put(piece.rows[k + 1], 0) else piece.home?.let { put(it, it.nodes.indexOf(piece) + 1) }
    } else if (a.rows.isNotEmpty()) put(a.rows[0], 0)
    else index++
  }

  fun left() {
    val b = before
    if (b == null) {
      val piece = row.owner ?: return
      val k = piece.rows.indexOf(row)
      if (k > 0) put(piece.rows[k - 1], piece.rows[k - 1].nodes.size) else piece.home?.let { put(it, it.nodes.indexOf(piece)) }
    } else if (b.rows.isNotEmpty()) put(b.rows.last(), b.rows.last().nodes.size)
    else index--
  }
}
