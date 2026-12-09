package com.tali.notes

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.tali.notes.canvas.Change
import com.tali.notes.geometry.Pt
import com.tali.notes.ink.Brushes
import com.tali.notes.ink.StrokeFactory
import com.tali.notes.model.CanvasItem
import com.tali.notes.model.InkItem
import com.tali.notes.model.PaperStyle
import com.tali.notes.model.PenType
import kotlin.math.cos
import kotlin.math.sin
import kotlin.random.Random
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Not a regular test: adds "Dense notes", two A4 pages full of handwriting (about 2,200 strokes a
 * page), for trying scrolling zoomed out in the app. Runs only when asked: `-e dense true`
 * (`-e pages 12` for more pages).
 */
@RunWith(AndroidJUnit4::class)
class DenseNotebookTest {
  @Test
  fun makeDenseNotebook() = runBlocking {
    assumeTrue(InstrumentationRegistry.getArguments().getString("dense") == "true")
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    Brushes.init(context.resources)
    val repo = context.talisApp.repository
    val pages = InstrumentationRegistry.getArguments().getString("pages")?.toInt() ?: 2
    val meta = repo.create(if (pages == 2) "Dense notes" else "Dense notes $pages", PaperStyle.LINES, pages = pages)
    val rnd = Random(7)
    val brush = Brushes.brush(PenType.FOUNTAIN, 0xFF1B1F2A.toInt(), 1.2f)
    val blue = Brushes.brush(PenType.FOUNTAIN, 0xFF2F5BD3.toInt(), 1.2f)
    val marker = Brushes.brush(PenType.HIGHLIGHTER, 0x80FFD54F.toInt(), 14f)
    val items = ArrayList<CanvasItem>()
    var z = 0L
    for (page in 0 until pages) {
      val top = page * (1871f + 40f)
      var line = 0
      while (true) {
        val y = top + 110f + line * 34f
        if (y > top + 1820f) break
        var x = 70f
        val pen = if (line % 7 == 3) blue else brush
        while (x < 1240f) {
          repeat(3 + rnd.nextInt(5)) {
            val cx = x + 5f
            val pts = List(22) { k ->
              val a = k / 21f * 6.6f
              Pt(cx + 6f * sin(a) + k * 0.35f + rnd.nextFloat(), y - 9f + 9f * cos(a * 0.9f) + rnd.nextFloat())
            }
            items += InkItem("dense-$z", z++, PenType.FOUNTAIN, StrokeFactory.strokeAlong(pts, pen))
            x += 13f
          }
          x += 18f
        }
        if (line % 9 == 4) items += InkItem("dense-$z", z++, PenType.HIGHLIGHTER, StrokeFactory.strokeAlong(listOf(Pt(70f, y - 6f), Pt(620f, y - 6f)), marker))
        line++
      }
    }
    items.chunked(250).forEach { repo.applyChange(meta.id, Change(emptyList(), it)) }
    delay(3000) // let the writer thread finish
  }
}
