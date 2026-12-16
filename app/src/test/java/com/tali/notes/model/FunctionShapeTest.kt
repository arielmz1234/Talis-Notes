package com.tali.notes.model

import com.tali.notes.data.ItemCodec
import com.tali.notes.geometry.Affine
import com.tali.notes.geometry.Pt
import com.tali.notes.geometry.Rect
import java.awt.BasicStroke
import java.awt.Color
import java.awt.RenderingHints
import java.awt.image.BufferedImage
import java.io.File
import javax.imageio.ImageIO
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.ln
import kotlin.math.sin
import kotlin.math.sqrt
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Reading a typed function, editing it, and the curves drawn from it. */
class FunctionShapeTest {
  private fun at(text: String, x: Double): Double = MathReader.read(text).let { r -> r.function?.at(x) ?: error("$text: ${r.problem} ${r.detail}") }

  private fun same(want: Double, text: String, x: Double) = assertEquals("$text at $x", want, at(text, x), 1e-9)

  @Test
  fun readsWhatSheTypes() {
    same(9.0, "x^{2}", 3.0)
    same(-9.0, "−x^{2}", 3.0)
    same(2 * 3 + 1.0, "2x+1", 3.0)
    same(3 * sin(3.0), "xsinx", 3.0)
    same(sin(6.0), "sin(2x)", 3.0)
    same(0.5, "\\f{1}{x}", 2.0)
    same(sqrt(5.0), "\\r{}{x+2}", 3.0)
    same(2.0, "\\r{3}{x}", 8.0)
    same(-2.0, "\\r{3}{x}", -8.0)
    same(exp(-2.0), "e^{−x}", 2.0)
    same(ln(4.0), "ln(x)", 4.0)
    same(3.0, "\\l{2}(x)", 8.0)
    same(2.0, "log(x)", 100.0)
    same(4.0, "\\a{x}", -4.0)
    same(PI * 2, "2π", 1.0)
    same(4.0, "y=x+1", 3.0)
    same(4.0, "f(x)=x+1", 3.0)
    assertTrue(at("\\r{}{x}", -1.0).isNaN())
  }

  @Test
  fun saysWhatsWrong() {
    fun problem(t: String) = FunctionShape.problem(t).problem
    assertEquals(MathProblem.EMPTY, problem(""))
    assertEquals(MathProblem.UNFINISHED, problem("x+"))
    assertEquals(MathProblem.UNFINISHED, problem("x^{}"))
    assertEquals(MathProblem.BRACKET, problem("(x+1"))
    assertEquals(MathProblem.EQUATION, problem("x^{2}+y^{2}=1"))
    assertEquals(MathProblem.UNKNOWN, problem("a+x"))
    assertEquals(MathProblem.NOWHERE, problem("\\r{}{−1−x^{2}}"))
    assertNull(problem("sin(x)"))
  }

  @Test
  fun keysWriteRealMath() {
    val e = MathEditor()
    e.type("x")
    e.power("2")
    e.type("+")
    e.piece(MathNode.fraction())
    e.type("1")
    e.right()
    e.type("x")
    assertEquals("x^{2}+\\f{1}{x}", e.text)
    // It reads back as it was written, and backspace takes it apart again.
    assertEquals(e.text, MathEditor(e.text).text)
    repeat(20) { e.backspace() }
    assertEquals("", e.text)
  }

  @Test
  fun pullingTheStretchDotShowsMoreOfTheAxisAtTheSameScale() {
    for (k in FunctionKind.entries) {
      val s = k.create(Pt(0f, 0f), Pt(120f, 100f))
      val dot = s.handles()[0]
      val more = s.withHandle(0, Pt(dot.x + 12f, dot.y)) as FunctionShape
      assertTrue("${k.id} reaches further", more.v[0] > s.v[0] || s.v[0] == k.most)
      assertEquals(s.kx, more.kx, 1e-4f)
      assertEquals(s.ky, more.ky, 1e-4f)
      assertEquals("the origin stays", s.place, more.place)
      // Dropped where it is, nothing creeps.
      val still = s.withHandle(0, dot) as FunctionShape
      assertEquals(k.id, s.v[0], still.v[0], s.v[0] * 1e-3f)
    }
  }

  @Test
  fun wavesHaveAHeightAndAWavelength() {
    for (k in listOf(FunctionKind.SIN, FunctionKind.COS, FunctionKind.TAN)) {
      val s = k.create(Pt(0f, 0f), Pt(200f, 60f))
      // (One cycle of tan is too short for its wavelength dot: it comes with the second.)
      assertEquals(if (k == FunctionKind.TAN) 2 else 3, s.handles().size)
      val wide = s.bounds(0f).width
      val height = s.handles()[1]
      val tall = s.withHandle(1, Pt(height.x, height.y - 20f)) as FunctionShape
      assertTrue(abs(tall.ky) > abs(s.ky))
      // (tan's outer pieces lean in a little when they are steeper.)
      if (k != FunctionKind.TAN) assertEquals("as long as before", wide, tall.bounds(0f).width, 1.5f)
      val long = (if (k == FunctionKind.TAN) s.withHandle(0, s.handles()[0] + Pt(200f, 0f)) else s) as FunctionShape
      val length = long.handles()[2]
      val shorter = long.withHandle(2, Pt(s.place.tx + (length.x - s.place.tx) * 0.6f, length.y)) as FunctionShape
      assertTrue("more waves in the same length", shorter.v[0] > long.v[0])
      assertEquals("its right end stays", long.handles()[0].x, shorter.handles()[0].x, 0.01f)
    }
  }

  /** sin, cos and tan start at one cycle and only get longer at their right end; sin and cos go down to a quarter. */
  @Test
  fun wavesGrowAtOneEnd() {
    for ((k, cycle) in listOf(FunctionKind.SIN to 2 * PI, FunctionKind.COS to 2 * PI, FunctionKind.TAN to PI)) {
      val s = k.create(Pt(0f, 0f), Pt(200f, 100f))
      assertEquals(k.id, cycle, s.v[0] - s.from!!.toDouble(), 1e-3)
      val box = Rect.around(s.curve().flatten())!!
      val more = s.withHandle(0, s.handles()[0] + Pt(400f, 0f)) as FunctionShape
      val now = Rect.around(more.curve().flatten())!!
      assertEquals("${k.id}: its left end stays", box.left, now.left, 0.05f)
      assertTrue(now.right > box.right + 350f)
      val least = s.withHandle(0, s.handles()[0] + Pt(-900f, 0f)) as FunctionShape
      assertEquals(if (k == FunctionKind.TAN) PI else PI / 2, least.v[0] - least.from!!.toDouble(), 1e-3)
      // Its dots stay apart, and dropped where they are nothing creeps.
      least.handles().let { d -> assertTrue("${k.id}: ${d[0].dist(d[1])}", d.size == 2 && d[0].dist(d[1]) > 24f) }
      for (shape in listOf(s, more, least)) shape.handles().forEachIndexed { i, d -> assertTrue("${k.id} $i", shape.withHandle(i, d).handles()[i].dist(d) < 0.2f) }
    }
  }

  /** eˣ and e⁻ˣ have a dot at each end, and each moves its own end only. */
  @Test
  fun exponentialsHaveADotAtEachEnd() {
    val typed = listOf("e^{x}", "2^{−x}", "3e^{x}+1").map { FunctionShape.custom(it, Pt(300f, 200f), 300f)!! }
    for (s in listOf(FunctionKind.EXP, FunctionKind.EXP_DOWN).map { it.create(Pt(0f, 0f), Pt(200f, 200f)) } + typed) {
      val (right, left) = s.handles()
      assertEquals(2, s.handles().size)
      assertTrue(left.x < right.x)
      val r = s.withHandle(0, right + Pt(20f, 0f)) as FunctionShape
      assertEquals(left.x, r.handles()[1].x, 0.01f)
      assertEquals(right.x + 20f, r.handles()[0].x, 0.01f)
      val l = s.withHandle(1, left + Pt(-20f, 0f)) as FunctionShape
      assertEquals(right.x, l.handles()[0].x, 0.01f)
      assertEquals(left.x - 20f, l.handles()[1].x, 0.01f)
      for (d in 0..1) assertTrue(s.withHandle(d, s.handles()[d]).handles()[d].dist(s.handles()[d]) < 0.2f)
      // The flat end never changes how high the steep one goes.
      val down = s.curve().flatten().first().y < s.curve().flatten().last().y
      val flat = if (down) r else l
      assertEquals(s.curve().flatten().minOf { it.y }, flat.curve().flatten().minOf { it.y }, 0.1f)
    }
  }

  /** 1/x has a dot at the top of its steep side, which runs further up (and down) without changing how far it goes sideways. */
  @Test
  fun oneOverXIsPulledUpItsSteepSide() {
    val s = FunctionKind.INVERSE.create(Pt(0f, 0f), Pt(200f, 200f))
    val (side, top) = s.handles()
    assertTrue(top.y < side.y && top.x < side.x && top.x > 100f)
    assertEquals(0f, top.y, 0.1f)
    val up = s.withHandle(1, top + Pt(0f, -100f)) as FunctionShape
    assertEquals(-100f, up.handles()[1].y, 0.1f)
    assertEquals(side.x, up.handles()[0].x, 0.01f)
    assertEquals(-100f, up.curve().flatten().minOf { it.y }, 0.5f)
    assertEquals(300f, up.curve().flatten().maxOf { it.y }, 0.5f)
    // Pulled along afterwards, it stays as tall.
    val along = up.withHandle(0, side + Pt(50f, 0f)) as FunctionShape
    assertEquals(-100f, along.handles()[1].y, 0.1f)
    for (d in 0..1) assertTrue(s.withHandle(d, s.handles()[d]).handles()[d].dist(s.handles()[d]) < 0.2f)
    assertTrue(s.withHandle(1, Pt(top.x, 400f)).handles().let { (a, b) -> a.dist(b) > 14f })
  }

  /** Typed waves do the same, by their own cycle. */
  @Test
  fun typedWavesStartAtOneCycle() {
    fun span(t: String) = FunctionShape.custom(t, Pt(300f, 200f), 300f)!!.let { it.from!!.toDouble() to it.v[0].toDouble() }
    for ((t, want) in listOf("sin(x)" to (0.0 to 2 * PI), "sin(2x)" to (0.0 to PI), "3cos(x+1)−2" to (0.0 to 2 * PI), "sin(πx)" to (0.0 to 2.0), "tan(x)" to (-PI / 2 to PI / 2), "sin(x)+cos(2x)" to (0.0 to 2 * PI), "xsin(x)" to (0.0 to 2 * PI), "sin(x°)" to (0.0 to 360.0))) {
      assertEquals(t, want.first, span(t).first, 1e-3)
      assertEquals(t, want.second, span(t).second, 1e-3)
    }
    val s = FunctionShape.custom("sin(x)", Pt(300f, 200f), 300f)!!
    val more = s.withHandle(0, s.handles().single() + Pt(500f, 0f)) as FunctionShape
    assertEquals(s.curve()[0][0].x, more.curve()[0][0].x, 0.01f)
    assertEquals("as tall as before", Rect.around(s.curve().flatten())!!.height, Rect.around(more.curve().flatten())!!.height, 0.1f)
    assertEquals(more.v, more.retyped("2sin(x)")!!.v)
    assertEquals(PI.toFloat(), more.retyped("sin(2x)")!!.v[0], 1e-3f)
  }

  /** Ones drawn before this look the same, and from then on only the end she pulls moves. */
  @Test
  fun olderOnesKeepTheirLook() {
    val turn = (2 * PI).toFloat()
    fun old(fn: String, v: List<Float>, text: String = "") = FunctionShape(fn, Affine.translate(200f, 200f), 20f, 20f, v, text)
    for (s in listOf(old("fn-sin", listOf(turn)), old("fn-cos", listOf(2 * turn)), old("custom", listOf(turn), "sin(x)"), old("custom", listOf(5f), "e^{x}"), old("fn-exp", listOf(5f)))) {
      val box = Rect.around(s.curve().flatten())!!
      assertEquals("${s.fn} ${s.text}", 200f - 20f * s.v[0], box.left, 0.1f)
      if (s.text != "e^{x}") assertEquals(200f + 20f * (if (s.fn == "fn-exp") 3f else s.v[0]), box.right, 0.1f)
      val more = s.withHandle(0, s.handles()[0] + Pt(15f, 0f)) as FunctionShape
      assertEquals(box.left, Rect.around(more.curve().flatten())!!.left, 0.1f)
      assertEquals(s.handles()[0].x + 15f, more.handles()[0].x, 0.1f)
    }
  }

  @Test
  fun jumpsAreNeverJoined() {
    // 1/x and tan have pieces; no drawn line crosses from one to the next.
    assertEquals(2, FunctionKind.INVERSE.create(Pt(0f, 0f), Pt(100f, 100f)).curve().size)
    assertEquals(1, FunctionKind.TAN.create(Pt(0f, 0f), Pt(100f, 100f)).curve().size)
    assertEquals(2, FunctionShape.custom("\\f{1}{x}", Pt(0f, 0f), 300f)!!.curve().size)
  }

  @Test
  fun aPeakIsNeverCut() {
    for (t in listOf("\\f{x}{x^{2}+1}", "sin(2x)", "3cos(x+1)", "x^{3}−4x", "e^{−(x−1)^{2}}")) {
      val s = FunctionShape.custom(t, Pt(300f, 200f), 300f)!!
      for (reach in listOf(1f, 1.31f, 1.79f, 2.3f)) assertEquals("$t × $reach", 1, s.copy(v = listOf(s.v[0] * reach)).curve().filter { it.size > 1 }.let { if (t.startsWith("x^")) 1 else it.size })
    }
  }

  @Test
  fun aTypedFunctionIsStoredAndTypedAgainInPlace() {
    val s = FunctionShape.custom("x^{2}", Pt(300f, 200f), 300f)!!.transformed(Affine.translate(10f, 20f)) as FunctionShape
    val json = ItemCodec.json.encodeToString(ShapeGeometry.serializer(), s)
    assertEquals(s, ItemCodec.json.decodeFromString(ShapeGeometry.serializer(), json))
    val again = s.retyped("x^{3}")!!
    assertEquals(s.place, again.place)
    assertEquals(s.kx, again.kx, 1e-3f)
    assertNull(s.retyped("x+"))
    assertNotNull(again.handles().single())
  }

  @Test
  fun theScalesNumbersAreRound() {
    assertEquals(listOf("1", "−20", "5000", "1000000", "1.5×10^{8}", "10^{8}", "0.2", "−0.05", "1.5", "10^{−7}"),
      listOf(AxisScale.round(1, 0), AxisScale.round(-2, 1), AxisScale.round(5, 3), AxisScale.round(1, 6), AxisScale.round(15, 7), AxisScale.round(10, 7), AxisScale.round(2, -1), AxisScale.round(-5, -2), AxisScale.round(15, -1), AxisScale.round(1, -7)))
    assertEquals(listOf("π/2", "−3π/4", "2π", "−π"), listOf(AxisScale.turn(2, 4), AxisScale.turn(-3, 4), AxisScale.turn(2, 1), AxisScale.turn(-4, 4)))
  }

  /** The steps follow how high the curve goes, stay put as it's pulled, and more of them come in. */
  @Test
  fun theScaleFitsTheFunction() {
    fun step(t: String, down: Boolean): Double {
      val s = FunctionShape.custom(t, Pt(300f, 200f), 400f, scale = true)!!
      val w = s.curve().flatten()
      val unit = if (down) s.ky.toDouble() else s.kx.toDouble()
      val end = if (down) w.maxOf { kotlin.math.abs(it.y - s.place.ty) } / unit else 5.0
      return AxisScale.marks(-end, end, unit, AxisScale.turns(t) && !down) { if (down) 27f else it.width * 13f + 11f }.map { kotlin.math.abs(it.at) }.min()
    }
    assertEquals(1.0, step("x", true), 1e-9)
    assertEquals(1.0, step("x", false), 1e-9)
    assertEquals(500.0, step("x^{5}", true), 1e-9)
    assertEquals(1.0, step("x^{5}", false), 1e-9)
    assertEquals(Math.PI / 2, step("sin(x)", false), 1e-9)
    val s = FunctionShape.custom("x^{5}", Pt(300f, 200f), 400f, scale = true)!!
    val dot = s.handles().single()
    val longer = s.withHandle(0, Pt(dot.x + 120f, dot.y)) as FunctionShape
    assertEquals(s.ky, longer.ky, 0f)
    assertTrue(longer.marks(2f).size > s.marks(2f).size)
    assertTrue("bigger: closer steps", (s.transformed(Affine.scaleAround(Pt(0f, 0f), 3f)) as FunctionShape).marks(2f).size > s.marks(2f).size)
    assertTrue(s.retyped(s.text, scale = false)!!.marks(2f).isEmpty())
  }

  /** The axes' numbers on a sheet (app/build/function-scales.png). */
  @Test
  fun scales() {
    val cell = 420
    val img = BufferedImage(4 * cell, 4 * cell, BufferedImage.TYPE_INT_RGB)
    val g = img.createGraphics()
    g.setRenderingHint(RenderingHints.KEY_ANTIALIASING, RenderingHints.VALUE_ANTIALIAS_ON)
    g.color = Color.WHITE
    g.fillRect(0, 0, img.width, img.height)
    g.color = Color(40, 40, 60)
    g.stroke = BasicStroke(2.4f, BasicStroke.CAP_ROUND, BasicStroke.JOIN_ROUND)
    val all = listOf("x", "x^{2}", "x^{5}", "x^{3}−4x", "sin(x)", "3cos(2x)", "tan(x)", "\\f{1}{x}", "\\r{}{x}", "ln(x)", "e^{x}", "0.02x", "\\f{x}{x^{2}+1}", "x^{9}", "1000x+5")
    (all + "x^{5}").forEachIndexed { i, t ->
      var s = FunctionShape.custom(t, Pt(i % 4 * cell + cell / 2f, i / 4 * cell + cell / 2f), 300f, scale = true)!!
      if (i == all.size) s = s.withHandle(0, s.handles()[0].let { Pt(it.x + 40f, it.y) }) as FunctionShape
      s.paths(2.4f).forEach { p -> for (k in 1 until p.size) g.draw(java.awt.geom.Line2D.Float(p[k - 1].x, p[k - 1].y, p[k].x, p[k].y)) }
    }
    ImageIO.write(img, "png", File("build/function-scales.png"))
  }

  /** Every function and a few typed ones on one sheet (app/build/functions.png), dots in red. */
  @Test
  fun sheet() {
    val cell = 190
    val typed = listOf("x^{2}", "sin(2x)", "\\f{1}{x}", "xsin(x)", "2sin(4x)", "e^{−x^{2}}", "ln(x)", "e^{−x}sin(5x)", "x^{3}−4x", "tan(x)", "cos(x)", "2^{x}")
    val img = BufferedImage(7 * cell, 8 * cell, BufferedImage.TYPE_INT_RGB)
    val g = img.createGraphics()
    g.setRenderingHint(RenderingHints.KEY_ANTIALIASING, RenderingHints.VALUE_ANTIALIAS_ON)
    g.color = Color.WHITE
    g.fillRect(0, 0, img.width, img.height)
    fun draw(s: ShapeGeometry, dots: Boolean = true) {
      g.color = Color(40, 40, 60)
      g.stroke = BasicStroke(1.8f, BasicStroke.CAP_ROUND, BasicStroke.JOIN_ROUND)
      s.paths(2f).forEach { p -> for (i in 1 until p.size) g.draw(java.awt.geom.Line2D.Float(p[i - 1].x, p[i - 1].y, p[i].x, p[i].y)) }
      g.color = Color(220, 40, 60)
      if (dots) s.handles().forEach { g.fillOval(it.x.toInt() - 3, it.y.toInt() - 3, 7, 7) }
    }
    FunctionKind.entries.forEachIndexed { i, k ->
      val x = i % 7 * cell + 25f
      val y = i / 7 * cell + 25f
      draw(k.create(Pt(x, y), Pt(x + 140, y + 120)))
      // Its tile.
      draw(k.icon.transformed(Affine.translate(i % 7 * cell + 60f, 4 * cell + i / 7 * cell / 2 + 60f)), dots = false)
    }
    typed.forEachIndexed { i, t ->
      draw(FunctionShape.custom(t, Pt(i % 6 * 215f + 115f, 2 * cell + i / 6 * cell + cell / 2f), 130f)!!)
    }
    // sin pulled out, and made taller with a shorter wave.
    val s = FunctionKind.SIN.create(Pt(30f, 5f * cell + 60), Pt(170f, 5f * cell + 140))
    draw(s.withHandle(0, Pt(620f, 0f)))
    val s2 = FunctionKind.SIN.create(Pt(680f, 5f * cell + 60), Pt(1180f, 5f * cell + 140))
    draw(s2.withHandle(2, Pt(1000f, 0f)))
    listOf(60f, 160f, 360f).forEachIndexed { i, w -> draw(ShapeKind.DIMENSION.create(Pt(40f + i * 250f, 6f * cell + 60), Pt(40f + i * 250f + w, 6f * cell + 60))) }
    draw(ShapeKind.DIMENSION.create(Pt(900f, 6f * cell + 20), Pt(1020f, 6f * cell + 140)))
    draw(ShapeKind.DIMENSION.create(Pt(1150f, 6f * cell + 20), Pt(1150f, 6f * cell + 140)))
    ImageIO.write(img, "png", File("build/functions.png"))
  }
}
