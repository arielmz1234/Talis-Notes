package com.tali.notes.pptx

import java.io.File
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Prints one slide's text as read and laid out (deck and slide on build/pptx-debug.txt). */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], application = android.app.Application::class)
class PptxDebugTest {
  @Test
  fun dump() {
    val f = File("build/pptx-debug.txt")
    assumeTrue(f.isFile)
    val (path, num) = f.readLines().let { it[0] to it[1].toInt() }
    PptxRenderShotTest.setUpAssets()
    PptxDocument(File(path)).use { doc ->
      val slide = doc.deck.slides[num - 1]
      fun walk(e: El, d: String) {
        when (e) {
          is ShapeEl -> {
            println("${d}shape ${e.box} fill=${e.fill} line=${e.line?.width}")
            e.text?.let { t ->
              println("$d  text insets ${t.insetL},${t.insetT},${t.insetR},${t.insetB} anchor=${t.anchor} rect=${e.textRect}")
              t.paragraphs.forEach { p -> println("$d  para align=${p.align} marL=${p.marL} ind=${p.indent} ln=${p.lineSpacing} bef=${p.spaceBefore} bullet=${p.bullet?.text}"); p.runs.forEach { r -> println("$d    run '${r.text}' ${r.font} ${r.size} b=${r.bold} c=${Integer.toHexString(r.argb)}") } }
              val layout = TextLayout(t, e.textRect.r - e.textRect.l - t.insetL - t.insetR)
              layout.lines.forEach { l -> println("$d    line ${l.start}-${l.end} w=${l.width} x0=${l.x0} top=${l.top} h=${l.height}") }
            }
          }
          is GroupEl -> { println("${d}group ${e.box}"); e.children.forEach { walk(it, "$d  ") } }
          else -> println("$d${e.javaClass.simpleName} ${e.box}")
        }
      }
      slide.elements.forEach { walk(it, "") }
    }
  }
}
