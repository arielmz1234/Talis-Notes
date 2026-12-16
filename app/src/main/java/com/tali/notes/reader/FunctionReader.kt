package com.tali.notes.reader

import com.tali.notes.geometry.Rect
import com.tali.notes.model.MathReader
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.exp
import kotlin.math.hypot
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt

/** A picture in grey, 0 (black) to 255. */
class Grey(val values: FloatArray, val width: Int, val height: Int)

/**
 * Reads a written or printed function in a picture: the picture is made even (shadows and the paper's
 * own grey taken out), the network finds each symbol with its place, the line it's written on and its
 * size ([FunctionNet]), and from those places the function is put together in the function card's own
 * text: what's small and raised is a power, what's over and under a bar a fraction, what's under a
 * root's bar in the root. If that can't be a function, the likeliest one near it that can is taken.
 *
 * The iPad app has the same in `FunctionReader.swift`: keep the two in step.
 */
class FunctionReader(private val net: FunctionNet) {
  /** One symbol found: what it is, how sure, what else it could be; its sides, the line it's written on and a digit's height there. */
  internal class Symbol(val name: String, val sure: Double, val others: List<Pair<String, Double>>, var left: Double, var top: Double, var right: Double, var bottom: Double, var line: Double, var size: Double) {
    /** What's over a bar or under a root, and what's under the bar. */
    val first = mutableListOf<Symbol>()
    val second = mutableListOf<Symbol>()

    val x
      get() = (left + right) / 2

    val y
      get() = (top + bottom) / 2

    val width
      get() = right - left

    val holds
      get() = name == BAR || name == ROOT

    fun copy(name: String = this.name) = Symbol(name, sure, others, left, top, right, bottom, line, size)
  }

  /** The function in [picture], as the card's text; null when nothing's there. */
  fun read(picture: Grey): String? {
    val (text, sure) = best(picture) ?: return null
    // Something that isn't writing gives a few unsure signs that say nothing.
    return if (sure < SURE && !fits(text)) null else text
  }

  /** What [picture] says, and how sure the symbols are on the whole. */
  private fun best(picture: Grey): Pair<String, Double>? {
    fun sure(of: List<Symbol>) = of.sumOf { it.sure } / of.size
    val w = picture.width
    val h = picture.height
    val s = minOf(WIDE.toDouble() / w, HIGH.toDouble() / h, 4.0)
    val first = look(picture, s)
    if (first.isEmpty()) return null
    val one = reading(first) to sure(first)
    // A second, closer look at just the writing, at the size it reads best.
    val size = first.map { it.size }.sorted()[first.size / 2]
    val l = max(0, (first.minOf { it.left } - 0.3 * size).toInt())
    val t = max(0, (first.minOf { it.top } - 0.3 * size).toInt())
    val r = min(w, ceil(first.maxOf { it.right } + 0.3 * size).toInt())
    val b = min(h, ceil(first.maxOf { it.bottom } + 0.3 * size).toInt())
    if (r - l < 4 || b - t < 4) return one
    val s2 = minOf(WIDE.toDouble() / (r - l), HIGH.toDouble() / (b - t), BEST / size)
    if (abs(ln(s2 / s)) < 0.12 && r - l > 0.9 * w) return one
    val part = Grey(FloatArray((r - l) * (b - t)) { i -> picture.values[(t + i / (r - l)) * w + l + i % (r - l)] }, r - l, b - t)
    val second = look(part, s2)
    if (second.isEmpty()) return one
    val two = reading(second) to sure(second)
    return if (two.first.isNotEmpty() && (fits(two.first) || !fits(one.first))) two else one
  }

  /** Where the writing nearest the middle of a whole [picture] is, in parts of it; null when none's found. */
  fun find(picture: Grey): Rect? {
    val s = min(1.0, FIND / max(picture.width, picture.height).toDouble())
    val found = look(picture, s).filter { it.sure > 0.4 }
    // Put together what's near each other.
    val group = IntArray(found.size) { it }
    fun of(i: Int): Int {
      var k = i
      while (group[k] != k) k = group[k]
      return k
    }
    for (i in found.indices) for (j in 0 until i) {
      val a = found[i]
      val b = found[j]
      val m = min(a.size, b.size) * 1.2
      if (a.left - m < b.right && b.left - m < a.right && a.top - m * 0.5 < b.bottom && b.top - m * 0.5 < a.bottom) group[of(i)] = of(j)
    }
    val cx = picture.width / 2.0
    val cy = picture.height / 2.0
    val best =
      found.indices.groupBy { of(it) }.values.map { g -> g.map { found[it] } }.filter { it.size > 1 }.maxByOrNull { g ->
        val gx = (g.minOf { it.left } + g.maxOf { it.right }) / 2
        val gy = (g.minOf { it.top } + g.maxOf { it.bottom }) / 2
        min(g.sumOf { it.sure }, 12.0) / (1 + 4 * hypot((gx - cx) / picture.width, (gy - cy) / picture.height))
      } ?: return null
    val room = best.map { it.size }.sorted()[best.size / 2] * 0.6
    return Rect(
      ((best.minOf { it.left } - room) / picture.width).toFloat().coerceIn(0f, 1f),
      ((best.minOf { it.top } - room) / picture.height).toFloat().coerceIn(0f, 1f),
      ((best.maxOf { it.right } + room) / picture.width).toFloat().coerceIn(0f, 1f),
      ((best.maxOf { it.bottom } + room) / picture.height).toFloat().coerceIn(0f, 1f),
    )
  }

  // ——— Looking ———

  /** The symbols in [g] seen at [s] times its size, in [g]'s own pixels. */
  private fun look(g: Grey, s: Double): List<Symbol> {
    val small = even(resized(g, max(8, (g.width * s).roundToInt()), max(8, (g.height * s).roundToInt())))
    val w = (small.width + 31) / 32 * 32
    val h = (small.height + 31) / 32 * 32
    val ink = Grey(FloatArray(w * h), w, h)
    for (y in 0 until small.height) small.values.copyInto(ink.values, y * w, y * small.width, (y + 1) * small.width)
    val out = symbols(net.look(ink.values, w, h), ink)
    for (o in out) {
      o.left /= s
      o.top /= s
      o.right /= s
      o.bottom /= s
      o.line /= s
      o.size /= s
    }
    return out
  }

  private fun symbols(seen: FunctionNet.Seen, ink: Grey): List<Symbol> {
    val cls = seen.symbols
    val h = cls.height
    val w = cls.width
    val best = FloatArray(h * w)
    for (c in 0 until cls.channels) for (i in 0 until h * w) best[i] = max(best[i], cls.values[c * h * w + i])
    val out = mutableListOf<Symbol>()
    val near = FloatArray(cls.channels)
    for (y in 0 until h) for (x in 0 until w) {
      val p = best[y * w + x]
      if (p < LEAST) continue
      val ys = max(0, y - 1)..min(h - 1, y + 1)
      val xs = max(0, x - 1)..min(w - 1, x + 1)
      if (ys.any { v -> xs.any { u -> best[v * w + u] > p } }) continue
      // What it is, and what else it could be (that may be strongest a step away).
      var first = 0
      for (c in 0 until cls.channels) {
        if (cls.values[(c * h + y) * w + x] > cls.values[(first * h + y) * w + x]) first = c
        var m = 0f
        for (v in ys) for (u in xs) m = max(m, cls.values[(c * h + v) * w + u])
        near[c] = m
      }
      val others = near.indices.sortedByDescending { near[it] }.take(4).filter { it != first && near[it] > 0.015f }.map { FunctionNet.SYMBOLS[it] to near[it].toDouble() }
      fun place(k: Int) = seen.places.values[(k * h + y) * w + x].toDouble()
      val px = (x + 0.5) * FunctionNet.STRIDE
      val py = (y + 0.5) * FunctionNet.STRIDE
      val size = exp(min(6.0, place(5)))
      out +=
        Symbol(
          FunctionNet.SYMBOLS[first], p.toDouble(), others,
          px - exp(min(7.0, place(0))), py - exp(min(6.0, place(1))), px + exp(min(7.0, place(2))), py + exp(min(6.0, place(3))),
          py + place(4) * size, size,
        )
    }
    out.sortByDescending { it.sure }
    val keep = mutableListOf<Symbol>()
    for (s in out) if (keep.none { same(s, it) }) keep += s
    // Letters seen inside a name that was read whole.
    val words = keep.filter { it.name in WORDS }
    val kept =
      keep.filter { s ->
        s.holds || words.none { w ->
          w !== s && (s.name !in WORDS || s.width < w.width) && w.sure > s.sure * 0.6 && s.x > w.left - 0.1 * w.size && s.x < w.right + 0.05 * w.size && s.y > w.top && s.y < w.bottom && s.size > 0.6 * w.size
        }
      }
    for (s in kept) if (s.holds || s.name == "−") follow(s, ink, keep)
    return kept
  }

  /** Two readings of one piece of ink. */
  private fun same(a: Symbol, b: Symbol): Boolean {
    val iw = min(a.right, b.right) - max(a.left, b.left)
    val ih = min(a.bottom, b.bottom) - max(a.top, b.top)
    if (iw <= 0 || ih <= 0) return false
    val both = iw * ih
    val one = a.width * (a.bottom - a.top)
    val two = b.width * (b.bottom - b.top)
    if (both / (one + two - both) > 0.5) return true
    if (a.holds || b.holds) return false
    val size = min(a.size, b.size)
    return abs(a.x - b.x) < 0.16 * size && abs(a.y - b.y) < 0.2 * size && both > 0.6 * min(one, two)
  }

  /** Where a bar ends, and a root's, is read off the ink: the network only knows roughly. */
  private fun follow(s: Symbol, ink: Grey, all: List<Symbol>) {
    val h = ink.height
    val w = ink.width
    val x0 = if (s.name == ROOT) (s.left * 0.35 + s.right * 0.65).toInt() else s.x.toInt()
    val y0 = if (s.name == ROOT) s.top + 0.06 * s.size else s.y
    val reach = max(3, (0.22 * s.size).toInt())
    fun dark(x: Int, y: Int) = ink.values[y * w + x] > 0.4f

    /** The middle of the ink nearest [y] in column [x], at most [span] away. */
    fun at(x: Int, y: Double, span: Double): Double? {
      val a = max(0, (y - span).toInt())
      val b = min(h - 1, (y + span).toInt())
      var found = -1
      var d = 1e9
      for (v in a..b) if (dark(x, v) && abs(v + 0.5 - y) < d) {
        d = abs(v + 0.5 - y)
        found = v
      }
      if (found < 0) return null
      var up = found
      var down = found
      while (up > 0 && dark(x, up - 1) && found - up < reach) up--
      while (down < h - 1 && dark(x, down + 1) && down - found < reach) down++
      return (up + down + 1) / 2.0
    }

    var startX = -1
    var startY = 0.0
    var k = 0
    search@ while (k < max(4.0, s.width / 4).toInt()) {
      for (x in intArrayOf(x0 + k, x0 - k)) {
        if (x < 0 || x >= w) continue
        startY = at(x, y0, reach.toDouble()) ?: continue
        startX = x
        break@search
      }
      k += 2
    }
    if (startX < 0) return
    fun end(step: Int): Int {
      var x = startX
      var y = startY
      var last = x
      var miss = 0
      while (x + step in 0 until w) {
        x += step
        val v = at(x, y, 2.5)
        if (v == null) {
          if (++miss > 3) break
          continue
        }
        miss = 0
        y += (v - y).coerceIn(-0.8, 0.8) * 0.7
        last = x
      }
      return last
    }
    var l = end(-1).toDouble()
    var r = end(1) + 1.0
    if (s.name == ROOT) {
      if (r > s.left + 0.5 * s.size && abs(r - s.right) < max(0.9 * s.size, 0.45 * s.width)) s.right = r
    } else {
      // A sign beside the bar that touches it isn't part of it.
      for (o in all) {
        if (o === s || o.name !in BESIDE || abs(o.y - s.y) > 0.3 * s.size || o.width > s.width) continue
        if (o.x < s.left + 0.25 * s.size) l = max(l, o.right) else if (o.x > s.right - 0.25 * s.size) r = min(r, o.left)
      }
      if (r - l > 0.5 * s.width && r - l < 2.2 * s.width) {
        val x = s.x
        s.left = min(x, l)
        s.right = max(x, r)
      }
    }
  }

  // ——— Putting it together ———

  /** A row being written: the main one, or ([kind]) a power's or a logarithm's base. */
  private class Level(var line: Double, var size: Double, val kind: String) {
    val out = mutableListOf<String>()
  }

  private fun fits(text: String) = MathReader.read(text).problem == null

  /** What [symbols] say, and if that can't be a function, the likeliest change that makes it one. */
  internal fun reading(symbols: List<Symbol>): String {
    val first = text(symbols)
    if (fits(first)) return first
    class Change(val cost: Double, val of: Symbol, val to: String?)
    val changes = mutableListOf<Change>()
    for (s in symbols) {
      for ((name, p) in s.others) changes += Change(ln(s.sure / p), s, name)
      // Perhaps it's nothing at all.
      if (s.sure < 0.55) changes += Change(0.6 + 2.5 * max(0.0, s.sure - 0.3) / 0.25, s, null)
    }
    changes.sortBy { it.cost }
    val tries = changes.take(24).map { listOf(it) }.toMutableList()
    val few = changes.take(9)
    for (i in few.indices) for (j in i + 1 until few.size) if (few[i].of !== few[j].of) tries += listOf(few[i], few[j])
    tries.sortBy { t -> t.sumOf { it.cost } }
    for (t in tries) {
      val changed = symbols.mapNotNull { s ->
        val c = t.firstOrNull { it.of === s }
        if (c == null) s else c.to?.let { s.copy(it) }
      }
      val text = text(changed)
      if (fits(text)) return text
    }
    return first
  }

  private fun text(found: List<Symbol>): String {
    val symbols = found.map { it.copy() }
    val holders = symbols.filter { it.holds }.sortedBy { it.width }
    val top = mutableListOf<Symbol>()
    for (s in symbols) {
      var home = false
      for (k in holders) {
        if (k === s || (s.holds && k.width <= s.width)) continue
        val side = side(k, s, symbols, holders)
        if (side == 0) continue
        (if (side == 1) k.first else k.second) += s
        home = true
        break
      }
      if (!home) top += s
    }
    return tidy(row(top), true)
  }

  /** Whether [s] is above or below the bar [k], not past its ends. */
  private fun over(k: Symbol, s: Symbol) = (s.x > k.left - 0.12 * k.size && s.x < k.right + 0.12 * k.size) || min(s.right, k.right) - max(s.left, k.left) > 0.45 * s.width

  /** 1: over the bar [k], or under the root; 2: under the bar; 0: neither. */
  private fun side(k: Symbol, s: Symbol, symbols: List<Symbol>, holders: List<Symbol>): Int {
    if (k.name == ROOT) {
      val inside =
        s.x > k.left + min(0.2 * k.size, 0.2 * k.width) && s.x < k.right + 0.08 * k.size && s.y > k.top - 0.1 * k.size && s.y < k.bottom + 0.25 * k.size &&
          s.right > k.left + 0.35 * k.size && s.right < k.right + 0.6 * s.width
      return if (inside) 1 else 0
    }
    val y = k.y
    if (!over(k, s) || s.name == ",") return 0
    // Beside the bar, not over or under it.
    if (s.name in SIGNS && abs(s.y - y) < 0.16 * k.size) return 0
    if (s.name in BRACKETS && min(y - s.top, s.bottom - y) > 0.3 * k.size) return 0
    val up = s.y < y
    // A wider bar (or a root's) between them keeps it.
    for (o in holders) {
      if (o === k || o === s || o.width <= k.width || s.x <= o.left || s.x >= o.right) continue
      val line = if (o.name == BAR) o.y else o.top
      if (min(s.y, y) < line && line < max(s.y, y)) return 0
    }
    // Reached from the bar without a jump: by itself, or over what's nearer.
    var edge = y
    for (o in symbols.filter { it !== k && over(k, it) && it.name != "," && (it.y < y) == up }.sortedBy { abs(it.y - y) }) {
      val gap = if (up) edge - o.bottom else o.top - edge
      if (gap > 0.75 * k.size) return 0
      edge = if (up) min(edge, o.top) else max(edge, o.bottom)
      if (o === s) return if (up) 1 else 2
    }
    return 0
  }

  private fun row(found: List<Symbol>): List<String> {
    if (found.isEmpty()) return emptyList()
    var symbols = found.sortedBy { if (it.holds || it.name in WORDS) it.left else max(it.left, it.x - 0.25 * it.size) }
    // A root's index: small, up at its hook.
    val indexes = HashMap<Symbol, List<Symbol>>()
    for (k in symbols) {
      if (k.name != ROOT) continue
      val small = symbols.filter { it !== k && !it.holds && it.size < 0.78 * k.size && it.line < k.line - 0.2 * k.size && it.x > k.left - 0.9 * k.size && it.x < k.left + 0.45 * k.size }
      fun touches(s: Symbol) = s.right > k.left - 0.16 * k.size
      val index = small.filter { s -> touches(s) || small.any { touches(it) && it.left - s.right < 0.3 * k.size } }
      if (index.isNotEmpty()) indexes[k] = index
    }
    val gone = indexes.values.flatten().toSet()
    symbols = symbols.filter { it !in gone }
    val levels = mutableListOf<Level>()
    fun close() {
      val l = levels.removeAt(levels.lastIndex)
      levels.last().out += l.kind + "{" + tidy(l.out, false) + "}"
    }
    var previous: Symbol? = null
    for (s in symbols) {
      if (levels.isEmpty()) levels += Level(s.line, s.size, "")
      else {
        var at = 0
        var up = ""
        var cost = 1e9
        for ((i, l) in levels.withIndex()) {
          if (i > 0 && s.name == ",") break
          val dy = (s.line - l.line) / l.size
          val q = ln(s.size / l.size)
          var v = 5 * dy * dy + 2.2 * q * q
          if (i < levels.lastIndex && s.name in SIGNS) v += 0.05
          if (l.kind == "_" && s.name == "(") v += 1.0
          if (v < cost) {
            cost = v
            at = i
          }
        }
        val l = levels.last()
        if (raisable(l.out) && s.name !in NEVER_FIRST) {
          val lift = (l.line - s.line) / l.size
          val q = ln(s.size / l.size) + 0.42
          val want = max(0.62, (l.line - previous!!.top) / l.size - 0.35)
          val off = max(0.0, abs(lift - want) - 0.12)
          var v = 3.2 * off * off + 2.2 * q * q
          if (lift > 0.18 && v < cost) {
            cost = v
            up = "^"
          }
          if (l.out.last() == "log") {
            v = 4 * max(0.0, abs(lift + 0.27) - 0.1).pow(2) + 2.2 * q * q
            if (lift < -0.05 && v < cost) up = "_"
          }
        }
        if (up.isEmpty()) while (levels.size > at + 1) close() else levels += Level(s.line, s.size, up)
      }
      val l = levels.last()
      if (s.name !in TINY) {
        // The line drifts along a tilted page.
        l.line = l.line * 0.35 + s.line * 0.65
        l.size = l.size * 0.7 + s.size * 0.3
      }
      l.out += piece(s, indexes[s])
      previous = s
    }
    while (levels.size > 1) close()
    return levels[0].out
  }

  /** Whether a power can sit on what was last written. */
  private fun raisable(out: List<String>): Boolean {
    val c = out.lastOrNull()?.takeIf { it.isNotEmpty() } ?: return false
    return c.takeLast(1) !in SIGNS && c != "(" && c != "," && c != "." && !c.startsWith("^")
  }

  private fun piece(s: Symbol, index: List<Symbol>?): String =
    when (s.name) {
      BAR -> {
        val a = tidy(row(s.first), false)
        val b = tidy(row(s.second), false)
        if (a.isNotEmpty() && b.isNotEmpty()) "\\f{$a}{$b}" else a.ifEmpty { b }.ifEmpty { "−" }
      }
      ROOT -> "\\r{" + (index?.let { tidy(row(it), false) } ?: "") + "}{" + tidy(row(s.first), false) + "}"
      else -> s.name
    }

  companion object {
    private const val BAR = "frac"
    private const val ROOT = "√"
    private const val LEAST = 0.3f

    /** Less sure than this on average, and not a function: there's no function in the picture. */
    private const val SURE = 0.7

    /** The size the network was trained at, and how tall a digit reads best. */
    private const val WIDE = 640
    private const val HIGH = 160
    private const val BEST = 56.0

    /** How large a whole photo is looked at to find the writing in it. */
    private const val FIND = 800

    private val WORDS = setOf("sin", "cos", "tan", "cot", "sec", "csc", "ln", "log", "arc", "exp")
    private val TRIG = setOf("sin", "cos", "tan")
    private val SIGNS = setOf("+", "−", "=", "×", "·", "÷", "/", "<", ">", "≤", "≥")
    private val BESIDE = setOf("+", "=", "−", "·", "×", "÷")
    private val BRACKETS = setOf("(", ")", "|")
    private val NEVER_FIRST = setOf("+", "=", "×", "÷", "/", "<", ">", "≤", "≥", ",", ")", "·", "%", "°", "!")
    private val TINY = setOf("·", ".", ",", "°")

    /** Pieces to the card's own text. */
    internal fun tidy(pieces: List<String>, main: Boolean): String {
      val out = pieces.toMutableList()
      if (main && out.size > 2 && out[0] in setOf("x", "y", "4", "9", "g") && out[1] == "=") out[0] = "y"
      // Only x goes into these functions: a y further on is a quickly written x.
      val led = main && out.size > 1 && out[0] == "y" && out[1] == "="
      for (i in out.indices) if (out[i] == "y" && !(led && i == 0)) out[i] = "x"
      // The card knows f(x).
      if (main && out.size > 4 && out[0] in setOf("g", "h") && out.subList(1, 5) == listOf("(", "x", ")", "=")) out[0] = "f"
      // Upright lines in pairs are an absolute value.
      val bars = out.indices.filter { out[it] == "|" }.toMutableList()
      if (bars.size % 2 == 1) out[bars.removeAt(bars.lastIndex)] = "1"
      for (pair in bars.chunked(2).reversed()) {
        val (a, b) = pair
        val inner = out.subList(a + 1, b).joinToString("")
        if (inner.isNotEmpty()) {
          out.subList(a, b + 1).clear()
          out.add(a, "\\a{$inner}")
        }
      }
      var i = 0
      while (i < out.size) {
        val c = out[i]
        val next = out.getOrNull(i + 1)
        when {
          c == "arc" && next in TRIG -> {
            out[i] = "a$next"
            out.removeAt(i + 1)
          }
          c in TRIG && next == "^{−1}" -> {
            out[i] = "a$c"
            out.removeAt(i + 1)
          }
          c == "log" && next != null && next.startsWith("_{") -> {
            out[i] = "\\l" + next.drop(1)
            out.removeAt(i + 1)
          }
          c.startsWith("_{") -> out[i] = c.drop(2).dropLast(1)
          c == "." && !(next != null && next.length == 1 && next[0].isDigit()) -> out[i] = "·"
        }
        i++
      }
      if (out.lastOrNull() == "·") out.removeAt(out.lastIndex)
      return out.joinToString("")
    }

    // ——— The picture ———

    /** How much each of [n] old pixels gives each of [m] new ones: their average going down, straight lines between them going up. */
    private fun shares(n: Int, m: Int): List<Pair<Int, FloatArray>> {
      val s = n.toDouble() / m
      return List(m) { i ->
        if (s >= 1) {
          val a = i * s
          val b = (i + 1) * s
          val from = a.toInt()
          val to = min(n, ceil(b).toInt())
          from to FloatArray(max(1, to - from)) { k -> ((min(b, from + k + 1.0) - max(a, (from + k).toDouble())) / s).toFloat() }
        } else {
          val c = ((i + 0.5) * s - 0.5).coerceIn(0.0, n - 1.0)
          val k = c.toInt()
          val f = (c - k).toFloat()
          if (k + 1 < n) k to floatArrayOf(1 - f, f) else k to floatArrayOf(1f)
        }
      }
    }

    internal fun resized(g: Grey, width: Int, height: Int): Grey {
      val across = shares(g.width, width)
      val down = shares(g.height, height)
      val lines = FloatArray(width * g.height)
      for (y in 0 until g.height) for (x in 0 until width) {
        val (from, part) = across[x]
        var v = 0f
        for (k in part.indices) v += g.values[y * g.width + from + k] * part[k]
        lines[y * width + x] = v
      }
      val out = FloatArray(width * height)
      for (y in 0 until height) {
        val (from, part) = down[y]
        for (k in part.indices) for (x in 0 until width) out[y * width + x] += lines[(from + k) * width + x] * part[k]
      }
      return Grey(out, width, height)
    }

    /** Paper to 0, the darkest writing to 1, shadows gone; light writing on a dark board turned round. */
    internal fun even(g: Grey): Grey {
      val w = g.width
      val h = g.height
      val sorted = g.values.copyOf().also { it.sort() }
      val middle = (sorted[(sorted.size - 1) / 2] + sorted[sorted.size / 2]) / 2
      val v = if (middle < 100f) FloatArray(g.values.size) { 255f - g.values[it] } else g.values
      val gw = (w + CELL - 1) / CELL
      val gh = (h + CELL - 1) / CELL
      var paper = FloatArray(gw * gh)
      for (cy in 0 until gh) for (cx in 0 until gw) {
        val cell = ArrayList<Float>(CELL * CELL)
        for (y in cy * CELL until min(h, (cy + 1) * CELL)) for (x in cx * CELL until min(w, (cx + 1) * CELL)) cell += v[y * w + x]
        cell.sort()
        paper[cy * gw + cx] = cell[(cell.size * 0.8).toInt()]
      }
      // A cell that's nearly all writing takes its neighbours' paper.
      for (largest in listOf(true, false)) {
        val from = paper
        paper = FloatArray(gw * gh) { i ->
          var out = 0f
          for (dy in -1..1) for (dx in -1..1) {
            val p = from[(i / gw + dy).coerceIn(0, gh - 1) * gw + (i % gw + dx).coerceIn(0, gw - 1)]
            out = if (largest) max(out, p) else out + p / 9f
          }
          out
        }
      }
      val ink = FloatArray(w * h)
      for (y in 0 until h) {
        val fy = ((y + 0.5f) / CELL - 0.5f).coerceIn(0f, gh - 1f)
        val y0 = fy.toInt()
        val y1 = min(y0 + 1, gh - 1)
        val ty = fy - y0
        for (x in 0 until w) {
          val fx = ((x + 0.5f) / CELL - 0.5f).coerceIn(0f, gw - 1f)
          val x0 = fx.toInt()
          val x1 = min(x0 + 1, gw - 1)
          val tx = fx - x0
          val p = (paper[y0 * gw + x0] * (1 - tx) + paper[y0 * gw + x1] * tx) * (1 - ty) + (paper[y1 * gw + x0] * (1 - tx) + paper[y1 * gw + x1] * tx) * ty
          ink[y * w + x] = (1 - v[y * w + x] / max(p, 1f)).coerceIn(0f, 1f)
        }
      }
      val dark = ink.copyOf().also { it.sort() }
      val top = max(dark[(ink.size * 0.985).toInt()], 0.12f)
      for (i in ink.indices) ink[i] = min(1f, ink[i] / top)
      return Grey(ink, w, h)
    }

    private const val CELL = 16
  }
}
