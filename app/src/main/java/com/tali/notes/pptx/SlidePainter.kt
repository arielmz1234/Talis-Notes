package com.tali.notes.pptx

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.BlurMaskFilter
import android.graphics.Canvas
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.DashPathEffect
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PathMeasure
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.sin

/** Blur radii against the effect's radius, matched to PowerPoint's export by eye. */
private const val SOFT_BLUR = 0.68f
/** How far in a soft edge is half faded, against its radius. */
private const val SOFT_INSET = 0.85f
private const val GLOW_BLUR = 0.45f

/**
 * Draws a [Slide] onto a canvas whose units are the slide's points (scale the canvas for pixels).
 * [pixelsPerPoint] is how sharp pictures need to be decoded. Not thread-safe: one per thread.
 */
class SlidePainter(private val deck: Deck, private val pixelsPerPoint: Float) {
  private val bitmaps = HashMap<String, Bitmap?>()

  fun draw(canvas: Canvas, slide: Slide) {
    canvas.save()
    canvas.clipRect(0f, 0f, deck.width, deck.height)
    paintFill(canvas, slide.background, RectF(0f, 0f, deck.width, deck.height), null)
    slide.elements.forEach { element(canvas, it) }
    canvas.restore()
  }

  private fun element(c: Canvas, el: El) {
    runCatching {
      when (el) {
        is ShapeEl -> shape(c, el)
        is PictureEl -> picture(c, el)
        is GroupEl -> group(c, el)
        is TableEl -> table(c, el)
        is ChartEl -> ChartPainter(c, el.chart, el.box).draw()
      }
    }
  }

  private inline fun placed(c: Canvas, box: Box, flips: Boolean, block: () -> Unit) {
    c.save()
    c.translate(box.x, box.y)
    if (box.rot != 0f) c.rotate(box.rot, box.w / 2, box.h / 2)
    if (flips && box.flipH) c.scale(-1f, 1f, box.w / 2, box.h / 2)
    if (flips && box.flipV) c.scale(1f, -1f, box.w / 2, box.h / 2)
    block()
    c.restore()
  }

  // ---- shapes ----

  private fun pathOf(g: GeoPath): Path {
    val p = Path()
    for (cmd in g.cmds) {
      when (cmd) {
        is PathCmd.Move -> p.moveTo(cmd.x, cmd.y)
        is PathCmd.Line -> p.lineTo(cmd.x, cmd.y)
        is PathCmd.Cubic -> p.cubicTo(cmd.x1, cmd.y1, cmd.x2, cmd.y2, cmd.x, cmd.y)
        PathCmd.Close -> p.close()
      }
    }
    return p
  }

  private fun shape(c: Canvas, s: ShapeEl) {
    val box = s.box
    placed(c, box, flips = true) {
      val paths = s.paths.map { it to pathOf(it) }
      val bounds = RectF(0f, 0f, box.w, box.h)
      s.shadow?.let { sh ->
        if (s.fill !is Fill.None || s.line != null) {
          // The shadow falls the same way on the page whichever way the shape is turned.
          c.save()
          val a = Math.toRadians(-box.rot.toDouble())
          var dx = (sh.dx * cos(a) - sh.dy * sin(a)).toFloat()
          var dy = (sh.dx * sin(a) + sh.dy * cos(a)).toFloat()
          if (box.flipH) dx = -dx
          if (box.flipV) dy = -dy
          c.translate(dx, dy)
          shapeShadow(c, sh, box)
          val p = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = sh.argb
            if (sh.blur > 0.5f) maskFilter = BlurMaskFilter(sh.blur / 2 / sh.blurShrink, BlurMaskFilter.Blur.NORMAL)
          }
          for ((g, path) in paths) if (g.filled && s.fill !is Fill.None) c.drawPath(path, p)
          c.restore()
        }
      }
      val outline = Path().apply { for ((g, path) in paths) if (g.filled) addPath(path) }
      s.effects?.glow?.let { if (s.fill !is Fill.None) glow(c, it, outline) }
      // The reflection shows the text too (in the shape's own frame: only when it isn't mirrored or a SmartArt box).
      val reflectedText = s.text?.takeIf { s.textBox == null && !box.flipH && !box.flipV }?.let { t ->
        { val r = s.textRect; text(c, t, RectF(r.l, r.t, r.r, r.b)) }
      }
      withEffects(c, s.effects, box, outline, reflectedText) {
        for ((g, path) in paths) if (g.filled) paintFill(c, s.fill, bounds, path, g.shade)
        s.line?.let { ln -> for ((g, path) in paths) if (g.stroked) stroke(c, ln, path, g) }
      }
    }
    val tb = s.textBox
    if (s.text != null && tb != null) {
      c.save()
      c.translate(tb.x, tb.y)
      if (tb.rot != 0f) c.rotate(tb.rot, tb.w / 2, tb.h / 2)
      text(c, s.text, RectF(0f, 0f, tb.w, tb.h))
      c.restore()
      return
    }
    s.text?.let { t ->
      // Text turns with the shape but never mirrors; upside-down when flipped vertically.
      c.save()
      c.translate(box.x, box.y)
      if (box.rot != 0f) c.rotate(box.rot, box.w / 2, box.h / 2)
      if (box.flipV) c.rotate(180f, box.w / 2, box.h / 2)
      val r = s.textRect
      val tl = if (box.flipH) box.w - r.r else r.l
      text(c, t, RectF(tl, r.t, tl + (r.r - r.l), r.b))
      c.restore()
    }
  }

  /** A text body in [rect] (insets inside it). */
  fun text(c: Canvas, t: TextBody, rect: RectF) {
    if (t.paragraphs.all { p -> p.runs.isEmpty() && p.bullet == null }) return
    c.save()
    val vertical = t.vert == 90 || t.vert == 270
    var r = rect
    if (vertical) {
      c.rotate(if (t.vert == 90) 90f else -90f, rect.centerX(), rect.centerY())
      r = RectF(rect.centerX() - rect.height() / 2, rect.centerY() - rect.width() / 2, rect.centerX() + rect.height() / 2, rect.centerY() + rect.width() / 2)
    }
    val left = r.left + t.insetL
    val right = r.right - t.insetR
    val top = r.top + t.insetT
    val bottom = r.bottom - t.insetB
    var layout = TextLayout(t, max(1f, right - left))
    // Shrink on overflow, worked out as PowerPoint does when nothing was saved: line spacing
    // tightens by up to 20% first, then the text shrinks in steps of 7.5%.
    if (t.autofit && layout.height > bottom - top + 0.5f) {
      val tries = listOf(1f to 0.1f, 1f to 0.2f) + (1..10).map { (1f - 0.075f * it) to 0.2f }
      for ((fs, red) in tries) {
        layout = TextLayout(t, max(1f, right - left), fs, red)
        if (layout.height <= bottom - top + 0.5f) break
      }
    }
    val y =
      when (t.anchor) {
        1 -> top + (bottom - top - layout.height) / 2
        2 -> bottom - layout.height
        else -> top
      }
    if (t.anchorCenter) {
      val dx = ((right - left) - layout.contentWidth) / 2
      layout.draw(c, left + dx, y, left + dx + layout.contentWidth)
    } else layout.draw(c, left, y, right)
    c.restore()
  }

  private fun paintFill(c: Canvas, fill: Fill, bounds: RectF, path: Path?, shade: Float = 0f) {
    when (fill) {
      Fill.None -> {}
      is Fill.Solid -> {
        val p = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = ColorScheme.shaded(fill.argb, shade) }
        if (path != null) c.drawPath(path, p) else c.drawRect(bounds, p)
      }
      is Fill.Pattern -> {
        val mixed = mix(fill.bg, fill.fg, fill.share)
        val p = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = ColorScheme.shaded(mixed, shade) }
        if (path != null) c.drawPath(path, p) else c.drawRect(bounds, p)
      }
      is Fill.Gradient -> {
        val p = Paint(Paint.ANTI_ALIAS_FLAG)
        p.shader = gradient(fill, bounds, shade)
        if (path != null) c.drawPath(path, p) else c.drawRect(bounds, p)
      }
      is Fill.Picture -> {
        val bmp = bitmap(fill.image) ?: return
        c.save()
        if (path != null) c.clipPath(path) else c.clipRect(bounds)
        val p = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply {
          alpha = (fill.alpha * 255).toInt().coerceIn(0, 255)
          fill.recolor?.let { colorFilter = ColorMatrixColorFilter(matrix(it)) }
        }
        if (fill.tile) {
          p.shader = BitmapShader(bmp, Shader.TileMode.REPEAT, Shader.TileMode.REPEAT).apply {
            val m = android.graphics.Matrix()
            m.setScale(1f / pixelsPerPoint, 1f / pixelsPerPoint)
            setLocalMatrix(m)
          }
          c.drawRect(bounds, p)
        } else drawCropped(c, bmp, fill.crop, bounds, p)
        c.restore()
      }
    }
  }

  /** A picture's recolouring as a colour matrix (on 0..255 values). */
  private fun matrix(r: Recolor): ColorMatrix {
    val m = ColorMatrix()
    if (r.grey) m.setSaturation(0f)
    if (r.bright != 0f || r.contrast != 0f) {
      // Contrast about the middle, then brightness.
      val c = (1f + r.contrast).coerceAtLeast(0f)
      val b = r.bright * 255f + 128f * (1f - c)
      m.postConcat(ColorMatrix(floatArrayOf(c, 0f, 0f, 0f, b, 0f, c, 0f, 0f, b, 0f, 0f, c, 0f, b, 0f, 0f, 0f, 1f, 0f)))
    }
    if (r.duoDark != null && r.duoLight != null) {
      val d = r.duoDark
      val l = r.duoLight
      fun row(c0: Float, c1: Float) = floatArrayOf((c1 - c0) * 0.299f, (c1 - c0) * 0.587f, (c1 - c0) * 0.114f, 0f, c0 * 255f)
      val rr = row(ColorScheme.r(d), ColorScheme.r(l))
      val gg = row(ColorScheme.g(d), ColorScheme.g(l))
      val bb = row(ColorScheme.b(d), ColorScheme.b(l))
      m.postConcat(ColorMatrix(rr + gg + bb + floatArrayOf(0f, 0f, 0f, 1f, 0f)))
    }
    return m
  }

  private fun mix(a: Int, b: Int, t: Float): Int =
    ColorScheme.argb(
      ColorScheme.a(a) + (ColorScheme.a(b) - ColorScheme.a(a)) * t,
      ColorScheme.r(a) + (ColorScheme.r(b) - ColorScheme.r(a)) * t,
      ColorScheme.g(a) + (ColorScheme.g(b) - ColorScheme.g(a)) * t,
      ColorScheme.b(a) + (ColorScheme.b(b) - ColorScheme.b(a)) * t,
    )

  private fun gradient(g: Fill.Gradient, b: RectF, shade: Float): Shader {
    val stops = ColorScheme.linearStops(g.stops)
    val colors = stops.map { ColorScheme.shaded(it.argb, shade) }.toIntArray()
    val pos = stops.map { it.pos.coerceIn(0f, 1f) }.toFloatArray()
    val cs = if (colors.size == 1) intArrayOf(colors[0], colors[0]) else colors
    val ps = if (pos.size == 1) floatArrayOf(0f, 1f) else pos
    if (g.radial) {
      val cx = b.left + b.width() * g.focusX
      val cy = b.top + b.height() * g.focusY
      val r = listOf(hypot(cx - b.left, cy - b.top), hypot(b.right - cx, cy - b.top), hypot(cx - b.left, b.bottom - cy), hypot(b.right - cx, b.bottom - cy)).max().coerceAtLeast(1f)
      return RadialGradient(cx, cy, r, cs, ps, Shader.TileMode.CLAMP)
    }
    val a = Math.toRadians(g.angle.toDouble())
    val dx = cos(a).toFloat()
    val dy = sin(a).toFloat()
    if (g.scaled) {
      // Set in a unit square, then stretched over the box.
      val half = (kotlin.math.abs(dx) + kotlin.math.abs(dy)) / 2
      return LinearGradient(0.5f - dx * half, 0.5f - dy * half, 0.5f + dx * half, 0.5f + dy * half, cs, ps, Shader.TileMode.CLAMP).apply {
        setLocalMatrix(android.graphics.Matrix().apply { setScale(b.width().coerceAtLeast(0.01f), b.height().coerceAtLeast(0.01f)); postTranslate(b.left, b.top) })
      }
    }
    // The gradient line runs corner to corner across the box at this angle.
    val half = (kotlin.math.abs(b.width() * dx) + kotlin.math.abs(b.height() * dy)) / 2
    val cx = b.centerX()
    val cy = b.centerY()
    return LinearGradient(cx - dx * half, cy - dy * half, cx + dx * half, cy + dy * half, cs, ps, Shader.TileMode.CLAMP)
  }

  private fun stroke(c: Canvas, ln: Line, path: Path, g: GeoPath) {
    val color = when (val f = ln.fill) {
      is Fill.Solid -> f.argb
      is Fill.Gradient -> f.stops.first().argb
      is Fill.Pattern -> f.fg
      else -> return
    }
    val w = ln.width.coerceAtLeast(0.25f)
    val p = Paint(Paint.ANTI_ALIAS_FLAG).apply {
      style = Paint.Style.STROKE
      this.color = color
      strokeWidth = w
      strokeCap = when (ln.cap) { 1 -> Paint.Cap.ROUND; 2 -> Paint.Cap.SQUARE; else -> Paint.Cap.BUTT }
      strokeJoin = when (ln.join) { 1 -> Paint.Join.BEVEL; 2 -> Paint.Join.MITER; else -> Paint.Join.ROUND }
      strokeMiter = 8f
      ln.dash?.let { d ->
        val iv = d.map { it * w }.toMutableList()
        // Round and square caps grow each dash by the width: take it off the dash, give it to the gap.
        if (ln.cap != 0) for (i in iv.indices step 2) {
          val cut = minOf(iv[i] - 0.01f, w)
          iv[i] -= cut
          if (i + 1 < iv.size) iv[i + 1] += cut
        }
        if (iv.size % 2 == 1) iv += iv.last()
        pathEffect = DashPathEffect(iv.toFloatArray(), 0f)
      }
    }
    c.drawPath(path, p)
    if (ln.head != null || ln.tail != null) {
      val open = g.cmds.none { it == PathCmd.Close }
      if (open) arrows(c, ln, path, color, w)
    }
  }

  private fun arrows(c: Canvas, ln: Line, path: Path, color: Int, w: Float) {
    val pm = PathMeasure(path, false)
    val len = pm.length
    if (len <= 0f) return
    val pos = FloatArray(2)
    val tan = FloatArray(2)
    ln.head?.let { e ->
      pm.getPosTan(0f, pos, tan)
      arrowHead(c, e, pos[0], pos[1], -tan[0], -tan[1], color, w)
    }
    ln.tail?.let { e ->
      pm.getPosTan(len, pos, tan)
      arrowHead(c, e, pos[0], pos[1], tan[0], tan[1], color, w)
    }
  }

  /** An arrowhead with its tip at (x, y), pointing along (dx, dy). Sizes as PowerPoint's: 2, 3 or 5 line widths. */
  private fun arrowHead(c: Canvas, e: ArrowEnd, x: Float, y: Float, dx0: Float, dy0: Float, color: Int, w0: Float) {
    val n = hypot(dx0, dy0).takeIf { it > 0 } ?: return
    val dx = dx0 / n
    val dy = dy0 / n
    val w = max(w0, 1f)
    val sizes = floatArrayOf(2f, 3f, 5f)
    val hw = sizes[e.w] * w / 2
    val hl = sizes[e.len] * w
    val nx = -dy
    val ny = dx
    val p = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = color }
    val path = Path()
    when (e.kind) {
      "triangle" -> {
        path.moveTo(x, y)
        path.lineTo(x - dx * hl + nx * hw, y - dy * hl + ny * hw)
        path.lineTo(x - dx * hl - nx * hw, y - dy * hl - ny * hw)
        path.close()
        c.drawPath(path, p)
      }
      "stealth" -> {
        path.moveTo(x, y)
        path.lineTo(x - dx * hl + nx * hw, y - dy * hl + ny * hw)
        path.lineTo(x - dx * hl * 0.6f, y - dy * hl * 0.6f)
        path.lineTo(x - dx * hl - nx * hw, y - dy * hl - ny * hw)
        path.close()
        c.drawPath(path, p)
      }
      "arrow" -> {
        p.style = Paint.Style.STROKE
        p.strokeWidth = w0
        p.strokeCap = Paint.Cap.ROUND
        p.strokeJoin = Paint.Join.ROUND
        path.moveTo(x - dx * hl + nx * hw, y - dy * hl + ny * hw)
        path.lineTo(x, y)
        path.lineTo(x - dx * hl - nx * hw, y - dy * hl - ny * hw)
        c.drawPath(path, p)
      }
      "diamond" -> {
        path.moveTo(x + dx * hl / 2, y + dy * hl / 2)
        path.lineTo(x + nx * hw, y + ny * hw)
        path.lineTo(x - dx * hl / 2, y - dy * hl / 2)
        path.lineTo(x - nx * hw, y - ny * hw)
        path.close()
        c.drawPath(path, p)
      }
      "oval" -> {
        c.save()
        c.translate(x, y)
        c.rotate(Math.toDegrees(atan2(dy, dx).toDouble()).toFloat())
        c.drawOval(-hl / 2, -hw, hl / 2, hw, p)
        c.restore()
      }
    }
  }

  // ---- pictures ----

  private fun bitmap(path: String): Bitmap? =
    bitmaps.getOrPut(path) {
      val bytes = deck.images(path) ?: return@getOrPut null
      val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
      BitmapFactory.decodeByteArray(bytes, 0, bytes.size, o)
      if (o.outWidth <= 0 || o.outHeight <= 0) return@getOrPut null
      // As sharp as the whole slide could need, no more.
      val need = (max(deck.width, deck.height) * pixelsPerPoint).coerceIn(256f, 4096f)
      var sample = 1
      while (max(o.outWidth, o.outHeight) / (sample * 2) >= need) sample *= 2
      BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = sample })
    }

  private fun drawCropped(c: Canvas, bmp: Bitmap, crop: Crop, bounds: RectF, p: Paint) {
    val fw = (1f - crop.l - crop.r).takeIf { it > 1e-4f } ?: return
    val fh = (1f - crop.t - crop.b).takeIf { it > 1e-4f } ?: return
    val iw = bounds.width() / fw
    val ih = bounds.height() / fh
    val x = bounds.left - crop.l * iw
    val y = bounds.top - crop.t * ih
    c.save()
    c.clipRect(bounds)
    c.drawBitmap(bmp, null, RectF(x, y, x + iw, y + ih), p)
    c.restore()
  }

  private fun picture(c: Canvas, pic: PictureEl) {
    val bmp = bitmap(pic.image) ?: return
    val box = pic.box
    placed(c, box, flips = true) {
      val bounds = RectF(0f, 0f, box.w, box.h)
      val clip = pic.clip?.map(::pathOf)
      pic.shadow?.let { sh ->
        c.save()
        c.translate(sh.dx, sh.dy)
        shapeShadow(c, sh, box)
        val p = Paint(Paint.ANTI_ALIAS_FLAG).apply {
          color = sh.argb
          if (sh.blur > 0.5f) maskFilter = BlurMaskFilter(sh.blur / 2 / sh.blurShrink, BlurMaskFilter.Blur.NORMAL)
        }
        // The shadow is of the whole picture, its frame included (PowerPoint's framed picture styles).
        (pic.line?.takeIf { it.fill is Fill.Solid })?.let { ln ->
          p.style = Paint.Style.FILL_AND_STROKE
          p.strokeWidth = ln.width
          p.strokeJoin = Paint.Join.MITER
        }
        if (clip != null) clip.forEach { c.drawPath(it, p) } else c.drawRect(bounds, p)
        c.restore()
      }
      val outline = Path().apply { if (clip != null) clip.forEach { addPath(it) } else addRect(bounds, Path.Direction.CW) }
      pic.effects?.glow?.let { glow(c, it, outline) }
      withEffects(c, pic.effects, box, outline) {
        c.save()
        clip?.let { c.clipPath(outline) }
        val p = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply {
          alpha = (pic.alpha * 255).toInt().coerceIn(0, 255)
          pic.recolor?.let { colorFilter = ColorMatrixColorFilter(matrix(it)) }
        }
        drawCropped(c, bmp, pic.crop, bounds, p)
        c.restore()
        pic.line?.let { ln ->
          if (clip != null) pic.clip.forEach { g -> stroke(c, ln, pathOf(g), g) }
          else stroke(c, ln, Path().apply { addRect(bounds, Path.Direction.CW) }, GeoPath(listOf(PathCmd.Close)))
        }
      }
    }
  }

  // ---- effects ----

  /** Scales and skews a shadow about its anchor in the box (a flattened "floor" shadow). */
  private fun shapeShadow(c: Canvas, sh: Shadow, box: Box) {
    if (!sh.shaped) return
    // The box's own frame on the slide (turn and mirroring), so a level shadow can be shaped on the slide.
    val frame = Matrix()
    if (!sh.turns) {
      frame.setRotate(box.rot, box.w / 2, box.h / 2)
      if (box.flipH) frame.preScale(-1f, 1f, box.w / 2, box.h / 2)
      if (box.flipV) frame.preScale(1f, -1f, box.w / 2, box.h / 2)
    }
    // Anchored on the box as it is before turning (as PowerPoint does).
    val r = RectF(0f, 0f, box.w, box.h)
    val ax = when (sh.align) { "tl", "l", "bl" -> r.left; "tr", "r", "br" -> r.right; else -> r.centerX() }
    val ay = when (sh.align) { "tl", "t", "tr" -> r.top; "bl", "b", "br" -> r.bottom; else -> r.centerY() }
    val m = Matrix(frame)
    m.postTranslate(-ax, -ay)
    m.postScale(sh.sx, sh.sy)
    m.postSkew(kotlin.math.tan(Math.toRadians(sh.kx.toDouble())).toFloat(), kotlin.math.tan(Math.toRadians(sh.ky.toDouble())).toFloat())
    m.postTranslate(ax, ay)
    val back = Matrix().also { frame.invert(it) }
    m.postConcat(back)
    c.concat(m)
  }

  /** A soft colour round [outline], reaching about [Glow.radius] out from it, under the shape. */
  private fun glow(c: Canvas, g: Glow, outline: Path) {
    val p = Paint(Paint.ANTI_ALIAS_FLAG).apply {
      color = g.argb
      style = Paint.Style.FILL_AND_STROKE
      strokeWidth = g.radius
      strokeJoin = Paint.Join.ROUND
      maskFilter = BlurMaskFilter(g.radius * GLOW_BLUR, BlurMaskFilter.Blur.NORMAL)
    }
    c.drawPath(outline, p)
  }

  /**
   * Draws [body] with its edges faded (soft edges: the outline shrunk and blurred, so it
   * reaches nothing at the edge and everything a radius in, like PowerPoint), then its reflection under it
   * (with [reflected] drawn in it too: the shape's text).
   */
  private fun withEffects(c: Canvas, fx: Effects?, box: Box, outline: Path, reflected: (() -> Unit)? = null, body: () -> Unit) {
    if (fx == null) return body()
    val soft = fx.softEdge
    fun faded() {
      if (soft <= 0.1f) return body()
      val room = RectF(-soft, -soft, box.w + soft, box.h + soft)
      c.saveLayer(room, null)
      body()
      val k = Matrix().apply {
        setScale(max(0.01f, (box.w - 2 * SOFT_INSET * soft) / box.w), max(0.01f, (box.h - 2 * SOFT_INSET * soft) / box.h), box.w / 2, box.h / 2)
      }
      val inner = Path(outline).apply { transform(k) }
      // The mask is a layer of its own laid over with DST_IN, so everything outside it goes too.
      c.saveLayer(room, Paint().apply { xfermode = PorterDuffXfermode(PorterDuff.Mode.DST_IN) })
      c.drawPath(inner, Paint(Paint.ANTI_ALIAS_FLAG).apply { maskFilter = BlurMaskFilter(soft * SOFT_BLUR, BlurMaskFilter.Blur.NORMAL) })
      c.restore()
      c.restore()
    }
    faded()
    val r = fx.reflection ?: return
    val top = box.h + r.dist
    val height = box.h * r.scaleY
    c.save()
    c.clipRect(RectF(-box.w, top, box.w * 2, top + height))
    c.saveLayer(RectF(-box.w, top, box.w * 2, top + height), null)
    c.save()
    c.translate(0f, top + height)
    c.scale(1f, -r.scaleY)
    faded()
    reflected?.invoke()
    c.restore()
    val a0 = (r.startAlpha * 255).toInt().coerceIn(0, 255)
    val a1 = (r.endAlpha * 255).toInt().coerceIn(0, 255)
    c.drawRect(RectF(-box.w, top - 2f, box.w * 2, top + height + 2f), Paint().apply {
      shader = LinearGradient(0f, top, 0f, top + max(1f, height * r.endPos), a0 shl 24, a1 shl 24, Shader.TileMode.CLAMP)
      xfermode = PorterDuffXfermode(PorterDuff.Mode.DST_IN)
    })
    c.restore()
    c.restore()
  }

  private fun group(c: Canvas, g: GroupEl) {
    c.save()
    if (g.box.rot != 0f) c.rotate(g.box.rot, g.box.cx, g.box.cy)
    g.children.forEach { element(c, it) }
    c.restore()
  }

  // ---- tables ----

  private fun table(c: Canvas, t: TableEl) {
    val box = t.box
    val xs = FloatArray(t.columns.size + 1)
    for (i in t.columns.indices) xs[i + 1] = xs[i] + t.columns[i]
    fun cellWidth(ci: Int, span: Int) = xs[minOf(ci + span, t.columns.size)] - xs[ci]
    // Rows grow to fit their text.
    val heights =
      t.rows.mapIndexed { ri, row ->
        var h = row.height
        row.cells.forEachIndexed { ci, cell ->
          if (cell.covered || cell.rowSpan > 1 || ci >= t.columns.size) return@forEachIndexed
          val tx = cell.text ?: return@forEachIndexed
          val w = cellWidth(ci, cell.span) - tx.insetL - tx.insetR
          val need = TextLayout(tx, max(1f, w)).height + tx.insetT + tx.insetB
          h = max(h, need)
        }
        h
      }
    val ys = FloatArray(t.rows.size + 1)
    for (i in t.rows.indices) ys[i + 1] = ys[i] + heights[i]
    c.save()
    c.translate(box.x, box.y)
    if (box.rot != 0f) c.rotate(box.rot, box.w / 2, box.h / 2)
    fun rectOf(ri: Int, ci: Int, cell: TableCell) = RectF(xs[ci], ys[ri], xs[minOf(ci + cell.span, t.columns.size)], ys[minOf(ri + cell.rowSpan, t.rows.size)])
    for ((ri, row) in t.rows.withIndex()) for ((ci, cell) in row.cells.withIndex()) {
      if (cell.covered || ci >= t.columns.size) continue
      paintFill(c, cell.fill, rectOf(ri, ci, cell), null)
    }
    for ((ri, row) in t.rows.withIndex()) for ((ci, cell) in row.cells.withIndex()) {
      if (cell.covered || ci >= t.columns.size) continue
      cell.text?.let { text(c, it, rectOf(ri, ci, cell)) }
    }
    for ((ri, row) in t.rows.withIndex()) for ((ci, cell) in row.cells.withIndex()) {
      if (cell.covered || ci >= t.columns.size) continue
      val r = rectOf(ri, ci, cell)
      fun edge(ln: Line?, x1: Float, y1: Float, x2: Float, y2: Float) {
        ln ?: return
        val color = (ln.fill as? Fill.Solid)?.argb ?: return
        val p = Paint(Paint.ANTI_ALIAS_FLAG).apply {
          style = Paint.Style.STROKE
          this.color = color
          strokeWidth = ln.width
          ln.dash?.let { d -> pathEffect = DashPathEffect(d.map { it * ln.width }.let { if (it.size % 2 == 1) it + it.last() else it }.toFloatArray(), 0f) }
        }
        c.drawLine(x1, y1, x2, y2, p)
      }
      edge(cell.left, r.left, r.top, r.left, r.bottom)
      edge(cell.top, r.left, r.top, r.right, r.top)
      edge(cell.right, r.right, r.top, r.right, r.bottom)
      edge(cell.bottom, r.left, r.bottom, r.right, r.bottom)
    }
    c.restore()
  }
}
