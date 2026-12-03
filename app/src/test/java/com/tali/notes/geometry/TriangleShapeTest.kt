package com.tali.notes.geometry

import com.tali.notes.model.PolyShape
import com.tali.notes.model.TriangleShape
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class TriangleShapeTest {
  private val t = TriangleShape(Pt(0f, 0f), Pt(200f, 0f), Pt(100f, -150f))

  private fun anglesOf(g: TriangleShape) = g.angles.map { Math.round(it) }

  @Test
  fun aCornerMovesOnItsOwn() {
    val moved = t.withHandle(2, Pt(60f, -170f)) as TriangleShape
    assertEquals(t.a, moved.a)
    assertEquals(t.b, moved.b)
    assertTrue(moved.c.dist(Pt(60f, -170f)) < 20f)
  }

  @Test
  fun awayFromTheUsualAnglesItFollowsTheFinger() {
    // Angle at the dragged corner about 67°: nothing to lock on to.
    val p = Pt(120f, -150f)
    val g = t.withHandle(2, p) as TriangleShape
    assertEquals(p, g.c)
  }

  @Test
  fun anglesLockOnToTheUsualOnes() {
    assertEquals(45f, TriangleShape.cornerLock(43.2f))
    assertEquals(30f, TriangleShape.cornerLock(31.9f))
    assertEquals(40f, TriangleShape.cornerLock(40.7f))
    assertEquals(90f, TriangleShape.cornerLock(92.8f))
    // Between them, nothing.
    assertEquals(null, TriangleShape.cornerLock(37.3f))
    assertEquals(null, TriangleShape.cornerLock(51.8f))
  }

  @Test
  fun onlyTheDraggedCornersAngleLocks() {
    // Just off a right angle at the first corner: that corner isn't the one dragged, so it stays as it comes.
    val p = Pt(6f, -140f)
    val g = t.withHandle(2, p) as TriangleShape
    assertEquals(p, g.c)
    // Just off isosceles: left as it comes too.
    assertEquals(Pt(104f, -150f), (t.withHandle(2, Pt(104f, -150f)) as TriangleShape).c)
  }

  @Test
  fun nearlyRightAngleAtTheMovingCornerBecomesExact() {
    // On (almost) the circle over the base: a right angle at the corner being dragged.
    val p = Pt(100f + 99f * kotlin.math.cos(2.2f), -99f * kotlin.math.sin(2.2f))
    val g = t.withHandle(2, p) as TriangleShape
    assertEquals(90f, g.angles[2], 0.01f)
    assertTrue(g.c.dist(p) < 3f)
  }

  @Test
  fun aNearUsualAngleAtTheMovingCornerBecomesExact() {
    for (p in listOf(Pt(100f, -175f), Pt(40f, -120f), Pt(170f, -60f))) {
      val g = t.withHandle(2, p) as TriangleShape
      val a = g.angles[2]
      val locked = TriangleShape.cornerLock(a)
      if (locked != null) assertEquals("from $p", locked, a, 0.01f)
      assertTrue(g.c.dist(p) < 12f)
    }
  }

  @Test
  fun oldTrianglesBecomeTriangleShapes() {
    val old = PolyShape(listOf(Pt(0f, 0f), Pt(10f, 0f), Pt(0f, 10f)), true)
    assertTrue(ShapeRecognizer.asTriangle(old) is TriangleShape)
    val square = PolyShape(listOf(Pt(0f, 0f), Pt(10f, 0f), Pt(10f, 10f), Pt(0f, 10f)), true)
    assertEquals(square, ShapeRecognizer.asTriangle(square))
  }
}
