package com.tali.notes.pptx

import java.io.File
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * The shared sample presentation (testdata/sample-deck, also read by the iPad app's core tests)
 * read into the slide model: the same checks as the iPad's `SlideReaderTests`.
 */
class PptxReaderTest {
  private fun deck(): Deck {
    val repo = File("..").canonicalFile
    ShapeGeometry.source = { File(repo, "app/src/main/assets/pptx/presets.xml").inputStream() }
    val root = File(repo, "testdata/sample-deck")
    val out = File.createTempFile("sample", ".pptx")
    ZipOutputStream(out.outputStream()).use { z ->
      root.walkTopDown().filter { it.isFile }.forEach { f ->
        z.putNextEntry(ZipEntry(f.relativeTo(root).invariantSeparatorsPath))
        f.inputStream().use { it.copyTo(z) }
        z.closeEntry()
      }
    }
    return PptxDocument(out).use { it.deck }
  }

  private fun shapes(s: Slide) = s.elements.filterIsInstance<ShapeEl>()

  @Test
  fun readsSlidesAndSize() {
    val d = deck()
    assertEquals(3, d.slides.size)
    assertEquals(960f, d.width, 0.01f)
    assertEquals(540f, d.height, 0.01f)
  }

  @Test
  fun placeholdersInheritPlaceAndStyle() {
    val d = deck()
    val title = shapes(d.slides[0]).first { it.text?.paragraphs?.firstOrNull()?.runs?.firstOrNull()?.text == "Introduction to Statics" }
    assertEquals(66f, title.box.x, 0.1f)
    val run = title.text!!.paragraphs[0].runs[0]
    assertEquals(44f, run.size)
    assertEquals("Calibri Light", run.font)
    assertEquals(0xFF2E2A5C.toInt(), run.argb)
    assertTrue(shapes(d.slides[0]).any { (it.fill as? Fill.Solid)?.argb == 0xFF7A4ED6.toInt() })
  }

  @Test
  fun bulletsLevelsAndRightToLeft() {
    val body = shapes(deck().slides[0]).mapNotNull { it.text }.first { it.paragraphs.size == 5 }
    assertEquals("•", body.paragraphs[0].bullet?.text)
    assertEquals(Symbols.Kind.TRI_RIGHT, body.paragraphs[2].bullet?.glyph?.kind)
    assertEquals(24f, body.paragraphs[2].runs[0].size)
    val hebrew = body.paragraphs[4]
    assertTrue(hebrew.rtl)
    assertEquals(Align.RIGHT, hebrew.align)
    assertNull(hebrew.bullet)
    assertEquals("Arial", hebrew.runs[0].font)
  }

  @Test
  fun numbersStylesShapesAndGroups() {
    val els = deck().slides[1].elements
    val steps = els.filterIsInstance<ShapeEl>().mapNotNull { it.text }.first { it.paragraphs.size == 3 }
    assertEquals(listOf("1.", "2.", "3."), steps.paragraphs.map { it.bullet?.text })
    val support = els.filterIsInstance<ShapeEl>().first { it.text?.paragraphs?.firstOrNull()?.runs?.firstOrNull()?.text == "Support" }
    assertEquals(0xFF7A4ED6.toInt(), (support.fill as Fill.Solid).argb)
    assertEquals(0xFFFFFFFF.toInt(), support.text!!.paragraphs[0].runs[0].argb)
    assertTrue(els.filterIsInstance<ShapeEl>().any { it.line?.tail?.kind == "triangle" && it.line.dash != null })
    assertTrue(els.filterIsInstance<GroupEl>().any { kotlin.math.abs(it.box.rot + 10f) < 0.01f && it.children.size == 2 })
  }

  @Test
  fun tableAndChart() {
    val els = deck().slides[2].elements
    val table = els.filterIsInstance<TableEl>().first()
    assertEquals(4, table.rows.size)
    assertEquals(3, table.columns.size)
    assertEquals(0xFF7A4ED6.toInt(), (table.rows[0].cells[0].fill as Fill.Solid).argb)
    assertTrue(table.rows[0].cells[0].text!!.paragraphs[0].runs[0].bold)
    val chart = els.filterIsInstance<ChartEl>().first().chart
    assertEquals(ChartKind.BAR, chart.kind)
    assertEquals(2, chart.series.size)
    assertEquals(listOf("Steel", "Concrete", "Timber"), chart.categories)
    assertEquals(listOf(7.9, 16.1, 21.4), chart.series[1].values.filterNotNull())
    assertNotNull(chart.legend)
    assertEquals("b", chart.legend)
    // Its labels say only "show the value": PowerPoint reads the switches left out as on.
    assertTrue(chart.showValues && chart.showSeries && chart.showCategory && chart.labelKey)
    assertTrue(!chart.showPercent)
  }
}
