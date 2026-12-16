package com.tali.notes.model

import com.tali.notes.geometry.Affine
import com.tali.notes.geometry.Pt
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.roundToInt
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
 * The iPad app's TableShape.swift has the same rules.
 */
@Serializable
@SerialName("table")
data class TableShape(val place: Affine, val cols: List<Float>, val rows: List<Float>, val fills: List<Int> = emptyList()) : ShapeGeometry {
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
    lines(cols).dropLast(1).forEach { x -> out += listOf(at(x, 0f), at(x, h)) }
    lines(rows).dropLast(1).forEach { y -> out += listOf(at(0f, y), at(w, y)) }
    return out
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
    return copy(cols = sized(cols, nc), rows = sized(rows, nr), fills = tidy(cells.flatten()))
  }

  /** The colour of the cell in row [r], column [c]; 0 when it has none. */
  fun fill(r: Int, c: Int): Int = fills.getOrElse(r * cols.size + c) { 0 }

  /** The cell under [p] (row, column), or null outside the table. */
  fun cellAt(p: Pt): Pair<Int, Int>? {
    val q = place.inverse()?.apply(p) ?: return null
    if (q.x < 0f || q.y < 0f) return null
    val c = lines(cols).indexOfFirst { q.x < it }
    val r = lines(rows).indexOfFirst { q.y < it }
    return if (c < 0 || r < 0) null else r to c
  }

  /** The cell in row [r], column [c] filled with [color] (null takes its fill away). */
  fun filled(r: Int, c: Int, color: Int?): TableShape =
    copy(fills = tidy(List(rows.size * cols.size) { i -> if (i == r * cols.size + c) color ?: 0 else fills.getOrElse(i) { 0 } }))

  /** The filled cells: each one's outline on the page and its colour. */
  fun areas(): List<Pair<List<Pt>, Int>> {
    if (fills.isEmpty()) return emptyList()
    val xs = listOf(0f) + lines(cols)
    val ys = listOf(0f) + lines(rows)
    val out = ArrayList<Pair<List<Pt>, Int>>()
    for (r in rows.indices) for (c in cols.indices) {
      val f = fill(r, c)
      if (f != 0) out += listOf(at(xs[c], ys[r]), at(xs[c + 1], ys[r]), at(xs[c + 1], ys[r + 1]), at(xs[c], ys[r + 1])) to f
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

    /** How close to its neighbour's size a column or row settles on it, as a share of that size. */
    private const val EVEN = 0.05f

    fun inBox(l: Float, t: Float, w: Float, h: Float) = TableShape(Affine.translate(l, t), List(START) { w / START }, List(START) { h / START })

    /** Where each column's or row's far line is. */
    private fun lines(sizes: List<Float>): List<Float> {
      var sum = 0f
      return sizes.map { sum += it; sum }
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

    private fun min(a: Float, b: Float) = kotlin.math.min(a, b)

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
