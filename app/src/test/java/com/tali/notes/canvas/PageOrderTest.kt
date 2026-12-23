package com.tali.notes.canvas

import org.junit.Assert.assertEquals
import org.junit.Test

class PageOrderTest {
  @Test fun deleteSome() = assertEquals(listOf(0, 2, 4), Pages.withoutPages(5, setOf(1, 3)))

  @Test fun deleteAll() = assertEquals(emptyList<Int>(), Pages.withoutPages(3, setOf(0, 1, 2)))

  @Test fun copiesSitAfterTheirPage() = assertEquals(listOf(0, 1, 1, 2, 3, 3), Pages.withCopies(4, setOf(1, 3)))

  @Test
  fun onlyWritingIsCutAtThePageEdge() {
    val r = Pages.PORTRAIT.rect(0)
    val across = com.tali.notes.geometry.Rect(100f, r.bottom - 300f, 400f, r.bottom + 100f)
    for (between in listOf(false, true)) {
      assertEquals(null, Pages.PORTRAIT.clipFor(com.tali.notes.model.ImageItem("f", 1, "fill-ff00ff00-a.png", across), 3, between))
      assertEquals(null, Pages.PORTRAIT.clipFor(com.tali.notes.model.ImageItem("p", 1, "a.jpg", across), 3, between))
    }
  }
}
