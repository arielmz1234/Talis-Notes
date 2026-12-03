package com.tali.notes.ui.library

import androidx.compose.foundation.Canvas
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.tali.notes.R
import com.tali.notes.theme.Tali
import com.tali.notes.theme.TaliColors
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.sin

/**
 * The features walkthrough (Settings › Tips and tricks): the smaller things the app can do, each
 * with how to use it or turn it on, in the same card as the first-run tour.
 */
private val features =
  listOf(
    TourStep(R.string.feat_circle_title, R.string.feat_circle_body) { CircleSelectPicture(it) },
    TourStep(R.string.feat_box_title, R.string.feat_box_body) { BoxPicture(it) },
    TourStep(R.string.feat_hold_title, R.string.feat_hold_body) { HoldCirclePicture(it) },
    TourStep(R.string.feat_shapes_title, R.string.feat_shapes_body) { ShapesPicture(it) },
    TourStep(R.string.feat_scribble_title, R.string.feat_scribble_body) { ScribblePicture(it) },
    TourStep(R.string.feat_erases_title, R.string.feat_erases_body) { ErasesPicture(it) },
    TourStep(R.string.feat_starpens_title, R.string.feat_starpens_body) { StarPensPicture(it) },
    TourStep(R.string.feat_fingers_title, R.string.feat_fingers_body) { FingersPicture(it) },
    TourStep(R.string.feat_record_title, R.string.feat_record_body) { RecordPicture(it) },
    TourStep(R.string.feat_files_title, R.string.feat_files_body) { FilesPicture(it) },
    TourStep(R.string.feat_fill_title, R.string.feat_fill_body) { FillPicture(it) },
    TourStep(R.string.feat_shot_title, R.string.feat_shot_body) { ShotPicture(it) },
    TourStep(R.string.feat_lock_title, R.string.feat_lock_body) { LockPicture(it) },
    TourStep(R.string.feat_laser_title, R.string.feat_laser_body) { LaserPicture(it) },
    TourStep(R.string.feat_pages_title, R.string.feat_pages_body) { PagesPicture(it) },
    TourStep(R.string.feat_quick_title, R.string.feat_quick_body) { QuickOpenPicture(it) },
    TourStep(R.string.feat_room_title, R.string.feat_room_body) { RoomPicture(it) },
    TourStep(R.string.feat_star_title, R.string.feat_star_body) { StarNotebookPicture(it) },
  )

@Composable
fun FeaturesCard(onDone: () -> Unit) = StepsCard(features, onDone, finish = R.string.done, heading = stringResource(R.string.tips_and_tricks))

// ---- Small drawing helpers ----

private val Blue = Color(0xFF2F6FE0)
private val Red = Color(0xFFE5484D)
private val Gold = Color(0xFFF5B83D)

/** A short word in the accent's pill, as the app's badges and bubbles look. */
private fun DrawScope.pill(text: String, at: Offset, bg: Color, alpha: Float = 1f) {
  val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
    textSize = 12.dp.toPx()
    color = Color.White.copy(alpha = alpha).toArgb()
    textAlign = android.graphics.Paint.Align.CENTER
    isFakeBoldText = true
  }
  val w = paint.measureText(text) + 18.dp.toPx()
  val h = 24.dp.toPx()
  drawRoundRect(bg.copy(alpha = alpha), Offset(at.x - w / 2, at.y - h / 2), Size(w, h), CornerRadius(h / 2))
  drawContext.canvas.nativeCanvas.drawText(text, at.x, at.y + 4.5.dp.toPx(), paint)
}

/** A dot like a shape's handle. */
private fun DrawScope.handle(at: Offset, c: TaliColors) {
  drawCircle(Color.White, 5.5.dp.toPx(), at)
  drawCircle(c.accent, 5.5.dp.toPx(), at, style = Stroke(1.8.dp.toPx()))
}

/** A fingertip: a soft round touch. */
private fun DrawScope.finger(at: Offset, c: TaliColors, alpha: Float = 1f) {
  drawCircle(c.accent.copy(alpha = 0.18f * alpha), 17.dp.toPx(), at)
  drawCircle(c.accent.copy(alpha = 0.55f * alpha), 17.dp.toPx(), at, style = Stroke(1.5.dp.toPx()))
}

private fun DrawScope.dashedRect(l: Float, t: Float, r: Float, b: Float, c: TaliColors, alpha: Float = 1f) =
  drawRect(c.accent.copy(alpha = alpha), Offset(l, t), Size(r - l, b - t), style = Stroke(1.6.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 4.dp.toPx()))))

private fun DrawScope.triangle(cx: Float, cy: Float, s: Float, color: Color, width: Float = 2.6.dp.toPx()) {
  val p = Path().apply { moveTo(cx - s, cy + s * 0.75f); lineTo(cx, cy - s * 0.85f); lineTo(cx + s, cy + s * 0.75f); close() }
  ink(p, color, width)
}

/** A padlock, closed or with its shackle lifted by [open] (0..1). */
private fun DrawScope.padlock(at: Offset, c: TaliColors, open: Float) {
  val s = 1.dp.toPx()
  drawRoundRect(Color.White, Offset(at.x - 16 * s, at.y - 16 * s), Size(32 * s, 32 * s), CornerRadius(10 * s))
  drawRoundRect(c.accent, Offset(at.x - 8 * s, at.y - 2 * s), Size(16 * s, 12 * s), CornerRadius(2.5f * s))
  val lift = 4 * s * open
  val shackle = Path().apply {
    moveTo(at.x - 5 * s, at.y - 2 * s - lift)
    lineTo(at.x - 5 * s, at.y - 6 * s - lift)
    cubicTo(at.x - 5 * s, at.y - 12 * s - lift, at.x + 5 * s, at.y - 12 * s - lift, at.x + 5 * s, at.y - 6 * s - lift)
    lineTo(at.x + 5 * s, at.y - 2 * s - (if (open > 0.5f) 4 * s + lift else 0f))
  }
  drawPath(shackle, c.accent, style = Stroke(2.4f * s, cap = StrokeCap.Round))
}

// ---- The pictures ----

@Composable
private fun CircleSelectPicture(modifier: Modifier) {
  val c = Tali.colors
  val t = loop(4200)
  Canvas(modifier) {
    val w = size.width; val h = size.height
    ruledPage(c)
    val pts = cursive(w * 0.28f, w * 0.72f, h * 0.55f, 12.dp.toPx(), seed = 2)
    ink(partial(pts, 1f), c.ink, 2.4.dp.toPx())
    val ring = List(64) { k ->
      val a = -PI.toFloat() * 0.6f + k / 63f * PI.toFloat() * 2.08f
      Offset(w * 0.5f + cos(a) * w * 0.32f, h * 0.5f + sin(a) * h * 0.24f)
    }
    val drawn = ease(phase(t, 0.02f, 0.35f))
    val press = phase(t, 0.42f, 0.6f)
    val caught = ease(phase(t, 0.6f, 0.75f))
    if (caught <= 0f) {
      // Drawn in ink, then glowing while the pen presses on it.
      if (press > 0f) drawPath(partial(ring, 1f), c.accent.copy(alpha = 0.25f * press), style = Stroke(10.dp.toPx(), cap = StrokeCap.Round))
      ink(partial(ring, drawn), Blue, 2.4.dp.toPx())
      if (press > 0f) finger(ring[10], c)
    } else {
      // Caught: it pulls in tight as the selection's dashed frame.
      val l = w * 0.26f; val r = w * 0.74f; val top = h * 0.38f; val b = h * 0.62f
      val box = List(64) { k ->
        val p = ring[k]
        val q = Offset(p.x.coerceIn(l, r), p.y.coerceIn(top, b))
        Offset(p.x + (q.x - p.x) * caught, p.y + (q.y - p.y) * caught)
      }
      drawPath(partial(box, 1f), c.accent, style = Stroke(1.8.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 4.dp.toPx()))))
    }
  }
}

@Composable
private fun BoxPicture(modifier: Modifier) {
  val c = Tali.colors
  val t = loop(3600)
  Canvas(modifier) {
    val w = size.width; val h = size.height
    val pts = cursive(w * 0.3f, w * 0.7f, h * 0.62f, 12.dp.toPx(), seed = 1)
    ink(partial(pts, 1f), c.ink, 2.4.dp.toPx())
    val l = w * 0.24f; val r = w * 0.76f; val top = h * 0.42f; val b = h * 0.74f
    dashedRect(l, top, r, b, c)
    // The menu above, its square button pressed, then the box drawn in the pen's colour.
    val menuY = h * 0.22f
    drawRoundRect(c.surface, Offset(w * 0.3f, menuY - 16.dp.toPx()), Size(w * 0.4f, 32.dp.toPx()), CornerRadius(14.dp.toPx()))
    drawRoundRect(c.line, Offset(w * 0.3f, menuY - 16.dp.toPx()), Size(w * 0.4f, 32.dp.toPx()), CornerRadius(14.dp.toPx()), style = Stroke(1.dp.toPx()))
    val pressed = t in 0.25f..0.38f
    val btn = Offset(w * 0.56f, menuY)
    if (pressed) drawCircle(c.accentSoft, 14.dp.toPx(), btn)
    drawRect(c.ink, Offset(btn.x - 6.dp.toPx(), btn.y - 6.dp.toPx()), Size(12.dp.toPx(), 12.dp.toPx()), style = Stroke(1.8.dp.toPx()))
    listOf(w * 0.38f, w * 0.47f, w * 0.65f).forEach { x -> drawCircle(c.inkFaint, 2.5.dp.toPx(), Offset(x, menuY)) }
    val box = ease(phase(t, 0.4f, 0.65f))
    val g = 5.dp.toPx()
    val outline = listOf(Offset(l + g, top + g), Offset(r - g, top + g), Offset(r - g, b - g), Offset(l + g, b - g), Offset(l + g, top + g))
    if (box > 0f) ink(partial(outline, box), Blue, 2.6.dp.toPx())
  }
}

@Composable
private fun StarPensPicture(modifier: Modifier) {
  val c = Tali.colors
  val t = loop(3600)
  Canvas(modifier) {
    val w = size.width; val h = size.height
    val pens = listOf(c.ink, Blue, Red, Gold)
    val starred = listOf(true, false, true, true)
    // Two presses of the button hop to the next starred pen.
    val order = listOf(0, 2, 3)
    val at = order[(t * 3).toInt().coerceIn(0, 2)]
    pens.forEachIndexed { i, col ->
      val x = w * (0.2f + i * 0.2f)
      val top = h * 0.2f
      if (i == at) drawRoundRect(c.accentSoft, Offset(x - 18.dp.toPx(), top - 8.dp.toPx()), Size(36.dp.toPx(), 92.dp.toPx()), CornerRadius(12.dp.toPx()))
      drawRoundRect(Color.White, Offset(x - 8.dp.toPx(), top + 12.dp.toPx()), Size(16.dp.toPx(), 64.dp.toPx()), CornerRadius(4.dp.toPx()))
      drawRoundRect(c.line, Offset(x - 8.dp.toPx(), top + 12.dp.toPx()), Size(16.dp.toPx(), 64.dp.toPx()), CornerRadius(4.dp.toPx()), style = Stroke(1.dp.toPx()))
      drawRect(col, Offset(x - 8.dp.toPx(), top + 40.dp.toPx()), Size(16.dp.toPx(), 6.dp.toPx()))
      val tip = Path().apply { moveTo(x - 6.dp.toPx(), top + 12.dp.toPx()); lineTo(x, top); lineTo(x + 6.dp.toPx(), top + 12.dp.toPx()); close() }
      drawPath(tip, col)
      if (starred[i]) star(Offset(x + 10.dp.toPx(), top + 76.dp.toPx()), 6.dp.toPx(), Gold)
    }
    // The S Pen's button, flashing twice each hop.
    val local = (t * 3) % 1f
    val flash = (local in 0.05f..0.15f) || (local in 0.22f..0.32f)
    val y = h * 0.86f
    drawRoundRect(c.inkMuted, Offset(w * 0.18f, y - 6.dp.toPx()), Size(w * 0.6f, 12.dp.toPx()), CornerRadius(6.dp.toPx()))
    drawRoundRect(if (flash) c.accent else c.surface, Offset(w * 0.56f, y - 3.dp.toPx()), Size(18.dp.toPx(), 6.dp.toPx()), CornerRadius(3.dp.toPx()))
  }
}

private fun DrawScope.star(at: Offset, r: Float, color: Color) {
  val p = Path().apply {
    for (k in 0 until 10) {
      val rr = if (k % 2 == 0) r else r * 0.42f
      val a = -PI / 2 + k * PI / 5
      val q = Offset(at.x + rr * cos(a).toFloat(), at.y + rr * sin(a).toFloat())
      if (k == 0) moveTo(q.x, q.y) else lineTo(q.x, q.y)
    }
    close()
  }
  drawPath(p, color)
}

@Composable
private fun FingersPicture(modifier: Modifier) {
  val c = Tali.colors
  val t = loop(4400)
  Canvas(modifier) {
    val w = size.width; val h = size.height
    ruledPage(c)
    val pts = cursive(w * 0.12f, w * 0.88f, h * 0.4f, 13.dp.toPx(), seed = 3)
    // Written; two fingers tap and it's gone; three fingers tap and it's back.
    val gone = t in 0.35f..0.72f
    if (!gone) ink(partial(pts, ease(phase(t, 0f, 0.25f)).coerceAtLeast(if (t > 0.72f) 1f else 0f)), c.ink, 2.4.dp.toPx())
    val two = t in 0.28f..0.4f
    val three = t in 0.66f..0.78f
    val y = h * 0.74f
    if (two) listOf(w * 0.42f, w * 0.58f).forEach { finger(Offset(it, y), c) }
    if (three) listOf(w * 0.34f, w * 0.5f, w * 0.66f).forEach { finger(Offset(it, y), c) }
  }
}

@Composable
private fun FillPicture(modifier: Modifier) {
  val c = Tali.colors
  val t = loop(3400)
  Canvas(modifier) {
    val w = size.width; val h = size.height
    // A hand-drawn closed outline; a tap inside spreads the colour to its edges.
    val blob = Path().apply {
      val n = 48
      for (k in 0..n) {
        val a = k / n.toFloat() * 2 * PI.toFloat()
        val rr = 1f + 0.12f * sin(a * 3f) + 0.06f * cos(a * 5f)
        val p = Offset(w * 0.5f + cos(a) * w * 0.3f * rr, h * 0.5f + sin(a) * h * 0.3f * rr)
        if (k == 0) moveTo(p.x, p.y) else lineTo(p.x, p.y)
      }
      close()
    }
    val tap = Offset(w * 0.45f, h * 0.52f)
    val spread = ease(phase(t, 0.25f, 0.6f))
    if (spread > 0f) {
      drawContext.canvas.save()
      drawContext.canvas.clipPath(blob)
      drawCircle(Color(0xFF8BC4F0), w * 0.6f * spread, tap)
      drawContext.canvas.restore()
    }
    ink(blob, c.ink, 2.6.dp.toPx())
    if (t in 0.15f..0.3f) finger(tap, c)
  }
}

@Composable
private fun ShotPicture(modifier: Modifier) {
  val c = Tali.colors
  val t = loop(4000)
  Canvas(modifier) {
    val w = size.width; val h = size.height
    ruledPage(c)
    triangle(w * 0.3f, h * 0.42f, 18.dp.toPx(), c.ink)
    ink(partial(cursive(w * 0.48f, w * 0.85f, h * 0.48f, 10.dp.toPx(), seed = 4), 1f), Blue, 2.2.dp.toPx())
    // The lasso shows the area it will take, a flash, then the picture of it slides up.
    val drawn = ease(phase(t, 0.05f, 0.35f))
    val l = w * 0.14f; val r = w * 0.9f; val top = h * 0.24f; val b = h * 0.62f
    if (t < 0.45f) dashedRect(l, top, l + (r - l) * drawn, top + (b - top) * drawn, c)
    val flash = 1f - phase(t, 0.45f, 0.55f)
    if (t in 0.45f..0.55f) drawRect(Color.White.copy(alpha = flash * 0.9f), Offset(l, top), Size(r - l, b - top))
    val card = ease(phase(t, 0.55f, 0.7f))
    if (card > 0f) {
      val y = h - (h * 0.42f) * card
      drawRoundRect(Color.White, Offset(w * 0.22f, y), Size(w * 0.56f, h * 0.36f), CornerRadius(10.dp.toPx()))
      drawRoundRect(c.line, Offset(w * 0.22f, y), Size(w * 0.56f, h * 0.36f), CornerRadius(10.dp.toPx()), style = Stroke(1.dp.toPx()))
      triangle(w * 0.36f, y + h * 0.16f, 10.dp.toPx(), c.ink, 1.8.dp.toPx())
      ink(partial(cursive(w * 0.46f, w * 0.72f, y + h * 0.2f, 6.dp.toPx(), seed = 4), 1f), Blue, 1.6.dp.toPx())
    }
  }
}

@Composable
private fun LockPicture(modifier: Modifier) {
  val c = Tali.colors
  val t = loop(4200)
  Canvas(modifier) {
    val w = size.width; val h = size.height
    drawRoundRect(c.ink, Offset(w * 0.25f, h * 0.35f), Size(w * 0.5f, h * 0.4f), CornerRadius(4.dp.toPx()), style = Stroke(2.6.dp.toPx()))
    // Locked; a finger holds on it, a ring fills, and it unlocks.
    val hold = phase(t, 0.3f, 0.65f)
    val open = ease(phase(t, 0.65f, 0.75f))
    val lock = Offset(w * 0.5f, h * 0.2f)
    padlock(lock, c, open)
    if (t in 0.25f..0.68f) {
      val f = Offset(w * 0.5f, h * 0.6f)
      finger(f, c)
      drawArc(c.accent, -90f, 360f * hold, false, Offset(lock.x - 21.dp.toPx(), lock.y - 21.dp.toPx()), Size(42.dp.toPx(), 42.dp.toPx()), style = Stroke(2.5.dp.toPx(), cap = StrokeCap.Round))
    }
  }
}

@Composable
private fun LaserPicture(modifier: Modifier) {
  val c = Tali.colors
  val t = loop(3600)
  Canvas(modifier) {
    val w = size.width; val h = size.height
    ruledPage(c)
    // A red glowing loop, drawn, held a moment, then faded and thinned away.
    val pts = List(60) { k ->
      val a = k / 59f * 2.2f * PI.toFloat()
      Offset(w * 0.5f + cos(a) * w * 0.28f * (1 - k / 200f), h * 0.5f + sin(a) * h * 0.22f)
    }
    val drawn = ease(phase(t, 0f, 0.4f))
    val fade = 1f - phase(t, 0.62f, 0.85f)
    if (fade > 0f) {
      val p = partial(pts, drawn)
      drawPath(p, Red.copy(alpha = 0.25f * fade), style = Stroke(12.dp.toPx() * fade, cap = StrokeCap.Round))
      drawPath(p, Color(0xFFFFB3B5).copy(alpha = fade), style = Stroke(2.5.dp.toPx() * fade + 0.5f, cap = StrokeCap.Round))
    }
  }
}

@Composable
private fun PagesPicture(modifier: Modifier) {
  val c = Tali.colors
  val t = loop(4000)
  Canvas(modifier) {
    val w = size.width; val h = size.height
    val pw = w * 0.2f; val ph = h * 0.36f
    fun slot(i: Int) = Offset(w * 0.12f + (i % 3) * w * 0.28f, h * 0.08f + (i / 3) * h * 0.48f)
    // Page 1 is held, lifts, and moves to the last place; the others make way.
    val move = ease(phase(t, 0.2f, 0.6f))
    for (p in 1..4) {
      val from = slot(p); val to = slot(p - 1)
      val at = Offset(from.x + (to.x - from.x) * move, from.y + (to.y - from.y) * move)
      drawRoundRect(Color.White, at, Size(pw, ph), CornerRadius(5.dp.toPx()))
      drawRoundRect(c.line, at, Size(pw, ph), CornerRadius(5.dp.toPx()), style = Stroke(1.dp.toPx()))
      for (k in 1..3) drawLine(c.line, Offset(at.x + 6.dp.toPx(), at.y + ph * k / 4f), Offset(at.x + pw - 6.dp.toPx(), at.y + ph * k / 4f), 1.dp.toPx())
    }
    val a = slot(0); val z = slot(4)
    val lift = if (t in 0.1f..0.7f) 1f else 0f
    val held = Offset(a.x + (z.x - a.x) * move, a.y + (z.y - a.y) * move - 6.dp.toPx() * lift)
    drawRoundRect(Color.White, held, Size(pw, ph), CornerRadius(5.dp.toPx()))
    drawRoundRect(c.accent, held, Size(pw, ph), CornerRadius(5.dp.toPx()), style = Stroke(2.dp.toPx()))
    ink(partial(cursive(held.x + 6.dp.toPx(), held.x + pw - 6.dp.toPx(), held.y + ph * 0.4f, 5.dp.toPx()), 1f), c.ink, 1.4.dp.toPx())
    if (lift > 0f) finger(Offset(held.x + pw / 2, held.y + ph / 2), c)
  }
}

@Composable
private fun RoomPicture(modifier: Modifier) {
  val c = Tali.colors
  val t = loop(3800)
  Canvas(modifier) {
    val w = size.width; val h = size.height
    // A screen with its bars; they slide away and the page fills it, then come back.
    val hide = if (t < 0.5f) ease(phase(t, 0.15f, 0.35f)) else 1f - ease(phase(t, 0.7f, 0.9f))
    drawRoundRect(c.desk, Offset(0f, 0f), Size(w, h), CornerRadius(12.dp.toPx()))
    val page = Size(w * (0.62f + 0.16f * hide), h * (0.7f + 0.22f * hide))
    val po = Offset((w - page.width) / 2, h * (0.22f - 0.18f * hide))
    drawRoundRect(Color.White, po, page, CornerRadius(4.dp.toPx()))
    var y = po.y + 14.dp.toPx(); while (y < po.y + page.height) { drawLine(c.line, Offset(po.x + 6.dp.toPx(), y), Offset(po.x + page.width - 6.dp.toPx(), y), 1.dp.toPx()); y += 14.dp.toPx() }
    val barY = h * 0.08f - h * 0.2f * hide
    drawRoundRect(c.surface, Offset(w * 0.2f, barY - 10.dp.toPx()), Size(w * 0.6f, 20.dp.toPx()), CornerRadius(10.dp.toPx()))
    drawRoundRect(c.surface, Offset(w * 0.84f, barY - 10.dp.toPx()), Size(w * 0.12f, 20.dp.toPx()), CornerRadius(10.dp.toPx()))
    drawRect(c.inkMuted.copy(alpha = 0.5f * (1 - hide)), Offset(0f, h - 6.dp.toPx()), Size(w, 6.dp.toPx()))
  }
}

@Composable
private fun StarNotebookPicture(modifier: Modifier) {
  val c = Tali.colors
  val t = loop(3600)
  Canvas(modifier) {
    val w = size.width; val h = size.height
    val spines = listOf(Color(0xFF7C5CE0), Color(0xFF2FA37A), Blue)
    spines.forEachIndexed { i, col ->
      val x = w * (0.06f + i * 0.32f)
      val y = h * 0.28f
      drawRoundRect(Color.White, Offset(x, y), Size(w * 0.26f, h * 0.46f), CornerRadius(8.dp.toPx()))
      drawRoundRect(c.line, Offset(x, y), Size(w * 0.26f, h * 0.46f), CornerRadius(8.dp.toPx()), style = Stroke(1.dp.toPx()))
      drawRoundRect(col, Offset(x, y), Size(8.dp.toPx(), h * 0.46f), CornerRadius(3.dp.toPx()))
      for (k in 1..3) drawLine(c.line, Offset(x + 14.dp.toPx(), y + h * 0.46f * k / 4f), Offset(x + w * 0.26f - 6.dp.toPx(), y + h * 0.46f * k / 4f), 1.dp.toPx())
    }
    // Held, then a star pops onto its corner.
    val held = t in 0.1f..0.35f
    val card = Offset(w * 0.38f + w * 0.13f, h * 0.51f)
    if (held) finger(card, c)
    val pop = ease(phase(t, 0.38f, 0.5f))
    if (pop > 0f) {
      val s = if (pop < 1f) pop * 1.25f else 1f
      star(Offset(w * 0.38f + w * 0.24f, h * 0.7f), 9.dp.toPx() * s, Gold)
    }
  }
}

/**
 * A hand's scribble, as Tali scribbles: tall, narrow strokes up and down, leaning forward, reaching
 * above and below the word, each a little different, travelling along from [x0] to [x1] around
 * [y] ([r] about half the word's height), with tight rounded turns.
 */
private fun scribble(x0: Float, x1: Float, y: Float, r: Float): List<Offset> {
  val legs = 13
  val lean = r * 0.45f
  val corners = ArrayList<Offset>()
  for (k in 0..legs) {
    val f = k / legs.toFloat()
    // Bunched at the start, then travelling faster, as a hand speeds up.
    val x = x0 + (x1 - x0) * (f * 0.75f + f * f * 0.25f) + sin(k * 2.3f) * r * 0.12f
    val up = k % 2 == 1
    val reach = r * (if (up) 1.5f + 0.25f * sin(k * 1.7f) else 1.4f + 0.2f * cos(k * 1.3f))
    corners += Offset(x + if (up) lean else -lean * 0.4f, y + if (up) -reach else reach)
  }
  // Soft, rounded turns as a hand makes them (no sharp points): each corner cut well short and
  // joined by a curve, and the legs bowing a little between them.
  val out = ArrayList<Offset>()
  out += corners.first()
  for (k in 1 until corners.size - 1) {
    val a = corners[k - 1]; val c = corners[k]; val b = corners[k + 1]
    val inA = c + (a - c) * 0.32f
    val outB = c + (b - c) * 0.32f
    for (t in 0..10) {
      val u = t / 10f
      out += inA * ((1 - u) * (1 - u)) + c * (2 * u * (1 - u)) + outB * (u * u)
    }
  }
  out += corners.last()
  return out
}

@Composable
private fun ScribblePicture(modifier: Modifier) {
  val c = Tali.colors
  val t = loop(4200)
  Canvas(modifier) {
    val w = size.width; val h = size.height
    ruledPage(c)
    // A word written, scribbled over, and gone with the scribble on lift; the line below stays.
    val gone = 1f - ease(phase(t, 0.62f, 0.76f))
    if (gone > 0f) ink(partial(cursive(w * 0.2f, w * 0.62f, h * 0.4f, 13.dp.toPx(), seed = 5), ease(phase(t, 0f, 0.22f))), c.ink.copy(alpha = gone), 2.4.dp.toPx())
    ink(partial(cursive(w * 0.2f, w * 0.78f, h * 0.72f, 13.dp.toPx(), seed = 6), 1f), c.ink, 2.4.dp.toPx())
    val drawn = phase(t, 0.28f, 0.58f)
    if (drawn > 0f && gone > 0f) ink(partial(scribble(w * 0.17f, w * 0.62f, h * 0.36f, 13.dp.toPx()), drawn), Blue.copy(alpha = gone), 2.2.dp.toPx())
  }
}

@Composable
private fun HoldCirclePicture(modifier: Modifier) {
  val c = Tali.colors
  val t = loop(4200)
  Canvas(modifier) {
    val w = size.width; val h = size.height
    val o = Offset(w * 0.5f, h * 0.52f)
    val rr = min(w, h) * 0.3f
    // A wobbly circle by hand, the pen held still at its end (a ring fills), then it snaps round.
    val n = 72
    val turn = 2.08f * PI.toFloat()
    val start = -PI.toFloat() * 0.5f
    val snap = ease(phase(t, 0.58f, 0.68f))
    val pts = List(n + 1) { k ->
      val a = start + turn * k / n
      // Nearly round already, as a careful hand circle is; holding makes it exact.
      val wob = 1f + (0.035f * sin(a * 3f + 0.6f) + 0.02f * cos(a * 5f)) * (1f - snap)
      val sx = 1f + 0.03f * (1f - snap)
      Offset(o.x + cos(a) * rr * wob * sx, o.y + sin(a) * rr * wob)
    }
    val drawn = ease(phase(t, 0.02f, 0.4f))
    if (snap < 1f) ink(partial(pts, drawn), c.ink, 2.8.dp.toPx())
    else drawCircle(c.ink, rr, o, style = Stroke(2.8.dp.toPx()))
    val hold = phase(t, 0.42f, 0.58f)
    if (hold > 0f && snap < 1f) {
      val tip = pts.last()
      drawArc(c.accent, -90f, 360f * hold, false, Offset(tip.x - 14.dp.toPx(), tip.y - 14.dp.toPx()), Size(28.dp.toPx(), 28.dp.toPx()), style = Stroke(3.dp.toPx(), cap = StrokeCap.Round))
    }
    // Its dot, once it's a circle: drag it to size it.
    if (snap >= 1f) {
      val grow = ease(phase(t, 0.76f, 0.9f))
      handle(Offset(o.x + rr * 0.71f, o.y - rr * 0.71f), c)
      if (grow > 0f && t < 0.95f) drawCircle(c.accent.copy(alpha = 0.3f * (1f - grow)), rr * (1f + 0.15f * grow), o, style = Stroke(2.dp.toPx()))
    }
  }
}

@Composable
private fun ShapesPicture(modifier: Modifier) {
  val c = Tali.colors
  val t = loop(5200)
  Canvas(modifier) {
    val w = size.width; val h = size.height
    val s = 15.dp.toPx()
    val sw = 2.2.dp.toPx()
    // The basic shapes pop in one by one, then a starred subject's shapes join them below.
    fun pop(k: Int) = ease(phase(t, 0.04f + k * 0.06f, 0.14f + k * 0.06f))
    val cols = listOf(0.2f, 0.5f, 0.8f)
    val basics: List<DrawScope.(Offset, Float) -> Unit> = listOf(
      { o, a ->
        drawLine(c.ink.copy(alpha = a), Offset(o.x - s, o.y + s * 0.6f), Offset(o.x + s, o.y - s * 0.6f), sw, cap = StrokeCap.Round)
        val head = Path().apply { moveTo(o.x + s * 0.35f, o.y - s * 0.62f); lineTo(o.x + s, o.y - s * 0.6f); lineTo(o.x + s * 0.72f, o.y - s * 0.02f) }
        drawPath(head, c.ink.copy(alpha = a), style = Stroke(sw, cap = StrokeCap.Round, join = StrokeJoin.Round))
      },
      { o, a -> drawCircle(c.ink.copy(alpha = a), s * 0.9f, o, style = Stroke(sw)) },
      { o, a -> drawRect(c.ink.copy(alpha = a), Offset(o.x - s, o.y - s * 0.7f), Size(2 * s, 1.4f * s), style = Stroke(sw)) },
      { o, a -> triangle(o.x, o.y, s * 0.95f, c.ink.copy(alpha = a), sw) },
      { o, a ->
        val p = Path().apply {
          for (k in 0 until 10) {
            val r = if (k % 2 == 0) s else s * 0.45f
            val ang = -PI / 2 + k * PI / 5
            val q = Offset(o.x + r * cos(ang).toFloat(), o.y + r * sin(ang).toFloat())
            if (k == 0) moveTo(q.x, q.y) else lineTo(q.x, q.y)
          }
          close()
        }
        drawPath(p, c.ink.copy(alpha = a), style = Stroke(sw, join = StrokeJoin.Round))
      },
      { o, a ->
        val p = Path().apply { moveTo(o.x - s, o.y); cubicTo(o.x - s * 0.4f, o.y - s * 1.3f, o.x + s * 0.4f, o.y + s * 1.3f, o.x + s, o.y) }
        drawPath(p, c.ink.copy(alpha = a), style = Stroke(sw, cap = StrokeCap.Round))
      },
    )
    basics.forEachIndexed { k, draw ->
      val a = pop(k)
      if (a > 0f) draw(Offset(w * cols[k % 3], h * (0.16f + (k / 3) * 0.27f) + 6.dp.toPx() * (1 - a)), a)
    }
    // A subject, starred: a support, a resistor and a stack.
    val sub = ease(phase(t, 0.5f, 0.62f))
    if (sub > 0f) {
      val y = h * 0.8f + 8.dp.toPx() * (1 - sub)
      drawRoundRect(c.accentSoft.copy(alpha = sub), Offset(w * 0.04f, y - 24.dp.toPx()), Size(w * 0.92f, 48.dp.toPx()), CornerRadius(12.dp.toPx()))
      star(Offset(w * 0.1f, y), 8.dp.toPx() * (if (sub < 1f) sub else 1f), Gold)
      val col = c.ink.copy(alpha = sub)
      // A pin support: a triangle on hatched ground.
      val px = w * 0.3f
      triangle(px, y - 2.dp.toPx(), s * 0.7f, col, sw)
      drawLine(col, Offset(px - s, y + s * 0.6f), Offset(px + s, y + s * 0.6f), sw, cap = StrokeCap.Round)
      for (k in 0..3) { val x = px - s + k * s * 0.6f; drawLine(col, Offset(x + 4.dp.toPx(), y + s * 0.6f), Offset(x, y + s * 0.6f + 5.dp.toPx()), 1.4.dp.toPx()) }
      // A resistor.
      val rx = w * 0.56f
      val zig = Path().apply {
        moveTo(rx - s * 1.3f, y); lineTo(rx - s * 0.7f, y)
        for (k in 0 until 6) lineTo(rx - s * 0.7f + (k + 0.5f) * s * 1.4f / 6f, y + (if (k % 2 == 0) -1 else 1) * s * 0.45f)
        lineTo(rx + s * 0.7f, y); lineTo(rx + s * 1.3f, y)
      }
      drawPath(zig, col, style = Stroke(sw, cap = StrokeCap.Round, join = StrokeJoin.Round))
      // A stack.
      val sx = w * 0.82f
      drawRect(col, Offset(sx - s * 0.5f, y - s), Size(s, 2 * s), style = Stroke(sw))
      for (k in 1..2) drawLine(col, Offset(sx - s * 0.5f, y - s + k * s * 2f / 3f), Offset(sx + s * 0.5f, y - s + k * s * 2f / 3f), 1.6.dp.toPx())
    }
  }
}

@Composable
private fun RecordPicture(modifier: Modifier) {
  val c = Tali.colors
  val t = loop(5200)
  Canvas(modifier) {
    val w = size.width; val h = size.height
    // A page; the mic is tapped, its bar records (a red Done and a moving wave), and on Add the memo
    // pops in beside the page and plays.
    drawRoundRect(Color.White, Offset(w * 0.04f, h * 0.06f), Size(w * 0.46f, h * 0.88f), CornerRadius(6.dp.toPx()))
    drawRoundRect(c.line, Offset(w * 0.04f, h * 0.06f), Size(w * 0.46f, h * 0.88f), CornerRadius(6.dp.toPx()), style = Stroke(1.dp.toPx()))
    for (k in 0 until 6) drawLine(c.line, Offset(w * 0.08f, h * (0.2f + k * 0.12f)), Offset(w * 0.46f, h * (0.2f + k * 0.12f)), 1.dp.toPx())
    // Dark ink on the white page, in dark mode too.
    ink(partial(cursive(w * 0.09f, w * 0.44f, h * 0.2f - 2.dp.toPx(), 7.dp.toPx(), seed = 1), 1f), Color(0xFF2B2640), 1.8.dp.toPx())
    val mic = Offset(w * 0.8f, h * 0.13f)
    drawCircle(c.surface, 15.dp.toPx(), mic)
    drawCircle(c.line, 15.dp.toPx(), mic, style = Stroke(1.dp.toPx()))
    drawRoundRect(c.ink, Offset(mic.x - 3.5.dp.toPx(), mic.y - 8.dp.toPx()), Size(7.dp.toPx(), 11.dp.toPx()), CornerRadius(3.5.dp.toPx()))
    drawArc(c.ink, 0f, 180f, false, Offset(mic.x - 6.dp.toPx(), mic.y - 4.dp.toPx()), Size(12.dp.toPx(), 9.dp.toPx()), style = Stroke(1.5.dp.toPx(), cap = StrokeCap.Round))
    drawLine(c.ink, Offset(mic.x, mic.y + 5.dp.toPx()), Offset(mic.x, mic.y + 8.dp.toPx()), 1.5.dp.toPx(), cap = StrokeCap.Round)
    if (t in 0.04f..0.14f) finger(mic, c)
    val bar = ease(phase(t, 0.12f, 0.2f)) * (1f - ease(phase(t, 0.56f, 0.62f)))
    if (bar > 0f) {
      val top = h * 0.3f
      drawRoundRect(c.surface.copy(alpha = bar), Offset(w * 0.55f, top), Size(w * 0.42f, 34.dp.toPx()), CornerRadius(17.dp.toPx()))
      drawRoundRect(c.line.copy(alpha = bar), Offset(w * 0.55f, top), Size(w * 0.42f, 34.dp.toPx()), CornerRadius(17.dp.toPx()), style = Stroke(1.dp.toPx()))
      val dot = Offset(w * 0.55f + 17.dp.toPx(), top + 17.dp.toPx())
      val breathe = sin(t * 40f) * 0.5f + 0.5f
      drawCircle(Red.copy(alpha = 0.2f * bar), (10f + 3f * breathe).dp.toPx(), dot)
      drawCircle(Red.copy(alpha = bar), 8.dp.toPx(), dot)
      for (k in 0 until 7) {
        val x = dot.x + 18.dp.toPx() + k * 6.dp.toPx()
        val amp = (0.3f + 0.7f * (sin(k * 1.4f + t * 60f) * 0.5f + 0.5f)) * 16.dp.toPx() * bar
        drawLine(c.accent.copy(alpha = bar), Offset(x, top + 17.dp.toPx() - amp / 2), Offset(x, top + 17.dp.toPx() + amp / 2), 3.dp.toPx(), cap = StrokeCap.Round)
      }
    }
    if (t in 0.5f..0.57f) finger(Offset(w * 0.55f + 17.dp.toPx(), h * 0.3f + 17.dp.toPx()), c)
    // The memo beside the page: a spring past full size, then a progress ring as it plays.
    val pop = phase(t, 0.6f, 0.72f)
    if (pop > 0f) {
      val m = Offset(w * 0.6f, h * 0.6f)
      val s = if (pop < 1f) ease(pop) * (1f + 0.25f * sin(pop * PI.toFloat())) else 1f
      drawCircle(c.accent, 14.dp.toPx() * s, m)
      val tri = Path().apply { moveTo(m.x - 3.dp.toPx(), m.y - 5.dp.toPx()); lineTo(m.x + 5.dp.toPx(), m.y); lineTo(m.x - 3.dp.toPx(), m.y + 5.dp.toPx()); close() }
      drawPath(tri, c.onAccent)
      val play = phase(t, 0.76f, 0.98f)
      if (play > 0f) drawArc(c.accent, -90f, 360f * play, false, Offset(m.x - 19.dp.toPx(), m.y - 19.dp.toPx()), Size(38.dp.toPx(), 38.dp.toPx()), style = Stroke(2.5.dp.toPx(), cap = StrokeCap.Round))
    }
  }
}

@Composable
private fun FilesPicture(modifier: Modifier) {
  val c = Tali.colors
  val t = loop(4600)
  Canvas(modifier) {
    val w = size.width; val h = size.height
    // The + button is tapped and a notebook, a PDF and a picture land in the library.
    val plus = Offset(w * 0.86f, h * 0.84f)
    val pressed = t in 0.04f..0.14f
    drawRoundRect(c.accent, Offset(plus.x - 16.dp.toPx(), plus.y - 16.dp.toPx()), Size(32.dp.toPx(), 32.dp.toPx()), CornerRadius(11.dp.toPx()))
    drawLine(c.onAccent, Offset(plus.x - 7.dp.toPx(), plus.y), Offset(plus.x + 7.dp.toPx(), plus.y), 2.2.dp.toPx(), cap = StrokeCap.Round)
    drawLine(c.onAccent, Offset(plus.x, plus.y - 7.dp.toPx()), Offset(plus.x, plus.y + 7.dp.toPx()), 2.2.dp.toPx(), cap = StrokeCap.Round)
    if (pressed) finger(plus, c)
    val cw = w * 0.2f; val ch = h * 0.46f
    val pdfRed = Color(0xFFD64545)
    val pink = Color(0xFFD9529A)
    val slideOrange = Color(0xFFD9622B)
    // A notebook, a PDF, PowerPoint slides and a picture.
    for (k in 0..3) {
      val a = ease(phase(t, 0.16f + k * 0.08f, 0.32f + k * 0.08f)) * (1f - phase(t, 0.9f, 0.98f))
      if (a <= 0f) continue
      val x = w * (0.03f + k * 0.245f)
      val y = h * 0.12f + 10.dp.toPx() * (1 - a)
      val corner = 7.dp.toPx()
      if (k == 0) {
        // A notebook: a cover with a coloured spine and lines.
        drawRoundRect(Color.White.copy(alpha = a), Offset(x, y), Size(cw, ch), CornerRadius(corner))
        drawRoundRect(c.line.copy(alpha = a), Offset(x, y), Size(cw, ch), CornerRadius(corner), style = Stroke(1.dp.toPx()))
        drawRoundRect(Color(0xFF7C5CE0).copy(alpha = a), Offset(x, y), Size(7.dp.toPx(), ch), CornerRadius(3.dp.toPx()))
        for (l in 1..4) drawLine(c.line.copy(alpha = a), Offset(x + 12.dp.toPx(), y + ch * l / 5f), Offset(x + cw - 6.dp.toPx(), y + ch * l / 5f), 1.dp.toPx())
      } else {
        // A sheet with a folded corner and its kind's badge.
        val fold = 12.dp.toPx()
        val sheet = Path().apply { moveTo(x, y); lineTo(x + cw - fold, y); lineTo(x + cw, y + fold); lineTo(x + cw, y + ch); lineTo(x, y + ch); close() }
        drawPath(sheet, Color.White.copy(alpha = a))
        drawPath(sheet, c.line.copy(alpha = a), style = Stroke(1.dp.toPx()))
        drawPath(Path().apply { moveTo(x + cw - fold, y); lineTo(x + cw - fold, y + fold); lineTo(x + cw, y + fold); close() }, c.sunken.copy(alpha = a))
        val tint = when (k) { 1 -> pdfRed; 2 -> slideOrange; else -> pink }
        if (k == 2) {
          // A slide: a title bar and a little chart.
          drawRect(slideOrange.copy(alpha = 0.3f * a), Offset(x + 5.dp.toPx(), y + ch * 0.2f), Size(cw - 10.dp.toPx(), ch * 0.12f))
          for (b in 0..2) {
            val bh = ch * (0.12f + 0.08f * b)
            drawRect(slideOrange.copy(alpha = 0.55f * a), Offset(x + 8.dp.toPx() + b * 9.dp.toPx(), y + ch * 0.68f - bh), Size(6.dp.toPx(), bh))
          }
          pill("PPT", Offset(x + cw / 2, y + ch * 0.86f), tint, a)
        } else if (k == 1) {
          for (l in 1..3) drawLine(c.line.copy(alpha = a), Offset(x + 6.dp.toPx(), y + ch * (0.22f + l * 0.14f)), Offset(x + cw - 6.dp.toPx(), y + ch * (0.22f + l * 0.14f)), 1.5.dp.toPx())
          pill("PDF", Offset(x + cw / 2, y + ch * 0.86f), tint, a)
        } else {
          // A little landscape.
          val m = Path().apply { moveTo(x + 6.dp.toPx(), y + ch * 0.62f); lineTo(x + cw * 0.38f, y + ch * 0.32f); lineTo(x + cw * 0.6f, y + ch * 0.5f); lineTo(x + cw * 0.74f, y + ch * 0.4f); lineTo(x + cw - 6.dp.toPx(), y + ch * 0.62f); close() }
          drawPath(m, tint.copy(alpha = 0.35f * a))
          drawCircle(Gold.copy(alpha = a), 4.dp.toPx(), Offset(x + cw * 0.72f, y + ch * 0.22f))
          drawRoundRect(tint.copy(alpha = a), Offset(x + cw / 2 - 12.dp.toPx(), y + ch * 0.86f - 9.dp.toPx()), Size(24.dp.toPx(), 18.dp.toPx()), CornerRadius(9.dp.toPx()))
          drawCircle(Color.White.copy(alpha = a), 2.5.dp.toPx(), Offset(x + cw / 2, y + ch * 0.86f))
        }
      }
    }
  }
}

@Composable
private fun QuickOpenPicture(modifier: Modifier) {
  val c = Tali.colors
  val t = loop(3600)
  // The button's own icon: a notebook with a rewind clock.
  val icon = androidx.compose.ui.graphics.vector.rememberVectorPainter(com.tali.notes.ui.components.TaliIcons.RecentNotebook)
  Canvas(modifier) {
    val w = size.width; val h = size.height
    // The button beside Back, and recent notebooks drifting in under it.
    val b = Offset(w * 0.18f, h * 0.14f)
    drawCircle(c.accentSoft, 18.dp.toPx(), b)
    val s = 24.dp.toPx()
    translate(b.x - s / 2, b.y - s / 2) { with(icon) { draw(Size(s, s), colorFilter = androidx.compose.ui.graphics.ColorFilter.tint(c.accent)) } }
    val spines = listOf(Color(0xFF7C5CE0), Color(0xFF2FA37A), Red, Blue)
    spines.forEachIndexed { i, col ->
      val k = ease(phase(t, 0.08f + i * 0.07f, 0.28f + i * 0.07f)) * (1f - phase(t, 0.85f, 0.95f))
      if (k <= 0f) return@forEachIndexed
      val y = h * (0.3f + i * 0.17f) + 8.dp.toPx() * (1 - k)
      drawRoundRect(Color.White.copy(alpha = k), Offset(w * 0.12f, y), Size(w * 0.76f, h * 0.14f), CornerRadius(8.dp.toPx()))
      drawRoundRect(col.copy(alpha = k), Offset(w * 0.14f, y + 4.dp.toPx()), Size(20.dp.toPx(), h * 0.14f - 8.dp.toPx()), CornerRadius(3.dp.toPx()))
      drawLine(c.inkMuted.copy(alpha = k), Offset(w * 0.3f, y + h * 0.07f), Offset(w * (0.6f + 0.06f * (i % 2)), y + h * 0.07f), 3.dp.toPx(), cap = StrokeCap.Round)
    }
    if (t in 0.5f..0.62f) finger(Offset(w * 0.5f, h * 0.47f + h * 0.07f), c)
  }
}

/**
 * The eraser's Erases choices: the pen ticked, the highlighter and fill not; the eraser sweeps
 * across and takes the writing, leaving the highlight and the coloured-in area as they were.
 */
@Composable
private fun ErasesPicture(modifier: Modifier) {
  val c = Tali.colors
  val t = loop(4400)
  Canvas(modifier) {
    val w = size.width; val h = size.height
    // The three choices along the top: pen (ticked), highlighter, fill.
    val chipW = w * 0.28f; val chipH = 24.dp.toPx(); val cy = h * 0.1f
    listOf(Triple(0.17f, c.ink, true), Triple(0.5f, Color(0xFFFFD43B), false), Triple(0.83f, Color(0xFF8BC4F0), false)).forEach { (x, swatch, on) ->
      val l = w * x - chipW / 2
      if (on) drawRoundRect(c.blueSoft, Offset(l, cy - chipH / 2), Size(chipW, chipH), CornerRadius(9.dp.toPx()))
      drawRoundRect(if (on) c.sky else c.line, Offset(l, cy - chipH / 2), Size(chipW, chipH), CornerRadius(9.dp.toPx()), style = Stroke(1.dp.toPx()))
      if (on) {
        val tick = Path().apply { moveTo(l + 8.dp.toPx(), cy); lineTo(l + 11.dp.toPx(), cy + 3.5.dp.toPx()); lineTo(l + 17.dp.toPx(), cy - 4.dp.toPx()) }
        drawPath(tick, c.blue, style = Stroke(1.8.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
      }
      drawRoundRect(swatch, Offset(l + chipW * 0.45f, cy - 3.dp.toPx()), Size(chipW * 0.4f, 6.dp.toPx()), CornerRadius(3.dp.toPx()))
    }
    // A coloured-in area and a highlighted line, each with writing on it.
    drawRoundRect(Color(0xFF8BC4F0), Offset(w * 0.08f, h * 0.3f), Size(w * 0.84f, h * 0.24f), CornerRadius(14.dp.toPx()))
    drawRoundRect(Color(0xFFFFD43B).copy(alpha = 0.75f), Offset(w * 0.1f, h * 0.68f), Size(w * 0.8f, h * 0.14f), CornerRadius(3.dp.toPx()))
    val sweep = ease(phase(t, 0.2f, 0.7f))
    val cut = w * 0.08f + w * 0.86f * sweep
    val shown = phase(t, 0f, 0.08f) > 0f && t < 0.92f
    if (shown) {
      drawContext.canvas.save()
      drawContext.canvas.clipRect(cut, 0f, w, h)
      ink(partial(cursive(w * 0.14f, w * 0.86f, h * 0.48f, 11.dp.toPx(), seed = 2), 1f), Color(0xFF2B2640), 2.4.dp.toPx())
      ink(partial(cursive(w * 0.14f, w * 0.86f, h * 0.8f, 11.dp.toPx(), seed = 4), 1f), Color(0xFF2B2640), 2.4.dp.toPx())
      drawContext.canvas.restore()
    }
    // The eraser, sweeping down and across.
    // Down and up across both lines as it goes, following the sweep (it used to keep bobbing in
    // place while the sweep slowed to a stop), and gone once it's across.
    if (sweep > 0f && sweep < 0.97f) {
      val y = h * (0.42f + 0.32f * (0.5f - 0.5f * cos(sweep * 6f * PI.toFloat())))
      drawCircle(c.accent.copy(alpha = 0.14f), 12.dp.toPx(), Offset(cut, y))
      drawCircle(c.accent, 12.dp.toPx(), Offset(cut, y), style = Stroke(2.dp.toPx()))
    }
  }
}
