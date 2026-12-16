package com.tali.notes.model

import com.tali.notes.geometry.Affine
import com.tali.notes.geometry.Geo
import com.tali.notes.geometry.Pt
import com.tali.notes.geometry.Rect
import com.tali.notes.geometry.Snap
import com.tali.notes.geometry.SnapFeatures
import com.tali.notes.geometry.SnapGuide
import com.tali.notes.geometry.SnapSession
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
 * it's drawn (and, for tan and 1/x, how tall). Pulling its stretch dot shows more of x and whatever y that
 * needs, at the same scale; the curve is worked out again, never stretched as a picture.
 *
 * Most reach as far left as right. A wave (sin, or a typed one with it) is drawn from [from] on and
 * only gets longer at its right end; an exponential has a dot at each end, for that end alone. Ones
 * drawn before that have no [from]: they look as they did until a dot is pulled.
 *
 * With [scale], the axes carry numbers ([AxisScale]) as far apart as they need to be readable: pulled
 * longer or made bigger, more of them come in.
 *
 * The iPad app has the same in `FunctionShape.swift`: keep the two in step.
 */
@Serializable
@SerialName("function")
data class FunctionShape(val fn: String, val place: Affine, val kx: Float, val ky: Float, val v: List<Float>, val text: String = "", val scale: Boolean = false, val from: Float? = null) : ShapeGeometry {
  val isCustom: Boolean
    get() = fn == CUSTOM

  private val kind: FunctionKind?
    get() = FunctionKind.of(fn)

  /** How far it's drawn along x, in its own units: its right end (as far left too, unless [from] says otherwise). */
  private val reach: Float
    get() = v.getOrElse(0) { 1f }

  /** How a typed function is drawn; null for one of the subject's own. */
  private val plan: Plan? by lazy { if (isCustom) MathReader.read(text).function?.let(::plan) else null }

  private val grows: Grows
    get() = kind?.grows ?: plan?.grows ?: Grows.ALIKE

  /** Where the curve starts and ends along x. */
  private val left: Double
    get() = from?.toDouble() ?: kind?.oldSpan(reach.toDouble())?.first ?: -reach.toDouble()

  private val right: Double
    get() = if (from != null) reach.toDouble() else kind?.oldSpan(reach.toDouble())?.second ?: reach.toDouble()

  /** What's drawn, in units: along x and along y. */
  private class Window(val x0: Double, val x1: Double, val y0: Double, val y1: Double)

  private class Drawn(val window: Window, val curve: List<List<Pt>>)

  private val drawn: Drawn by lazy {
    val fit = kind?.window(left, right, abs(ky), v.getOrElse(1) { 0f })
    if (fit != null) {
      val w = Window(fit[0], fit[1], fit[2], fit[3])
      Drawn(w, traced(kind!!.value, w))
    } else customDrawn()
  }

  private fun customDrawn(): Drawn {
    val f = MathReader.read(text).function ?: return Drawn(Window(-1.0, 1.0, -1.0, 1.0), emptyList())
    val w = window(f, plan, left, right, from == null, kx / abs(ky).toDouble())
    // (A wave's x axis starts a little before the wave does.)
    return Drawn(w, traced(f::at, Window(max(w.x0, left), w.x1, w.y0, w.y1)))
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

  /** What a dot does: the right end, the left end, how far 1/x runs up (and down) beside the axis, a wave's height and its wavelength. */
  private enum class Role { END, START, RISE, HEIGHT, LENGTH }

  /** The stretch dot first (more of x). An exponential has one at its other end too, 1/x one at the top of its steep side; sin, cos and tan have their height, and their wavelength where there's room. */
  private val roles: List<Role>
    get() {
      val k = kind
      val wave = k?.wave
      return when {
        k == null && !isCustom -> emptyList()
        grows == Grows.EACH -> listOf(Role.END, Role.START)
        k == FunctionKind.INVERSE -> listOf(Role.END, Role.RISE)
        wave == null -> listOf(Role.END)
        right >= wave.mark + WAVE_ROOM -> listOf(Role.END, Role.HEIGHT, Role.LENGTH)
        else -> listOf(Role.END, Role.HEIGHT)
      }
    }

  override fun handles(): List<Pt> = roles.map(::spot)

  private fun spot(role: Role): Pt {
    val k = kind
    // A typed one's are on the x axis; one that only exists left of 0 has it there.
    if (k == null) return dot(if (role == Role.START) left else if (stretchesLeft) left else right, 0.0)
    val wave = k.wave
    return when (role) {
      Role.END -> dot(right, k.endHeight(right))
      Role.START -> dot(left, k.endHeight(left))
      Role.RISE -> drawn.window.y1.let { dot(1 / it, it) }
      Role.HEIGHT -> heightAt(wave!!).let { dot(it, k.value(it)) }
      Role.LENGTH -> dot(wave!!.mark, wave.markHeight)
    }
  }

  /** Where a wave's height dot is along x: on its top, or halfway up when the curve ends there (a quarter of sin). */
  private fun heightAt(wave: Wave) = if (right - wave.peak < 0.6) wave.peak / 2 else wave.peak

  /** A typed function that only exists left of 0 (√−x) grows that way. */
  private val stretchesLeft: Boolean
    get() = grows == Grows.ALIKE && drawn.window.let { -it.x0 > it.x1 }

  override fun withHandle(index: Int, p: Pt): ShapeGeometry {
    val local = place.inverse()?.apply(p) ?: return this
    val role = roles.getOrNull(index) ?: return this
    val k = kind
    val wave = k?.wave
    val along = local.x / kx
    val rest = v.drop(1)
    return when (role) {
      Role.END ->
        when (grows) {
          Grows.ALIKE -> copy(v = listOf((if (stretchesLeft) -along else along).coerceIn(k?.least ?: CUSTOM_LEAST, k?.most ?: CUSTOM_MOST)) + rest)
          Grows.RIGHT -> {
            val least = k?.least ?: (plan!!.cycle / if (plan!!.from < 0) 2 else 4).toFloat()
            val most = k?.most ?: max(CUSTOM_MOST, (60 * plan!!.cycle).toFloat())
            copy(v = listOf(along.coerceIn(least, most)) + rest, from = left.toFloat())
          }
          Grows.EACH -> copy(v = listOf(along.coerceIn(k?.least ?: CUSTOM_LEAST, k?.let { if (it.risesRight) STEEPEST else it.most } ?: CUSTOM_MOST)) + rest, from = left.toFloat())
        }
      Role.START -> copy(v = listOf(right.toFloat()) + rest, from = -(-along).coerceIn(k?.least ?: CUSTOM_LEAST, k?.let { if (it.risesRight) it.most else STEEPEST } ?: CUSTOM_MOST))
      Role.RISE -> copy(v = listOf(reach, (-local.y / ky).coerceIn(LEAST_RISE, MOST_RISE)))
      Role.HEIGHT -> {
        // Taller or flatter; pulled past the axis, it turns over.
        val tall = -local.y / k!!.value(heightAt(wave!!)).toFloat()
        copy(ky = if (abs(tall) < LEAST_HEIGHT) (if (tall < 0f) -LEAST_HEIGHT else LEAST_HEIGHT) else tall)
      }
      Role.LENGTH -> {
        // A longer or shorter wave in the same length, as long as the dot itself stays on it.
        val length = right.toFloat() * kx
        val widest = length / (wave!!.mark + WAVE_ROOM).toFloat()
        val wide = (local.x / wave.mark.toFloat()).coerceIn(min(LEAST_WAVE, widest), widest)
        copy(kx = wide, v = listOf(length / wide) + rest)
      }
    }
  }

  // ---- Snapping ----

  /**
   * What snaps: the curve itself, its ends and its highest and lowest places, the origin, and the
   * axes (never the writing).
   */
  internal fun snaps(): SnapFeatures = features

  private val features: SnapFeatures by lazy {
    val back = place.inverse()
    val ends = mutableListOf<Pt>()
    val turns = mutableListOf<Pt>()
    for (run in curve()) {
      if (run.isEmpty()) continue
      ends += run.first()
      ends += run.last()
      if (back == null) continue
      var rising = 0
      for (i in 1 until run.size) {
        val d = back.apply(run[i]).y - back.apply(run[i - 1]).y
        val way = if (abs(d) < 1e-4f) 0 else if (d > 0f) 1 else -1
        if (way == 0) continue
        if (rising != 0 && way != rising) turns += run[i - 1]
        rising = way
      }
    }
    // As few straight pieces as still lie on the curve: a long wave would otherwise be thousands.
    var rough = 0.15f
    var runs = curve().map { Geo.simplify(it, rough) }
    while (runs.sumOf { it.size } > MOST_PIECES && rough < 3f) {
      rough *= 2
      runs = curve().map { Geo.simplify(it, rough) }
    }
    val axes = axes(1f)
    // So many pieces (a long tan): only where the whole of it begins and ends.
    val tips = if (ends.size <= MOST_TURNS) ends else listOf(ends.first(), ends.last())
    val points = tips + (if (turns.size <= MOST_TURNS) turns else emptyList()) + place.apply(Pt(0f, 0f)) + axes.flatMap { (a, b) -> listOf(a, b) }
    val segments = runs.flatMap { r -> r.zipWithNext() } + axes
    SnapFeatures(points, segments, Rect.around(curve().flatten() + axes.flatMap { (a, b) -> listOf(a, b) }))
  }

  /** Where dot [index], a [role], ends up when it's dragged to [p]. */
  private fun dotAt(index: Int, role: Role, p: Pt): Pt {
    val moved = withHandle(index, p) as FunctionShape
    // A typed one's dot is on the x axis: no need to work the whole curve out again.
    return if (kind == null) moved.dot(if (role == Role.START || stretchesLeft) moved.left else moved.right, 0.0) else moved.spot(role)
  }

  /**
   * Dot [index] dragged to [raw]. The dot only follows the pen along the curve (or one way), so it's
   * where the dot itself gets to that locks on: the curve's end onto a line it reaches, or lined up
   * with other shapes.
   */
  fun dragging(index: Int, raw: Pt, targets: List<SnapFeatures>, s: SnapSession): Pair<ShapeGeometry, List<SnapGuide>> {
    val free = withHandle(index, raw)
    val role = roles.getOrNull(index)
    if (targets.isEmpty() || role == null) return free to emptyList()
    val way = (place.apply(if (role == Role.HEIGHT || role == Role.RISE) Pt(0f, 1f) else Pt(1f, 0f)) - place.apply(Pt(0f, 0f))).normalized()
    fun pen(i: Float) = raw + way * ((i / PATH - 0.5f) * 2f * s.reach)
    val path = (0..PATH).map { dotAt(index, role, pen(it.toFloat())) }
    val (i, guides) = Snap.alongPath(path, path[PATH / 2], 2f * s.reach / PATH, targets, s) ?: return free to emptyList()
    return withHandle(index, pen(i)) to guides
  }

  /**
   * This one with [text] (and [scale]) instead, typed again: its origin stays where it was, turned and sized as it
   * was, and it reaches as far along x as before unless the new function starts out differently.
   */
  fun retyped(text: String, scale: Boolean = this.scale): FunctionShape? {
    val made = custom(text, Pt.ZERO, 100f, scale) ?: return null
    val now = made.plan
    val before = plan
    val same = before != null && now != null && before.grows == now.grows && abs(before.from - now.from) < 1e-3 && abs(before.to - now.to) < 1e-3
    if (same) return made.copy(place = place, kx = kx, ky = kx * made.ky / made.kx, v = listOf(reach), from = from)
    val unit = (kx * (right - left) / (made.right - made.left)).toFloat()
    return made.copy(place = place, kx = unit, ky = unit * made.ky / made.kx)
  }

  companion object {
    const val CUSTOM = "custom"

    /** How tall the written function's digits are, at least. */
    private const val TITLE = 22f

    /** How tall the axes' numbers are, at least. */
    private const val MARK = 13f
    private const val LEAST_HEIGHT = 6f

    /** How finely a dragged dot's way is looked at, either side of the pen (an even number). */
    private const val PATH = 64

    /** A curve is at most about this many pieces for snapping, and more bends than this aren't places to meet. */
    private const val MOST_PIECES = 300
    private const val MOST_TURNS = 40
    private const val LEAST_WAVE = 3f
    /** A wave's wavelength dot needs the curve to go on this far past it (an eighth of a turn). */
    private const val WAVE_ROOM = PI / 4

    /** eˣ stops here (about 55) on its steep side, however far it's pulled. */
    private const val STEEPEST = 4f
    /** How far up 1/x can be pulled, in units. */
    private const val LEAST_RISE = 2f
    private const val MOST_RISE = 60f
    private const val CUSTOM_LEAST = 1f
    private const val CUSTOM_MOST = 200f

    /** What stops [text] from being drawn, or null when it can be. */
    fun problem(text: String): MathParse {
      val read = MathReader.read(text)
      val f = read.function ?: return read
      return if (plan(f) == null) MathParse(null, MathProblem.NOWHERE) else read
    }

    /** How a typed function starts out, from [from] to [to], and which ends then grow. [cycle] is one turn of a wave, the whole of it when it [repeats]. */
    private class Plan(val grows: Grows, val from: Double, val to: Double, val cycle: Double = 0.0, val repeats: Boolean = false)

    /** One cycle for sin and the like; −5..5 for the rest, further if it only starts there. Null: it has no value anywhere near. */
    private fun plan(f: MathFunction): Plan? {
      if (f.isTrig) {
        val found = cycle(f)
        val cycle = found ?: (2 * PI)
        fun steep(x: Double) = f.at(x).let { !it.isFinite() || abs(it) > 1e6 }
        // tan runs off in the middle of 0..π: its one whole piece is around 0.
        val from = if (steep(cycle / 2) && !steep(0.0)) -cycle / 2 else 0.0
        if (samples(f, from, from + cycle).count { it.isFinite() } >= 3) return Plan(Grows.RIGHT, from, from + cycle, cycle, found != null)
      }
      val x = listOf(if (f.isTrig) 2 * PI else 5.0, 20.0, 100.0).firstOrNull { x -> samples(f, -x, x).count { it.isFinite() } >= 3 } ?: return null
      val each = f.isExponential && samples(f, -x, x).let { v -> v.take(120).any { it.isFinite() } && v.drop(121).any { it.isFinite() } }
      return Plan(if (each) Grows.EACH else Grows.ALIKE, -x, x)
    }

    /** How long [f] takes to repeat: a share or a few times of 2π, 2 (sin πx) or 360 (degrees). Null when it doesn't. */
    private fun cycle(f: MathFunction): Double? {
      val at = List(40) { 0.137 + it * 0.7731 }
      val v = at.map(f::at)
      val seen = v.filter { it.isFinite() }
      if (seen.size < 3 || seen.max() - seen.min() < 1e-9) return null
      val lengths = listOf(2 * PI, 2.0, 360.0).flatMap { b -> (2..40).map { b / it } + (1..4).map { b * it } }.sorted()
      return lengths.firstOrNull { c ->
        at.indices.all { i ->
          val y = f.at(at[i] + c)
          if (v[i].isFinite() && y.isFinite()) abs(y - v[i]) <= 1e-6 * (1 + abs(y)) else v[i].isFinite() == y.isFinite()
        }
      }
    }

    private fun samples(f: MathFunction, from: Double, to: Double) = DoubleArray(241) { f.at(from + (to - from) * it / 240) }

    /** [text] drawn about [width] wide with its box centred on [center]; null if it can't be drawn. */
    fun custom(text: String, center: Pt, width: Float, scale: Boolean = false): FunctionShape? {
      val f = MathReader.read(text).function ?: return null
      val p = plan(f) ?: return null
      val kx = width / (p.to - p.from).toFloat()
      val shape = FunctionShape(CUSTOM, Affine.IDENTITY, kx, kx * rise(f, p, scale).toFloat(), listOf(p.to.toFloat()), text, scale, if (p.grows == Grows.ALIKE) null else p.from.toFloat())
      val box = Rect.around(shape.paths(2.4f).flatten()) ?: return null
      return shape.copy(place = Affine.translate(center.x - box.center.x, center.y - box.center.y))
    }

    /**
     * How much taller a unit of y is than one of x: the same, unless the curve would then hardly rise
     * or be almost all off the top. With a [scale] to read it by, the whole curve shows however high it
     * goes (x⁵ up to 3125), as long as it doesn't run off to infinity on the way; a wave always does.
     */
    private fun rise(f: MathFunction, p: Plan, scale: Boolean): Double {
      val x = (p.to - p.from) / 2
      val v = samples(f, p.from, p.to).filter { it.isFinite() }
      if (v.isEmpty()) return 1.0
      val span = max(v.max(), 0.0) - min(v.min(), 0.0)
      if (span <= 2 * x) return if (span > 1e-9) max(1.0, 0.8 * x / span) else 1.0
      val top = v.maxOf { abs(it) }
      if ((scale || p.grows == Grows.RIGHT) && top <= HIGHEST) {
        // Looked at closer, a curve that runs off somewhere gets much higher there; one that doesn't stays.
        val closer = (0..4000).map { abs(f.at(p.from + x * it / 2000)) }.filter { it.isFinite() }.max()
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

    /**
     * What's shown of [f] drawn from [from] to [to], with a unit of x [flat] times a unit of y: never much
     * taller than it's wide, and always with both axes. [alike]: as far left as right. Lengthening one end
     * never changes how the other one looks.
     */
    private fun window(f: MathFunction, plan: Plan?, from: Double, to: Double, alike: Boolean, flat: Double): Window {
      val far = max(-from, to)
      val wave = plan?.grows == Grows.RIGHT && !alike
      // A wave that repeats is as tall however many cycles of it there are.
      val until = if (wave && plan.repeats) min(to, from + plan.cycle) else to
      val v = samples(f, from, until)
      val step = (until - from) / 240
      fun x(i: Int) = from + step * i
      val x0 = if (wave) min(from, -0.12 * plan.cycle) else if (v.indices.any { x(it) < -step / 2 && v[it].isFinite() }) from else -0.12 * far
      val x1 = if (wave || v.indices.any { x(it) > step / 2 && v[it].isFinite() }) to else 0.12 * far
      val tall =
        when {
          // (tan never stops rising: a little less of it.)
          wave -> if (!plan.repeats) max(far, plan.cycle) else if (plan.from < 0) 0.75 * plan.cycle else plan.cycle
          alike || plan?.grows != Grows.EACH -> far
          else -> {
            // The steep end says how high it goes.
            fun high(x: Double) = f.at(x).let { if (it.isFinite()) abs(it) else Double.MAX_VALUE }
            if (high(to) > 1.5 * high(from)) to else if (high(from) > 1.5 * high(to)) -from else far
          }
        }
      val most = tall * flat
      val seen = v.filter { it.isFinite() }
      var lowest = min(seen.minOrNull() ?: 0.0, 0.0)
      var highest = max(seen.maxOrNull() ?: 0.0, 0.0)
      // A peak usually falls between two samples: found exactly, or its tip would be cut off.
      for (i in 1 until 240) {
        val (a, b, c) = Triple(v[i - 1], v[i], v[i + 1])
        if (!(a.isFinite() && b.isFinite() && c.isFinite())) continue
        val x = x(i)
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

/** Which way a function gets longer: both ways alike, only at its right end (a wave), or each end by its own dot (an exponential). */
enum class Grows { ALIKE, RIGHT, EACH }

/** Where a wave's dots sit, in units: its height at [peak], its length at [mark]. */
class Wave(val peak: Double, val mark: Double, val markHeight: Double)

/**
 * The functions in the Functions subject. Each starts out to [start] along x (from [from], or as far
 * left) and can be pulled from [least] to [most]: the steep ones stop where they'd run off any page.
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
  val wave: Wave? = null,
  val grows: Grows = Grows.ALIKE,
  val from: Float? = null,
) {
  SQUARE("fn-x2", "x^{2}", "x²", 2f, 0.5f, 5f, { it * it }),
  CUBE("fn-x3", "x^{3}", "x³", 1.6f, 0.5f, 3f, { it * it * it }),
  FOURTH("fn-x4", "x^{4}", "x⁴", 1.4f, 0.5f, 2.4f, { it * it * it * it }),
  ROOT("fn-sqrt", "\\r{}{x}", "√x", 4f, 0.5f, 200f, { sqrt(it) }),
  SIN("fn-sin", "sin", "sin", TURN, TURN / 4, 60f * TURN, { kotlin.math.sin(it) }, Wave(PI / 2, 1.5 * PI, -1.0), Grows.RIGHT, 0f),
  COS("fn-cos", "cos", "cos", TURN, TURN / 4, 60f * TURN, { kotlin.math.cos(it) }, Wave(0.0, PI, -1.0), Grows.RIGHT, 0f),
  TAN("fn-tan", "tan", "tan", TURN / 4, TURN / 4, 60f * TURN, { tan(it) }, Wave(PI / 4, PI, 0.0), Grows.RIGHT, -TURN / 4),
  LOG("fn-log", "log", "log", 10f, 1.5f, 1000f, { if (it > 0) log10(it) else Double.NaN }),
  LN("fn-ln", "ln", "ln", 6f, 1.5f, 400f, { if (it > 0) ln(it) else Double.NaN }),
  EXP("fn-exp", "e^{x}", "eˣ", 2f, 0.5f, 20f, { exp(it) }, grows = Grows.EACH, from = -2f),
  EXP_DOWN("fn-exp-down", "e^{−x}", "e⁻ˣ", 2f, 0.5f, 20f, { exp(-it) }, grows = Grows.EACH, from = -2f),
  INVERSE("fn-inverse", "\\f{1}{x}", "1/x", 4f, 1f, 60f, { if (it == 0.0) Double.NaN else 1 / it });

  /** eˣ (its right end is the steep one), not e⁻ˣ. */
  internal val risesRight: Boolean
    get() = this == EXP

  /** From where to where one drawn before it had a [from] goes, reaching [reach]. */
  internal fun oldSpan(reach: Double): Pair<Double, Double> =
    when (this) {
      EXP -> -reach to min(reach, OLD_STEEPEST)
      EXP_DOWN -> -min(reach, OLD_STEEPEST) to reach
      else -> -reach to reach
    }

  /** What's drawn from [from] to [reach] along x: x from, x to, y from, y to. [unit] is how tall a unit of y is and [tall] how tall tan is drawn (for 1/x in units; 0 until its dot is pulled). */
  internal fun window(from: Double, reach: Double, unit: Float, tall: Float): DoubleArray =
    when (this) {
      SQUARE, FOURTH -> doubleArrayOf(-reach, reach, 0.0, value(reach))
      CUBE -> doubleArrayOf(-reach, reach, value(-reach), value(reach))
      ROOT -> doubleArrayOf(0.0, reach, 0.0, value(reach))
      SIN, COS -> doubleArrayOf(from, reach, -1.0, 1.0)
      TAN -> (max(tall, unit * 1.2f) / unit).toDouble().let { doubleArrayOf(from, reach, -it, it) }
      LOG -> doubleArrayOf(0.0, reach, -1.2, value(reach))
      LN -> doubleArrayOf(0.0, reach, -2.5, value(reach))
      EXP -> doubleArrayOf(from, reach, 0.0, value(reach))
      EXP_DOWN -> doubleArrayOf(from, reach, 0.0, value(from))
      INVERSE -> (if (tall > 0f) tall.toDouble() else 4.0).let { doubleArrayOf(-reach, reach, -it, it) }
    }

  /** How high its stretch dot sits: on the curve's end (tan runs off there: on the axis). */
  internal fun endHeight(x: Double) = if (this == TAN) 0.0 else value(x)

  /** Drawn in the box dragged from [p0] to [p1]. */
  fun create(p0: Pt, p1: Pt): FunctionShape {
    val l = min(p0.x, p1.x)
    val t = min(p0.y, p1.y)
    val w = max(abs(p1.x - p0.x), LEAST_SIZE)
    val h = max(abs(p1.y - p0.y), LEAST_SIZE)
    val box = window((from ?: -start).toDouble(), start.toDouble(), 1f, TAN_TALL)
    val kx = w / (box[1] - box[0]).toFloat()
    val ky = h / (box[3] - box[2]).toFloat()
    val place = Affine.translate(l - (box[0] * kx).toFloat(), t + (box[3] * ky).toFloat())
    return FunctionShape(id, place, kx, ky, if (this == TAN) listOf(start, h / 2f) else listOf(start), from = from)
  }

  /** Its tile: the function's name, written out. */
  val icon: ShapeGeometry by lazy { written(sign) }

  companion object {
    private const val LEAST_SIZE = 24f

    /** tan starts out four times as tall as it is an eighth of a turn along. */
    private const val TAN_TALL = 4f

    /** eˣ used to be drawn up to x = 3 at most on its steep side. */
    private const val OLD_STEEPEST = 3.0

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
