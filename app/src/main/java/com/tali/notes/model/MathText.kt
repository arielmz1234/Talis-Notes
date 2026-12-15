package com.tali.notes.model

import com.tali.notes.geometry.Pt
import com.tali.notes.geometry.Rect
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.sin

/**
 * A function written out in lines, like the lettering on a drawing: on the page above a custom
 * function's axes, on the Functions tiles, and in the card where it's typed. Being lines, it's
 * drawn with the shape's own pen and is the same on every device and in PDFs.
 *
 * Sizes are in heights of a digit; y goes down from the line it's written on. The iPad app has the
 * same in `MathText.swift`: keep the two in step.
 */
class MathText private constructor(
  val width: Float,
  /** How far it reaches above and below the line it's written on (both positive). */
  val above: Float,
  val below: Float,
  val lines: List<List<Pt>>,
  /** The empty boxes still to fill. */
  val boxes: List<Rect>,
  val carets: List<Caret>,
) {
  /** A place the cursor can be: in [row], before its node [index]. */
  class Caret(val row: MathRow, val index: Int, val x: Float, val top: Float, val bottom: Float)

  fun caret(row: MathRow, index: Int): Caret? = carets.firstOrNull { it.row === row && it.index == index }

  /** The cursor's place nearest to [p]. */
  fun nearest(p: Pt): Caret? =
    carets.minByOrNull { c ->
      val dy = if (p.y < c.top) c.top - p.y else if (p.y > c.bottom) p.y - c.bottom else 0f
      val dx = p.x - c.x
      // A small box (a power's) wins over the row round it when the finger is on it.
      dx * dx + dy * dy * 4f + (c.bottom - c.top) * 0.01f
    }

  private fun placed(dx: Float, dy: Float, s: Float = 1f): MathText {
    fun p(q: Pt) = Pt(q.x * s + dx, q.y * s + dy)
    return MathText(
      width * s, above * s - dy, below * s + dy, lines.map { it.map(::p) },
      boxes.map { Rect(it.left * s + dx, it.top * s + dy, it.right * s + dx, it.bottom * s + dy) },
      carets.map { Caret(it.row, it.index, it.x * s + dx, it.top * s + dy, it.bottom * s + dy) },
    )
  }

  private class Glyph(val width: Float, val lines: List<List<Pt>>)

  companion object {
    /** A power is this big beside what it belongs to. */
    private const val SMALL = 0.66f
    private const val GAP = 0.14f
    private const val BOX = 0.62f

    fun of(text: String): MathText = of(MathRow.of(text))

    fun of(row: MathRow): MathText {
      if (row.isEmpty) {
        val box = Rect(0f, -BOX - 0.14f, BOX * 0.86f, 0f)
        return MathText(box.width, 0.8f, 0.1f, emptyList(), listOf(box), listOf(Caret(row, 0, box.width / 2f, -0.72f, -0.04f)))
      }
      val lines = mutableListOf<List<Pt>>()
      val boxes = mutableListOf<Rect>()
      val carets = mutableListOf<Caret>()
      var x = 0f
      var above = 1f
      var below = 0.1f
      // How high what's just been written reaches: a power sits on its shoulder.
      var lastAbove = 0f

      fun add(t: MathText, at: Float, dy: Float = 0f, s: Float = 1f) {
        val q = t.placed(at, dy, s)
        lines += q.lines
        boxes += q.boxes
        carets += q.carets
        above = max(above, q.above)
        below = max(below, q.below)
      }

      fun caretHere(i: Int, at: Float) {
        carets += Caret(row, i, at, -1.04f, 0.16f)
      }

      row.nodes.forEachIndexed { i, n ->
        val previous = row.nodes.getOrNull(i - 1)
        when (n.kind) {
          MathNode.Kind.SYMBOL -> {
            // Signs between two things get room; a minus in front of one doesn't.
            val between = n.symbol in SPACED && previous != null && !(previous.kind == MathNode.Kind.SYMBOL && (previous.symbol in SPACED || previous.symbol == "(" || previous.symbol == ","))
            val room = if (between) 0.22f else 0f
            // "sin 2x" without brackets keeps its name apart from what follows; so does a comma.
            val apart = previous?.kind == MathNode.Kind.SYMBOL && ((previous.symbol.length > 1 && n.symbol != "(") || previous.symbol == ",")
            x += room + if (apart) 0.24f else 0f
            caretHere(i, x - if (i == 0) GAP * 0.8f else (GAP + room) / 2f)
            val tall = if (n.symbol == "(" || n.symbol == ")") bracketReach(row, i) else null
            if (tall != null && (tall.first > 1.15f || tall.second > 0.3f)) {
              val w = 0.2f + 0.05f * (tall.first + tall.second)
              val top = -tall.first - 0.06f
              val bottom = tall.second + 0.06f
              val bow = curve(Pt(w, top), Pt(-w * 0.25f, top * 0.68f + bottom * 0.32f), Pt(-w * 0.25f, top * 0.32f + bottom * 0.68f), Pt(w, bottom))
              lines += bow.map { p -> if (n.symbol == "(") Pt(x + p.x, p.y) else Pt(x + w - p.x, p.y) }
              above = max(above, -top)
              below = max(below, bottom)
              x += w + GAP
              lastAbove = -top
            } else {
              val inverse = INVERSE[n.symbol]
              val word = word(inverse ?: n.symbol)
              add(word, x)
              x += word.width + GAP
              if (inverse != null) {
                // sin⁻¹, written as its key shows it.
                val up = word("−1")
                add(up, x - GAP * 0.3f, -0.55f, 0.56f)
                x += up.width * 0.56f + GAP * 0.7f
              }
              lastAbove = if (n.symbol in LOW) 0.66f else 1f
            }
            x += room
          }
          MathNode.Kind.POWER -> {
            caretHere(i, x - GAP / 2f)
            val t = of(n.rows[0])
            // Its foot a little above the middle of what it raises.
            val lift = max(lastAbove, 0.66f) - 0.24f + (t.below - 0.1f) * SMALL
            add(t, x, -lift, SMALL)
            x += t.width * SMALL + GAP
            lastAbove = lift + t.above * SMALL
          }
          MathNode.Kind.FRACTION -> {
            caretHere(i, x - GAP / 2f)
            val top = of(n.rows[0])
            val bottom = of(n.rows[1])
            val s = 0.82f
            val w = max(top.width, bottom.width) * s + 0.24f
            val mid = -0.42f
            x += 0.06f
            add(top, x + (w - top.width * s) / 2f, mid - 0.14f - top.below * s, s)
            add(bottom, x + (w - bottom.width * s) / 2f, mid + 0.22f + bottom.above * s, s)
            lines += listOf(Pt(x, mid), Pt(x + w, mid))
            x += w + GAP + 0.06f
            lastAbove = -mid + 0.14f + (top.above + top.below) * s
          }
          MathNode.Kind.ROOT, MathNode.Kind.NTH_ROOT -> {
            caretHere(i, x - GAP / 2f)
            val body = of(n.rows.last())
            val top = -(max(body.above, 1f) + 0.2f)
            val bottom = max(body.below, 0.1f)
            if (n.kind == MathNode.Kind.NTH_ROOT) {
              val index = of(n.rows[0])
              val s = 0.5f
              add(index, x, -0.62f - index.below * s, s)
              x += max(index.width * s - 0.12f, 0f)
            }
            lines += listOf(Pt(x, -0.4f), Pt(x + 0.12f, -0.48f), Pt(x + 0.3f, bottom), Pt(x + 0.52f, top), Pt(x + 0.72f + body.width, top))
            above = max(above, -top)
            below = max(below, bottom)
            add(body, x + 0.66f)
            x += 0.72f + body.width + GAP
            lastAbove = -top
          }
          MathNode.Kind.ABS -> {
            caretHere(i, x - GAP / 2f)
            val body = of(n.rows[0])
            val top = -max(body.above, 1f) - 0.06f
            val bottom = max(body.below, 0.1f) + 0.04f
            x += 0.06f
            lines += listOf(Pt(x, top), Pt(x, bottom))
            add(body, x + 0.2f)
            x += 0.4f + body.width
            lines += listOf(Pt(x, top), Pt(x, bottom))
            above = max(above, -top)
            below = max(below, bottom)
            x += 0.06f + GAP
            lastAbove = -top
          }
          MathNode.Kind.LOG -> {
            caretHere(i, x - GAP / 2f)
            val word = word("log")
            add(word, x)
            x += word.width + GAP * 0.7f
            val base = of(n.rows[0])
            val s = 0.56f
            add(base, x, 0.3f, s)
            x += base.width * s + GAP
            lastAbove = 1f
          }
        }
      }
      x -= GAP
      caretHere(row.nodes.size, x + GAP * 0.8f)
      return MathText(x, above, below, lines, boxes, carets)
    }

    private val SPACED = setOf("+", "−", "-", "×", "÷", "=", "<", ">", "≤", "≥", "·")
    private val LOW = setOf("x", "e", "π", "a", "c", "m", "n", "o", "r", "s", "u", "v", "w", "z", "y", "p", "q", "g")
    private val INVERSE = mapOf("asin" to "sin", "acos" to "cos", "atan" to "tan", "arcsin" to "sin", "arccos" to "cos", "arctan" to "tan")

    /** How far what's between the bracket at [at] and its other half reaches above and below; null when there are only letters. */
    private fun bracketReach(row: MathRow, at: Int): Pair<Float, Float>? {
      val step = if (row.nodes[at].symbol == "(") 1 else -1
      val alone = MathRow()
      var depth = 0
      var i = at
      while (i in row.nodes.indices) {
        val s = row.nodes[i].symbol
        if (s == "(") depth++
        if (s == ")") depth--
        if (depth == 0) break
        if (i != at) alone.nodes.add(if (step > 0) alone.nodes.size else 0, row.nodes[i])
        i += step
      }
      if (alone.nodes.none { it.rows.isNotEmpty() }) return null
      return of(alone).let { it.above to it.below }
    }

    private fun word(s: String): MathText {
      val lines = mutableListOf<List<Pt>>()
      var x = 0f
      for (ch in if (s == "pi") "π" else s) {
        val g = glyph(ch) ?: continue
        g.lines.forEach { l -> lines += l.map { Pt(x + it.x, it.y) } }
        x += g.width + GAP
      }
      return MathText((x - GAP).coerceAtLeast(0f), 1f, 0.1f, lines, emptyList(), emptyList())
    }

    private val made = HashMap<Char, Glyph?>()

    @Synchronized private fun glyph(c: Char): Glyph? = made.getOrPut(c) { GLYPHS[if (c == '-') '−' else c]?.let(::parse) }

    private fun curve(a: Pt, b: Pt, c: Pt, d: Pt, n: Int = 12): List<Pt> =
      (0..n).map { i ->
        val t = i / n.toFloat()
        val u = 1f - t
        a * (u * u * u) + b * (3f * u * u * t) + c * (3f * u * t * t) + d * (t * t * t)
      }

    /**
     * A letter from its line in [GLYPHS]: "width; …" in hundredths, y up, with M x y (the pen goes
     * down), L x y, C (a curve: two pulls and an end) and A cx cy rx ry from to (part of an
     * ellipse, in degrees).
     */
    private fun parse(s: String): Glyph {
      val t = s.substringAfter(';').trim().split(' ')
      val lines = mutableListOf<MutableList<Pt>>()
      var i = 0
      fun num() = t[++i].toFloat() / 100f
      fun pt(): Pt {
        val x = num()
        return Pt(x, -num())
      }
      while (i < t.size) {
        when (t[i]) {
          "M" -> lines.add(mutableListOf(pt()))
          "L" -> lines.last().add(pt())
          "C" -> {
            val from = lines.last().last()
            val p = pt()
            val q = pt()
            lines.last().addAll(curve(from, p, q, pt()).drop(1))
          }
          "A" -> {
            val c = pt()
            val rx = num()
            val ry = num()
            val from = num() * 100f
            val to = num() * 100f
            val n = max(8, (abs(to - from) / 12f).toInt())
            val arc =
              (0..n).map { k ->
                val a = (from + (to - from) * k / n) * (PI / 180).toFloat()
                Pt(c.x + rx * cos(a), c.y - ry * sin(a))
              }
            // Carries on from the line before when it starts where that ended.
            if (lines.isNotEmpty() && lines.last().last().dist(arc[0]) < 0.03f) lines.last().addAll(arc.drop(1)) else lines.add(arc.toMutableList())
          }
        }
        i++
      }
      return Glyph(s.substringBefore(';').trim().toFloat() / 100f, lines)
    }

    private val GLYPHS: Map<Char, String> =
      mapOf(
        '0' to "58; A 29 50 29 50 90 450",
        '1' to "32; M 2 80 L 26 100 L 26 0",
        '2' to "56; A 28 72 26 28 165 -35 L 0 0 L 56 0",
        '3' to "56; A 27 76 24 24 150 -90 A 27 26 29 26 90 -150",
        '4' to "58; M 44 0 L 44 100 L 0 30 L 58 30",
        '5' to "56; M 51 100 L 9 100 L 5 55 A 27 33 29 33 139 -145",
        '6' to "56; M 46 100 C 20 90 0 62 0 32 A 28 32 28 32 180 540",
        '7' to "54; M 0 100 L 54 100 L 18 0",
        '8' to "56; A 28 76 23 24 -90 270 A 28 26 28 26 90 450",
        '9' to "56; M 10 0 C 36 10 56 38 56 68 A 28 68 28 32 0 360",
        '.' to "8; M 4 0 L 4 5",
        ',' to "10; M 8 6 L 2 -18",
        'a' to "50; A 25 33 25 33 0 360 M 50 66 L 50 0",
        'b' to "50; M 0 100 L 0 0 M 50 33 A 25 33 25 33 0 360",
        'c' to "46; A 27 33 27 33 48 312",
        'd' to "50; A 25 33 25 33 0 360 M 50 100 L 50 0",
        'e' to "50; M 1 36 L 49 36 A 25 33 25 33 6 318",
        'f' to "32; M 32 97 C 20 103 12 95 12 80 L 12 0 M 0 62 L 28 62",
        'g' to "50; A 25 33 25 33 0 360 M 50 66 L 50 -8 C 50 -36 14 -38 5 -22",
        'h' to "46; M 0 100 L 0 0 M 0 38 C 2 74 46 78 46 42 L 46 0",
        'i' to "6; M 3 66 L 3 0 M 3 88 L 3 93",
        'j' to "16; M 13 66 L 13 -14 C 13 -30 4 -34 -2 -30 M 13 88 L 13 93",
        'k' to "44; M 0 100 L 0 0 M 40 66 L 0 24 M 15 40 L 44 0",
        'l' to "16; M 3 100 L 3 14 C 3 3 8 -1 16 1",
        'm' to "72; M 0 66 L 0 0 M 0 40 C 2 74 36 76 36 44 L 36 0 M 36 40 C 38 74 72 76 72 44 L 72 0",
        'n' to "46; M 0 66 L 0 0 M 0 38 C 2 74 46 78 46 42 L 46 0",
        'o' to "54; A 27 33 27 33 90 450",
        'p' to "50; M 0 66 L 0 -34 M 50 33 A 25 33 25 33 0 360",
        'q' to "50; A 25 33 25 33 0 360 M 50 66 L 50 -34",
        'r' to "30; M 0 66 L 0 0 M 0 38 C 4 58 14 68 30 64",
        's' to "42; M 39 56 C 30 70 2 70 2 50 C 2 31 42 36 42 16 C 42 -5 8 -5 0 11",
        't' to "32; M 13 90 L 13 16 C 13 1 22 -2 32 3 M 0 64 L 30 64",
        'u' to "46; M 0 66 L 0 24 C 0 -10 44 -8 46 28 M 46 66 L 46 0",
        'v' to "46; M 0 66 L 23 0 L 46 66",
        'w' to "70; M 0 66 L 17 0 L 35 60 L 53 0 L 70 66",
        'x' to "50; M 1 59 C 12 72 19 64 25 33 C 31 2 38 -6 50 8 M 49 64 C 38 66 31 50 25 33 C 19 16 12 0 0 2",
        'y' to "46; M 0 66 L 24 4 M 46 66 L 16 -20 C 12 -32 4 -35 -2 -32",
        'z' to "46; M 0 66 L 45 66 L 0 0 L 46 0",
        'π' to "60; M 0 52 C 4 62 8 63 16 63 L 60 63 M 20 63 C 20 36 16 10 6 1 M 42 63 L 42 16 C 42 2 50 -2 58 5",
        '+' to "54; M 0 42 L 54 42 M 27 15 L 27 69",
        '−' to "50; M 0 42 L 50 42",
        '×' to "44; M 1 21 L 43 63 M 1 63 L 43 21",
        '·' to "8; M 4 40 L 4 45",
        '÷' to "54; M 0 42 L 54 42 M 27 65 L 27 70 M 27 14 L 27 19",
        '/' to "38; M 0 -8 L 38 106",
        '=' to "54; M 0 54 L 54 54 M 0 30 L 54 30",
        '<' to "50; M 50 70 L 2 42 L 50 14",
        '>' to "50; M 0 70 L 48 42 L 0 14",
        '≤' to "50; M 50 78 L 2 52 L 50 26 M 2 8 L 50 8",
        '≥' to "50; M 0 78 L 48 52 L 0 26 M 0 8 L 48 8",
        '(' to "22; M 22 110 C -5 76 -5 16 22 -18",
        ')' to "22; M 0 110 C 27 76 27 16 0 -18",
        '!' to "8; M 4 100 L 4 28 M 4 0 L 4 5",
        '%' to "76; A 15 79 15 21 0 360 M 64 100 L 12 0 M 76 21 A 61 21 15 21 0 360",
        '°' to "26; A 13 86 13 14 0 360",
      )
  }
}
