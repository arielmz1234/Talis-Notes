package com.tali.notes.canvas

/**
 * Finds the area around a tapped point that her writing encloses, on a grid of "wall" pixels (the
 * ink drawn into a mask). Small gaps in hand-drawn outlines are bridged by thickening the walls a
 * little first; if the area still runs out to the edge of the search window, it isn't closed and
 * nothing is filled (rather than flooding the page). The result is grown back by a few pixels so
 * the fill tucks under the lines instead of leaving a thin gap beside them.
 */
object AreaFill {
  /**
   * [walls] is a [w] by [h] grid (row by row). Returns the filled grid, or null when the tap is on a
   * line or the area isn't closed. [bridge] is how many pixels of gap to close.
   */
  /**
   * [growBack]: grow the result back out by the bridged gap in every direction, as before. Off, the
   * caller gets the bare flood (stopping short of the lines) and grows it itself: a square grow-back
   * crossed thin lines and coloured past them.
   */
  fun fill(walls: BooleanArray, w: Int, h: Int, x: Int, y: Int, bridge: Int, growBack: Boolean = true): BooleanArray? {
    if (x !in 0 until w || y !in 0 until h) return null
    val thick = dilate(walls, w, h, bridge)
    if (thick[y * w + x]) return null
    val filled = BooleanArray(w * h)
    // Scanline flood fill: each stack entry seeds one run of open cells in a row.
    var stack = IntArray(256)
    var top = 0
    stack[top++] = y * w + x
    var leaked = false
    while (top > 0) {
      val i = stack[--top]
      if (filled[i] || thick[i]) continue
      val row = i / w
      var l = i % w
      while (l > 0 && !thick[row * w + l - 1] && !filled[row * w + l - 1]) l--
      var r = i % w
      while (r < w - 1 && !thick[row * w + r + 1] && !filled[row * w + r + 1]) r++
      if (l == 0 || r == w - 1 || row == 0 || row == h - 1) {
        leaked = true
        break
      }
      for (cx in l..r) filled[row * w + cx] = true
      for (ny in intArrayOf(row - 1, row + 1)) {
        var open = false
        for (cx in l..r) {
          val j = ny * w + cx
          val free = !filled[j] && !thick[j]
          if (free && !open) {
            if (top == stack.size) stack = stack.copyOf(stack.size * 2)
            stack[top++] = j
          }
          open = free
        }
      }
    }
    if (leaked) return null
    return if (growBack) dilate(filled, w, h, bridge + 2) else filled
  }

  /** Grows the true cells of [grid] by [r] cells in every direction (a square brush, two passes). */
  fun dilate(grid: BooleanArray, w: Int, h: Int, r: Int): BooleanArray {
    if (r <= 0) return grid.copyOf()
    val horizontal = BooleanArray(w * h)
    for (y in 0 until h) {
      var last = -r - 1 // index of the most recent true cell in this row
      for (x in 0 until w) {
        if (grid[y * w + x]) last = x
        if (x - last <= r) horizontal[y * w + x] = true
      }
      last = w + r + 1
      for (x in w - 1 downTo 0) {
        if (grid[y * w + x]) last = x
        if (last - x <= r) horizontal[y * w + x] = true
      }
    }
    val out = BooleanArray(w * h)
    for (x in 0 until w) {
      var last = -r - 1
      for (y in 0 until h) {
        if (horizontal[y * w + x]) last = y
        if (y - last <= r) out[y * w + x] = true
      }
      last = h + r + 1
      for (y in h - 1 downTo 0) {
        if (horizontal[y * w + x]) last = y
        if (last - y <= r) out[y * w + x] = true
      }
    }
    return out
  }

  /**
   * The bare flood [filled] grown up to and under the lines round it, never out past them. [alpha]
   * is the mask's ink, 0-255 per pixel. Three steps: through the band the flood was kept out of
   * (within [bridge] of a line) right up to any ink at all, as far as it goes, so narrow corners
   * where two lines meet fill to their tip; one pixel into the ink's soft edge; then on under solid
   * ink only. The band near any area it isn't filling (the outside, the other side of a line, a gap
   * it bridged) is left alone, so it never creeps out through a gap or round an outline.
   */
  fun underLines(filled: BooleanArray, w: Int, h: Int, alpha: IntArray, bridge: Int): BooleanArray {
    val n = w * h
    val walls = BooleanArray(n) { alpha[it] > 40 }
    val inked = BooleanArray(n) { alpha[it] > 6 }
    val solid = BooleanArray(n) { alpha[it] > 160 }
    val band = dilate(walls, w, h, bridge)
    // Everything open that isn't this area: the outside, the other side of a line. Tiny islands of
    // it don't count: in a narrow corner the open strip down its middle breaks into specks of a
    // few pixels, and keeping clear of those left a white notch near the tip (2 Dec 2026).
    val open = BooleanArray(n) { !band[it] && !filled[it] }
    val island = smallParts(open, w, h, 4 * (bridge + 1) * (bridge + 1))
    val elsewhere = BooleanArray(n) { open[it] && !island[it] }
    val nearElsewhere = dilate(elsewhere, w, h, bridge)
    val shown = filled.copyOf()
    growWithin(shown, w, h, Int.MAX_VALUE, BooleanArray(n) { (band[it] && !inked[it] && !nearElsewhere[it]) || island[it] })
    growWithin(shown, w, h, 1, inked)
    growWithin(shown, w, h, bridge + 1, solid)
    return shown
  }

  /** The true cells of [grid] in connected parts (four sides) of fewer than [limit] cells. */
  fun smallParts(grid: BooleanArray, w: Int, h: Int, limit: Int): BooleanArray {
    val seen = BooleanArray(w * h)
    val out = BooleanArray(w * h)
    var stack = IntArray(256)
    var part = IntArray(256)
    for (start in grid.indices) {
      if (!grid[start] || seen[start]) continue
      var top = 0
      var size = 0
      stack[top++] = start
      seen[start] = true
      while (top > 0) {
        val i = stack[--top]
        if (size < limit) {
          if (size == part.size) part = part.copyOf(part.size * 2)
          part[size] = i
        }
        size++
        val x = i % w
        for (j in intArrayOf(if (x > 0) i - 1 else -1, if (x < w - 1) i + 1 else -1, i - w, i + w)) {
          if (j < 0 || j >= grid.size || !grid[j] || seen[j]) continue
          seen[j] = true
          if (top == stack.size) stack = stack.copyOf(stack.size * 2)
          stack[top++] = j
        }
      }
      if (size < limit) for (k in 0 until size) out[part[k]] = true
    }
    return out
  }

  /**
   * Grows the true cells of [grid] (in place) one cell at a time to the four sides, into [allowed]
   * cells only, [steps] times at most or until nothing more can be reached. Layer by layer from the
   * edge, so it costs about one look at each cell however far it goes.
   */
  fun growWithin(grid: BooleanArray, w: Int, h: Int, steps: Int, allowed: BooleanArray) {
    var frontier = IntArray(1024)
    var count = 0
    fun add(list: IntArray, size: Int, i: Int): IntArray {
      val out = if (size == list.size) list.copyOf(list.size * 2) else list
      out[size] = i
      return out
    }
    for (y in 0 until h) for (x in 0 until w) {
      val i = y * w + x
      if (!grid[i]) continue
      if ((x > 0 && !grid[i - 1] && allowed[i - 1]) || (x < w - 1 && !grid[i + 1] && allowed[i + 1]) || (y > 0 && !grid[i - w] && allowed[i - w]) || (y < h - 1 && !grid[i + w] && allowed[i + w])) {
        frontier = add(frontier, count, i)
        count++
      }
    }
    var step = 0
    var next = IntArray(1024)
    while (count > 0 && step < steps) {
      var nextCount = 0
      for (f in 0 until count) {
        val i = frontier[f]
        val x = i % w
        val y = i / w
        if (x > 0 && !grid[i - 1] && allowed[i - 1]) { grid[i - 1] = true; next = add(next, nextCount, i - 1); nextCount++ }
        if (x < w - 1 && !grid[i + 1] && allowed[i + 1]) { grid[i + 1] = true; next = add(next, nextCount, i + 1); nextCount++ }
        if (y > 0 && !grid[i - w] && allowed[i - w]) { grid[i - w] = true; next = add(next, nextCount, i - w); nextCount++ }
        if (y < h - 1 && !grid[i + w] && allowed[i + w]) { grid[i + w] = true; next = add(next, nextCount, i + w); nextCount++ }
      }
      val t = frontier
      frontier = next
      next = t
      count = nextCount
      step++
    }
  }
}
