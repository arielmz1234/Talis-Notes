package com.tali.notes.model

import com.tali.notes.geometry.Affine
import com.tali.notes.geometry.Pt
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/**
 * A table: columns [cols] wide and rows [rows] tall, in its own frame from its top-left corner, put
 * on the page by [place]. The filled cells' colours are in [fills], row by row (0 = no fill; empty
 * when nothing is filled).
 *
 * Its dots, in this order: one for each column's right-hand line, along the top; one for each row's
 * bottom line, down the left side; then the two + dots, in the middle of the right side and of the
 * bottom. A line inside the table moves between its neighbours and an outside one makes the last
 * column or row bigger or smaller, so nothing else in the table moves away from what's written in
 * it. A + dot pulled outwards adds columns or rows there and pushed back in takes them away.
 *
 * Merged cells are [merges]: each a rectangle of cells, `[row, column, rows, columns]`, drawn as one
 * cell (the lines inside it hidden, one fill). The eraser rubbed along a line inside the table merges
 * the cells either side ([rubbed], [mergedAcross]); a straight line drawn along a hidden line splits
 * the merged cell there again ([splitAlong]). Merges are always rectangles: merging two cells that
 * would leave another shape takes in whatever makes it a rectangle, as spreadsheets do.
 * The iPad app's TableShape.swift has the same rules.
 */
@Serializable
@SerialName("table")
data class TableShape(
  val place: Affine,
  val cols: List<Float>,
  val rows: List<Float>,
  val fills: List<Int> = emptyList(),
  val merges: List<List<Int>> = emptyList(),
) : ShapeGeometry {
  val width: Float
    get() = cols.sum()

  val height: Float
    get() = rows.sum()

  val addColumns: Int
    get() = cols.size + rows.size

  val addRows: Int
    get() = cols.size + rows.size + 1

  private fun at(x: Float, y: Float) = place.apply(Pt(x, y))

  /** The outside first (one closed line, so its corners are sharp), then the lines inside it. */
  override fun paths(penSize: Float): List<List<Pt>> {
    val w = width
    val h = height
    val out = mutableListOf(listOf(at(0f, 0f), at(w, 0f), at(w, h), at(0f, h), at(0f, 0f)))
    val xs = edges(cols)
    val ys = edges(rows)
    // Each line inside, in stretches where no merged cell hides it.
    for (i in 0 until cols.size - 1) runs(rows.size) { r -> !hidesColumnLine(i, r) }.forEach { (a, b) -> out += listOf(at(xs[i + 1], ys[a]), at(xs[i + 1], ys[b])) }
    for (i in 0 until rows.size - 1) runs(cols.size) { c -> !hidesRowLine(i, c) }.forEach { (a, b) -> out += listOf(at(xs[a], ys[i + 1]), at(xs[b], ys[i + 1])) }
    return out
  }

  /** The table's outside, on the page: its four corners. */
  fun corners(): List<Pt> = listOf(at(0f, 0f), at(width, 0f), at(width, height), at(0f, height))

  /** The merged cell holding row [r], column [c] as `[row, column, rows, columns]`; a cell of its own is 1 × 1. */
  fun region(r: Int, c: Int): List<Int> = merges.firstOrNull { inside(it, r, c) } ?: listOf(r, c, 1, 1)

  /** Whether the line between columns [i] and i + 1 is hidden in row [r] (inside a merged cell). */
  fun hidesColumnLine(i: Int, r: Int) = merges.any { inside(it, r, i) && inside(it, r, i + 1) }

  /** Whether the line between rows [i] and i + 1 is hidden in column [c]. */
  fun hidesRowLine(i: Int, c: Int) = merges.any { inside(it, i, c) && inside(it, i + 1, c) }

  /**
   * The eraser moved from [a] to [b] (page units) with [reach] each side: for each stretch of a line
   * inside the table it went *along* (within about 30 degrees of the line, close to it all the way),
   * how far along it, in the table's own units. Crossing a line counts for nothing, so rubbing out
   * writing in a cell never merges it. Keys are `"v:i:r"` (the line after column i, in row r) and
   * `"h:i:c"` (the line under row i, in column c).
   */
  fun rubbed(a: Pt, b: Pt, reach: Float): Map<String, Float> {
    val inv = place.inverse() ?: return emptyMap()
    val p = inv.apply(a)
    val q = inv.apply(b)
    val s = place.scaleFactor().coerceAtLeast(1e-3f)
    val near = reach / s
    val dx = q.x - p.x
    val dy = q.y - p.y
    val len = sqrt(dx * dx + dy * dy)
    if (len < 1e-3f) return emptyMap()
    val out = HashMap<String, Float>()
    val xs = edges(cols)
    val ys = edges(rows)
    // Along a column line: mostly up and down.
    if (abs(dx) <= abs(dy) * ALONG) {
      for (i in 0 until cols.size - 1) {
        val x = xs[i + 1]
        if (abs(p.x - x) > near || abs(q.x - x) > near) continue
        for (r in rows.indices) {
          if (hidesColumnLine(i, r)) continue
          val got = overlap(min(p.y, q.y), max(p.y, q.y), ys[r], ys[r + 1])
          if (got > 0f) out["v:$i:$r"] = got
        }
      }
    }
    if (abs(dy) <= abs(dx) * ALONG) {
      for (i in 0 until rows.size - 1) {
        val y = ys[i + 1]
        if (abs(p.y - y) > near || abs(q.y - y) > near) continue
        for (c in cols.indices) {
          if (hidesRowLine(i, c)) continue
          val got = overlap(min(p.x, q.x), max(p.x, q.x), xs[c], xs[c + 1])
          if (got > 0f) out["h:$i:$c"] = got
        }
      }
    }
    return out
  }

  /** How far the eraser has to go along the stretch [key] (table units) before it merges the cells either side. */
  fun rubNeeded(key: String): Float {
    val (kind, i, j) = key.split(":").let { Triple(it[0], it[1].toInt(), it[2].toInt()) }
    val size = if (kind == "v") rows.getOrElse(j) { 0f } else cols.getOrElse(j) { 0f }
    val s = place.scaleFactor().coerceAtLeast(1e-3f)
    return min(size * RUB_SHARE, RUB_MOST / s)
  }

  /** The cells either side of the stretch [key] merged into one rectangle (null if it's already hidden or isn't a line inside). */
  fun mergedAcross(key: String): TableShape? {
    val parts = key.split(":")
    if (parts.size != 3) return null
    val i = parts[1].toIntOrNull() ?: return null
    val j = parts[2].toIntOrNull() ?: return null
    val (a, b) = when (parts[0]) {
      "v" -> if (i in 0 until cols.size - 1 && j in rows.indices && !hidesColumnLine(i, j)) (j to i) to (j to i + 1) else return null
      "h" -> if (i in 0 until rows.size - 1 && j in cols.indices && !hidesRowLine(i, j)) (i to j) to (i + 1 to j) else return null
      else -> return null
    }
    return merged(region(a.first, a.second), region(b.first, b.second))
  }

  /** [x] and [y] merged, with whatever else it takes to make one rectangle. */
  private fun merged(x: List<Int>, y: List<Int>): TableShape {
    var r0 = min(x[0], y[0])
    var c0 = min(x[1], y[1])
    var r1 = max(x[0] + x[2], y[0] + y[2])
    var c1 = max(x[1] + x[3], y[1] + y[3])
    // Grow until no merged cell sticks out of it.
    while (true) {
      val out = merges.firstOrNull { m -> m[0] < r1 && m[0] + m[2] > r0 && m[1] < c1 && m[1] + m[3] > c0 && (m[0] < r0 || m[1] < c0 || m[0] + m[2] > r1 || m[1] + m[3] > c1) } ?: break
      r0 = min(r0, out[0])
      c0 = min(c0, out[1])
      r1 = max(r1, out[0] + out[2])
      c1 = max(c1, out[1] + out[3])
    }
    val box = listOf(r0, c0, r1 - r0, c1 - c0)
    val kept = merges.filterNot { m -> m[0] >= r0 && m[1] >= c0 && m[0] + m[2] <= r1 && m[1] + m[3] <= c1 }
    // One colour for the whole cell: its top-left's, or the first colour in it.
    val colour = fill(r0, c0).takeIf { it != 0 } ?: (r0 until r1).flatMap { r -> (c0 until c1).map { c -> fill(r, c) } }.firstOrNull { it != 0 } ?: 0
    val cells = List(rows.size * cols.size) { k -> val r = k / cols.size; val c = k % cols.size; if (r in r0 until r1 && c in c0 until c1) colour else fill(r, c) }
    return copy(merges = kept + listOf(box), fills = tidy(cells))
  }

  /**
   * A straight line drawn along [pts] (page units) that runs along a hidden line inside a merged
   * cell, most of the way across it, splits that cell there; null if it doesn't. [reach]: how far
   * from the hidden line the drawing may wander, in page units.
   */
  fun splitAlong(pts: List<Pt>, reach: Float): TableShape? {
    if (merges.isEmpty() || pts.size < 2) return null
    val inv = place.inverse() ?: return null
    val q = pts.map { inv.apply(it) }
    val near = reach / place.scaleFactor().coerceAtLeast(1e-3f)
    val xs = edges(cols)
    val ys = edges(rows)
    val minX = q.minOf { it.x }
    val maxX = q.maxOf { it.x }
    val minY = q.minOf { it.y }
    val maxY = q.maxOf { it.y }
    for (m in merges) {
      val top = ys[m[0]]
      val bottom = ys[m[0] + m[2]]
      val left = xs[m[1]]
      val right = xs[m[1] + m[3]]
      // Up and down: the column lines inside it.
      for (c in m[1] + 1 until m[1] + m[3]) {
        val x = xs[c]
        if (q.all { abs(it.x - x) <= near } && overlap(minY, maxY, top, bottom) >= (bottom - top) * SPLIT_SHARE) {
          return copy(merges = merges - listOf(m) + listOf(listOf(m[0], m[1], m[2], c - m[1]), listOf(m[0], c, m[2], m[1] + m[3] - c)).filter { it[2] * it[3] > 1 })
        }
      }
      for (r in m[0] + 1 until m[0] + m[2]) {
        val y = ys[r]
        if (q.all { abs(it.y - y) <= near } && overlap(minX, maxX, left, right) >= (right - left) * SPLIT_SHARE) {
          return copy(merges = merges - listOf(m) + listOf(listOf(m[0], m[1], r - m[0], m[3]), listOf(r, m[1], m[0] + m[2] - r, m[3])).filter { it[2] * it[3] > 1 })
        }
      }
    }
    return null
  }

  // Affine.then applies the left-hand transform first: here, the table's own place, then [m].
  override fun transformed(m: Affine) = copy(place = place.then(m))

  override fun handles(): List<Pt> = lines(cols).map { at(it, 0f) } + lines(rows).map { at(0f, it) } + listOf(at(width, height / 2f), at(width / 2f, height))

  override fun addsPoint(index: Int) = index >= addColumns

  override fun withHandle(index: Int, p: Pt): ShapeGeometry = dragged(index, p, even = false)

  /** Dot [index] dragged to [p]; with [even], a line settles where the column or row gets as big as the one beside it. */
  fun dragged(index: Int, p: Pt, even: Boolean): TableShape {
    val q = place.inverse()?.apply(p) ?: return this
    val least = LEAST_CELL / place.scaleFactor().coerceAtLeast(1e-3f)
    return when {
      index < 0 -> this
      index < cols.size -> copy(cols = moved(cols, index, q.x, least, even))
      index < addColumns -> copy(rows = moved(rows, index - cols.size, q.y, least, even))
      index == addColumns -> resized(rows.size, counted(cols, q.x))
      index == addRows -> resized(counted(rows, q.y), cols.size)
      else -> this
    }
  }

  /** The line dot [index] moves along the table's edge: where its column or row starts, and [p] brought onto it. Null for the + dots. */
  fun track(index: Int, p: Pt): Pair<Pt, Pt>? {
    val q = place.inverse()?.apply(p) ?: return null
    return when {
      index < 0 || index >= addColumns -> null
      index < cols.size -> at(cols.take(index).sum(), 0f) to at(q.x, 0f)
      else -> at(0f, rows.take(index - cols.size).sum()) to at(0f, q.y)
    }
  }

  /**
   * With [r] rows and [c] columns: new ones go after the last and are as big as it, and the last
   * ones go when there are fewer. A new cell takes the colour of its row (or column) when all of it
   * is that colour, so a coloured heading row carries on over a new column.
   */
  fun resized(r: Int, c: Int): TableShape {
    val nr = r.coerceIn(1, MOST)
    val nc = c.coerceIn(1, MOST)
    if (nr == rows.size && nc == cols.size) return this
    var cells = (rows.indices).map { y -> cols.indices.map { x -> fill(y, x) } }
    cells = cells.map { row -> if (nc <= row.size) row.take(nc) else row + List(nc - row.size) { row.distinct().singleOrNull() ?: 0 } }
    if (nr <= cells.size) cells = cells.take(nr)
    else {
      val next = List(nc) { x -> cells.map { it[x] }.distinct().singleOrNull() ?: 0 }
      cells = cells + List(nr - cells.size) { next }
    }
    // Merged cells keep what's left of them; a cell left on its own isn't a merge any more.
    val left = merges.mapNotNull { m ->
      if (m[0] >= nr || m[1] >= nc) return@mapNotNull null
      listOf(m[0], m[1], min(m[2], nr - m[0]), min(m[3], nc - m[1])).takeIf { it[2] * it[3] > 1 }
    }
    return copy(cols = sized(cols, nc), rows = sized(rows, nr), fills = tidy(cells.flatten()), merges = left)
  }

  /** The colour of the cell in row [r], column [c]; 0 when it has none. */
  fun fill(r: Int, c: Int): Int = fills.getOrElse(r * cols.size + c) { 0 }

  /** The cell under [p] (row, column), or null outside the table. */
  fun cellAt(p: Pt): Pair<Int, Int>? {
    val q = place.inverse()?.apply(p) ?: return null
    if (q.x < 0f || q.y < 0f) return null
    val c = lines(cols).indexOfFirst { q.x < it }
    val r = lines(rows).indexOfFirst { q.y < it }
    return if (c < 0 || r < 0) null else region(r, c).let { it[0] to it[1] }
  }

  /** The cell in row [r], column [c] filled with [color] (null takes its fill away). */
  fun filled(r: Int, c: Int, color: Int?): TableShape {
    // A merged cell is coloured whole.
    val m = region(r, c)
    return copy(fills = tidy(List(rows.size * cols.size) { i -> val y = i / cols.size; val x = i % cols.size; if (y in m[0] until m[0] + m[2] && x in m[1] until m[1] + m[3]) color ?: 0 else fills.getOrElse(i) { 0 } }))
  }

  /** The filled cells: each one's outline on the page and its colour. */
  fun areas(): List<Pair<List<Pt>, Int>> {
    if (fills.isEmpty()) return emptyList()
    val xs = listOf(0f) + lines(cols)
    val ys = listOf(0f) + lines(rows)
    val out = ArrayList<Pair<List<Pt>, Int>>()
    for (r in rows.indices) for (c in cols.indices) {
      // A merged cell once, from its top-left corner.
      val m = region(r, c)
      if (m[0] != r || m[1] != c) continue
      val f = fill(r, c)
      val r1 = r + m[2]
      val c1 = c + m[3]
      if (f != 0) out += listOf(at(xs[c], ys[r]), at(xs[c1], ys[r]), at(xs[c1], ys[r1]), at(xs[c], ys[r1])) to f
    }
    return out
  }

  companion object {
    /** The most columns, or rows, a table can have. */
    const val MOST = 30

    /** What a new table starts with, each way. */
    const val START = 3

    /** The narrowest a column, or the lowest a row, can be made (page units, about 1.5 mm). */
    const val LEAST_CELL = 10f

    /** A move counts as along a line while it goes sideways at most this share of how far it goes along (about 30 degrees). */
    private const val ALONG = 0.58f

    /** How much of a stretch of line the eraser has to go along to merge (a share of it)… */
    private const val RUB_SHARE = 0.6f

    /** …but never more than this (page units, about 1 cm), so long cells merge as readily. */
    private const val RUB_MOST = 60f

    /** How much of a merged cell a line drawn along a hidden line has to cross to split it. */
    private const val SPLIT_SHARE = 0.6f

    /** How close to its neighbour's size a column or row settles on it, as a share of that size. */
    private const val EVEN = 0.05f

    fun inBox(l: Float, t: Float, w: Float, h: Float) = TableShape(Affine.translate(l, t), List(START) { w / START }, List(START) { h / START })

    /** Where each column's or row's far line is. */
    private fun lines(sizes: List<Float>): List<Float> {
      var sum = 0f
      return sizes.map { sum += it; sum }
    }

    /** 0 then where each line is. */
    private fun edges(sizes: List<Float>) = listOf(0f) + lines(sizes)

    private fun inside(m: List<Int>, r: Int, c: Int) = r >= m[0] && r < m[0] + m[2] && c >= m[1] && c < m[1] + m[3]

    private fun overlap(a0: Float, a1: Float, b0: Float, b1: Float) = max(0f, min(a1, b1) - max(a0, b0))

    /** The stretches [from, to) of 0 until [n] where [shows] holds. */
    private fun runs(n: Int, shows: (Int) -> Boolean): List<Pair<Int, Int>> {
      val out = ArrayList<Pair<Int, Int>>()
      var start = -1
      for (k in 0..n) {
        val on = k < n && shows(k)
        if (on && start < 0) start = k
        if (!on && start >= 0) { out += start to k; start = -1 }
      }
      return out
    }

    private fun tidy(fills: List<Int>) = if (fills.all { it == 0 }) emptyList() else fills

    private fun sized(sizes: List<Float>, n: Int) = if (n <= sizes.size) sizes.take(n) else sizes + List(n - sizes.size) { sizes.last() }

    private fun moved(sizes: List<Float>, i: Int, to: Float, least: Float, even: Boolean): List<Float> {
      val start = sizes.take(i).sum()
      val out = sizes.toMutableList()
      if (i == sizes.lastIndex) {
        var size = max(to - start, min(least, sizes[i]))
        if (even && i > 0 && abs(size - sizes[i - 1]) < sizes[i - 1] * EVEN) size = sizes[i - 1]
        out[i] = size
        return out
      }
      // Between its neighbours: one grows by what the other gives up.
      val both = sizes[i] + sizes[i + 1]
      val edge = min(least, min(sizes[i], sizes[i + 1]))
      var size = (to - start).coerceIn(edge, both - edge)
      if (even && abs(size - both / 2f) < both / 2f * EVEN) size = both / 2f
      out[i] = size
      out[i + 1] = both - size
      return out
    }


    /** How many columns (or rows) there are with the far side pulled to [to]: one more for each of the last one's size, one fewer once past the middle of one. */
    private fun counted(sizes: List<Float>, to: Float): Int {
      val far = sizes.sum()
      if (to >= far) return (sizes.size + ((to - far) / sizes.last()).coerceAtMost(MOST.toFloat()).roundToInt()).coerceIn(1, MOST)
      var n = sizes.size
      var end = far
      while (n > 1 && to < end - sizes[n - 1] / 2f) {
        end -= sizes[n - 1]
        n--
      }
      return n
    }
  }
}
