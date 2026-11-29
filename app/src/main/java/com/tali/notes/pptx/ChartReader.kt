package com.tali.notes.pptx

import org.w3c.dom.Element

/**
 * A chart from the numbers its part keeps (charts carry a copy of their data, so no spreadsheet is
 * needed): its kind, series, colours, labels, legend and axes.
 */
internal class ChartReader(private val reader: PptxReader, private val path: String, ctx: PptxReader.Ctx) {
  private val ctx = ctx.at(path, false)

  fun read(): Chart? {
    val root = reader.pkg.xml(path) ?: return null
    val chart = root.child("chart") ?: return null
    // Office's chart style (1-48): its colours are 1 grey, 2 every accent, 3-8 one accent each, every 8 styles.
    // Its rows (every 8 styles) set what a chart leaves out, measured in PowerPoint: line widths, and
    // row 5 a white framed chart with the colour tinted 20% behind the plot, row 6 a black one.
    val styleNo = (root.resolvedKids().firstOrNull { it.local == "style" }?.int("val") ?: 2).let { if (it > 100) it - 100 else it }.coerceIn(1, 48)
    style = (styleNo - 1) % 8 + 1
    val row = (styleNo - 1) / 8
    // A chart naming no style at all draws its gridlines and axes black (PowerPoint, measured).
    val lineGrey = if (root.resolvedKids().any { it.local == "style" }) STYLE_GREY else 0xFF000000.toInt()
    val plot = chart.child("plotArea") ?: return null
    val kinds = mapOf(
      "barChart" to ChartKind.BAR, "bar3DChart" to ChartKind.BAR, "lineChart" to ChartKind.LINE, "line3DChart" to ChartKind.LINE,
      "pieChart" to ChartKind.PIE, "pie3DChart" to ChartKind.PIE, "ofPieChart" to ChartKind.PIE, "doughnutChart" to ChartKind.DOUGHNUT,
      "areaChart" to ChartKind.AREA, "area3DChart" to ChartKind.AREA, "scatterChart" to ChartKind.SCATTER, "radarChart" to ChartKind.RADAR,
      "bubbleChart" to ChartKind.SCATTER,
    )
    val typeEl = plot.resolvedKids().firstOrNull { it.local in kinds } ?: return null
    val kind = kinds.getValue(typeEl.local)
    val vary = typeEl.child("varyColors")?.flag("val") ?: (kind == ChartKind.PIE || kind == ChartKind.DOUGHNUT)
    val sers = typeEl.children("ser").sortedBy { it.child("order")?.int("val") ?: 0 }
    var categories: List<String> = emptyList()
    val series =
      sers.mapIndexed { i, s ->
        val idx = s.child("idx")?.int("val") ?: i
        val name = s.child("tx")?.let { tx -> tx.child("v")?.text ?: cache(tx.child("strRef"))?.firstOrNull() }.orEmpty()
        val cat = s.child("cat") ?: s.child("xVal")
        if (categories.isEmpty()) cat?.let { categories = strings(it) }
        val values = numbers(s.child("val") ?: s.child("yVal"))
        val xValues = if (kind == ChartKind.SCATTER) s.child("xVal")?.let { numbers(it) } else null
        val sp = s.child("spPr")
        val auto = autoColor(idx, sers.size)
        val fill = sp?.kids()?.firstOrNull { it.local in PptxReader.FILLS }?.let { reader.fill(it, ctx, null) } ?: Fill.Solid(auto)
        val defaultLine = if (kind == ChartKind.LINE || kind == ChartKind.SCATTER || kind == ChartKind.RADAR) Line(ROW_LINE[row], Fill.Solid(auto), cap = 1, join = 0) else null
        val line = sp?.child("ln")?.let { ln -> reader.line(listOf(ln), null, ctx) ?: if (ln.child("noFill") != null) null else defaultLine?.let { d -> ln.long("w")?.let { d.copy(width = it / EMU) } ?: d } } ?: defaultLine
        val points = HashMap<Int, Fill>()
        if (vary) values.indices.forEach { points[it] = Fill.Solid(autoColor(it, values.size)) }
        s.children("dPt").forEach { dp ->
          val pi = dp.child("idx")?.int("val") ?: return@forEach
          dp.child("spPr")?.kids()?.firstOrNull { it.local in PptxReader.FILLS }?.let { reader.fill(it, ctx, null) }?.let { points[pi] = it }
        }
        ChartSeries(name, values, xValues, fill, line, points)
      }
    if (series.isEmpty()) return null
    val labels = sers.firstOrNull()?.child("dLbls") ?: typeEl.child("dLbls")
    // Labels on: each part PowerPoint shows. A part the file leaves out counts as shown (PowerPoint
    // reads a missing switch as on; its own files always write every one).
    val labelsOn = labels != null && labels.child("delete")?.flag("val") != true
    fun shows(name: String) = labelsOn && (labels!!.child(name)?.flag("val") ?: true)
    val pieLike = kind == ChartKind.PIE || kind == ChartKind.DOUGHNUT
    val showVal = shows("showVal")
    val showPct = pieLike && shows("showPercent")
    val showSer = shows("showSerName")
    val showCat = shows("showCatName")
    val showKey = shows("showLegendKey")
    val separator = labels?.child("separator")?.text?.takeIf { it.isNotEmpty() }
    val valAx = plot.child("valAx")
    val catAx = plot.child("catAx") ?: plot.child("dateAx") ?: plot.children("valAx").getOrNull(1)
    // Text: the chart's own text properties, else 10 pt dark grey.
    val txPr = root.child("txPr")
    val axisTx = (valAx ?: catAx)?.child("txPr")
    val defRPr = axisTx?.at("p", "pPr", "defRPr") ?: txPr?.at("p", "pPr", "defRPr")
    val textSize = (defRPr?.long("sz") ?: txPr?.at("p", "pPr", "defRPr")?.long("sz") ?: 1000) / 100f
    val textArgb = defRPr?.child("solidFill")?.let { ctx.scheme.colorIn(it) } ?: if (row == 5) 0xFFFFFFFF.toInt() else ctx.scheme.scheme("tx1") ?: 0xFF000000.toInt()
    val font = defRPr?.child("latin")?.attr("typeface")?.let { reader.resolveFont(it, ctx) } ?: reader.resolveFont("+mn-lt", ctx)
    val grid = valAx?.child("majorGridlines")
    val gridArgb = grid?.at("spPr", "ln")?.let { reader.line(listOf(it), null, ctx) }?.fill?.let { (it as? Fill.Solid)?.argb } ?: lineGrey
    val axisArgb = catAx?.at("spPr", "ln")?.let { reader.line(listOf(it), null, ctx) }?.fill?.let { (it as? Fill.Solid)?.argb } ?: lineGrey
    val autoDeleted = chart.child("autoTitleDeleted")?.flag("val") == true
    val title =
      chart.child("title")?.let { t ->
        val rich = t.at("tx", "rich")
        if (rich != null) reader.textBody(rich, emptyList(), null, null, ctx, null, cellDefaults = true)
        else if (series.size == 1 && series[0].name.isNotBlank()) simpleText(series[0].name, 14f, textArgb, font)
        else null
      } ?: if (!autoDeleted && series.size == 1 && (kind == ChartKind.PIE || kind == ChartKind.DOUGHNUT) && series[0].name.isNotBlank()) simpleText(series[0].name, 14f, textArgb, font) else null
    val legend = chart.child("legend")?.let { it.child("legendPos")?.attr("val") ?: "r" }
    val gap = typeEl.child("gapWidth")?.int("val")?.toFloat() ?: 150f
    val overlap = typeEl.child("overlap")?.int("val")?.toFloat() ?: if ((typeEl.child("grouping")?.attr("val") ?: "clustered").contains("tacked")) 100f else 0f
    val ownBg = root.child("spPr")?.kids()?.firstOrNull { it.local in PptxReader.FILLS }
    val bg = ownBg?.let { reader.fill(it, ctx, null) } ?: when (row) { 4 -> Fill.Solid(0xFFFFFFFF.toInt()); 5 -> Fill.Solid(0xFF000000.toInt()); else -> Fill.None }
    val border = root.child("spPr")?.child("ln")?.let { reader.line(listOf(it), null, ctx) } ?: if (row == 4 && ownBg == null) Line(0.75f, Fill.Solid(STYLE_GREY)) else null
    val plotBg = plot.child("spPr")?.kids()?.firstOrNull { it.local in PptxReader.FILLS }?.let { reader.fill(it, ctx, null) }
      ?: when (row) {
        4 -> Fill.Solid(ColorScheme.mixLinear(if (style <= 2) 0xFF000000.toInt() else ctx.scheme.scheme("accent${style - 2}") ?: 0xFF000000.toInt(), 0xFFFFFFFF.toInt(), 0.8f))
        5 -> Fill.Solid(0xFF3F3F3F.toInt())
        else -> Fill.None
      }
    val marker = typeEl.child("marker")?.flag("val") ?: sers.any { it.at("marker", "symbol")?.attr("val").let { v -> v != null && v != "none" } }
    return Chart(
      kind = kind,
      horizontal = typeEl.child("barDir")?.attr("val") == "bar",
      grouping = typeEl.child("grouping")?.attr("val") ?: "clustered",
      categories = categories.ifEmpty { series.maxOf { it.values.size }.let { n -> (1..n).map { it.toString() } } },
      series = series,
      title = title,
      legend = legend,
      showValues = showVal,
      showPercent = showPct,
      showSeries = showSer,
      showCategory = showCat,
      labelKey = showKey,
      labelSeparator = separator,
      holeSize = (typeEl.child("holeSize")?.int("val") ?: 50) / 100f,
      textArgb = textArgb,
      textSize = textSize,
      font = font,
      gridArgb = gridArgb,
      axisArgb = axisArgb,
      gapWidth = gap,
      overlap = overlap,
      background = bg,
      plotBackground = plotBg,
      valueAxis = valAx != null && valAx.child("delete")?.flag("val") != true,
      categoryAxis = catAx != null && catAx.child("delete")?.flag("val") != true,
      gridLines = grid != null,
      numberFormat = valAx?.child("numFmt")?.attr("formatCode"),
      markers = marker,
      smooth = sers.any { it.child("smooth")?.flag("val") == true },
      border = border,
      categorySize = catAx?.child("txPr")?.at("p", "pPr", "defRPr")?.long("sz")?.let { it / 100f },
      tilt = if (typeEl.local == "pie3DChart") (chart.at("view3D", "rotX")?.int("val") ?: 30).toFloat().coerceIn(1f, 90f) else null,
      turn = (chart.at("view3D", "rotY")?.int("val") ?: 0).toFloat(),
      depth = (chart.at("view3D", "depthPercent")?.int("val") ?: 100) / 100f * PIE_DEPTH,
      labelArgb = labels?.at("txPr", "p", "pPr", "defRPr")?.child("solidFill")?.let { ctx.scheme.colorIn(it) },
      labelBold = labels?.at("txPr", "p", "pPr", "defRPr")?.flag("b") == true,
    )
  }

  private fun simpleText(t: String, size: Float, argb: Int, font: String) =
    TextBody(0f, 0f, 0f, 0f, 0, false, true, 0, 1, listOf(Para(Align.CENTER, false, 0f, 0f, Spacing(pct = 1f), Spacing(pts = 0f), Spacing(pts = 0f), null, listOf(Run(t, size, false, false, false, false, argb, font, 0f, 0f, null)), size, font, emptyList(), 72f)))

  private var style = 2

  private companion object {
    /** Gridlines, axes and the row-5 frame, in every style. */
    val STYLE_GREY = 0xFF868686.toInt()
    /** A 3D pie's thickness at depthPercent 100, as a share of its diameter (measured). */
    const val PIE_DEPTH = 0.1f
    /** Line widths by style row (points). */
    val ROW_LINE = floatArrayOf(2.25f, 3.5f, 3.5f, 5.5f, 3.5f, 3.5f)
  }

  /**
   * Series colours as Office picks them. Colourful (style 2): the six accents, then darker, then
   * lighter. Grey (1) and one accent (3-8): shades of one colour, the darkest and lightest first,
   * then working inwards (three series: dark, light, middle).
   */
  private fun autoColor(i: Int, count: Int): Int {
    if (style != 2) {
      val base = if (style == 1) 0xFF808080.toInt() else ctx.scheme.scheme("accent${style - 2}") ?: 0xFF4472C4.toInt()
      if (count <= 1) return base
      // Grey runs darkest, lightest, then inwards; one accent runs dark to light (measured).
      val rank =
        if (style == 1) {
          val order = ArrayList<Int>()
          var lo = 0
          var hi = count - 1
          while (lo <= hi) {
            order += lo
            if (hi != lo) order += hi
            lo++
            hi--
          }
          order[i % count]
        } else i % count
      val t = -1f + 2f * rank / (count - 1)
      // Shade to 60% and tint to 68% (in linear light) at the ends.
      return if (t < 0) ColorScheme.mixLinear(base, 0xFF000000.toInt(), -t * 0.4f) else ColorScheme.mixLinear(base, 0xFFFFFFFF.toInt(), t * 0.32f)
    }
    val accent = ctx.scheme.scheme("accent${i % 6 + 1}") ?: 0xFF4472C4.toInt()
    val round = i / 6
    if (round == 0) return accent
    val hsl = ColorScheme.toHsl(ColorScheme.r(accent), ColorScheme.g(accent), ColorScheme.b(accent))
    val l = if (round % 2 == 1) hsl[2] * 0.6f else hsl[2] * 0.8f + 0.2f
    return ColorScheme.fromHsl(hsl[0], hsl[1], l.coerceIn(0f, 1f), 1f)
  }

  private fun cache(ref: Element?): List<String>? {
    val c = ref?.child("strCache") ?: ref?.child("numCache") ?: return null
    val n = c.child("ptCount")?.int("val") ?: 0
    val out = MutableList(n) { "" }
    c.children("pt").forEach { pt ->
      val i = pt.int("idx") ?: return@forEach
      while (out.size <= i) out += ""
      out[i] = pt.child("v")?.text.orEmpty()
    }
    return out
  }

  private fun strings(cat: Element): List<String> {
    cat.child("strRef")?.let { return cache(it).orEmpty() }
    cat.child("numRef")?.let { return cache(it).orEmpty().map(::tidyNumber) }
    cat.child("strLit")?.let { lit -> return lit.children("pt").map { it.child("v")?.text.orEmpty() } }
    cat.child("multiLvlStrRef")?.child("multiLvlStrCache")?.child("lvl")?.let { lvl -> return lvl.children("pt").map { it.child("v")?.text.orEmpty() } }
    return emptyList()
  }

  private fun numbers(v: Element?): List<Double?> {
    v ?: return emptyList()
    val ref = v.child("numRef") ?: v.child("numLit")?.let { lit -> return lit.children("pt").map { it.child("v")?.text?.toDoubleOrNull() } }
    return cache(ref).orEmpty().map { it.toDoubleOrNull() }
  }

  private fun tidyNumber(s: String): String = s.toDoubleOrNull()?.let { d -> if (d == Math.floor(d) && kotlin.math.abs(d) < 1e15) d.toLong().toString() else s } ?: s
}
