package com.tali.notes.canvas

import com.tali.notes.canvas.PageHomes.Item
import com.tali.notes.geometry.Rect
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Which page things go with, and when a notebook gets another page (TaliCore's `PageMovesTests` checks the same). */
class PageHomesTest {
  private val l = Pages.PORTRAIT
  private val end = l.rect(0).bottom
  private fun home(vararg items: Item, count: Int = 3) = PageHomes.of(l, items.toList(), count)

  @Test
  fun aShapeAcrossTwoPagesGoesWithTheOneItIsMoreOn() {
    val h = home(Item("up", end - 300, end + 100), Item("down", end - 100, end + 300), Item("past", 3 * l.pitch + 50, 3 * l.pitch + 90))
    assertEquals(0, h["up"])
    assertEquals(1, h["down"])
    assertEquals(2, h["past"])
  }

  @Test
  fun aStrokeGoesWithThePageItBeganOn() {
    // Most of it is hidden past the edge of page 1.
    assertEquals(0, home(Item("s", end - 50, end + 600, startY = end - 40))["s"])
  }

  @Test
  fun aGroupStaysInOnePiece() {
    val h = home(Item("a", end - 400, end - 300, group = "g"), Item("b", end + 60, end + 100, group = "g"), Item("c", end + 60, end + 100))
    assertEquals(listOf(0, 0, 1), listOf(h["a"], h["b"], h["c"]))
  }

  @Test
  fun aColouredAreaGoesWithItsLines() {
    // Its lines are on page 1, its own middle on page 2.
    assertEquals(0, home(Item("w", end - 300, end + 200, startY = end - 300), Item("f", end - 90, end + 190, walls = listOf("w")))["f"])
    // Its lines are gone: where it is.
    assertEquals(1, home(Item("f", end - 90, end + 190, walls = listOf("w")))["f"])
  }

  @Test
  fun movingAPageNeverAddsOne() {
    val hanging = Rect(100f, end + 2 * l.pitch - 300, 400f, end + 2 * l.pitch + 120)
    assertTrue(l.needed(hanging) > 3)
    assertEquals(3, l.holding(3, listOf(hanging)))
    // Drawn there, it brings a page; changed where it already hangs, it doesn't.
    assertEquals(4, l.grown(3, listOf(hanging), emptyList()))
    assertEquals(3, l.grown(3, listOf(hanging), listOf(hanging)))
    // Put back wholly past the end, it still gets its page.
    assertEquals(5, l.holding(3, listOf(l.rect(4))))
  }

  @Test
  fun undoAndRedoOnlyPutThingsBack() {
    val c = Change(emptyList(), emptyList(), pages = 1)
    assertTrue(!c.settled && c.inverse().settled && c.again().settled)
    assertEquals(-1, c.inverse().pages)
    assertEquals(1, c.again().pages)
  }
}
