package com.tali.notes.model

import com.tali.notes.geometry.Affine
import com.tali.notes.geometry.Pt
import com.tali.notes.geometry.Rect
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.exp
import kotlin.math.floor
import kotlin.math.hypot
import kotlin.math.ln
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sqrt
import kotlin.math.tan
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/**
 * A function's curve: one of the subject's own ([FunctionKind], just the curve), or one she typed
 * ([CUSTOM], with its axes and the function written above). Its frame has x = y = 0 at the origin:
 * one unit is [kx] wide and [ky] tall, [place] puts it on the page, and [v] holds how far along x
 * it's drawn (and, for tan, how tall). Pulling its stretch dot shows more of x and whatever y that
 * needs, at the same scale; the curve is worked out again, never stretched as a picture.
 *
 * With [scale], the axes carry numbers ([AxisScale]) as far apart as they need to be readable: pulled
 * longer or made bigger, more of them come in.
 *
 * The iPad app has the same in `FunctionShape.swift`: keep the two in step.
 */
@Serializable
@SerialName("function")
data class FunctionShape(val fn: String, val place: Affine, val kx: Float, val ky: Float, val v: List<Float>, val text: String = "", val scale: Boolean = false) : ShapeGeometry {
  val isCustom: Boolean
    get() = fn == CUSTOM

  private val kind: FunctionKind?
    get() = FunctionKind.of(fn)

  /** How far it's drawn along x, in its own units (both ways, or one way for a root or a logarithm). */
  private val reach: Float
    get() = v.getOrElse(0) { 1f }

  /** What's drawn, in units: along x and along y. */
  private class Window(val x0: Double, val x1: Double, val y0: Double, val y1: Double)

  private class Drawn(val window: Window, val curve: List<List<Pt>>)

  private val drawn: Drawn by lazy {
    val fit = kind?.window(reach.toDouble(), abs(ky), v.getOrElse(1) { 0f })
    if (fit != null) {
      val w = Window(fit[0], fit[1], fit[2], fit[3])
      Drawn(w, traced(kind!!.value, w))
    } else customDrawn()
  }

  private fun customDrawn(): Drawn {
    val f = MathReader.read(text).function ?: return Drawn(Window(-1.0, 1.0, -1.0, 1.0), emptyList())
    val w = window(f, reach.toDouble(), kx / abs(ky).toDouble())
    return Drawn(w, traced(f::at, w))
  }

  private fun traced(f: (Double) -> Double, w: Window): List<List<Pt>> {
    val size = max(place.scaleFactor(), 1e-3f)
    return FunctionCurve.trace(f, w.x0, w.x1, w.y0, w.y1, kx.toDouble(), ky.toDouble(), 0.12 / size).map { run -> run.map(place::apply) }
  }

  /** The curve itself, on the page, in one piece or (tan, 1/x) several. */
  fun curve(): List<List<Pt>> = drawn.curve

  /** How far the axes go on past what's drawn; with numbers, far enough that the last one is clear of the arrowhead. */
  private fun beyond(penSize: Float) = if (scale) max(26f, penSize * 9f) else max(14f, penSize * 5f)

  /** The axes as lines from tail to tip, on the page. */
  private fun axes(penSize: Float): List<Pair<Pt, Pt>> {
    if (!isCustom) return emptyList()
    val w = drawn.window
    val over = beyond(penSize) / max(place.scaleFactor(), 1e-3f)
    fun at(x: Double, y: Double, dx: Float = 0f, dy: Float = 0f) = place.apply(Pt((x * kx).toFloat() + dx, -(y * ky).toFloat() + dy))
    return listOf(at(w.x0, 0.0) to at(w.x1, 0.0, dx = over), at(0.0, w.y0) to at(0.0, w.y1, dy = -over))
  }

  /** Just the axes and their heads (the typing card's preview). */
  fun axesOnly(): List<List<Pt>> = axes(1f).flatMap { (tail, tip) -> listOf(listOf(tail, tip)) + arrowHead(tail, tip, 1f) }

  /** The numbers along the axes, each with its mark across the axis; none without [scale]. */
  fun marks(penSize: Float): List<List<Pt>> {
    if (!isCustom || !scale) return emptyList()
    val w = drawn.window
    val size = max(place.scaleFactor(), 1e-3f)
    val letter = max(MARK, penSize * 5.5f) / size
    val half = max(4f, penSize * 1.6f) / size
    val out = mutableListOf<List<Pt>>()
    val flipX = if (place.mirrors) -1f else 1f

    fun write(t: MathText, left: Float, base: Float) {
      val middle = left + t.width * letter / 2f
      t.lines.forEach { l -> out += l.map { p -> place.apply(Pt(middle + (left + p.x * letter - middle) * flipX, base + p.y * letter)) } }
    }

    for (m in AxisScale.marks(w.x0, w.x1, kx.toDouble(), AxisScale.turns(text)) { it.width * letter + letter * 0.85f }) {
      val x = (m.at * kx).toFloat()
      out += listOf(place.apply(Pt(x, -half)), place.apply(Pt(x, half)))
      write(m.text, x - m.text.width * letter / 2f, half + letter * 1.35f)
    }
    for (m in AxisScale.marks(w.y0, w.y1, abs(ky).toDouble(), false) { letter * 2.1f }) {
      val y = -(m.at * ky).toFloat()
      out += listOf(place.apply(Pt(-half, y)), place.apply(Pt(half, y)))
      write(m.text, -half - letter * 0.5f - m.text.width * letter, y + letter * 0.5f)
    }
    return out
  }

  /** The axes, their numbers and the function written above them: always solid, whatever the curve's line style. */
  fun around(penSize: Float): List<List<Pt>> {
    if (!isCustom) return emptyList()
    val out = mutableListOf<List<Pt>>()
    for ((tail, tip) in axes(penSize)) {
      out += listOf(tail, tip)
      out += arrowHead(tail, tip, penSize)
    }
    out += marks(penSize)
    // Written as big as her pen needs to stay readable, turned and placed with the axes.
    val scale = max(place.scaleFactor(), 1e-3f)
    val letter = max(TITLE, penSize * 8f) / scale
    val title = MathText.of(text)
    val w = drawn.window
    val over = (beyond(penSize) + max(16f, penSize * 4f)) / scale
    val x = ((w.x0 + w.x1) / 2 * kx).toFloat() - title.width * letter / 2f
    val y = -(w.y1 * ky).toFloat() - over - title.below * letter
    // Mirrored, the writing keeps the right way round.
    val flipX = if (place.mirrors) -1f else 1f
    val middle = ((w.x0 + w.x1) / 2 * kx).toFloat()
    title.lines.forEach { l -> out += l.map { p -> place.apply(Pt(middle + (x + p.x * letter - middle) * flipX, y + p.y * letter)) } }
    return out
  }

  override fun paths(penSize: Float) = curve() + around(penSize)

  // A function this version doesn't know draws nothing, but still has a place.
  override fun bounds(penSize: Float): Rect = (Rect.around(paths(penSize).flatten()) ?: place.apply(Pt(0f, 0f)).let { Rect(it.x, it.y, it.x, it.y) }).outset(penSize)

  override fun transformed(m: Affine) = copy(place = place.then(m))

  // ---- Dots ----

  private fun dot(x: Double, y: Double) = place.apply(Pt((x * kx).toFloat(), -(y * ky).toFloat()))

  /** The stretch dot first (more of x); sin, cos and tan then have their height and their wavelength. */
  override fun handles(): List<Pt> {
    val k = kind
    if (k == null) {
      val w = drawn.window
      // On the x axis, at the end that has the curve.
      return if (isCustom) listOf(dot(if (stretchesLeft) w.x0 else w.x1, 0.0)) else emptyList()
    }
    val end = k.end(reach.toDouble())
    val stretch = dot(end, k.endHeight(end))
    val wave = k.wave ?: return listOf(stretch)
    return listOf(stretch, dot(wave.peak, wave.peakHeight), dot(wave.mark, wave.markHeight))
  }

  /** A typed function that only exists left of 0 (√−x) grows that way. */
  private val stretchesLeft: Boolean
    get() = drawn.window.let { -it.x0 > it.x1 }

  override fun withHandle(index: Int, p: Pt): ShapeGeometry {
    val local = place.inverse()?.apply(p) ?: return this
    val k = kind
    if (index == 0) {
      val along = (if (k?.growsLeft == true || (k == null && stretchesLeft)) -local.x else local.x) / kx
      return copy(v = listOf(along.coerceIn(k?.least ?: CUSTOM_LEAST, k?.most ?: CUSTOM_MOST)) + v.drop(1))
    }
    val wave = k?.wave ?: return this
    if (index == 1) {
      // Taller or flatter; pulled past the axis, it turns over.
      val tall = -local.y / wave.peakHeight.toFloat()
      return copy(ky = if (abs(tall) < LEAST_HEIGHT) (if (tall < 0f) -LEAST_HEIGHT else LEAST_HEIGHT) else tall)
    }
    // A longer or shorter wave in the same length: at least one whole drawing of it stays.
    val length = reach * kx
    val wide = (local.x / wave.mark.toFloat()).coerceIn(min(LEAST_WAVE, length / k.least), length / k.least)
    return copy(kx = wide, v = listOf(length / wide) + v.drop(1))
  }

  /** What snaps: the curve's ends, its axes and where they cross (never the writing). */
  internal fun snapParts(): List<ShapeGeometry> = curve().map { PolyShape(it, closed = false, smooth = false) } + axes(1f).map { (a, b) -> LineShape(a, b) }

  /**
   * This one with [text] (and [scale]) instead, typed again: its origin stays where it was, turned and sized as it
   * was, and it reaches as far along x as before unless the new function starts out differently.
   */
  fun retyped(text: String, scale: Boolean = this.scale): FunctionShape? {
    val made = custom(text, Pt.ZERO, 100f, scale) ?: return null
    val before = MathReader.read(this.text).function?.let { start(it) }
    val reach = if (before != null && abs(before - made.reach) < 1e-3) this.reach else made.reach
    val unit = kx * this.reach / reach
    return made.copy(place = place, kx = unit, ky = unit * made.ky / made.kx, v = listOf(reach))
  }

  companion object {
    const val CUSTOM = "custom"

    /** How tall the written function's digits are, at least. */
    private const val TITLE = 22f

    /** How tall the axes' numbers are, at least. */
    private const val MARK = 13f
    private const val LEAST_HEIGHT = 6f
    private const val LEAST_WAVE = 3f
    private const val CUSTOM_LEAST = 1f
    private const val CUSTOM_MOST = 200f

    /** What stops [text] from being drawn, or null when it can be. */
    fun problem(text: String): MathParse {
      val read = MathReader.read(text)
      val f = read.function ?: return read
      return if (start(f) == null) MathParse(null, MathProblem.NOWHERE) else read
    }

    /** How far along x a typed function starts out: −5..5 (a whole wave or so for sin and the like), further if it only starts there. */
    private fun start(f: MathFunction): Double? =
      listOf(if (f.isTrig) 2 * PI else 5.0, 20.0, 100.0).firstOrNull { x -> samples(f, -x, x).count { it.isFinite() } >= 3 }

    private fun samples(f: MathFunction, from: Double, to: Double) = DoubleArray(241) { f.at(from + (to - from) * it / 240) }

    /** [text] drawn about [width] wide with its box centred on [center]; null if it can't be drawn. */
    fun custom(text: String, center: Pt, width: Float, scale: Boolean = false): FunctionShape? {
      val f = MathReader.read(text).function ?: return null
      val x = start(f) ?: return null
      val kx = width / (2f * x.toFloat())
      val shape = FunctionShape(CUSTOM, Affine.IDENTITY, kx, kx * rise(f, x, scale).toFloat(), listOf(x.toFloat()), text, scale)
      val box = Rect.around(shape.paths(2.4f).flatten()) ?: return null
      return shape.copy(place = Affine.translate(center.x - box.center.x, center.y - box.center.y))
    }

    /**
     * How much taller a unit of y is than one of x: the same, unless the curve would then hardly rise
     * or be almost all off the top. With a [scale] to read it by, the whole curve shows however high it
     * goes (x⁵ up to 3125), as long as it doesn't run off to infinity on the way.
     */
    private fun rise(f: MathFunction, x: Double, scale: Boolean): Double {
      val v = samples(f, -x, x).filter { it.isFinite() }
      if (v.isEmpty()) return 1.0
      val span = max(v.max(), 0.0) - min(v.min(), 0.0)
      if (span <= 2 * x) return if (span > 1e-9) max(1.0, 0.8 * x / span) else 1.0
      val top = v.maxOf { abs(it) }
      if (scale && top <= HIGHEST) {
        // Looked at closer, a curve that runs off somewhere gets much higher there; one that doesn't stays.
        val closer = (0..4000).map { abs(f.at(-x + x * it / 2000)) }.filter { it.isFinite() }.max()
        if (closer < top * 1.5) return min(1.0, x / top)
      }
      if (v.count { abs(it) <= x } >= v.size * 0.15) return 1.0
      return x / v.map { abs(it) }.sorted()[(v.size * 0.9).toInt()]
    }

    /** Past this (e to a big power) the whole curve would be a flat line and a wall. */
    private const val HIGHEST = 1e9

    /** The top of [g]'s one hump between [from] and [to]. */
    private fun peak(from: Double, to: Double, g: (Double) -> Double): Double {
      var a = from
      var b = to
      repeat(30) {
        val m = a + (b - a) / 3
        val n = b - (b - a) / 3
        if (g(m) < g(n)) a = m else b = n
      }
      return g((a + b) / 2).let { if (it.isFinite()) it else g(from) }
    }

    /** What's shown of [f] drawn [reach] along x, with a unit of x [flat] times a unit of y: never taller than it's wide, and always with both axes. */
    private fun window(f: MathFunction, reach: Double, flat: Double): Window {
      val v = samples(f, -reach, reach)
      val left = (0 until 120).any { v[it].isFinite() }
      val right = (121..240).any { v[it].isFinite() }
      val x0 = if (left) -reach else -0.12 * reach
      val x1 = if (right) reach else 0.12 * reach
      val most = reach * flat
      val seen = v.filter { it.isFinite() }
      val step = 2 * reach / 240
      var lowest = min(seen.minOrNull() ?: 0.0, 0.0)
      var highest = max(seen.maxOrNull() ?: 0.0, 0.0)
      // A peak usually falls between two samples: found exactly, or its tip would be cut off.
      for (i in 1 until 240) {
        val (a, b, c) = Triple(v[i - 1], v[i], v[i + 1])
        if (!(a.isFinite() && b.isFinite() && c.isFinite())) continue
        val x = -reach + step * i
        if (b >= a && b >= c && b < most) highest = max(highest, peak(x - step, x + step) { f.at(it) })
        if (b <= a && b <= c && b > -most) lowest = min(lowest, -peak(x - step, x + step) { -f.at(it) })
      }
      var y0 = max(lowest, -most)
      var y1 = min(highest, most)
      // Enough of the y axis to see it's one.
      if (y1 - y0 < most * 0.3) y1 = y0 + most * 0.3
      if (y0 > -most * 0.1) y0 = -most * 0.1
      return Window(x0, x1, y0, y1)
    }
  }
}

/** The numbers along a function's axes: round ones (1, 2 or 5 and zeros), or parts of π for sin and the like. */
internal object AxisScale {
  class Mark(val at: Double, val text: MathText)

  /** Whether [text]'s x is best counted in parts of π: it has a sin or the like, and not of degrees. */
  fun turns(text: String): Boolean = "°" !in text && MathReader.read(text).function?.isTrig == true

  /**
   * The marks between [from] and [to] (never at 0, where the axes cross), with a unit [unit] long on
   * the page: the closest round step at which each has the [room] its number needs.
   */
  fun marks(from: Double, to: Double, unit: Double, turns: Boolean, room: (MathText) -> Float): List<Mark> {
    for ((step, name) in if (turns) TURNS.asSequence() else rounds(unit)) {
      if (step * unit < LEAST_ROOM) continue
      val first = ceil(from / step - 1e-6).toLong()
      val last = floor(to / step + 1e-6).toLong()
      if (last - first > MOST) continue
      val marks = (first..last).filter { it != 0L }.map { Mark(it * step, MathText.of(name(it))) }
      if (marks.all { room(it.text) <= step * unit }) return marks
    }
    return emptyList()
  }

  private const val LEAST_ROOM = 8.0
  private const val MOST = 400

  /** 1, 2, 5, 10, 20… (and tenths and so on under them), from about where they'd fit. */
  private fun rounds(unit: Double): Sequence<Pair<Double, (Long) -> String>> {
    val start = floor(log10(LEAST_ROOM / unit)).toInt()
    return (start..start + 8).asSequence().flatMap { p -> listOf(1, 2, 5).map { m -> m * 10.0.pow(p) to { n: Long -> round(n * m, p) } }.asSequence() }
  }

  /** [n] × 10^[p], written out; a very large or small one as a power of ten. */
  internal fun round(n: Long, p: Int): String {
    val sign = if (n < 0) "−" else ""
    var digits = abs(n)
    var power = p
    while (digits != 0L && digits % 10 == 0L) {
      digits /= 10
      power++
    }
    val long = digits.toString().length + power
    if (power >= 0 && long <= 7) return sign + digits + "0".repeat(power)
    if (power < 0 && power >= -4) {
      val s = digits.toString().padStart(1 - power, '0')
      return sign + s.dropLast(-power) + "." + s.takeLast(-power)
    }
    // 1.5×10⁸: one digit before the point.
    val s = digits.toString()
    val ten = "10^{" + (if (long < 1) "−" else "") + abs(long - 1) + "}"
    return sign + if (digits == 1L) ten else s.take(1) + (if (s.length > 1) "." + s.drop(1) else "") + "×" + ten
  }

  private val TURNS: List<Pair<Double, (Long) -> String>> =
    listOf(PI / 4 to 4L, PI / 2 to 2L).map { (step, parts) -> step to { n: Long -> turn(n, parts) } } +
      listOf(1L, 2L, 5L, 10L, 20L, 50L).map { m -> m * PI to { n: Long -> turn(n * m, 1) } }

  /** [n]/[parts] of π: π/2, −3π/4, 2π. */
  internal fun turn(n: Long, parts: Long): String {
    var top = abs(n)
    var under = parts
    while (under > 1 && top % 2 == 0L) {
      top /= 2
      under /= 2
    }
    return (if (n < 0) "−" else "") + (if (top == 1L) "" else "$top") + "π" + if (under > 1) "/$under" else ""
  }
}

/** Where a wave's dots sit, in units: its height at [peak], its length at [mark]. */
class Wave(val peak: Double, val peakHeight: Double, val mark: Double, val markHeight: Double)

/**
 * The functions in the Functions subject. Each starts [start] along x and can be pulled from
 * [least] to [most]: the steep ones stop where they'd run off any page.
 */
enum class FunctionKind(
  val id: String,
  /** As it's written on its tile ([MathText]), and read out. */
  val sign: String,
  val label: String,
  val start: Float,
  val least: Float,
  val most: Float,
  val value: (Double) -> Double,
  /** Grows to the left (eˣ: its right end is the steep one). */
  val growsLeft: Boolean = false,
  val wave: Wave? = null,
) {
  SQUARE("fn-x2", "x^{2}", "x²", 2f, 0.5f, 5f, { it * it }),
  CUBE("fn-x3", "x^{3}", "x³", 1.6f, 0.5f, 3f, { it * it * it }),
  FOURTH("fn-x4", "x^{4}", "x⁴", 1.4f, 0.5f, 2.4f, { it * it * it * it }),
  ROOT("fn-sqrt", "\\r{}{x}", "√x", 4f, 0.5f, 200f, { sqrt(it) }),
  SIN("fn-sin", "sin", "sin", TURN, TURN, 60f * TURN, { kotlin.math.sin(it) }, wave = Wave(PI / 2, 1.0, 1.5 * PI, -1.0)),
  COS("fn-cos", "cos", "cos", TURN, TURN, 60f * TURN, { kotlin.math.cos(it) }, wave = Wave(0.0, 1.0, PI, -1.0)),
  TAN("fn-tan", "tan", "tan", 0.75f * TURN, 0.75f * TURN, 60f * TURN, { tan(it) }, wave = Wave(PI / 4, 1.0, PI, 0.0)),
  LOG("fn-log", "log", "log", 10f, 1.5f, 1000f, { if (it > 0) log10(it) else Double.NaN }),
  LN("fn-ln", "ln", "ln", 6f, 1.5f, 400f, { if (it > 0) ln(it) else Double.NaN }),
  EXP("fn-exp", "e^{x}", "eˣ", 2f, 0.5f, 20f, { exp(it) }, growsLeft = true),
  EXP_DOWN("fn-exp-down", "e^{−x}", "e⁻ˣ", 2f, 0.5f, 20f, { exp(-it) }),
  INVERSE("fn-inverse", "\\f{1}{x}", "1/x", 4f, 1f, 60f, { if (it == 0.0) Double.NaN else 1 / it });

  /** What's drawn when it reaches [reach] along x: x from, x to, y from, y to. [unit] is how tall a unit of y is and [tall] how tall tan is drawn. */
  internal fun window(reach: Double, unit: Float, tall: Float): DoubleArray =
    when (this) {
      SQUARE, FOURTH -> doubleArrayOf(-reach, reach, 0.0, value(reach))
      CUBE -> doubleArrayOf(-reach, reach, value(-reach), value(reach))
      ROOT -> doubleArrayOf(0.0, reach, 0.0, value(reach))
      SIN, COS -> doubleArrayOf(-reach, reach, -1.0, 1.0)
      TAN -> (max(tall, unit * 1.2f) / unit).toDouble().let { doubleArrayOf(-reach, reach, -it, it) }
      LOG -> doubleArrayOf(0.0, reach, -1.2, value(reach))
      LN -> doubleArrayOf(0.0, reach, -2.5, value(reach))
      EXP -> min(reach, STEEPEST).let { doubleArrayOf(-reach, it, 0.0, value(it)) }
      EXP_DOWN -> min(reach, STEEPEST).let { doubleArrayOf(-it, reach, 0.0, value(-it)) }
      INVERSE -> doubleArrayOf(-reach, reach, -4.0, 4.0)
    }

  /** Where its stretch dot is along x: the curve's end. */
  internal fun end(reach: Double) = if (growsLeft) -reach else reach

  /** How high its stretch dot sits: on the curve's end (tan runs off there: on the axis). */
  internal fun endHeight(x: Double) = if (this == TAN) 0.0 else value(x)

  /** Drawn in the box dragged from [p0] to [p1]. */
  fun create(p0: Pt, p1: Pt): FunctionShape {
    val l = min(p0.x, p1.x)
    val t = min(p0.y, p1.y)
    val w = max(abs(p1.x - p0.x), LEAST_SIZE)
    val h = max(abs(p1.y - p0.y), LEAST_SIZE)
    val box = window(start.toDouble(), 1f, TAN_TALL)
    val kx = w / (box[1] - box[0]).toFloat()
    val ky = h / (box[3] - box[2]).toFloat()
    val place = Affine.translate(l - (box[0] * kx).toFloat(), t + (box[3] * ky).toFloat())
    return FunctionShape(id, place, kx, ky, if (this == TAN) listOf(start, h / 2f) else listOf(start))
  }

  /** Its tile: the function's name, written out. */
  val icon: ShapeGeometry by lazy { written(sign) }

  companion object {
    private const val LEAST_SIZE = 24f

    /** tan starts out four times as tall as it is an eighth of a turn along. */
    private const val TAN_TALL = 4f

    /** eˣ is drawn up to x = 3 (about 20) on its steep side. */
    private const val STEEPEST = 3.0

    fun of(id: String): FunctionKind? = entries.firstOrNull { it.id == id }

    /** [text] as a drawing, for a tile. */
    fun written(text: String): ShapeGeometry = GroupShape(MathText.of(text).lines.map { l -> PolyShape(l.map { it * 40f }, closed = false) })
  }
}

private const val TURN = (2 * PI).toFloat()

/** Draws a function as lines: smooth where it bends, stopped where it leaves the window, broken where it jumps. */
object FunctionCurve {
  /**
   * [f] from [x0] to [x1], kept between [y0] and [y1], as runs of points (y down) with a unit of x
   * [kx] wide and one of y [ky] tall. No point of the curve is further than [fine] from the lines.
   */
  fun trace(f: (Double) -> Double, x0: Double, x1: Double, y0: Double, y1: Double, kx: Double, ky: Double, fine: Double): List<List<Pt>> {
    val runs = mutableListOf<List<Pt>>()
    var run = mutableListOf<Pt>()
    val tall = abs(y1 - y0)
    // A hair of room, so a curve that just touches the edge isn't cut by rounding.
    val low = y0 - tall * 1e-6
    val high = y1 + tall * 1e-6

    fun shown(y: Double) = y >= low && y <= high
    fun end() {
      if (run.size > 1) runs += run
      run = mutableListOf()
    }
    fun add(x: Double, y: Double) {
      val p = Pt((x * kx).toFloat(), -(y * ky).toFloat())
      if (run.isEmpty() || run.last().dist(p) > 1e-4f) run.add(p)
    }

    /** Between a shown place [a] and one that isn't, where the curve leaves: on the window's edge, or at its last value. */
    fun leaving(a: Double, b: Double): Pair<Double, Double> {
      var inside = a
      var outside = b
      repeat(44) {
        val m = (inside + outside) / 2
        if (shown(f(m))) inside = m else outside = m
      }
      val out = f(outside)
      val y = f(inside)
      return inside to if (out > high && high - y < tall * 0.05) y1 else if (out < low && y - low < tall * 0.05) y0 else y
    }

    fun between(a: Double, ya: Double, b: Double, yb: Double, depth: Int) {
      val m = (a + b) / 2
      val ym = f(m)
      if (shown(ya) && shown(yb)) {
        if (shown(ym)) {
          // How far the middle is from the straight line between the two.
          val dx = (b - a) * kx
          val dy = (yb - ya) * ky
          val off = abs((ym - ya) * ky * dx - (m - a) * kx * dy) / max(hypot(dx, dy), 1e-9)
          if (off <= fine) {
            add(b, yb)
            return
          }
        }
        if (depth == 0) {
          // Still apart this close together: it jumps there.
          if (abs(yb - ya) > tall * 0.02 || !shown(ym)) end()
          add(b, yb)
          return
        }
        between(a, ya, m, ym, depth - 1)
        between(m, ym, b, yb, depth - 1)
        return
      }
      if (shown(ya) || shown(yb)) {
        if (depth > 4) {
          between(a, ya, m, ym, depth - 1)
          between(m, ym, b, yb, depth - 1)
          return
        }
        if (shown(ya)) {
          val (x, y) = leaving(a, b)
          add(x, y)
          end()
        } else {
          end()
          val (x, y) = leaving(b, a)
          add(x, y)
          add(b, yb)
        }
        return
      }
      // Neither end shows: it may still cross the window in between.
      if (depth > 0 && (shown(ym) || (ya > high) != (yb > high) && ya.isFinite() && yb.isFinite())) {
        between(a, ya, m, ym, depth - 1)
        between(m, ym, b, yb, depth - 1)
      }
    }

    val steps = ((x1 - x0) * kx / 4).toInt().coerceIn(96, 900)
    var x = x0
    var y = f(x)
    if (shown(y)) add(x, y)
    for (i in 1..steps) {
      val nx = x0 + (x1 - x0) * i / steps
      val ny = f(nx)
      between(x, y, nx, ny, 12)
      x = nx
      y = ny
    }
    end()
    return runs
  }
}
