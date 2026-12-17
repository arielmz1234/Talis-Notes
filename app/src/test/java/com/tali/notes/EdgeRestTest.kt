package com.tali.notes

import com.tali.notes.canvas.EdgeRest
import com.tali.notes.canvas.pagesEdgeSpeed
import com.tali.notes.geometry.Pt
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class EdgeRestTest {
  @Test
  fun aHardSwipeDoesNotCountAsResting() {
    val r = EdgeRest(Pt(500f, 300f), 1000, 1f)
    var t = 1000L
    var y = 300f
    while (y < 790f) {
      assertFalse(r.settled(Pt(500f, y), t))
      y += 30f
      t += 16
    }
    assertFalse("still part of the swipe", r.settled(Pt(500f, 790f), t + 200))
    assertTrue("kept there", r.settled(Pt(500f, 790f), t + 500))
  }

  @Test
  fun pickedUpWithoutMovingNeverCounts() {
    val r = EdgeRest(Pt(500f, 790f), 0, 1f)
    for (t in 0L..2000L step 16) assertFalse(r.settled(Pt(500f, 790f), t))
  }

  @Test
  fun carriedSlowlyCounts() {
    val r = EdgeRest(Pt(500f, 600f), 0, 1f)
    var last = false
    for (i in 0..100) last = r.settled(Pt(500f, 600f + i), i * 16L)
    assertTrue(last)
  }
  @Test
  fun pagesScrollFromTheFingerNearEitherEnd() {
    // A 600 px grid: zones of 110 px (a quarter would be 150).
    assertEquals(0f, pagesEdgeSpeed(300f, 600f, 1f), 0f)
    assertEquals(0f, pagesEdgeSpeed(111f, 600f, 1f), 0f)
    assertEquals("half way in", 1200f * 0.4f, pagesEdgeSpeed(600f - 55f, 600f, 1f), 0.5f)
    assertEquals(-1200f * 0.4f, pagesEdgeSpeed(55f, 600f, 1f), 0.5f)
    assertEquals("past the bottom: full speed", 1200f, pagesEdgeSpeed(640f, 600f, 1f), 0f)
    // A short grid: a quarter of it.
    assertTrue(pagesEdgeSpeed(130f, 400f, 1f) == 0f && pagesEdgeSpeed(90f, 400f, 1f) < 0f)
  }
}
