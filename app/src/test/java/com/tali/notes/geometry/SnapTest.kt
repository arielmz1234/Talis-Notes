package com.tali.notes.geometry

import com.tali.notes.model.LineShape
import com.tali.notes.model.PolyShape
import com.tali.notes.model.snapFeatures
import com.tali.notes.model.upgraded
import com.tali.notes.model.GroupShape
import com.tali.notes.model.ShapeKind
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SnapTest {
  private fun rect(l: Float, t: Float, r: Float, b: Float) = PolyShape(listOf(Pt(l, t), Pt(r, t), Pt(r, b), Pt(l, b)), true)

  @Test
  fun aLineEndLocksOntoAnUprightLine() {
    val wall = LineShape(Pt(100f, 0f), Pt(100f, 200f)).snapFeatures()
    // A level line whose right end stops 6 units short of the wall.
    val beam = LineShape(Pt(0f, 80f), Pt(94f, 80f)).snapFeatures()
    val r = Snap.move(beam, listOf(wall), tol = 10f)
    assertEquals(6f, r.offset.x, 0.01f)
    assertEquals(0f, r.offset.y, 0.01f)
    assertTrue(r.guides.any { it is SnapGuide.Touch })
  }

  @Test
  fun anEndOnACornerBeatsAnEdge() {
    val box = rect(100f, 100f, 200f, 160f).snapFeatures()
    val line = LineShape(Pt(0f, 0f), Pt(96f, 97f)).snapFeatures()
    val r = Snap.move(line, listOf(box), tol = 10f)
    assertEquals(4f, r.offset.x, 0.01f)
    assertEquals(3f, r.offset.y, 0.01f)
  }

  @Test
  fun boxesLineUpTheirTopsAndMiddles() {
    val a = rect(0f, 0f, 100f, 50f).snapFeatures()
    // Far to the right, its top 5 above the first one's top.
    val b = rect(300f, -5f, 360f, 40f).snapFeatures()
    val r = Snap.move(b, listOf(a), tol = 8f)
    assertEquals(5f, r.offset.y, 0.01f)
    assertEquals(0f, r.offset.x, 0.01f)
    assertTrue(r.guides.single() is SnapGuide.Align)
  }

  @Test
  fun sameSizeBoxesShowEveryLineThatLinesUp() {
    val a = rect(0f, 0f, 100f, 50f).snapFeatures()
    val b = rect(300f, 4f, 400f, 54f).snapFeatures()
    val r = Snap.move(b, listOf(a), tol = 8f)
    assertEquals(-4f, r.offset.y, 0.01f)
    // Top, middle and bottom all line up.
    assertEquals(3, r.guides.filterIsInstance<SnapGuide.Align>().count { !it.vertical })
  }

  @Test
  fun resizingLinesUpTheFarSide() {
    val target = rect(0f, 0f, 200f, 50f).snapFeatures()
    // A box beside it, being resized from its top-left corner.
    val box = Rect(300f, 0f, 400f, 48f)
    val (s, guides) = Snap.scale(box, Pt(300f, 0f), 1.02f, listOf(target), tol = 4f)
    // Its bottom (48 × 1.02 = 49) locks to the target's bottom at 50.
    assertEquals(50f / 48f, s, 0.001f)
    assertTrue(guides.any { it is SnapGuide.Align && !it.vertical && it.at == 50f })
  }

  @Test
  fun nothingNearbyMeansNoNudge() {
    val a = rect(0f, 0f, 100f, 50f).snapFeatures()
    val b = rect(300f, 120f, 360f, 170f).snapFeatures()
    val r = Snap.move(b, listOf(a), tol = 8f)
    assertEquals(Pt.ZERO, r.offset)
    assertTrue(r.guides.isEmpty())
  }

  @Test
  fun aDraggedEndLandsOnASlantedEdge() {
    val slope = LineShape(Pt(0f, 0f), Pt(100f, 100f)).snapFeatures()
    val p = Snap.point(Pt(50f, 46f), listOf(slope), tol = 8f)
    assertNotNull(p)
    assertEquals(p!!.x, p.y, 0.01f)
    assertNull(Snap.point(Pt(50f, 30f), listOf(slope), tol = 8f))
  }

  @Test
  fun aLineKeepsItsAngleWhenItStopsOnAnEdge() {
    val wall = LineShape(Pt(100f, 0f), Pt(100f, 200f)).snapFeatures()
    // Drawn level from (0, 50) and stopping just short of the wall, 4 units low.
    val p = Snap.alongLine(Pt(0f, 50f), Pt(95f, 50f), listOf(wall), tol = 8f)
    assertEquals(Pt(100f, 50f), p)
    assertEquals(Pt(100f, 200f), Snap.corner(Pt(97f, 195f), listOf(wall), tol = 8f))
  }

  @Test
  fun aLevelLinesEndSlidesAlongToLineUpWithABox() {
    // A level line above a box (a tester's video): its end lines up with the box's side and middle, staying level.
    val box = rect(0f, 100f, 200f, 200f).snapFeatures()
    val (side, sideGuides) = Snap.alongAngle(Pt(-80f, 40f), Pt(205f, 40f), listOf(box), tol = 8f)
    assertEquals(200f, side.x, 0.01f)
    assertEquals(40f, side.y, 0.01f)
    assertTrue((sideGuides.single() as SnapGuide.Align).vertical)
    val (middle, _) = Snap.alongAngle(Pt(-80f, 40f), Pt(96f, 40f), listOf(box), tol = 8f)
    assertEquals(100f, middle.x, 0.01f)
    assertEquals(40f, middle.y, 0.01f)
    // An upright line's end stops level with the box's top; a 45° line keeps its angle.
    val (up, _) = Snap.alongAngle(Pt(300f, 400f), Pt(300f, 104f), listOf(box), tol = 8f)
    assertEquals(300f, up.x, 0.01f)
    assertEquals(100f, up.y, 0.01f)
    val (diag, _) = Snap.alongAngle(Pt(-100f, -100f), Pt(-3f, -3f), listOf(box), tol = 8f)
    assertEquals(diag.x, diag.y, 0.01f)
    assertEquals(0f, diag.x, 0.01f)
    // Nothing near: it stays where it was.
    val (free, none) = Snap.alongAngle(Pt(-80f, 40f), Pt(150f, 40f), listOf(box), tol = 8f)
    assertEquals(150f, free.x, 0.01f)
    assertTrue(none.isEmpty())
  }

  @Test
  fun aDotLinesUpWithAnotherShapesSide() {
    val box = rect(0f, 0f, 100f, 50f).snapFeatures()
    val (p, guides) = Snap.alignPoint(Pt(103f, 200f), listOf(box), tol = 6f)
    assertEquals(100f, p.x, 0.01f)
    assertEquals(200f, p.y, 0.01f)
    assertTrue(guides.single() is SnapGuide.Align)
  }

  @Test
  fun engineeringSymbolsAttachAtTheirPoint() {
    // A support drawn from its tip: the tip is where the pen landed, and it snaps (its hatching doesn't).
    val pin = ShapeKind.PIN_SUPPORT.create(Pt(200f, 100f), Pt(200f, 180f))
    val f = pin.snapFeatures()
    assertTrue(f.points.any { it.dist(Pt(200f, 100f)) < 0.01f })
    assertTrue(f.points.size < 12)
    assertEquals(180f, f.box!!.bottom + 0f, 25f)
    // A point load's tip is the end of the drag; a moment is centred where it starts.
    assertEquals(Pt(50f, 90f), (ShapeKind.POINT_LOAD.create(Pt(50f, 10f), Pt(50f, 90f)) as LineShape).b)
    assertEquals(Pt(5f, 5f), (ShapeKind.MOMENT.create(Pt(5f, 5f), Pt(45f, 5f)) as com.tali.notes.model.ArcShape).center)
    // A fixed support's wall runs from start to end.
    val wall = ShapeKind.FIXED_SUPPORT.create(Pt(0f, 0f), Pt(0f, 100f)).snapFeatures()
    assertTrue(wall.points.containsAll(listOf(Pt(0f, 0f), Pt(0f, 100f))))
    assertEquals(1, wall.segments.size)
  }

  @Test
  fun touchingHoldsFromFurtherThanLiningUp() {
    val s = SnapSession(contact = 10f, align = 5f)
    val box = rect(0f, 0f, 100f, 50f).snapFeatures()
    // 7 away: a corner landing on the box's side catches (a touch)...
    val touching = rect(107f, 10f, 160f, 40f).snapFeatures()
    assertEquals(-7f, Snap.move(touching, listOf(box), s).offset.x, 0.01f)
    // ...but a box far below with its side 7 off the box's side doesn't line up (softer).
    s.begin()
    val below = rect(107f, 300f, 160f, 340f).snapFeatures()
    assertEquals(0f, Snap.move(below, listOf(box), s).offset.x, 0.01f)
  }

  @Test
  fun aShapeInsideAnotherLocksFirmlyOnItsMiddle() {
    val s = SnapSession(contact = 10f, align = 5f)
    val outer = rect(0f, 0f, 200f, 100f).snapFeatures()
    // A small box 8 right and 7 down of the middle: further than sides catch, but middles hold firmly.
    val inner = rect(78f, 37f, 138f, 77f).snapFeatures()
    val r = Snap.move(inner, listOf(outer), s)
    assertEquals(-8f, r.offset.x, 0.01f)
    assertEquals(-7f, r.offset.y, 0.01f)
    assertEquals(2, r.guides.count { it is SnapGuide.Align })
  }

  @Test
  fun pulledFreeOfALockItLetsGoUntilSheMovesAway() {
    val s = SnapSession(contact = 10f, align = 5f)
    val corner = listOf(rect(100f, 100f, 200f, 160f).snapFeatures())
    fun at(x: Float, y: Float): Pt? {
      s.begin()
      return Snap.point(Pt(x, y), corner, s).also { s.end() }
    }
    // Onto the corner, then pulled away past where it catches, then back near it: left free.
    assertEquals(Pt(100f, 100f), at(96f, 97f))
    assertNull(at(85f, 85f))
    assertNull(at(95f, 95f))
    // The edges meeting there don't pull it back onto the corner either.
    assertNull(at(97f, 98f))
    // Far away and back: it catches again.
    assertNull(at(40f, 40f))
    assertEquals(Pt(100f, 100f), at(96f, 97f))
  }

  @Test
  fun aLockSheSlidesOutOfIntoAnotherDoesntLetGo() {
    val s = SnapSession(contact = 10f, align = 5f)
    val wall = listOf(LineShape(Pt(100f, 0f), Pt(100f, 400f)).snapFeatures())
    fun at(x: Float, y: Float): Pt? {
      s.begin()
      return Snap.point(Pt(x, y), wall, s).also { s.end() }
    }
    // Sliding along the wall stays on it the whole way.
    assertEquals(100f, at(104f, 100f)!!.x, 0.01f)
    assertEquals(100f, at(104f, 200f)!!.x, 0.01f)
    assertEquals(100f, at(97f, 300f)!!.x, 0.01f)
  }

  @Test
  fun moveShowsOneCrossWhereItTouches() {
    // A box resting in a corner touches both walls at once: one cross.
    val floor = LineShape(Pt(0f, 100f), Pt(300f, 100f)).snapFeatures()
    val wall = LineShape(Pt(0f, 0f), Pt(0f, 100f)).snapFeatures()
    val box = rect(3f, 40f, 63f, 97f).snapFeatures()
    val r = Snap.move(box, listOf(floor, wall), tol = 10f)
    assertEquals(-3f, r.offset.x, 0.01f)
    assertEquals(3f, r.offset.y, 0.01f)
    assertEquals(1, r.guides.count { it is SnapGuide.Touch })
  }

  @Test
  fun resizingALevelLineDoesntJumpToAnotherShapesHeight() {
    // A level line touching another line, resized from its left end: its height is nothing, so lining
    // its "bottom" up with the other line's would have thrown its length wildly.
    val other = LineShape(Pt(200f, 50f), Pt(200f, 150f)).snapFeatures()
    val box = Rect(0f, 100f, 200f, 100f)
    val (s, _) = Snap.scale(box, Pt(0f, 98.8f), 1.3f, listOf(other), tol = 10f)
    assertEquals(1.3f, s, 0.001f)
  }

  @Test
  fun handwritingLinesUpItsMiddleOnly() {
    val box = rect(0f, 0f, 200f, 100f).snapFeatures()
    // Writing whose middle is 3 off the box's middle lines up; its own left edge 2 off the box's doesn't count.
    val writing = SnapFeatures.middleOf(Rect(2f, 300f, 196f, 340f))
    val r = Snap.move(writing, listOf(box), tol = 8f)
    assertEquals(1f, r.offset.x, 0.01f)
    assertEquals(0f, r.offset.y, 0.01f)
  }

  @Test
  fun handwritingsMiddleLinesUpWithAShapesSides() {
    val box = rect(0f, 0f, 200f, 100f).snapFeatures()
    // Writing whose middle is 4 right of the box's right side: it lines up there; its own edges never do.
    val writing = SnapFeatures.middleOf(Rect(154f, 300f, 254f, 340f))
    val r = Snap.move(writing, listOf(box), tol = 8f)
    assertEquals(-4f, r.offset.x, 0.01f)
    // Its bottom 2 off the box's top doesn't count.
    val below = SnapFeatures.middleOf(Rect(500f, -60f, 600f, -2f))
    assertEquals(0f, Snap.move(below, listOf(box), tol = 8f).offset.y, 0.01f)
  }

  @Test
  fun resizingHandwritingLinesUpOnlyItsMiddle() {
    val target = rect(0f, 0f, 200f, 60f).snapFeatures()
    // Its bottom (10 + 48 × 1.02) comes within 1 of the target's bottom: a shape locks on there...
    val box = Rect(300f, 10f, 400f, 58f)
    assertEquals(50f / 48f, Snap.scale(box, Pt(300f, 10f), 1.02f, listOf(target), SnapSession(4f)).first, 0.001f)
    // ...handwriting doesn't (its middle isn't near anything).
    assertEquals(1.02f, Snap.scale(box, Pt(300f, 10f), 1.02f, listOf(target), SnapSession(4f), middleOnly = true).first, 0.001f)
  }

  @Test
  fun aRectanglesSideDraggedPastTheOtherTurnsItOver() {
    val r = rect(0f, 0f, 100f, 50f)
    // The right side's dot (index 1) dragged to x = -40: the rectangle now runs from -40 to 0.
    val g = r.withHandle(1, Pt(-40f, 25f)) as PolyShape
    assertEquals(-40f, g.points.minOf { it.x }, 0.01f)
    assertEquals(0f, g.points.maxOf { it.x }, 0.01f)
    // The dot she's dragging is still under the pen.
    assertEquals(-40f, g.handles()[1].x, 0.01f)
  }

  @Test
  fun aDistributedLoadGainsArrowsAsItLengthens() {
    val load = ShapeKind.DISTRIBUTED_LOAD.create(Pt(0f, 0f), Pt(112f, 40f)) as com.tali.notes.model.LoadShape
    assertEquals(4, load.count)
    // The right end dragged out to 224: twice as many gaps, same spacing; arrows still hang down.
    val longer = load.withHandle(1, Pt(224f, 0f)) as com.tali.notes.model.LoadShape
    assertEquals(8, longer.count)
    assertEquals(40f, longer.handles()[2].y, 0.01f)
    // Old loads (a group of a line and arrows) load as one.
    val old = GroupShape(listOf(LineShape(Pt(0f, 0f), Pt(90f, 0f))) + (0..3).map { i -> LineShape(Pt(i * 30f, 0f), Pt(i * 30f, 40f), arrowEnd = true) })
    assertEquals(com.tali.notes.model.LoadShape(Pt(0f, 0f), Pt(90f, 0f), 40f, 3), old.upgraded())
  }

  @Test
  fun dimensionIsALineWithMarks() {
    val g = ShapeKind.DIMENSION.create(Pt(0f, 0f), Pt(100f, 0f))
    assertTrue(g is LineShape && g.ticks && g.arrowStart && g.arrowEnd)
    // Dots at its two ends, like any line.
    assertEquals(2, g.handles().size)
    // A bar and a slash through each end, no arrowheads, the same size however long the line is.
    fun ends(length: Float) = ShapeKind.DIMENSION.create(Pt(0f, 0f), Pt(length, 0f)).paths(2f).drop(1).map { p -> p.first().dist(p.last()) }
    assertEquals(4, ends(100f).size)
    assertEquals(ends(40f), ends(400f))
    // Old ones (three loose lines) load as the same dimension line.
    val old = GroupShape(listOf(LineShape(Pt(0f, 0f), Pt(100f, 0f), arrowStart = true, arrowEnd = true), LineShape(Pt(0f, -8f), Pt(0f, 8f)), LineShape(Pt(100f, -8f), Pt(100f, 8f))))
    assertEquals(LineShape(Pt(0f, 0f), Pt(100f, 0f), arrowStart = true, arrowEnd = true, ticks = true), old.upgraded())
  }

  // ---- Functions ----

  private fun kind(k: com.tali.notes.model.FunctionKind) = k.create(Pt(0f, 0f), Pt(200f, 200f))

  @Test
  fun aFunctionIsCarriedOntoALineLikeAnyShape() {
    // x²: its ends at the top corners of 200 × 200, its lowest place (the origin) at the bottom's middle.
    val f = kind(com.tali.notes.model.FunctionKind.SQUARE).snapFeatures()
    assertTrue("${f.points.size} points", f.points.size <= 80 && f.segments.size <= 600)
    val slanted = LineShape(Pt(20f, 126f), Pt(190f, 296f)).snapFeatures()
    // The origin, at (100, 200), is 6/√2 from the slanted line: it goes onto it.
    val r = Snap.move(f, listOf(slanted), tol = 10f)
    assertTrue(r.guides.any { it is SnapGuide.Touch })
    val o = Pt(100f, 200f) + r.offset
    assertEquals(o.x - 90f, o.y - 196f, 0.05f)
  }

  @Test
  fun everyFunctionStaysLightEnoughToTouch() {
    for (k in com.tali.notes.model.FunctionKind.entries) {
      for (far in listOf(0f, 400f, 4000f)) {
        val g = kind(k).let { s -> if (far == 0f) s else s.withHandle(0, s.handles()[0] + Pt(far, 0f)) }
        val f = g.snapFeatures()
        assertTrue("$k at $far: ${f.points.size} points, ${f.segments.size} edges", f.points.size <= 80 && f.segments.size <= 600)
      }
    }
    val typed = com.tali.notes.model.FunctionShape.custom("sin(x)+x", Pt(0f, 0f), 300f)!!.snapFeatures()
    assertTrue(typed.points.size <= 80 && typed.segments.size <= 600)
  }

  @Test
  fun aFunctionsEndStopsOnTheLineItReaches() {
    val f = kind(com.tali.notes.model.FunctionKind.SQUARE)
    val end = f.handles()[0]
    // A level line 8 above its end: the curve grows until its end is exactly on it, not the pen.
    val level = LineShape(Pt(150f, end.y - 8f), Pt(300f, end.y - 8f)).snapFeatures()
    val (g, guides) = f.dragging(0, end + Pt(1f, 0f), listOf(level), SnapSession(10f))
    assertTrue(guides.any { it is SnapGuide.Touch })
    assertEquals(end.y - 8f, g.handles()[0].y, 0.05f)
    // An upright one beside it.
    val wall = LineShape(Pt(end.x + 5f, -500f), Pt(end.x + 5f, 300f)).snapFeatures()
    assertEquals(end.x + 5f, f.dragging(0, end + Pt(4f, 0f), listOf(wall), SnapSession(10f)).first.handles()[0].x, 0.05f)
    // Steep there: the wall is 4 from the pen and its end 17 along the curve, and it still touches
    // rather than lining up with the wall's top.
    val top = LineShape(Pt(end.x + 5f, end.y - 6f), Pt(end.x + 5f, 300f)).snapFeatures()
    val steep = f.dragging(0, end + Pt(1f, 0f), listOf(LineShape(Pt(end.x - 3f, end.y - 6f), Pt(end.x - 3f, 300f)).snapFeatures()), SnapSession(10f))
    assertEquals(end.x - 3f, steep.first.handles()[0].x, 0.05f)
    assertTrue(steep.second.single() is SnapGuide.Touch)
    assertTrue(f.dragging(0, end + Pt(1f, 0f), listOf(top), SnapSession(10f)).second.isNotEmpty())
    // Far from anything it follows the pen.
    assertTrue(f.dragging(0, end + Pt(-60f, 0f), listOf(level, wall), SnapSession(10f)).second.isEmpty())
  }

  @Test
  fun aWavesHeightAndATypedFunctionsAxisLockOnToo() {
    val sin = kind(com.tali.notes.model.FunctionKind.SIN)
    val top = sin.handles()[1]
    val level = LineShape(Pt(-100f, top.y - 7f), Pt(400f, top.y - 7f)).snapFeatures()
    assertEquals(top.y - 7f, sin.dragging(1, top + Pt(0f, -3f), listOf(level), SnapSession(10f)).first.handles()[1].y, 0.05f)
    val typed = com.tali.notes.model.FunctionShape.custom("x^{2}", Pt(0f, 0f), 300f)!!
    val end = typed.handles()[0]
    val wall = LineShape(Pt(end.x + 6f, -300f), Pt(end.x + 6f, 300f)).snapFeatures()
    assertEquals(end.x + 6f, typed.dragging(0, end + Pt(2f, 0f), listOf(wall), SnapSession(10f)).first.handles()[0].x, 0.05f)
  }

  @Test
  fun noSubjectShapeIsTooFinelyDrawnToTouch() {
    val heavy = com.tali.notes.model.ShapePacks.all.flatMap { it.shapes }.mapNotNull { s ->
      val f = s.create(Pt(0f, 0f), Pt(200f, 160f)).snapFeatures()
      if (f.points.size > 300 || f.segments.size > 2000) "${s.id}: ${f.points.size} points, ${f.segments.size} edges" else null
    }
    assertTrue(heavy.joinToString("\n"), heavy.isEmpty())
  }
}
