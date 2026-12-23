package com.tali.notes.canvas

import com.tali.notes.model.CanvasItem
import com.tali.notes.model.ImageItem
import com.tali.notes.model.InkItem

/**
 * Which page everything belongs to when pages are moved, copied, cleared or deleted (the same rule as
 * TaliCore's `PageHomes`): something across two pages goes with the one its middle is on; a stroke with
 * the page it began on, which is where it shows; a group stays in one piece; and a coloured area goes
 * with the lines round it.
 */
object PageHomes {
  /** [startY]: where a stroke that reaches onto another page began (null: go by its middle). */
  class Item(val id: String, val top: Float, val bottom: Float, val startY: Float? = null, val group: String? = null, val walls: Collection<String> = emptyList())

  /** The page (0 is the first) of each of [items] by id, among the first [count]. */
  fun of(layout: Pages, items: List<Item>, count: Int): Map<String, Int> {
    fun page(y: Float) = layout.indexAt(y).coerceIn(0, (count - 1).coerceAtLeast(0))
    val groups = items.filter { it.group != null }.groupBy { it.group }.mapValues { (_, g) -> page((g.minOf { it.top } + g.maxOf { it.bottom }) / 2f) }
    val out = HashMap<String, Int>(items.size * 2)
    items.forEach { i -> out[i.id] = groups[i.group] ?: page(i.startY ?: ((i.top + i.bottom) / 2f)) }
    // An area's lines may lie on different pages: the one most of them are on, its own if as many.
    val fills = items.filter { it.group == null && it.walls.isNotEmpty() }.mapNotNull { f ->
      val most = f.walls.mapNotNull { out[it] }.groupingBy { it }.eachCount()
      val best = most.values.maxOrNull() ?: return@mapNotNull null
      f.id to if (most[out[f.id]] == best) out.getValue(f.id) else most.filterValues { it == best }.keys.min()
    }
    return out + fills
  }

  /** With [between] (Write between pages) a stroke shows on every page it reaches, so it goes by its middle too. */
  fun of(layout: Pages, items: Collection<CanvasItem>, count: Int, between: Boolean): Map<String, Int> =
    of(layout, items.map { i ->
      val b = i.bounds
      // Reading where a stroke began unpacks it: only for one that reaches onto another page.
      val start = if (i is InkItem && !between && layout.indexAt(b.top) != layout.indexAt(b.bottom)) i.start.y else null
      Item(i.id, b.top, b.bottom, start, i.group, (i as? ImageItem)?.walls.orEmpty())
    }, count)
}
