package com.tali.notes.pptx

import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin

/** How much darker a 3D pie's rim is than its top (in linear light, toward black). */
private const val PIE_RIM_SHADE = 0.35f

/** How far apart a value axis's steps are at the least, against its labels' size (PowerPoint, measured). */
private const val AXIS_STEP = 2f
/** The label size a hidden value axis is spaced for. */
private const val HIDDEN_AXIS_PT = 10f

/** Draws a [Chart] in its box (slide points), laid out as Office lays charts out by default. */
class ChartPainter(private val c: Canvas, private val chart: Chart, private val box: Box) {
  private val label = FontBook.paint(chart.font, chart.textSize, false, false, chart.textArgb)
  private val lineH = chart.textSize * 1.2f
  private val dataLabel = if (chart.labelArgb == null && !chart.labelBold) null else FontBook.paint(chart.font, chart.textSize, chart.labelBold, false, chart.labelArgb ?: chart.textArgb)
  private val catSize = chart.categorySize ?: chart.textSize
  private val catLabel = FontBook.paint(chart.font, catSize, false, false, chart.textArgb)
  private val catLineH = catSize * 1.2f
  /** Data labels, drawn after every bar, line and slice so none hides one (as PowerPoint does). */
  private val labels = ArrayList<() -> Unit>()

  fun draw() {
    c.save()
    c.translate(box.x, box.y)
    c.clipRect(-2f, -2f, box.w + 2f, box.h + 2f)
    fill(chart.background, RectF(0f, 0f, box.w, box.h))
    chart.border?.let { ln ->
      (ln.fill as? Fill.Solid)?.let { f ->
        val h = ln.width / 2
        c.drawRect(RectF(h, h, box.w - h, box.h - h), Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = ln.width; color = f.argb })
      }
    }
    var area = RectF(box.w * 0.02f + 4f, 6f, box.w - box.w * 0.02f - 4f, box.h - 6f)
    chart.title?.let { t ->
      val layout = TextLayout(t, area.width())
      layout.draw(c, area.left, area.top, area.right)
      area = RectF(area.left, area.top + layout.height + 6f, area.right, area.bottom)
    }
    area = legend(area)
    when (chart.kind) {
      ChartKind.PIE, ChartKind.DOUGHNUT -> pie(area)
      else -> axes(area)
    }
    labels.forEach { it() }
    c.restore()
  }

  private fun fill(f: Fill, r: RectF) {
    val color = when (f) {
      is Fill.Solid -> f.argb
      is Fill.Gradient -> f.stops.first().argb
      is Fill.Pattern -> f.fg
      else -> return
    }
    c.drawRect(r, Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = color })
  }

  private fun colorOf(f: Fill): Int = when (f) {
    is Fill.Solid -> f.argb
    is Fill.Gradient -> f.stops.first().argb
    is Fill.Pattern -> f.fg
    else -> 0
  }

  private fun entries(): List<Pair<String, Int>> =
    if (chart.kind == ChartKind.PIE || chart.kind == ChartKind.DOUGHNUT) {
      val s = chart.series.first()
      chart.categories.indices.map { i -> chart.categories[i] to colorOf(s.pointFills[i] ?: s.fill) }
    } else chart.series.map { s -> s.name to (if (chart.kind == ChartKind.LINE || chart.kind == ChartKind.SCATTER || chart.kind == ChartKind.RADAR) s.line?.fill?.let(::colorOf) ?: colorOf(s.fill) else colorOf(s.fill)) }

  /** Draws the legend where it goes and returns what's left for the plot. */
  private fun legend(area: RectF): RectF {
    val pos = chart.legend ?: return area
    val items = entries()
    if (items.isEmpty()) return area
    val key = chart.textSize * 0.7f
    val gap = chart.textSize * 0.5f
    val widths = items.map { key + gap / 2 + label.measureText(it.first) }
    val p = Paint(Paint.ANTI_ALIAS_FLAG)
    fun item(i: Int, x: Float, yMid: Float) {
      p.color = items[i].second
      val lineKey = chart.kind == ChartKind.LINE || chart.kind == ChartKind.SCATTER || chart.kind == ChartKind.RADAR
      if (lineKey) {
        p.strokeWidth = 2.25f
        c.drawLine(x, yMid, x + key * 1.6f, yMid, p)
      } else c.drawRect(x, yMid - key / 2, x + key, yMid + key / 2, p)
      val tx = x + (if (lineKey) key * 1.6f else key) + gap / 2
      c.drawText(items[i].first, tx, yMid + chart.textSize * 0.35f, label)
    }
    return when (pos) {
      "b", "t" -> {
        val total = widths.sum() + gap * 2 * (items.size - 1)
        var x = area.centerX() - min(total, area.width()) / 2
        val y = if (pos == "b") area.bottom - lineH / 2 else area.top + lineH / 2
        items.indices.forEach { i ->
          item(i, x, y)
          x += widths[i] + gap * 2
        }
        if (pos == "b") RectF(area.left, area.top, area.right, area.bottom - lineH - 6f) else RectF(area.left, area.top + lineH + 6f, area.right, area.bottom)
      }
      else -> {
        val w = (widths.maxOrNull() ?: 0f) + key
        val total = items.size * lineH
        var y = area.centerY() - total / 2 + lineH / 2
        val x = if (pos == "l") area.left else area.right - w
        items.indices.forEach { i ->
          item(i, x, y)
          y += lineH
        }
        if (pos == "l") RectF(area.left + w + 8f, area.top, area.right, area.bottom) else RectF(area.left, area.top, area.right - w - 8f, area.bottom)
      }
    }
  }

  private fun format(v: Double, percent: Boolean = false): String {
    val f = chart.numberFormat ?: "General"
    if (percent || f.contains('%')) {
      val d = f.substringAfter('.', "").takeWhile { it == '0' }.length
      return String.format(java.util.Locale.US, "%.${d}f%%", v * 100)
    }
    if (f == "General" || f.isBlank()) {
      val s = if (abs(v - Math.rint(v)) < 1e-9) Math.rint(v).toLong().toString() else String.format(java.util.Locale.US, "%.10g", v).trimEnd('0').trimEnd('.')
      return s
    }
    val decimals = f.substringAfter('.', "").takeWhile { it == '0' || it == '#' }.count { it == '0' }
    val grouped = f.contains(',')
    val nf = java.text.NumberFormat.getNumberInstance(java.util.Locale.US).apply {
      minimumFractionDigits = decimals
      maximumFractionDigits = decimals
      isGroupingUsed = grouped
    }
    val prefix = f.takeWhile { it == '$' || it == '€' || it == '£' || it == '₪' }.replace("\"", "")
    return prefix + nf.format(v)
  }

  /** [s] broken at its spaces into lines no wider than [width] (a word wider than that keeps a line of its own). */
  private fun wrap(s: String, width: Float): List<String> {
    if (catLabel.measureText(s) <= width) return listOf(s)
    val out = ArrayList<String>()
    var line = ""
    for (w in s.split(' ').filter { it.isNotEmpty() }) {
      val tried = if (line.isEmpty()) w else "$line $w"
      if (line.isNotEmpty() && catLabel.measureText(tried) > width) { out += line; line = w } else line = tried
    }
    if (line.isNotEmpty()) out += line
    return out.ifEmpty { listOf(s) }
  }

  /**
   * A tidy axis for values between [lo] and [hi]: (min, max, step), as Excel picks it: the finest
   * step of 1, 2 or 5 (times a power of ten) that keeps steps [AXIS_STEP] label sizes apart along [length] points,
   * with the top a step past the largest value plus a twentieth.
   */
  private fun scale(lo0: Double, hi0: Double, length: Float): Triple<Double, Double, Double> {
    val lo = min(0.0, lo0)
    var hi = max(0.0, hi0)
    if (hi == lo) hi = lo + 1
    val range = hi - lo
    val top = hi + (if (hi0 > 0) range * 0.05 else 0.0)
    val bottom = if (lo0 < 0) lo - range * 0.05 else lo
    // Measured: 10 pt labels 20 points a step, 12 pt 24-29; a hidden axis as if its labels were 10 pt.
    val most = max(2, (length / (AXIS_STEP * (if (chart.valueAxis) chart.textSize else HIDDEN_AXIS_PT))).toInt())
    var mag = 10.0.pow(floor(log10(range / most)) - 1)
    while (true) {
      for (m in doubleArrayOf(1.0, 2.0, 5.0)) {
        val step = m * mag
        val n = ceil(top / step - 1e-9) - floor(bottom / step + 1e-9)
        if (n <= most) return Triple(floor(bottom / step + 1e-9) * step, ceil(top / step - 1e-9) * step, step)
      }
      mag *= 10
    }
  }

  private fun axes(area0: RectF) {
    val stacked = chart.grouping.contains("tacked")
    val percent = chart.grouping == "percentStacked"
    val n = chart.categories.size.coerceAtLeast(1)
    // Value range.
    var lo = 0.0
    var hi = 0.0
    if (stacked) {
      for (i in 0 until n) {
        var pos = 0.0
        var neg = 0.0
        chart.series.forEach { s -> val v = s.values.getOrNull(i) ?: 0.0; if (v >= 0) pos += v else neg += v }
        hi = max(hi, pos)
        lo = min(lo, neg)
      }
      if (percent) {
        hi = 1.0
        lo = 0.0
      }
    } else chart.series.forEach { s -> s.values.forEach { v -> if (v != null) { hi = max(hi, v); lo = min(lo, v) } } }
    val horizontal0 = chart.horizontal && chart.kind == ChartKind.BAR
    val (vmin, vmax, step) = if (percent) Triple(0.0, 1.0, 0.1) else scale(lo, hi, if (horizontal0) area0.width() * 0.5f else area0.height() - lineH * 2)
    val ticks = ArrayList<Double>()
    var t = vmin
    while (t <= vmax + step * 1e-6) { ticks += t; t += step }
    val horizontal = chart.horizontal && chart.kind == ChartKind.BAR
    val valueLabels = ticks.map { format(it, percent) }
    val valW = if (chart.valueAxis && !horizontal) (valueLabels.maxOfOrNull { label.measureText(it) } ?: 0f) + 6f else 0f
    val catLabelW = chart.categories.maxOfOrNull { catLabel.measureText(it) } ?: 0f
    // Under the plot, a label wider than its slot wraps at its spaces, as PowerPoint does.
    val slotGuess = (area0.width() - valW - 4f) / n
    val catLines = if (chart.categoryAxis && !horizontal) chart.categories.map { wrap(it, slotGuess) } else emptyList()
    val catH = if (chart.categoryAxis && !horizontal) catLineH * (catLines.maxOfOrNull { it.size } ?: 1) + 4f else 0f
    val catW = if (chart.categoryAxis && horizontal) catLabelW + 8f else 0f
    val valH = if (chart.valueAxis && horizontal) lineH + 4f else 0f
    val plot = RectF(area0.left + valW + catW, area0.top + chart.textSize * 0.6f, area0.right - 4f, area0.bottom - catH - valH)
    if (plot.width() <= 4 || plot.height() <= 4) return
    fill(chart.plotBackground, plot)
    val grid = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = chart.gridArgb; strokeWidth = 0.75f; style = Paint.Style.STROKE }
    fun vy(v: Double) = (plot.bottom - (v - vmin) / (vmax - vmin) * plot.height()).toFloat()
    fun vx(v: Double) = (plot.left + (v - vmin) / (vmax - vmin) * plot.width()).toFloat()
    // Gridlines and value labels.
    ticks.forEachIndexed { i, v ->
      if (horizontal) {
        val x = vx(v)
        if (chart.gridLines) c.drawLine(x, plot.top, x, plot.bottom, grid)
        if (chart.valueAxis) {
          val s = valueLabels[i]
          c.drawText(s, x - label.measureText(s) / 2, plot.bottom + chart.textSize + 2f, label)
        }
      } else {
        val y = vy(v)
        if (chart.gridLines) c.drawLine(plot.left, y, plot.right, y, grid)
        if (chart.valueAxis) {
          val s = valueLabels[i]
          c.drawText(s, plot.left - 6f - label.measureText(s), y + chart.textSize * 0.35f, label)
        }
      }
    }
    val slot = (if (horizontal) plot.height() else plot.width()) / n
    // Category labels.
    if (chart.categoryAxis) chart.categories.forEachIndexed { i, s ->
      if (horizontal) {
        // Bars run top to bottom in reverse category order, as Office draws them.
        val y = plot.bottom - slot * (i + 0.5f)
        c.drawText(s, plot.left - 6f - catLabel.measureText(s), y + catSize * 0.35f, catLabel)
      } else {
        val x = if (chart.kind == ChartKind.BAR) plot.left + slot * (i + 0.5f) else if (n > 1) plot.left + plot.width() * i / (n - 1).coerceAtLeast(1) * (if (chart.kind == ChartKind.AREA || chart.kind == ChartKind.LINE) 1f else 1f) else plot.centerX()
        val cx = if (chart.kind == ChartKind.BAR || chart.kind == ChartKind.LINE) plot.left + slot * (i + 0.5f) else x
        (catLines.getOrNull(i) ?: listOf(s)).forEachIndexed { li, part ->
          c.drawText(part, cx - catLabel.measureText(part) / 2, plot.bottom + catSize + 3f + li * catLineH, catLabel)
        }
      }
    }
    val p = Paint(Paint.ANTI_ALIAS_FLAG)
    when (chart.kind) {
      ChartKind.BAR -> {
        val k = chart.series.size.coerceAtLeast(1)
        val gap = chart.gapWidth / 100f
        val ov = if (stacked) 1f else chart.overlap / 100f
        // Bars per slot: k bars overlapping by ov, then a gap of gap bar widths.
        val barW = slot / (if (stacked) 1f + gap else k - (k - 1) * ov + gap)
        val start = barW * gap / 2
        val posBase = DoubleArray(n)
        val negBase = DoubleArray(n)
        chart.series.forEachIndexed { si, s ->
          s.values.forEachIndexed { i, v0 ->
            if (i >= n || v0 == null) return@forEachIndexed
            var v = v0
            if (percent) {
              val total = chart.series.sumOf { abs(it.values.getOrNull(i) ?: 0.0) }.takeIf { it > 0 } ?: 1.0
              v /= total
            }
            val base = if (stacked) (if (v >= 0) posBase[i] else negBase[i]) else 0.0
            val top = base + v
            if (stacked) { if (v >= 0) posBase[i] = top else negBase[i] = top }
            val off = if (stacked) 0f else si * barW * (1 - ov)
            p.color = colorOf(s.pointFills[i] ?: s.fill)
            val r =
              if (horizontal) {
                val y0 = plot.bottom - slot * i - start - off - barW
                RectF(vx(min(base, top).coerceAtLeast(vmin)), y0, vx(max(base, top)), y0 + barW)
              } else {
                val x0 = plot.left + slot * i + start + off
                RectF(x0, vy(max(base, top)), x0 + barW, vy(min(base, top).coerceAtLeast(vmin)))
              }
            c.drawRect(r, p)
            val lines = labelLines(s, i, v0, null)
            val key = colorOf(s.pointFills[i] ?: s.fill)
            if (horizontal) drawLabel(lines, r.right + 3f, r.centerY(), above = false, key = key, left = true)
            else drawLabel(lines, r.centerX(), if (stacked) r.centerY() else r.top - 3f, above = !stacked, key = key)
          }
        }
      }
      ChartKind.LINE, ChartKind.AREA, ChartKind.RADAR, ChartKind.SCATTER -> {
        val xs = FloatArray(n) { i -> if (chart.kind == ChartKind.AREA) (if (n > 1) plot.left + plot.width() * i / (n - 1) else plot.centerX()) else plot.left + slot * (i + 0.5f) }
        val base = DoubleArray(n)
        chart.series.forEach { s ->
          val pts = ArrayList<Pair<Float, Float>>()
          val at = ArrayList<Int>()
          s.values.forEachIndexed { i, v0 ->
            if (i >= n || v0 == null) return@forEachIndexed
            at += i
            var v = v0
            if (stacked) {
              v += base[i]
              base[i] = v
            }
            val x = if (chart.kind == ChartKind.SCATTER && s.xValues != null) {
              val xv = s.xValues.getOrNull(i) ?: i.toDouble()
              val xmax = s.xValues.filterNotNull().maxOrNull()?.takeIf { it > 0 } ?: 1.0
              plot.left + (xv / xmax * plot.width()).toFloat()
            } else xs[i]
            pts += x to vy(v)
          }
          if (pts.isEmpty()) return@forEach
          val path = Path()
          pts.forEachIndexed { i, (x, y) -> if (i == 0) path.moveTo(x, y) else path.lineTo(x, y) }
          if (chart.kind == ChartKind.AREA) {
            val area = Path(path)
            area.lineTo(pts.last().first, vy(0.0))
            area.lineTo(pts.first().first, vy(0.0))
            area.close()
            p.style = Paint.Style.FILL
            p.color = colorOf(s.fill)
            c.drawPath(area, p)
          } else {
            val ln = s.line
            p.style = Paint.Style.STROKE
            p.strokeWidth = ln?.width ?: 2.25f
            p.strokeCap = Paint.Cap.ROUND
            p.strokeJoin = Paint.Join.ROUND
            p.color = ln?.fill?.let(::colorOf) ?: colorOf(s.fill)
            if (chart.kind != ChartKind.SCATTER || ln != null) c.drawPath(path, p)
            if (chart.markers || chart.kind == ChartKind.SCATTER) {
              p.style = Paint.Style.FILL
              pts.forEach { (x, y) -> c.drawCircle(x, y, 2.5f, p) }
            }
          }
          pts.forEachIndexed { k, (x, y) ->
            val i = at[k]
            drawLabel(labelLines(s, i, s.values[i], null), x, y - 5f, above = true, key = s.line?.fill?.let(::colorOf) ?: colorOf(s.fill))
          }
        }
      }
      else -> {}
    }
    // The axis line under the categories.
    if (chart.categoryAxis) {
      val ap = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = chart.axisArgb; strokeWidth = 0.75f }
      if (horizontal) c.drawLine(vx(0.0.coerceIn(vmin, vmax)), plot.top, vx(0.0.coerceIn(vmin, vmax)), plot.bottom, ap)
      else c.drawLine(plot.left, vy(0.0.coerceIn(vmin, vmax)), plot.right, vy(0.0.coerceIn(vmin, vmax)), ap)
    }
  }

  private fun pie(area: RectF) {
    val s = chart.series.firstOrNull() ?: return
    val vals = s.values.map { max(0.0, it ?: 0.0) }
    val total = vals.sum().takeIf { it > 0 } ?: return
    // A 3D pie is seen from [tilt] degrees above: its top squashed to sin(tilt), its rim [depth] thick.
    val k = chart.tilt?.let { sin(Math.toRadians(it.toDouble())).toFloat() } ?: 1f
    val wall = chart.tilt?.let { chart.depth * cos(Math.toRadians(it.toDouble())).toFloat() } ?: 0f
    val d = min(area.width(), area.height() / (k + wall)) * 0.92f
    val h = d * wall
    val cy = area.centerY() - h / 2
    val oval = RectF(area.centerX() - d / 2, cy - d * k / 2, area.centerX() + d / 2, cy + d * k / 2)
    val start = -90f + chart.turn
    var a = start
    val p = Paint(Paint.ANTI_ALIAS_FLAG)
    val edge = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; color = 0xFFFFFFFF.toInt(); strokeWidth = 0.75f }
    val hole = if (chart.kind == ChartKind.DOUGHNUT) chart.holeSize.coerceIn(0.1f, 0.9f) else 0f
    if (h > 0.1f) {
      // The rim first: each slice's part of the front half (0..180 degrees, below the middle), darker.
      val low = RectF(oval).apply { offset(0f, h) }
      var b = start
      vals.forEachIndexed { i, v ->
        val sweep = (v / total * 360).toFloat()
        for (turn in floatArrayOf(-360f, 0f, 360f)) {
          val s0 = max(b + turn, 0f)
          val s1 = min(b + turn + sweep, 180f)
          if (s1 > s0) {
            val rim = Path().apply { arcTo(oval, s0, s1 - s0); arcTo(low, s1, s0 - s1); close() }
            p.color = ColorScheme.mixLinear(colorOf(s.pointFills[i] ?: s.fill), 0xFF000000.toInt(), PIE_RIM_SHADE)
            c.drawPath(rim, p)
          }
        }
        b += sweep
      }
    }
    vals.forEachIndexed { i, v ->
      val sweep = (v / total * 360).toFloat()
      p.color = colorOf(s.pointFills[i] ?: s.fill)
      val path = Path()
      if (hole > 0f) {
        val inner = RectF(oval.centerX() - d * hole / 2, oval.centerY() - d * hole / 2, oval.centerX() + d * hole / 2, oval.centerY() + d * hole / 2)
        path.arcTo(oval, a, sweep)
        path.arcTo(inner, a + sweep, -sweep)
        path.close()
      } else {
        path.moveTo(oval.centerX(), oval.centerY())
        path.arcTo(oval, a, sweep)
        path.close()
      }
      c.drawPath(path, p)
      c.drawPath(path, edge)
      val lines = labelLines(s, i, vals[i], v / total)
      if (lines.isNotEmpty()) {
        val mid = Math.toRadians((a + sweep / 2).toDouble())
        val rr = if (hole > 0f) d / 2 * (1 + hole) / 2 else d / 2 * 0.65f
        val tx = oval.centerX() + (rr * cos(mid)).toFloat()
        val ty = oval.centerY() + (rr * k * sin(mid)).toFloat()
        drawLabel(lines, tx, ty, above = false, key = colorOf(s.pointFills[i] ?: s.fill))
      }
      a += sweep
    }
  }

  /**
   * A data label's lines, as PowerPoint writes them: series name, category name, value and
   * percentage (each only if asked for), joined by the chart's separator (", " if none) and
   * wrapped at word breaks to a fifth of the chart's width.
   */
  private fun labelLines(s: ChartSeries, i: Int, v: Double?, share: Double?): List<String> {
    val parts =
      listOfNotNull(
        if (chart.showSeries) s.name else null,
        if (chart.showCategory) chart.categories.getOrNull(i) else null,
        if (chart.showValues && v != null) format(v) else null,
        if (chart.showPercent && share != null) "${Math.round(share * 100)}%" else null,
      ).filter { it.isNotEmpty() }
    if (parts.isEmpty()) return emptyList()
    val most = max(box.w * 0.2f, label.measureText("00000"))
    val out = ArrayList<String>()
    parts.joinToString(chart.labelSeparator ?: ", ").split('\n').forEach { para ->
      var line = ""
      para.split(' ').forEach { w ->
        val t = if (line.isEmpty()) w else "$line $w"
        if (line.isNotEmpty() && label.measureText(t) > most) {
          out += line
          line = w
        } else line = t
      }
      out += line
    }
    return out
  }

  /**
   * Label lines centred on [x] (or starting there, [left]); [y] is the last line's baseline when
   * [above], else the block's middle. A legend key (the series' colour) goes before the first line.
   */
  private fun drawLabel(lines: List<String>, x: Float, y: Float, above: Boolean, key: Int, left: Boolean = false) {
    if (lines.isNotEmpty()) labels += { paintLabel(lines, x, y, above, key, left) }
  }

  private fun paintLabel(lines: List<String>, x: Float, y: Float, above: Boolean, key: Int, left: Boolean) {
    val size = chart.textSize * 0.6f
    val keyW = if (chart.labelKey) size + chart.textSize * 0.25f else 0f
    val n = lines.size
    val label = dataLabel ?: label
    lines.forEachIndexed { k, s ->
      val base = if (above) y - lineH * (n - 1 - k) else y + chart.textSize * 0.35f + lineH * (k - (n - 1) / 2f)
      val extra = if (k == 0) keyW else 0f
      val x0 = if (left) x else x - (label.measureText(s) + extra) / 2
      if (extra > 0f) {
        val kp = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = key }
        val cy = base - chart.textSize * 0.35f
        c.drawRect(x0, cy - size / 2, x0 + size, cy + size / 2, kp)
      }
      c.drawText(s, x0 + extra, base, label)
    }
  }
}
