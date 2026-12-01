package com.tali.notes.geometry

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class FreeSelectTest {
  private val stroke = listOf(Pt(0f, 0f), Pt(100f, 0f))

  @Test fun tracingAcrossPicksItUp() = assertTrue(Lasso.nearPath(stroke, listOf(Pt(50f, -40f), Pt(50f, 40f)), 5f))

  @Test fun passingCloseCounts() = assertTrue(Lasso.nearPath(stroke, listOf(Pt(-20f, 8f), Pt(120f, 8f)), 10f))

  @Test fun passingFarDoesNot() = assertFalse(Lasso.nearPath(stroke, listOf(Pt(-20f, 30f), Pt(120f, 30f)), 10f))

  @Test fun touchingASinglePoint() = assertTrue(Lasso.nearPath(stroke, listOf(Pt(30f, 4f)), 5f))

  @Test fun pictureTouched() = assertTrue(Lasso.nearRect(Rect(0f, 0f, 50f, 50f), listOf(Pt(-30f, 25f), Pt(80f, 25f)), 5f))

  @Test fun pictureMissed() = assertFalse(Lasso.nearRect(Rect(0f, 0f, 50f, 50f), listOf(Pt(-30f, 90f), Pt(80f, 90f)), 5f))

  private fun arc(fraction: Double, r: Float = 100f, wobble: Float = 0f) = (0..60).map { i ->
    val a = -Math.PI / 2 + 2 * Math.PI * fraction * i / 60
    val rr = r + wobble * kotlin.math.sin(i * 1.7).toFloat()
    Pt(rr * kotlin.math.cos(a).toFloat(), rr * kotlin.math.sin(a).toFloat())
  }

  @Test fun aQuickSixtyPercentCircleStillPicksWhatsInside() {
    val loop = Lasso.freeLoop(arc(0.62, wobble = 6f), closeGap = 20f)
    assertTrue(loop != null && Lasso.touchesPath(listOf(Pt(-10f, 0f), Pt(10f, 5f)), loop))
  }

  @Test fun theRestOfTheCircleIsFilledIn() {
    // Something in the part she didn't draw round is still inside.
    val loop = Lasso.freeLoop(arc(0.65), closeGap = 20f)!!
    assertTrue(Lasso.touchesPath(listOf(Pt(-60f, -20f), Pt(-55f, -25f)), loop))
    // Outside the circle is still outside.
    assertFalse(Lasso.touchesPath(listOf(Pt(-160f, -20f), Pt(-150f, -25f)), loop))
  }

  @Test fun halfACircleIsNotALoop() = assertTrue(Lasso.freeLoop(arc(0.45), closeGap = 20f) == null)

  @Test fun aStraightTraceIsNotALoop() = assertTrue(Lasso.freeLoop((0..20).map { Pt(it * 10f, 0f) }, closeGap = 20f) == null)

  @Test fun aZigzagIsNotALoop() = assertTrue(Lasso.freeLoop((0..20).map { Pt(it * 10f, if (it % 2 == 0) 0f else 30f) }, closeGap = 20f) == null)
}
