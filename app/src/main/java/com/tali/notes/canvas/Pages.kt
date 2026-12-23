package com.tali.notes.canvas

import com.tali.notes.export.Exporter
import com.tali.notes.geometry.Rect
import kotlin.math.floor

/**
 * Where the pages of a paged notebook sit on the canvas: one column of pages starting at the
 * origin, with a small gap between them. A notebook's pages are A4, upright ([PORTRAIT]) or on their
 * side ([LANDSCAPE]) as chosen when it was made; a PDF or picture added on its own has pages the
 * shape of its own first page or picture ([of] with an aspect), as long on their long side as A4.
 * Everything is in world units (dp).
 */
@ConsistentCopyVisibility
data class Pages private constructor(val width: Float, val height: Float) {
  val landscape: Boolean
    get() = width > height
  val pitch = height + GAP

  /** Width over height. */
  val aspect: Float
    get() = width / height

  fun rect(index: Int) = Rect(0f, index * pitch, width, index * pitch + height)

  fun all(count: Int): List<Rect> = List(count) { rect(it) }

  /** The page a height falls on (the gap below a page counts as that page). */
  fun indexAt(y: Float): Int = floor(y / pitch).toInt()

  /** Whether [x], [y] lies on one of the first [count] pages. */
  fun contains(count: Int, x: Float, y: Float): Boolean {
    if (x < 0f || x > width || y < 0f) return false
    val i = indexAt(y)
    return i < count && y - i * pitch <= height
  }

  /**
   * Where [item] is shown on the first [count] pages. Only writing (pen and highlighter strokes) is
   * cut: never drawn past a page's sides; with [between] (Write between pages) it may cross the gaps,
   * otherwise a stroke stays on the page it began on. The rest is only hidden: moved, it shows again.
   * Null for everything else: shapes, coloured areas, pictures and text show whole, across two pages
   * too, as on the iPad (the owner, 23 Dec 2026).
   */
  fun clipFor(item: com.tali.notes.model.CanvasItem, count: Int, between: Boolean): Rect? {
    if (item !is com.tali.notes.model.InkItem || count <= 0) return null
    if (between) return Rect(0f, 0f, width, rect(count - 1).bottom)
    return rect(indexAt(item.start.y).coerceIn(0, count - 1))
  }

  /** How many pages it takes to hold everything down to [content]'s bottom edge. */
  fun needed(content: Rect?): Int = if (content == null) 1 else (indexAt(content.bottom) + 1).coerceAtLeast(1)

  /**
   * How many pages there should be after an edit, with [count] now: something reaching below the last
   * page brings the pages it needs, but not when what it replaces ([was]) reached as far already (a
   * shape hanging off the last page, recoloured).
   */
  fun grown(count: Int, added: List<Rect>, was: List<Rect>): Int {
    val need = needed(added.reduceOrNull(Rect::union))
    return if (need > count && need > needed(was.reduceOrNull(Rect::union))) need else count
  }

  /**
   * The same after pages were laid out again, or an undo or redo: only something mostly past
   * the last page needs one. A page moved to the end never adds another, whatever hangs over its
   * bottom edge.
   */
  fun holding(count: Int, added: List<Rect>): Int = maxOf(count, (added.maxOfOrNull { indexAt(it.center.y) } ?: 0) + 1)

  companion object {
    /** The pages left after deleting [gone] (by index) from [count]: the order to lay them out in. */
    fun withoutPages(count: Int, gone: Set<Int>): List<Int> = (0 until count).filterNot { it in gone }

    /** Every page, each one in [copied] followed straight after by its copy. */
    fun withCopies(count: Int, copied: Set<Int>): List<Int> = (0 until count).flatMap { if (it in copied) listOf(it, it) else listOf(it) }

    const val GAP = 40f
    val PORTRAIT = Pages(Exporter.A4_WIDTH, Exporter.A4_HEIGHT)
    val LANDSCAPE = Pages(Exporter.A4_HEIGHT, Exporter.A4_WIDTH)

    /** A4 pages, or with [aspect] (width over height, from a PDF's page or a picture) pages of that shape. */
    fun of(landscape: Boolean, aspect: Float? = null): Pages {
      val a = aspect?.takeIf { it.isFinite() && it > 0f }?.coerceIn(0.25f, 4f) ?: return if (landscape) LANDSCAPE else PORTRAIT
      val long = Exporter.A4_HEIGHT
      return if (a >= 1f) Pages(long, long / a) else Pages(long * a, long)
    }
  }
}
