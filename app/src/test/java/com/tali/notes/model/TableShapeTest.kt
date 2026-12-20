package com.tali.notes.model

import com.tali.notes.geometry.Affine
import com.tali.notes.geometry.Pt
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs

/** The same cases as the iPad app's TableShapeTests. */
class TableShapeTest {
  private val table = ShapeKind.TABLE.create(Pt(100f, 100f), Pt(400f, 250f)) as TableShape

  private fun near(a: List<Float>, vararg b: Float) {
    assertEquals(b.size, a.size)
    a.zip(b.toList()).forEach { (x, y) -> assertEquals(y, x, 0.01f) }
  }

  @Test
  fun startsThreeByThreeInTheBoxDrawn() {
    near(table.cols, 100f, 100f, 100f)
    near(table.rows, 50f, 50f, 50f)
    assertEquals(5, table.paths(2f).size)
    val b = table.bounds(0f)
    assertEquals(100f, b.left, 0.01f)
    assertEquals(250f, b.bottom, 0.01f)
  }

  @Test
  fun aLineInsideMovesBetweenItsNeighbours() {
    val t = table.withHandle(0, Pt(230f, 90f)) as TableShape
    near(t.cols, 130f, 70f, 100f)
    // Never past the next line.
    near((table.withHandle(0, Pt(900f, 100f)) as TableShape).cols, 190f, 10f, 100f)
    near((table.withHandle(4, Pt(0f, 180f)) as TableShape).rows, 50f, 30f, 70f)
  }

  @Test
  fun theOutsideLineChangesOnlyTheLast() {
    near((table.withHandle(2, Pt(460f, 100f)) as TableShape).cols, 100f, 100f, 160f)
    near((table.withHandle(5, Pt(100f, 0f)) as TableShape).rows, 50f, 50f, 10f)
  }

  @Test
  fun aLineSettlesWhereTheTwoAreEqual() {
    near(table.withHandle(0, Pt(230f, 100f)).let { it as TableShape }.dragged(0, Pt(203f, 100f), even = true).cols, 100f, 100f, 100f)
    near(table.dragged(2, Pt(404f, 100f), even = true).cols, 100f, 100f, 100f)
    near(table.dragged(2, Pt(404f, 100f), even = false).cols, 100f, 100f, 104f)
  }

  @Test
  fun thePlusAddsAndTakesAway() {
    val right = table.addColumns
    assertEquals(Pt(400f, 175f), table.handles()[right])
    assertEquals(4, (table.withHandle(right, Pt(490f, 175f)) as TableShape).cols.size)
    assertEquals(6, (table.withHandle(right, Pt(710f, 175f)) as TableShape).cols.size)
    assertEquals(3, (table.withHandle(right, Pt(380f, 175f)) as TableShape).cols.size)
    assertEquals(2, (table.withHandle(right, Pt(330f, 175f)) as TableShape).cols.size)
    assertEquals(1, (table.withHandle(right, Pt(-900f, 175f)) as TableShape).cols.size)
    assertEquals(TableShape.MOST, (table.withHandle(right, Pt(1e7f, 175f)) as TableShape).cols.size)
    assertEquals(5, (table.withHandle(table.addRows, Pt(250f, 350f)) as TableShape).rows.size)
  }

  @Test
  fun whatIsThereStaysPutWhenOneIsAdded() {
    val t = (table.withHandle(0, Pt(230f, 100f)) as TableShape)
    val more = t.resized(4, 4)
    assertEquals(t.handles().take(3), more.handles().take(3))
    near(more.cols, 130f, 70f, 100f, 100f)
  }

  @Test
  fun cellsKeepTheirColours() {
    assertEquals(0 to 2, table.cellAt(Pt(390f, 110f)))
    assertNull(table.cellAt(Pt(401f, 110f)))
    assertNull(table.cellAt(Pt(90f, 110f)))
    var t = table
    for (c in 0..2) t = t.filled(0, c, 0x55112233)
    t = t.filled(2, 1, 7)
    // The whole first row is coloured, so a new column's first cell is too.
    val wider = t.resized(3, 4)
    assertEquals(0x55112233, wider.fill(0, 3))
    assertEquals(0, wider.fill(2, 3))
    assertEquals(7, wider.fill(2, 1))
    val fewer = wider.resized(2, 2)
    assertEquals(2, fewer.areas().size)
    assertTrue(fewer.filled(0, 0, null).filled(0, 1, null).fills.isEmpty())
  }

  @Test
  fun turnedAndSavedItStaysTheSameTable() {
    val t = table.filled(1, 1, 5).transformed(Affine.rotateAround(Pt(0f, 0f), 0.7f)) as TableShape
    // Every dot dropped where it is changes nothing.
    t.handles().forEachIndexed { i, p ->
      val same = t.withHandle(i, p) as TableShape
      near(same.cols, *t.cols.toFloatArray())
      near(same.rows, *t.rows.toFloatArray())
    }
    val json = Json.encodeToString(ShapeGeometry.serializer(), t)
    assertTrue(json.startsWith("{\"type\":\"table\""))
    assertEquals(t, Json.decodeFromString(ShapeGeometry.serializer(), json))
  }

  @Test
  fun otherShapesCanMeetItsLines() {
    val s = table.snapFeatures()
    assertTrue(Pt(200f, 100f) in s.points)
    assertTrue(s.segments.any { it == Pt(200f, 100f) to Pt(200f, 250f) })
  }

  @Test
  fun rubbingAlongALineMergesTheCellsEitherSide() {
    val got = table.rubbed(Pt(201f, 105f), Pt(199f, 145f), 6f)
    assertEquals(40f, got["v:0:0"]!!, 0.5f)
    assertTrue(got["v:0:0"]!! >= table.rubNeeded("v:0:0"))
    val t = table.mergedAcross("v:0:0")!!
    assertEquals(listOf(listOf(0, 0, 1, 2)), t.merges)
    // The line between them is gone in the top row only.
    assertTrue(t.hidesColumnLine(0, 0))
    assertTrue(!t.hidesColumnLine(0, 1))
    val line = t.paths(2f).first { it.size == 2 && it.all { p -> abs(p.x - 200f) < 0.01f } }
    assertEquals(150f, minOf(line[0].y, line[1].y), 0.01f)
    // Tapping either half finds the merged cell.
    assertEquals(0 to 0, t.cellAt(Pt(280f, 120f)))
  }

  @Test
  fun crossingALineMergesNothing() {
    assertTrue(table.rubbed(Pt(150f, 120f), Pt(250f, 126f), 6f).keys.none { it.startsWith("v") })
    assertTrue(table.rubbed(Pt(150f, 120f), Pt(250f, 126f), 6f).isEmpty())
  }

  @Test
  fun mergesStayRectangles() {
    val t = table.mergedAcross("v:0:0")!!.mergedAcross("h:0:1")!!
    assertEquals(listOf(listOf(0, 0, 2, 2)), t.merges)
  }

  @Test
  fun aMergedCellIsFilledWholeAndSplitsBack() {
    val t = table.mergedAcross("v:0:0")!!.filled(0, 1, 0xFFFF0000.toInt())
    val areas = t.areas()
    assertEquals(1, areas.size)
    assertEquals(300f, areas[0].first.maxOf { it.x }, 0.01f)
    val split = t.splitAlong(listOf(Pt(200f, 102f), Pt(201f, 125f), Pt(200f, 148f)), 6f)!!
    assertTrue(split.merges.isEmpty())
    // A line drawn somewhere else splits nothing.
    assertNull(t.splitAlong(listOf(Pt(250f, 102f), Pt(250f, 148f)), 6f))
  }

  @Test
  fun mergesSurviveSavingAndOldTablesLoad() {
    val t: ShapeGeometry = table.mergedAcross("v:0:0")!!
    val json = Json { ignoreUnknownKeys = true }
    val back = json.decodeFromString(ShapeGeometry.serializer(), json.encodeToString(ShapeGeometry.serializer(), t)) as TableShape
    assertEquals((t as TableShape).merges, back.merges)
    val old = json.decodeFromString(ShapeGeometry.serializer(), json.encodeToString(ShapeGeometry.serializer(), table)) as TableShape
    assertTrue(old.merges.isEmpty())
  }

  @Test
  fun fewerRowsKeepWhatsLeftOfAMerge() {
    val t = table.mergedAcross("h:0:0")!!.mergedAcross("h:1:0")!!
    assertEquals(listOf(listOf(0, 0, 3, 1)), t.merges)
    assertEquals(listOf(listOf(0, 0, 2, 1)), t.resized(2, 3).merges)
    assertTrue(t.resized(1, 3).merges.isEmpty())
  }
}
