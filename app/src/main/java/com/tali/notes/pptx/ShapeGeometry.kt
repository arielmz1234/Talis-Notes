package com.tali.notes.pptx

import java.io.InputStream
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt
import kotlin.math.tan
import org.w3c.dom.Element

/** Where a shape's text goes, in the shape's own coordinates. */
data class TextRect(val l: Float, val t: Float, val r: Float, val b: Float)

class Geometry(val paths: List<GeoPath>, val textRect: TextRect)

/**
 * DrawingML shape geometry: the 187 preset shapes from the standard's own definitions
 * (assets/pptx/presets.xml, the guides and paths of ECMA-376's presetShapeDefinitions.xml) and
 * custom geometry, both through the standard's guide formulas, so every shape is PowerPoint's.
 */
object ShapeGeometry {
  const val EMU_PER_PT = 12700.0

  /** Opens the preset definitions; the app points it at its assets, tests at the file. */
  @Volatile var source: (() -> InputStream)? = null

  private val presets: Map<String, Element> by lazy {
    val bytes = source?.invoke()?.use { it.readBytes() } ?: return@lazy emptyMap()
    OfficePackage.parseXml(bytes)?.kids()?.associateBy { it.local }.orEmpty()
  }

  fun hasPreset(name: String) = presets.containsKey(name)

  /** A preset shape [name] at [w]×[h] with the file's adjust values [adj] (gd elements). */
  fun preset(name: String, w: Float, h: Float, adj: List<Element>): Geometry? {
    val def = presets[name] ?: return null
    return build(def, w, h, adj)
  }

  /** a:custGeom. */
  fun custom(geom: Element, w: Float, h: Float): Geometry = build(geom, w, h, emptyList(), unit = 1.0 / EMU_PER_PT)

  fun rect(w: Float, h: Float): Geometry =
    Geometry(
      listOf(GeoPath(listOf(PathCmd.Move(0f, 0f), PathCmd.Line(w, 0f), PathCmd.Line(w, h), PathCmd.Line(0f, h), PathCmd.Close))),
      TextRect(0f, 0f, w, h),
    )

  private fun build(def: Element, w: Float, h: Float, adj: List<Element>, unit: Double = 1.0): Geometry {
    val g = Guides(w.toDouble(), h.toDouble())
    def.child("avLst")?.children("gd")?.forEach { g.define(it) }
    adj.forEach { g.define(it) }
    def.child("gdLst")?.children("gd")?.forEach { g.define(it) }
    val tr =
      def.child("rect")?.let { r -> TextRect(g.value(r.attr("l")).toFloat(), g.value(r.attr("t")).toFloat(), g.value(r.attr("r")).toFloat(), g.value(r.attr("b")).toFloat()) }
        ?: TextRect(0f, 0f, w, h)
    val paths = def.child("pathLst")?.children("path")?.map { path(it, g, w, h, unit) }.orEmpty()
    return Geometry(paths, tr)
  }

  private fun path(p: Element, g: Guides, w: Float, h: Float, unit: Double): GeoPath {
    val pw = p.attr("w")?.toDoubleOrNull()?.takeIf { it > 0 }
    val ph = p.attr("h")?.toDoubleOrNull()?.takeIf { it > 0 }
    val sx = if (pw != null) w / pw else unit
    val sy = if (ph != null) h / ph else unit
    val cmds = ArrayList<PathCmd>()
    var cx = 0.0
    var cy = 0.0
    var startX = 0.0
    var startY = 0.0
    fun pt(e: Element?): Pair<Double, Double> = (g.value(e?.attr("x")) * sx) to (g.value(e?.attr("y")) * sy)
    for (c in p.kids()) {
      when (c.local) {
        "moveTo" -> {
          val (x, y) = pt(c.child("pt"))
          cmds += PathCmd.Move(x.toFloat(), y.toFloat())
          cx = x
          cy = y
          startX = x
          startY = y
        }
        "lnTo" -> {
          val (x, y) = pt(c.child("pt"))
          cmds += PathCmd.Line(x.toFloat(), y.toFloat())
          cx = x
          cy = y
        }
        "cubicBezTo" -> {
          val pts = c.children("pt").map(::pt)
          if (pts.size == 3) {
            cmds += PathCmd.Cubic(pts[0].first.toFloat(), pts[0].second.toFloat(), pts[1].first.toFloat(), pts[1].second.toFloat(), pts[2].first.toFloat(), pts[2].second.toFloat())
            cx = pts[2].first
            cy = pts[2].second
          }
        }
        "quadBezTo" -> {
          val pts = c.children("pt").map(::pt)
          if (pts.size == 2) {
            val (qx, qy) = pts[0]
            val (x, y) = pts[1]
            cmds +=
              PathCmd.Cubic(
                (cx + 2.0 / 3 * (qx - cx)).toFloat(), (cy + 2.0 / 3 * (qy - cy)).toFloat(),
                (x + 2.0 / 3 * (qx - x)).toFloat(), (y + 2.0 / 3 * (qy - y)).toFloat(), x.toFloat(), y.toFloat(),
              )
            cx = x
            cy = y
          }
        }
        "arcTo" -> {
          val wr = g.value(c.attr("wR")) * sx
          val hr = g.value(c.attr("hR")) * sy
          val st = g.value(c.attr("stAng")) / 60000.0
          val sw = g.value(c.attr("swAng")) / 60000.0
          val end = arc(cmds, cx, cy, wr, hr, st, sw)
          cx = end.first
          cy = end.second
        }
        "close" -> {
          cmds += PathCmd.Close
          cx = startX
          cy = startY
        }
      }
    }
    val shade =
      when (p.attr("fill")) {
        "darken" -> -0.4f
        "darkenLess" -> -0.2f
        "lighten" -> 0.4f
        "lightenLess" -> 0.2f
        else -> 0f
      }
    return GeoPath(cmds, filled = p.attr("fill") != "none", stroked = p.flag("stroke") != false, shade = shade)
  }

  /** An elliptical arc from the current point, as cubics. Angles are the standard's (degrees, clockwise, as seen). */
  fun arc(cmds: MutableList<PathCmd>, x0: Double, y0: Double, wr: Double, hr: Double, stDeg: Double, swDeg: Double): Pair<Double, Double> {
    if (wr <= 0 || hr <= 0 || abs(swDeg) < 1e-9) return x0 to y0
    fun param(deg: Double): Double {
      val a = Math.toRadians(deg)
      return atan2(wr * sin(a), hr * cos(a))
    }
    val ps = param(stDeg)
    var pe = param(stDeg + swDeg)
    var d = pe - ps
    val full = abs(swDeg) >= 360.0 - 1e-6
    if (full) d = if (swDeg > 0) 2 * Math.PI else -2 * Math.PI
    else if (swDeg > 0) {
      while (d <= 0) d += 2 * Math.PI
      if (swDeg > 180 && d < Math.PI) d += 2 * Math.PI
    } else {
      while (d >= 0) d -= 2 * Math.PI
      if (swDeg < -180 && d > -Math.PI) d -= 2 * Math.PI
    }
    val ccx = x0 - wr * cos(ps)
    val ccy = y0 - hr * sin(ps)
    val segs = max(1, kotlin.math.ceil(abs(d) / (Math.PI / 2)).toInt())
    val step = d / segs
    var a = ps
    var px = x0
    var py = y0
    repeat(segs) {
      val b = a + step
      val k = 4.0 / 3 * tan(step / 4)
      val c1x = px - k * wr * sin(a)
      val c1y = py + k * hr * cos(a)
      val ex = ccx + wr * cos(b)
      val ey = ccy + hr * sin(b)
      val c2x = ex + k * wr * sin(b)
      val c2y = ey - k * hr * cos(b)
      cmds += PathCmd.Cubic(c1x.toFloat(), c1y.toFloat(), c2x.toFloat(), c2y.toFloat(), ex.toFloat(), ey.toFloat())
      px = ex
      py = ey
      a = b
    }
    return px to py
  }

  /** The standard's guide formulas over a shape [w]×[h]. Angles are 60000ths of a degree. */
  class Guides(w: Double, h: Double) {
    private val v = HashMap<String, Double>()

    init {
      val ss = min(w, h)
      val ls = max(w, h)
      v["w"] = w
      v["h"] = h
      v["l"] = 0.0
      v["t"] = 0.0
      v["r"] = w
      v["b"] = h
      v["hc"] = w / 2
      v["vc"] = h / 2
      v["ss"] = ss
      v["ls"] = ls
      for (n in listOf(2, 3, 4, 5, 6, 8, 10, 12, 16, 32)) {
        v["wd$n"] = w / n
        v["hd$n"] = h / n
        v["ssd$n"] = ss / n
      }
      v["cd2"] = 10800000.0
      v["cd4"] = 5400000.0
      v["cd8"] = 2700000.0
      v["3cd4"] = 16200000.0
      v["3cd8"] = 8100000.0
      v["5cd8"] = 13500000.0
      v["7cd8"] = 18900000.0
    }

    fun value(s: String?): Double {
      s ?: return 0.0
      return v[s] ?: s.toDoubleOrNull() ?: 0.0
    }

    fun define(gd: Element) {
      val name = gd.attr("name") ?: return
      v[name] = eval(gd.attr("fmla").orEmpty())
    }

    private fun rad(a: Double) = Math.toRadians(a / 60000.0)

    fun eval(f: String): Double {
      val p = f.trim().split(Regex("\\s+"))
      if (p.isEmpty()) return 0.0
      fun a(i: Int) = value(p.getOrNull(i))
      return when (p[0]) {
        "val" -> a(1)
        "*/" -> if (a(3) == 0.0) 0.0 else a(1) * a(2) / a(3)
        "+-" -> a(1) + a(2) - a(3)
        "+/" -> if (a(3) == 0.0) 0.0 else (a(1) + a(2)) / a(3)
        "?:" -> if (a(1) > 0) a(2) else a(3)
        "abs" -> abs(a(1))
        "at2" -> Math.toDegrees(atan2(a(2), a(1))) * 60000.0
        "cat2" -> a(1) * cos(atan2(a(3), a(2)))
        "sat2" -> a(1) * sin(atan2(a(3), a(2)))
        "cos" -> a(1) * cos(rad(a(2)))
        "sin" -> a(1) * sin(rad(a(2)))
        "tan" -> a(1) * tan(rad(a(2)))
        "max" -> max(a(1), a(2))
        "min" -> min(a(1), a(2))
        "mod" -> sqrt(a(1) * a(1) + a(2) * a(2) + a(3) * a(3))
        "pin" -> if (a(2) < a(1)) a(1) else if (a(2) > a(3)) a(3) else a(2)
        "sqrt" -> sqrt(max(0.0, a(1)))
        else -> value(p[0])
      }
    }
  }
}
