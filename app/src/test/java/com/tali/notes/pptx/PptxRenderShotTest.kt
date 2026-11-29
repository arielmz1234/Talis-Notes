package com.tali.notes.pptx

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Typeface
import java.io.File
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Draws every slide of the decks in the folder named on the first line of build/pptx-decks.txt (or
 * by PPTX_DECKS) to build/pptx-shots/<deck>/NN.png (a second line limits it to decks starting so), to compare with PowerPoint's own export of
 * them. Skipped when no folder is given (the decks aren't in the repository).
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], application = android.app.Application::class)
class PptxRenderShotTest {
  @Test
  fun rendersDecks() {
    // Gradle's configuration cache keeps the environment it first saw, so a file can name the folder too.
    val named = File("build/pptx-decks.txt").takeIf { it.isFile }?.readLines()
    val dir = (named?.getOrNull(0)?.takeIf { it.isNotBlank() } ?: System.getProperty("PPTX_DECKS") ?: System.getenv("PPTX_DECKS"))?.let(::File)
    assumeTrue(dir != null && dir.isDirectory)
    setUpAssets()
    val only = named?.getOrNull(1)?.takeIf { it.isNotBlank() } ?: System.getProperty("PPTX_ONLY") ?: System.getenv("PPTX_ONLY")
    val out = File("build/pptx-shots").apply { mkdirs() }
    for (f in dir!!.listFiles { f -> f.name.endsWith(".pptx") }!!.sortedBy { it.name }) {
      if (only != null && !f.name.startsWith(only)) continue
      val name = f.nameWithoutExtension
      val target = File(out, name).apply { mkdirs() }
      val t0 = System.currentTimeMillis()
      PptxDocument(f).use { doc ->
        val deck = doc.deck
        val px = 1600
        val k = px / deck.width
        val painter = SlidePainter(deck, k)
        deck.slides.forEachIndexed { i, slide ->
          val bmp = Bitmap.createBitmap(px, (deck.height * k).toInt(), Bitmap.Config.ARGB_8888)
          val c = Canvas(bmp)
          c.scale(k, k)
          painter.draw(c, slide)
          File(target, "%02d.png".format(i + 1)).outputStream().use { bmp.compress(Bitmap.CompressFormat.PNG, 100, it) }
        }
        println("PPTX $name: ${deck.slides.size} slides in ${System.currentTimeMillis() - t0} ms, ${doc.failures.size} failures")
        doc.failures.distinctBy { it.toString() }.take(5).forEach { println("  " + it.stackTraceToString().lines().take(4).joinToString(" | ")) }
      }
    }
  }

  companion object {
    fun setUpAssets() {
      val assets = File("src/main/assets/pptx")
      ShapeGeometry.source = { File(assets, "presets.xml").inputStream() }
      Widths.source = { File(assets, "widths.txt").inputStream() }
      FontBook.loader = { name -> File(assets, "fonts/$name").takeIf { it.isFile }?.let { Typeface.createFromFile(it) } }
    }
  }
}
