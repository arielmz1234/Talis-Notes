package com.tali.notes

import com.tali.notes.canvas.Change
import com.tali.notes.canvas.Document
import com.tali.notes.data.ItemCodec
import com.tali.notes.data.ItemRow
import com.tali.notes.geometry.Affine
import com.tali.notes.geometry.Pt
import com.tali.notes.geometry.Rect
import com.tali.notes.model.ImageItem
import com.tali.notes.model.LineShape
import com.tali.notes.model.PenType
import com.tali.notes.model.ShapeItem
import com.tali.notes.model.withGroup
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Groups are kept with what's in them, the same way in both apps, and page counts undo. */
class GroupTest {
  private val box = Rect(0f, 0f, 10f, 10f)
  private val line = ShapeItem("a", 1, PenType.FINELINER, -0x1000000, 2f, LineShape(Pt(0f, 0f), Pt(10f, 10f)), knownBounds = box)

  @Test
  fun aGroupIsSavedAndReadBack() {
    for (item in listOf(line, ImageItem("b", 2, "x.jpg", box))) {
      val row = ItemCodec.encode(item.withGroup("g-1"))
      assertEquals("g-1", ItemCodec.decode(row)!!.group)
      assertTrue(row.payload.decodeToString().contains("\"group\":\"g-1\""))
      assertNull(ItemCodec.decode(ItemCodec.encode(item))!!.group)
    }
  }

  @Test
  fun aStrokeKeepsItsGroupInThePenColumn() {
    val row = ItemRow("s", 1, ItemCodec.KIND_INK, "FOUNTAIN/LOCKED/G=g-1", -0x1000000, 2f, ByteArray(0), 0f, 0f, 10f, 10f)
    val item = ItemCodec.decode(row)!!
    assertEquals("g-1", item.group)
    assertTrue(item.locked)
    assertNull(ItemCodec.decode(ItemRow("s", 1, ItemCodec.KIND_INK, "FOUNTAIN", -0x1000000, 2f, ByteArray(0), 0f, 0f, 10f, 10f))!!.group)
  }

  @Test
  fun aGroupStaysThroughEdits() {
    val g = ImageItem("b", 2, "x.jpg", box).withGroup("g-1") as ImageItem
    assertEquals("g-1", g.transformed(Affine.translate(5f, 5f)).group)
    assertEquals("g-1", g.withLocked(true).withZ(9).group)
    assertEquals("g-1", g.flipped(true).inFront(true, 4).group)
    assertNull(g.withGroup(null).group)
  }

  @Test
  fun addingAPageUndoes() {
    val d = Document(emptyList())
    var pages = 3
    d.listeners += { pages += it.pages }
    d.commit(Change(emptyList(), emptyList(), pages = 1))
    assertEquals(4, pages)
    d.undo()
    assertEquals(3, pages)
    d.redo()
    assertEquals(4, pages)
  }
}
