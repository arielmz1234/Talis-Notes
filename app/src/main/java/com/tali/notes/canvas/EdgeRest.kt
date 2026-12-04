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
    private const val SETTLE_MS = 350L
  }
}
