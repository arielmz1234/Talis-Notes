package com.tali.notes.canvas

import com.tali.notes.geometry.Pt

/**
 * Whether what's being carried rests at a screen edge, rather than having been swiped there. A hard
 * swipe that ends near an edge isn't a wish to scroll: it slid the notebook a long way (the owner,
 * 5 Dec 2026). Nor does the page move before the selection does (picked up near an edge).
 */
class EdgeRest(private val from: Pt, start: Long, density: Float) {
  private val stride = STRIDE_DP * density
  private var mark = from
  private var markAt = start
  private var quickAt = Long.MIN_VALUE / 2
  private var carried = false

  /** Called every frame with where it's carried now (screen pixels). */
  fun settled(p: Pt, now: Long): Boolean {
    if (p.dist(from) >= stride) carried = true
    if (p.dist(mark) >= stride) {
      if (now - markAt < STRIDE_MS) quickAt = now
      mark = p
      markAt = now
    }
    return carried && now - quickAt >= SETTLE_MS
  }

  companion object {
    /** Steps this long tell how fast it's carried; over about 200 dp a second is quick. */
    private const val STRIDE_DP = 24f
    private const val STRIDE_MS = 120L
    private const val SETTLE_MS = 250L
  }
}

/**
 * How hard an edge zone pushes, [t] of the way in (0 at its inner side, 1 at the edge): a definite
 * start, then faster the deeper in (the iPad app's `EdgeScroll.ramp`, the same numbers).
 */
fun edgeRamp(t: Float): Float = if (t <= 0f) 0f else 0.2f + 0.8f * t.coerceAtMost(1f).let { it * it }

/**
 * The pages overview while a page is carried: px a second to scroll its grid with the finger [y] px
 * down a grid [height] px tall (past either end counts as at the edge). Zones of 110 dp, at most a
 * quarter of the grid each; up to 1200 dp a second. The iPad app's `EdgeScroll.pages`.
 */
fun pagesEdgeSpeed(y: Float, height: Float, density: Float): Float {
  val zone = minOf(110f * density, height * 0.25f)
  if (zone <= 0f) return 0f
  fun push(dist: Float) = edgeRamp((zone - dist) / zone)
  return (push(height - y) - push(y)) * 1200f * density
}
