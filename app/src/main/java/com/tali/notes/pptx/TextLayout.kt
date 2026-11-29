package com.tali.notes.pptx

import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.text.TextPaint
import java.text.Bidi
import java.text.BreakIterator

/**
 * Lays out and draws a slide's text the way PowerPoint does: lines broken at word boundaries by the
 * widths of the fonts the slide names (through [Faces]), line height from those fonts' own ascent
 * and descent times the paragraph's spacing, space before and after paragraphs, bullets and
 * numbers hanging at the indent, tabs, alignment and justification, and right-to-left text
 * (Hebrew, Arabic) ordered by the Unicode bidi rules. Units are points.
 */
class TextLayout(private val body: TextBody, private val width: Float, private val fontScale: Float = body.fontScale, private val lineReduction: Float = body.lineReduction) {
  class Line(
    val para: Int,
    val start: Int,
    val end: Int,
    /** Where the text starts, from the paragraph's margin side (bullet and indent included). */
    val x0: Float,
    val width: Float,
    val top: Float,
    val height: Float,
    val baseline: Float,
    val first: Boolean,
    val last: Boolean,
    val forced: Boolean,
    /** Each character's advance, tabs included. */
    val advances: FloatArray,
  )

  /** [placed]: runs whose letters sit at the width table's places (drawn one by one). */
  private class P(val para: Para, val text: String, val runAt: IntArray, val advances: FloatArray, val paints: List<TextPaint>, val placed: BooleanArray, val own: FloatArray)

  private val paras = ArrayList<P>()
  val lines = ArrayList<Line>()
  var height = 0f
    private set

  /** The widest line, for text that doesn't wrap. */
  var contentWidth = 0f
    private set

  /** The paragraphs as shrunk to fit: sizes times the font scale, spacing given as a share less the reduction. */
  private val paragraphs: List<Para> =
    if (fontScale == 1f && lineReduction == 0f) body.paragraphs
    else body.paragraphs.map { p ->
      Para(
        p.align, p.rtl, p.marL, p.indent,
        lineSpacing = if (p.lineSpacing.pct != null) Spacing(pct = (p.lineSpacing.pct - lineReduction).coerceAtLeast(0.1f)) else p.lineSpacing,
        spaceBefore = p.spaceBefore,
        spaceAfter = p.spaceAfter,
        bullet = p.bullet?.let { b -> Bullet(b.text, b.argb, b.font, b.size * fontScale, b.glyph) },
        runs = p.runs.map { r -> Run(r.text, r.size * fontScale, r.bold, r.italic, r.underline, r.strike, r.argb, r.font, r.baseline, r.spacing * fontScale, r.highlight, r.outline, r.shadow) },
        endSize = p.endSize * fontScale,
        endFont = p.endFont,
        tabs = p.tabs,
        defaultTab = p.defaultTab,
      )
    }

  init {
    layout()
  }

  private fun prepare(p: Para): P {
    val text = p.runs.joinToString("") { it.text }
    val runAt = IntArray(text.length)
    val adv = FloatArray(text.length)
    val paints = p.runs.map { FontBook.paint(it.font, it.size, it.bold, it.italic, it.argb, it.spacing) }
    var s = 0
    val chars = text.toCharArray()
    val placed = BooleanArray(p.runs.size)
    val own = FloatArray(text.length)
    p.runs.forEachIndexed { ri, r ->
      val e = s + r.text.length
      for (i in s until e) runAt[i] = ri
      if (e > s) {
        val rtl = isRtl(r.text)
        paints[ri].getTextRunAdvances(chars, s, e - s, s, e - s, rtl, adv, s)
        // A font without a matching stand-in: each letter as wide as in the real font.
        val table = if (Faces.of(r.font).exact || rtl) null else Widths.of(r.font, r.bold, r.italic)
        if (table != null) {
          placed[ri] = true
          // The stand-in's own widths, letter by letter (no ligatures: they're drawn one at a time).
          for (i in s until e) own[i] = paints[ri].measureText(chars, i, 1)
          for (i in s until e) Widths.width(table, chars[i])?.let { adv[i] = it * r.size + r.spacing }
        }
      }
      s = e
    }
    for (i in chars.indices) if (chars[i] == '\t' || chars[i] == '\n') adv[i] = 0f
    return P(p, text, runAt, adv, paints, placed, own)
  }

  /**
   * The line's height and where its baseline sits, as PowerPoint sets them (measured): a single line
   * is 1.2 × the largest size on it, times the spacing; at 100% or less the baseline sits the font's
   * descent above the bottom of the line, above 100% at 0.755 of the line. Returns (height, baseline, single).
   */
  private fun metrics(p: P, start: Int, end: Int, withBullet: Boolean): Triple<Float, Float, Float> {
    var size = 0f
    var desc = 0f
    var any = false
    for (i in start until end) {
      val c = p.text[i]
      if (c == '\n') continue
      val r = p.para.runs[p.runAt[i]]
      val s = if (r.baseline != 0f) r.size * 1.5f else r.size
      size = maxOf(size, s)
      desc = maxOf(desc, Faces.of(r.font).descent * s)
      any = true
    }
    if (!any) {
      size = p.para.endSize
      desc = Faces.of(p.para.endFont).descent * size
    }
    if (withBullet) p.para.bullet?.let { b ->
      if (b.size > size) {
        size = b.size
        desc = maxOf(desc, Faces.of(b.font).descent * b.size)
      }
    }
    val single = 1.2f * size
    val sp = p.para.lineSpacing
    val h = sp.pts ?: (single * (sp.pct ?: 1f))
    val base = if (h <= single + 0.01f) h - desc else maxOf(0.755f * h, single - desc)
    return Triple(h, base, single)
  }

  /** Space before or after: points, or a share of a single line (as tightened by shrink on overflow). */
  private fun spacing(s: Spacing, natural: Float): Float = s.pts ?: ((s.pct ?: 0f) * natural * (1f - lineReduction))

  private fun bulletAdvance(p: Para): Float {
    val b = p.bullet ?: return 0f
    b.glyph?.let { return it.advance * b.size }
    val paint = FontBook.paint(b.font ?: p.runs.firstOrNull()?.font ?: p.endFont, b.size, false, false, b.argb)
    return paint.measureText(b.text)
  }

  private fun layout() {
    var y = 0f
    val wrap = body.wrap
    paragraphs.forEachIndexed { pi, para ->
      val p = prepare(para)
      paras += p
      val n = p.text.length
      val bi = BreakIterator.getLineInstance()
      bi.setText(p.text)
      val bulletEnd = if (para.bullet != null) para.marL + para.indent + bulletAdvance(para) else 0f
      var start = 0
      var first = true
      val paraLines = ArrayList<Line>()
      do {
        val x0 = if (first) (if (para.bullet != null) maxOf(para.marL, bulletEnd) else para.marL + para.indent) else para.marL
        val avail = width - x0
        val adv = FloatArray(n)
        var x = 0f
        var i = start
        var lastBreak = -1
        var end = n
        var forced = false
        var next = n
        while (i < n) {
          val c = p.text[i]
          if (c == '\n') {
            end = i
            next = i + 1
            forced = true
            break
          }
          val a = if (c == '\t') nextTab(para, x0 + x) - (x0 + x) else p.advances[i]
          if (wrap && !c.isWhitespace() && x + a > avail + 0.01f && i > start) {
            if (lastBreak > start) {
              end = lastBreak
              next = lastBreak
            } else {
              end = i
              next = i
            }
            break
          }
          adv[i] = a
          x += a
          i++
          if (i < n && bi.isBoundary(i)) lastBreak = i
        }
        if (i >= n && !forced) {
          end = n
          next = n
        }
        // Spaces at the end of a line hang past it.
        var contentEnd = end
        while (contentEnd > start && p.text[contentEnd - 1].let { it == ' ' || it == ' ' || it == '\t' }) contentEnd--
        var w = 0f
        for (k in start until contentEnd) w += adv[k]
        val (h, base, _) = metrics(p, start, end, first)
        paraLines += Line(pi, start, contentEnd, x0, w, 0f, h, base, first, false, forced, adv)
        contentWidth = maxOf(contentWidth, x0 + w)
        start = next
        first = false
      } while (start < n)
      if (paraLines.isEmpty()) {
        val (h, base, _) = metrics(p, 0, 0, false)
        paraLines += Line(pi, 0, 0, para.marL + para.indent, 0f, 0f, h, base, true, false, false, FloatArray(0))
      }
      // A paragraph ending in a line break has an empty line after it.
      if (n > 0 && p.text[n - 1] == '\n') {
        val (h, base, _) = metrics(p, n, n, false)
        paraLines += Line(pi, n, n, para.marL, 0f, 0f, h, base, false, false, false, FloatArray(n))
      }
      val firstNatural = metrics(p, paraLines[0].start, paraLines[0].end, true).third
      val lastNatural = metrics(p, paraLines.last().start, paraLines.last().end, false).third
      // PowerPoint leaves out the space before a text's first paragraph.
      if (pi > 0) y += spacing(para.spaceBefore, firstNatural)
      for ((k, l) in paraLines.withIndex()) {
        lines += Line(l.para, l.start, l.end, l.x0, l.width, y, l.height, y + l.baseline, l.first, k == paraLines.lastIndex, l.forced, l.advances)
        y += l.height
      }
      y += spacing(para.spaceAfter, lastNatural)
    }
    height = y
  }

  private fun nextTab(p: Para, x: Float): Float {
    for (t in p.tabs) if (t > x + 0.01f) return t
    val step = if (p.defaultTab > 1f) p.defaultTab else 72f
    val base = p.tabs.lastOrNull()?.takeIf { it > x } ?: 0f
    var t = maxOf(base, 0f)
    while (t <= x + 0.01f) t += step
    return t
  }

  /** Draws the text with its top at [top], between [left] and [right]. */
  fun draw(canvas: Canvas, left: Float, top: Float, right: Float) {
    for (l in lines) {
      val p = paras[l.para]
      val para = p.para
      val rtl = para.rtl
      val y = top + l.baseline
      val areaL = if (rtl) left else left + l.x0
      val areaR = if (rtl) right - l.x0 else right
      val free = (areaR - areaL) - l.width
      val justify = (para.align == Align.JUSTIFY && !l.last && !l.forced) || para.align == Align.DISTRIBUTED
      val startX =
        when {
          justify -> if (rtl) areaR - l.width - free else areaL
          para.align == Align.CENTER -> areaL + free / 2
          para.align == Align.RIGHT -> areaR - l.width
          para.align == Align.LEFT -> areaL
          rtl -> areaR - l.width
          else -> areaL
        }
      // Extra room spread over the spaces (or letters, when distributed).
      val adv = l.advances.copyOf()
      if (justify && free > 0) {
        val gaps = (l.start until l.end).count { p.text[it] == ' ' }
        if (gaps > 0) for (k in l.start until l.end) if (p.text[k] == ' ') adv[k] += free / gaps
        else if (para.align == Align.DISTRIBUTED && l.end - l.start > 1) for (k in l.start until l.end - 1) adv[k] += free / (l.end - l.start - 1)
      }
      if (l.first) drawBullet(canvas, para, l, left, right, y)
      if (l.end > l.start) drawRuns(canvas, p, l, adv, startX, y, rtl, justify && free > 0)
    }
  }

  private fun drawBullet(canvas: Canvas, para: Para, l: Line, left: Float, right: Float, y: Float) {
    val b = para.bullet ?: return
    val bx = para.marL + para.indent
    val g = b.glyph
    if (g != null) {
      val s = b.size
      val w = g.advance * s
      val x = if (para.rtl) right - bx - w else left + bx
      val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = b.argb }
      val l0 = x + g.x0 * s
      val r0 = x + g.x1 * s
      val t0 = y - g.y1 * s
      val b0 = y - g.y0 * s
      val path = Path()
      when (g.kind) {
        Symbols.Kind.TRI_RIGHT -> { path.moveTo(l0, t0); path.lineTo(r0, (t0 + b0) / 2); path.lineTo(l0, b0); path.close() }
        Symbols.Kind.TRI_LEFT -> { path.moveTo(r0, t0); path.lineTo(l0, (t0 + b0) / 2); path.lineTo(r0, b0); path.close() }
        Symbols.Kind.TRI_UP -> { path.moveTo(l0, b0); path.lineTo((l0 + r0) / 2, t0); path.lineTo(r0, b0); path.close() }
        Symbols.Kind.TRI_DOWN -> { path.moveTo(l0, t0); path.lineTo((l0 + r0) / 2, b0); path.lineTo(r0, t0); path.close() }
        Symbols.Kind.SQUARE -> path.addRect(l0, t0, r0, b0, Path.Direction.CW)
        Symbols.Kind.CIRCLE -> path.addOval(l0, t0, r0, b0, Path.Direction.CW)
        Symbols.Kind.DIAMOND -> { path.moveTo((l0 + r0) / 2, t0); path.lineTo(r0, (t0 + b0) / 2); path.lineTo((l0 + r0) / 2, b0); path.lineTo(l0, (t0 + b0) / 2); path.close() }
        Symbols.Kind.SQUARE_OUTLINE, Symbols.Kind.BOX_SHADOW -> {
          val t = (r0 - l0) * 0.08f
          path.addRect(l0, t0, r0, b0, Path.Direction.CW)
          path.addRect(l0 + t, t0 + t, r0 - t, b0 - t, Path.Direction.CCW)
          if (g.kind == Symbols.Kind.BOX_SHADOW) {
            path.addRect(r0, t0 + t * 2, r0 + t * 1.5f, b0 + t * 1.5f, Path.Direction.CW)
            path.addRect(l0 + t * 2, b0, r0, b0 + t * 1.5f, Path.Direction.CW)
          }
        }
        Symbols.Kind.CIRCLE_OUTLINE -> {
          val t = (r0 - l0) * 0.08f
          path.addOval(l0, t0, r0, b0, Path.Direction.CW)
          path.addOval(l0 + t, t0 + t, r0 - t, b0 - t, Path.Direction.CCW)
        }
      }
      canvas.drawPath(path, paint)
      return
    }
    val font = b.font ?: para.runs.firstOrNull()?.font ?: para.endFont
    val paint = FontBook.paint(font, b.size, false, false, b.argb)
    val w = paint.measureText(b.text)
    val x = if (para.rtl) right - bx - w else left + bx
    canvas.drawText(b.text, x, y, paint)
  }

  private fun drawRuns(canvas: Canvas, p: P, l: Line, adv: FloatArray, startX: Float, y: Float, rtl: Boolean, spread: Boolean) {
    val s = l.start
    val e = l.end
    val text = p.text
    val chars = text.toCharArray()
    val bidi = Bidi(text.substring(s, e), if (rtl) Bidi.DIRECTION_RIGHT_TO_LEFT else Bidi.DIRECTION_LEFT_TO_RIGHT)
    val count = bidi.runCount
    val levels = ByteArray(count) { bidi.getRunLevel(it).toByte() }
    val order = Array<Any>(count) { it }
    Bidi.reorderVisually(levels, 0, order, 0, count)
    var x = startX
    for (o in order) {
      val ri = o as Int
      val a = s + bidi.getRunStart(ri)
      val b = s + bidi.getRunLimit(ri)
      val runRtl = bidi.getRunLevel(ri) % 2 == 1
      // Pieces of one style inside this direction run, in the order they're seen (each tab alone;
      // when justified, a piece ends after each space so the extra room shows).
      val pieces = ArrayList<IntArray>()
      var k = a
      while (k < b) {
        var m = k + 1
        if (text[k] != '\t') {
          while (m < b && p.runAt[m] == p.runAt[k] && text[m] != '\t' && !(spread && text[m - 1] == ' ')) m++
        }
        pieces += intArrayOf(k, m)
        k = m
      }
      if (runRtl) pieces.reverse()
      for (pc in pieces) {
        var w = 0f
        for (q in pc[0] until pc[1]) w += adv[q]
        val run = p.para.runs[p.runAt[pc[0]]]
        val paint = p.paints[p.runAt[pc[0]]]
        if (text[pc[0]] != '\t') {
          if (p.placed[p.runAt[pc[0]]] && !runRtl) {
            // Letter by letter, each at the real font's place.
            var lx = x
            for (q in pc[0] until pc[1]) {
              // The stand-in letter stretched to the real one's width, so the spacing stays even.
              val k = if (p.own[q] > 0f) (l.advances[q] - run.spacing) / (p.own[q] - run.spacing).coerceAtLeast(0.01f) else 1f
              val base = paint.textScaleX
              val kk = k.coerceIn(0.8f, 1.25f)
              paint.textScaleX = base * kk
              // Squeezed or widened only so far; what's left over is shared out either side.
              val spare = if (p.own[q] > 0f) ((l.advances[q] - run.spacing) - (p.own[q] - run.spacing) * kk) / 2 else 0f
              drawPiece(canvas, chars, q, q + 1, q, q + 1, lx + spare, y, adv[q], false, run, paint)
              paint.textScaleX = base
              lx += adv[q]
            }
          } else drawPiece(canvas, chars, pc[0], pc[1], a, b, x, y, w, runRtl, run, paint)
        }
        x += w
      }
    }
  }

  private fun drawPiece(canvas: Canvas, chars: CharArray, s: Int, e: Int, ctxS: Int, ctxE: Int, x: Float, y: Float, w: Float, rtl: Boolean, run: Run, paint: TextPaint) {
    val f = Faces.of(run.font)
    val shift = if (run.baseline != 0f) -run.baseline * run.size * 1.5f else 0f
    run.highlight?.let { h ->
      val hp = Paint().apply { color = h }
      canvas.drawRect(x, y - f.ascent * run.size, x + w, y + f.descent * run.size, hp)
    }
    run.shadow?.let { sh ->
      val sp = TextPaint(paint)
      sp.color = sh.argb
      if (sh.blur > 0.5f) sp.maskFilter = android.graphics.BlurMaskFilter(sh.blur / 2, android.graphics.BlurMaskFilter.Blur.NORMAL)
      canvas.drawTextRun(chars, s, e - s, ctxS, ctxE - ctxS, x + sh.dx, y + shift + sh.dy, rtl, sp)
    }
    if (run.argb ushr 24 != 0) canvas.drawTextRun(chars, s, e - s, ctxS, ctxE - ctxS, x, y + shift, rtl, paint)
    if (run.underline || run.strike) {
      val lp = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = run.argb }
      val t = maxOf(run.size * 0.06f, 0.5f)
      if (run.underline) canvas.drawRect(x, y + shift + run.size * 0.12f, x + w, y + shift + run.size * 0.12f + t, lp)
      if (run.strike) canvas.drawRect(x, y + shift - run.size * 0.27f, x + w, y + shift - run.size * 0.27f + t, lp)
    }
  }

  companion object {
    fun isRtl(s: String): Boolean {
      for (c in s) {
        when (Character.getDirectionality(c)) {
          Character.DIRECTIONALITY_RIGHT_TO_LEFT, Character.DIRECTIONALITY_RIGHT_TO_LEFT_ARABIC -> return true
          Character.DIRECTIONALITY_LEFT_TO_RIGHT -> return false
        }
      }
      return false
    }
  }
}
