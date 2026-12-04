package com.tali.notes

import com.tali.notes.canvas.EdgeRest
import com.tali.notes.geometry.Pt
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
    assertFalse("still part of the swipe", r.settled(Pt(500f, 790f), t + 250))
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
}
