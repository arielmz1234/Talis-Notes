package com.tali.notes

import android.graphics.Bitmap
import android.graphics.HardwareRenderer
import android.graphics.Matrix
import android.graphics.PixelFormat
import android.graphics.RenderNode
import android.hardware.HardwareBuffer
import android.media.ImageReader
import android.os.SystemClock
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.tali.notes.canvas.Document
import com.tali.notes.canvas.ItemRenderer
import com.tali.notes.canvas.TileCache
import com.tali.notes.data.ImageStore
import com.tali.notes.geometry.Pt
import com.tali.notes.geometry.Rect
import com.tali.notes.ink.Brushes
import com.tali.notes.ink.StrokeFactory
import com.tali.notes.model.CanvasItem
import com.tali.notes.model.InkItem
import com.tali.notes.model.PenType
import java.io.File
import kotlin.math.cos
import kotlin.math.sin
import kotlin.random.Random
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/**
 * How long a frame takes while scrolling two A4 pages full of handwriting, zoomed out so a whole
 * page shows, drawn through the canvas's own tiles ([TileCache]) on the real graphics pipeline.
 * Compares tiles drawn as display lists with tiles kept as pictures ([TileCache.layers]), and
 * checks both look the same. Writes `scroll-cost.txt` and `scroll-cost.png` (display lists left,
 * pictures right) in the app's external files folder. Run with `adb shell am instrument`.
 */
@RunWith(AndroidJUnit4::class)
class ScrollCostTest {
  private val w = 2000
  private val h = 1200

  /** About [perPage] strokes of word-like handwriting per page, on 36-unit lines. */
  private fun handwriting(pages: Int, perPage: Int): List<CanvasItem> {
    val rnd = Random(7)
    val brush = Brushes.brush(PenType.FOUNTAIN, 0xFF1B1F2A.toInt(), 1.2f)
    val marker = Brushes.brush(PenType.HIGHLIGHTER, 0x80FFD54F.toInt(), 14f)
    val items = ArrayList<CanvasItem>()
    var z = 0L
    for (page in 0 until pages) {
      val top = page * (1871f + 40f)
      var n = 0
      var line = 0
      while (n < perPage) {
        val y = top + 90f + line * 36f
        if (y > top + 1820f) break
        var x = 60f
        while (x < 1240f && n < perPage) {
          val letters = 3 + rnd.nextInt(5)
          repeat(letters) {
            val cx = x + 5f
            val pts = List(22) { k ->
              val a = k / 21f * 6.6f
              Pt(cx + 6f * sin(a) + k * 0.35f + rnd.nextFloat(), y - 9f + 9f * cos(a * 0.9f) + rnd.nextFloat())
            }
            items += InkItem("s${z}", z++, PenType.FOUNTAIN, StrokeFactory.strokeAlong(pts, brush))
            n++
            x += 13f
          }
          x += 18f
        }
        // Now and then a line highlighted.
        if (line % 9 == 4) items += InkItem("h${z}", z++, PenType.HIGHLIGHTER, StrokeFactory.strokeAlong(listOf(Pt(60f, y - 6f), Pt(600f, y - 6f)), marker))
        line++
      }
    }
    return items
  }

  private class Frames(val w: Int, val h: Int) {
    val reader: ImageReader = ImageReader.newInstance(w, h, PixelFormat.RGBA_8888, 3, HardwareBuffer.USAGE_GPU_SAMPLED_IMAGE or HardwareBuffer.USAGE_GPU_COLOR_OUTPUT)
    val root = RenderNode("root").apply { setPosition(0, 0, w, h) }
    val hw = HardwareRenderer().apply {
      setSurface(reader.surface)
      setContentRoot(root)
    }

    private fun matrix(scale: Float, x: Float, y: Float) = Matrix().apply {
      setTranslate(-x, -y)
      postScale(scale, scale)
    }

    /** Whether the last frame left pictures to render in later frames. */
    var more = false

    fun draw(scale: Float, x: Float, y: Float, tiles: TileCache, doc: Document, ahead: Boolean = false): Long {
      val t0 = SystemClock.elapsedRealtimeNanos()
      val c = root.beginRecording()
      c.drawColor(0xFFFFFFFF.toInt())
      val m = matrix(scale, x, y)
      c.concat(m)
      more = tiles.draw(c, Rect(x, y, x + w / scale, y + h / scale), scale, m, doc, ahead)
      root.endRecording()
      hw.createRenderRequest().setWaitForPresent(true).syncAndDraw()
      val t = SystemClock.elapsedRealtimeNanos() - t0
      reader.acquireLatestImage()?.close()
      return t
    }

    /** The view at rest there: drawn, settled as the canvas does ([TileCache.refreshForScale]), drawn again. */
    fun shot(scale: Float, x: Float, y: Float, tiles: TileCache, doc: Document): Bitmap {
      draw(scale, x, y, tiles, doc)
      tiles.refreshForScale(Rect(x, y, x + w / scale, y + h / scale), scale, matrix(scale, x, y))
      // As the canvas does: frames keep coming while pictures wait their turn.
      draw(scale, x, y, tiles, doc)
      repeat(60) { if (more) draw(scale, x, y, tiles, doc) }
      val c = root.beginRecording()
      c.drawColor(0xFFFFFFFF.toInt())
      val m = matrix(scale, x, y)
      c.concat(m)
      tiles.draw(c, Rect(x, y, x + w / scale, y + h / scale), scale, m, doc)
      root.endRecording()
      hw.createRenderRequest().setWaitForPresent(true).syncAndDraw()
      val image = latest()
      val bmp = Bitmap.wrapHardwareBuffer(image.hardwareBuffer!!, null)!!.copy(Bitmap.Config.ARGB_8888, false)
      image.close()
      return bmp
    }

    /** The frame just drawn there again, as a bitmap, without settling first. */
    fun shotAsIs(scale: Float, x: Float, y: Float, tiles: TileCache, doc: Document): Bitmap {
      val c = root.beginRecording()
      c.drawColor(0xFFFFFFFF.toInt())
      val m = matrix(scale, x, y)
      c.concat(m)
      tiles.draw(c, Rect(x, y, x + w / scale, y + h / scale), scale, m, doc)
      root.endRecording()
      hw.createRenderRequest().setWaitForPresent(true).syncAndDraw()
      val image = latest()
      val bmp = Bitmap.wrapHardwareBuffer(image.hardwareBuffer!!, null)!!.copy(Bitmap.Config.ARGB_8888, false)
      image.close()
      return bmp
    }

    /** The frame just drawn (it can reach the reader a moment after the draw returns). */
    private fun latest(): android.media.Image {
      repeat(100) {
        reader.acquireLatestImage()?.let { return it }
        Thread.sleep(5)
      }
      error("no frame")
    }

    fun close() {
      hw.destroy()
      reader.close()
    }
  }

  @Test
  fun scrollingTwoFullPagesZoomedOut() {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    Brushes.init(context.resources)
    val items = handwriting(2, 2200)
    val doc = Document(items)
    // Build every stroke's mesh first, as the warm-up does.
    items.forEach { (it as InkItem).stroke }
    val report = StringBuilder("strokes=${items.size}\n")
    val results = HashMap<String, Double>()
    val shots = HashMap<String, Bitmap>()
    for (scale in listOf(0.64f, 0.3f, 1.5f)) {
      for (layers in listOf(false, true)) {
        val tiles = TileCache(ItemRenderer(Brushes.renderer(), ImageStore(context.cacheDir)))
        tiles.layers = layers
        val f = Frames(w, h)
        // Warm up: record and draw the tiles once.
        repeat(5) { f.draw(scale, 0f, 0f, tiles, doc) }
        val times = ArrayList<Long>()
        // Scroll down 2 screens and back, 4 px of screen a frame.
        val span = 2 * h / scale
        var y = 0f
        var dy = 4f / scale
        repeat(240) {
          times += f.draw(scale, -100f, y, tiles, doc)
          y += dy
          if (y > span || y < 0f) dy = -dy
        }
        times.sort()
        val median = times[times.size / 2] / 1e6
        val p90 = times[times.size * 9 / 10] / 1e6
        report.append("scale=$scale layers=$layers median=${"%.2f".format(median)}ms p90=${"%.2f".format(p90)}ms\n")
        results["$scale/$layers"] = median
        if (scale == 0.64f) shots["$layers"] = f.shot(scale, -100.37f, 300.71f, tiles, doc)
        f.close()
      }
    }
    // Both ways must look the same.
    val a = shots["false"]!!
    val b = shots["true"]!!
    var differing = 0
    var worst = 0
    for (yy in 0 until h) for (xx in 0 until w) {
      val p = a.getPixel(xx, yy)
      val q = b.getPixel(xx, yy)
      val d = maxOf(kotlin.math.abs((p shr 16 and 255) - (q shr 16 and 255)), kotlin.math.abs((p shr 8 and 255) - (q shr 8 and 255)), kotlin.math.abs((p and 255) - (q and 255)))
      worst = maxOf(worst, d)
      if (d > 24) differing++
    }
    report.append("differing(>24)=$differing worst=$worst\n")
    val dir = context.getExternalFilesDir(null)!!
    val sheet = Bitmap.createBitmap(w * 2, h, Bitmap.Config.ARGB_8888)
    android.graphics.Canvas(sheet).apply {
      drawBitmap(a, 0f, 0f, null)
      drawBitmap(b, w.toFloat(), 0f, null)
    }
    File(dir, "scroll-cost.png").outputStream().use { sheet.compress(Bitmap.CompressFormat.PNG, 100, it) }
    File(dir, "scroll-cost.txt").writeText(report.toString())
    assertTrue("pictures look different:\n$report", differing < w * h / 20000)
  }

  /** Scrolling down 10 full pages zoomed out, so new tiles keep coming into view. */
  @Test
  fun scrollingDownALongNotebook() {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    Brushes.init(context.resources)
    val items = handwriting(10, 2200)
    val doc = Document(items)
    items.forEach { (it as InkItem).stroke }
    val report = StringBuilder("strokes=${items.size}\n")
    val scale = 0.64f
    for (way in listOf("lists", "pictures", "lists", "pictures")) {
      val tiles = TileCache(ItemRenderer(Brushes.renderer(), ImageStore(context.cacheDir)))
      tiles.layers = way != "lists"
      val f = Frames(w, h)
      repeat(3) { f.draw(scale, -100f, 0f, tiles, doc) }
      val times = ArrayList<Long>()
      var y = 0f
      // 12 screen pixels a frame (a brisk scroll), for 400 frames.
      repeat(400) {
        times += f.draw(scale, -100f, y, tiles, doc)
        y += 12f / scale
      }
      f.close()
      val sorted = times.sorted()
      fun ms(q: Double) = "%.1f".format(sorted[((sorted.size - 1) * q).toInt()] / 1e6)
      val over = times.count { it > 16_700_000 }
      report.append("$way: median ${ms(0.5)} p90 ${ms(0.9)} p99 ${ms(0.99)} max ${ms(1.0)} ms, over 16.7 ms: $over of 400\n")
    }
    File(context.getExternalFilesDir(null)!!, "scroll-long.txt").writeText(report.toString())
  }

  /**
   * Pinching out from 150% to 30% and back in, slowly and briskly, around a point on the page:
   * each frame's time, so a frame that renders every picture at once shows as a spike.
   */
  @Test
  fun zoomingOutAndIn() {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    Brushes.init(context.resources)
    val args = InstrumentationRegistry.getArguments()
    val low = args.getString("low")?.toFloat() ?: 0.3f
    val high = args.getString("high")?.toFloat() ?: 1.5f
    val items = handwriting(args.getString("pages")?.toInt() ?: 3, 2200)
    val doc = Document(items)
    items.forEach { (it as InkItem).stroke }
    val report = StringBuilder("strokes=${items.size}" + "\n")
    for (step in listOf(1.006f, 1.02f, 1.05f)) for (way in listOf("lists", "pictures", "readied")) {
      val tiles = TileCache(ItemRenderer(Brushes.renderer(), ImageStore(context.cacheDir)))
      tiles.layers = way != "lists"
      val f = Frames(w, h)
      // The point under the fingers stays put: world (660, 1900) at the screen's middle.
      fun at(scale: Float) = Pair(660f - w / 2f / scale, 1900f - h / 2f / scale)
      var scale = high
      repeat(3) { at(scale).let { (x, y) -> f.draw(scale, x, y, tiles, doc) } }
      if (way == "readied") {
        // The view rests a moment first, as after opening, readying what's round it.
        val (x, y) = at(scale)
        var n = 0
        val warmTimes = ArrayList<Long>()
        do warmTimes += f.draw(scale, x, y, tiles, doc, ahead = true) while (f.more && ++n < 300)
        report.append("  readied in $n frames: " + warmTimes.joinToString { "%.0f".format(it / 1e6) } + " ms" + "\n")
      }
      val times = ArrayList<Long>()
      var dir = -1
      while (true) {
        scale = if (dir < 0) scale / step else scale * step
        if (scale < low) dir = 1
        val (x, y) = at(scale)
        val ft = f.draw(scale, x, y, tiles, doc)
        times += ft
        if (ft > 16_700_000) report.append("  slow ${"%.1f".format(ft / 1e6)} ms at ${"%.3f".format(scale)}" + "\n")
        if (dir > 0 && scale > high) break
      }
      f.close()
      val sorted = times.sorted()
      fun ms(q: Double) = "%.1f".format(sorted[((sorted.size - 1) * q).toInt()] / 1e6)
      val over = times.count { it > 16_700_000 }
      report.append("step $step $way: ${times.size} frames, median ${ms(0.5)} p90 ${ms(0.9)} p99 ${ms(0.99)} max ${ms(1.0)} ms, over 16.7 ms: $over" + "\n")
    }
    File(context.getExternalFilesDir(null)!!, "zoom-cost.txt").writeText(report.toString())
  }

  /**
   * Mid-scroll, tile pictures sit between pixels; where two meet, a line crossing from one into the
   * other must stay as dark as elsewhere (no light seam), at rest and while moving.
   */
  @Test
  fun noSeamWhereTilesMeet() {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    Brushes.init(context.resources)
    val pen = Brushes.brush(PenType.FINELINER, 0xFF000000.toInt(), 1.6f)
    val dot = Brushes.brush(PenType.FINELINER, 0xFF000000.toInt(), 2f)
    // A level and an upright line across the tile corner at (768, 768), and enough dots in each of
    // the four tiles that they're kept as pictures.
    val items = ArrayList<CanvasItem>()
    items += InkItem("level", 0, PenType.FINELINER, StrokeFactory.strokeAlong(listOf(Pt(500f, 700f), Pt(1000f, 700f)), pen))
    items += InkItem("upright", 1, PenType.FINELINER, StrokeFactory.strokeAlong(listOf(Pt(700f, 500f), Pt(700f, 1000f)), pen))
    var z = 2L
    for (tx in 0..1) for (ty in 0..1) repeat(30) { k ->
      val x = 420f + tx * 768f + (k % 6) * 30f
      val y = 300f + ty * 768f + (k / 6) * 30f
      items += InkItem("d$z", z++, PenType.FINELINER, StrokeFactory.strokeAlong(listOf(Pt(x, y), Pt(x + 3f, y)), dot))
    }
    val doc = Document(items)
    items.forEach { (it as InkItem).stroke }
    val scale = 0.6371f
    val report = StringBuilder()
    var worstDip = 0
    for (layers in listOf(false, true)) {
      val tiles = TileCache(ItemRenderer(Brushes.renderer(), ImageStore(context.cacheDir)))
      tiles.layers = layers
      val f = Frames(w, h)
      f.draw(scale, 13.37f, 9.81f, tiles, doc)
      // Moved a fraction of a pixel and not settled: pictures drawn between pixels.
      for ((x, y) in listOf(13.37f + 0.43f / scale to 9.81f + 0.71f / scale, 13.37f to 9.81f)) {
        f.draw(scale, x, y, tiles, doc)
        val img = f.shotAsIs(scale, x, y, tiles, doc)
        // Along the level line, through the upright tile edge, and down the upright line.
        val rowY = ((700f - y) * scale).toInt()
        val colX = ((700f - x) * scale).toInt()
        val edge = ((768f - x) * scale).toInt()
        fun darkness(px: Int) = 255 - (px and 255)
        val along = (edge - 20..edge + 20).map { darkness(img.getPixel(it, rowY)) }
        val down = ((768f - y) * scale).toInt().let { e -> (e - 20..e + 20).map { darkness(img.getPixel(colX, it)) } }
        val dip = maxOf(along.max() - along.min(), down.max() - down.min())
        worstDip = maxOf(worstDip, dip)
        report.append("layers=$layers at $x,$y: darkness along ${along.min()}..${along.max()}, down ${down.min()}..${down.max()}\n")
      }
      f.close()
    }
    File(context.getExternalFilesDir(null)!!, "tile-seams.txt").writeText(report.toString())
    assertTrue("a seam where tiles meet:\n$report", worstDip <= 24)
  }
}
