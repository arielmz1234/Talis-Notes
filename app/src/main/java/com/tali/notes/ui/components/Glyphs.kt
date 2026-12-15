package com.tali.notes.ui.components

import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.draw.clip
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.size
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
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.tali.notes.geometry.Rect
import com.tali.notes.model.CustomShape
import com.tali.notes.model.ShapeGeometry
import com.tali.notes.geometry.Pt
import com.tali.notes.model.PaperStyle
import com.tali.notes.model.LineStyle
import com.tali.notes.model.PenType
import com.tali.notes.model.ShapeKind
import com.tali.notes.theme.Tali

/**
 * A pen drawn like a real tool standing in a tray: neutral body, a coloured band, and a tip shaped
 * by its style. The canvas is 26 x 56 dp; the tip points up.
 */
@Composable
fun PenGlyph(type: PenType, color: Color, modifier: Modifier = Modifier, line: LineStyle = LineStyle.SOLID) {
  val c = Tali.colors
  val body = if (c.isDark) Color(0xFFD6CFEC) else Color(0xFFF1ECFA)
  val outline = if (c.isDark) Color(0xFFA99DCC) else Color(0xFFD8CCEE)
  val wood = Color(0xFFE9C9A0)
  Canvas(modifier.size(26.dp, 56.dp)) {
    val u = size.width / 26f
    val cx = size.width / 2f
    val wide = type == PenType.HIGHLIGHTER
    val half = (if (wide) 8f else 6.5f) * u
    val bodyTop = 20f * u
    // Body
    drawRoundRect(body, Offset(cx - half, bodyTop), Size(half * 2, size.height - bodyTop + 6f * u), CornerRadius(3f * u))
    drawRoundRect(outline, Offset(cx - half, bodyTop), Size(half * 2, size.height - bodyTop + 6f * u), CornerRadius(3f * u), style = Stroke(1f * u))
    // Colour band
    drawRect(color, Offset(cx - half, bodyTop + 9f * u), Size(half * 2, 4f * u))
    // A dotted or dashed pen wears its pattern down the body.
    val pattern = if (type == PenType.DASHED) LineStyle.SHORT_DASH else line
    if (pattern != LineStyle.SOLID) {
      val w = 2f * u
      drawLine(color.copy(alpha = 0.75f), Offset(cx, bodyTop + 18f * u), Offset(cx, size.height), w, StrokeCap.Round, com.tali.notes.ui.notebook.pathEffect(pattern, w))
    }
    when (type) {
      PenType.FINELINER, PenType.DASHED -> {
        cone(cx, bodyTop, half, 9f * u, 1.6f * u, body, outline)
        drawRoundRect(color, Offset(cx - 1.6f * u, 4f * u), Size(3.2f * u, 8f * u), CornerRadius(1.6f * u))
      }
      PenType.FOUNTAIN -> {
        // A brush pen's round tip, full at its root and running to a point: a fineliner that writes
        // thicker as it's pressed (29 Nov 2026; the calligraphy pen took the nib).
        // A metal ring, then a full, round brush head swelling past it and running to a point
        // (fuller than the fineliner's thin tip, so the two read apart; 29 Nov 2026).
        drawRoundRect(outline, Offset(cx - half + 1f * u, bodyTop - 3.5f * u), Size((half - 1f * u) * 2, 4.5f * u), CornerRadius(1.2f * u))
        val tip =
          Path().apply {
            moveTo(cx - 4.2f * u, bodyTop - 3f * u)
            cubicTo(cx - 6.2f * u, 11f * u, cx - 3.4f * u, 4.6f * u, cx, 1.6f * u)
            cubicTo(cx + 3.4f * u, 4.6f * u, cx + 6.2f * u, 11f * u, cx + 4.2f * u, bodyTop - 3f * u)
            close()
          }
        drawPath(tip, color)
        val shine =
          Path().apply {
            moveTo(cx - 3f * u, 13.5f * u)
            quadraticTo(cx - 3.4f * u, 8.5f * u, cx - 1f * u, 5f * u)
          }
        drawPath(shine, Color.White.copy(alpha = 0.45f), style = Stroke(1.1f * u, cap = StrokeCap.Round))
      }
      PenType.PENCIL -> {
        val cone = Path().apply {
          moveTo(cx - half, bodyTop)
          lineTo(cx, 3f * u)
          lineTo(cx + half, bodyTop)
          close()
        }
        drawPath(cone, wood)
        val lead = Path().apply {
          moveTo(cx - 2.3f * u, 10f * u)
          lineTo(cx, 3f * u)
          lineTo(cx + 2.3f * u, 10f * u)
          close()
        }
        drawPath(lead, color)
      }
      PenType.CALLIGRAPHY -> {
        // The fountain pen's nib (the calligraphy pen took its picture, 29 Nov 2026).
        val nib =
          Path().apply {
            moveTo(cx - half + 1.5f * u, bodyTop)
            quadraticTo(cx - half * 0.6f, 9f * u, cx, 2f * u)
            quadraticTo(cx + half * 0.6f, 9f * u, cx + half - 1.5f * u, bodyTop)
            close()
          }
        drawPath(nib, color)
        drawLine(body, Offset(cx, 6f * u), Offset(cx, 14f * u), 1f * u)
        drawCircle(body, 1.3f * u, Offset(cx, 14.5f * u))
      }
      PenType.HIGHLIGHTER -> {
        cone(cx, bodyTop, half, 11f * u, 5f * u, body, outline)
        val tip = Path().apply {
          moveTo(cx - 5f * u, 11f * u)
          lineTo(cx + 5f * u, 5f * u)
          lineTo(cx + 5f * u, 11f * u)
          close()
        }
        drawPath(tip, color.copy(alpha = 0.85f))
      }
    }
  }
}

private fun DrawScope.cone(cx: Float, bodyTop: Float, half: Float, top: Float, topHalf: Float, fill: Color, outline: Color) {
  val p = Path().apply {
    moveTo(cx - half, bodyTop)
    lineTo(cx - topHalf, top)
    lineTo(cx + topHalf, top)
    lineTo(cx + half, bodyTop)
    close()
  }
  drawPath(p, fill)
  drawPath(p, outline, style = Stroke(1f * (size.width / 26f)))
}

/** The grid shape icons are built on: an arrowhead (20 units at most) is about 30% of the icon. */
private const val ICON_GRID = 66f

/** The shape itself, built from the same geometry the canvas uses, so icons never drift from reality. */
@Composable
fun ShapeIcon(kind: ShapeKind, color: Color, modifier: Modifier = Modifier, size: Dp = 30.dp) {
  Canvas(modifier.size(size)) {
    // Built on a fixed grid and scaled to fit, so arrowheads keep the same share of the icon on every screen.
    val s = ICON_GRID
    val k = this.size.width / s
    val m = s * 0.14f
    val geometry =
      when {
        kind == ShapeKind.CIRCLE -> kind.create(Pt(s / 2, s / 2), Pt(s - m, s / 2))
        // Three quarters of a circle reads at a glance as "part of a circle".
        kind == ShapeKind.PART_CIRCLE -> com.tali.notes.model.SectorShape.of(Pt(s / 2, s / 2), Pt(s - m, s / 2), 0.75f)
        // Wide and low, so it doesn't read as the circle.
        kind == ShapeKind.ELLIPSE -> kind.create(Pt(m * 0.5f, s * 0.3f), Pt(s - m * 0.5f, s * 0.7f))
        kind.dragIsSegment -> kind.create(Pt(m, s - m), Pt(s - m, m))
        kind == ShapeKind.POINT_LOAD -> kind.create(Pt(s / 2, m), Pt(s / 2, s - m))
        else -> kind.inBox(Pt(m, m), Pt(s - m, s - m))
      }
    val stroke = Stroke(width = s * k * 0.055f, cap = StrokeCap.Round, join = StrokeJoin.Round)
    geometry.paths(1f).forEach { pts ->
      if (pts.size < 2) return@forEach
      val path = Path().apply {
        moveTo(pts[0].x * k, pts[0].y * k)
        for (i in 1 until pts.size) lineTo(pts[i].x * k, pts[i].y * k)
      }
      drawPath(path, color, style = stroke)
    }
  }
}

/** Any shape geometry (such as one of her saved shapes), scaled to fit the icon; [unit] gives it a fixed scale instead (so lettering is one size). */
@Composable
fun GeometryIcon(geometry: ShapeGeometry, color: Color, modifier: Modifier = Modifier, size: Dp = 30.dp, unit: Dp? = null) {
  Canvas(modifier.size(size)) {
    val s = this.size.width
    val m = s * 0.12f
    val paths = geometry.paths(CustomShape.REFERENCE_PEN)
    val box = Rect.around(paths.flatten()) ?: return@Canvas
    val k = unit?.toPx() ?: ((s - 2 * m) / maxOf(box.width, box.height, 1f))
    val ox = (s - box.width * k) / 2f - box.left * k
    val oy = (s - box.height * k) / 2f - box.top * k
    val stroke = Stroke(width = if (unit != null) 1.7.dp.toPx() else s * 0.055f, cap = StrokeCap.Round, join = StrokeJoin.Round)
    paths.forEach { pts ->
      if (pts.size < 2) return@forEach
      val path = Path().apply {
        moveTo(ox + pts[0].x * k, oy + pts[0].y * k)
        for (i in 1 until pts.size) lineTo(ox + pts[i].x * k, oy + pts[i].y * k)
      }
      drawPath(path, color, style = stroke)
    }
  }
}

/**
 * A small square of paper showing its pattern: on dark paper (or in the dark theme) as the dark
 * page it would be, and in her own colours for it ([look]) when she has set them.
 */
@Composable
fun PaperSwatch(style: PaperStyle, modifier: Modifier = Modifier, dark: Boolean = false, look: com.tali.notes.model.PaperLook? = null, weight: Float = 1f) {
  val c = Tali.colors
  val chosen = if (dark) null else look?.line?.let { Color(it) }
  // Each of the usual greys, as the dark page shows it or in her line colour.
  fun ink(usual: Color): Color =
    when {
      dark -> when (usual.value) {
        Color(0xFFEDEDED).value -> Color(0xFF2E2D35)
        Color(0xFFDADADA).value, Color(0xFFD2D2D2).value -> Color(0xFF45434D)
        Color(0xFFF0A0B4).value -> Color(0x99E07A90)
        else -> Color(0xFF5E5C66)
      }
      chosen != null -> if (usual.value == Color(0xFFEDEDED).value) chosen.copy(alpha = chosen.alpha * 0.45f) else if (usual.value == Color(0xFFF0A0B4).value) usual else chosen
      else -> usual
    }
  // Clipped to its rounded corners: the white paper and its lines used to reach past the corners
  // and the edge, which showed as a stray bright line against the dark theme.
  Canvas(modifier.clip(RoundedCornerShape(8.dp))) {
    drawRoundRect(if (dark) Color(com.tali.notes.canvas.PaperRenderer.DARK_PAPER) else look?.paper?.let { Color(it) } ?: Color.White, cornerRadius = CornerRadius(8.dp.toPx()))
    val line = ink(Color(0xFFC4C4C4))
    val step = size.width / 7f
    // Her line thickness, toned down for the small picture (Normal draws as before).
    val w = 0.5f + 0.5f * weight.coerceIn(0.3f, 5f)
    // Too small to draw a pattern (and a zero step would never finish the loops below).
    if (step < 2f) return@Canvas
    when (style) {
      PaperStyle.BLANK -> Unit
      PaperStyle.DOTS -> {
        var y = step
        while (y < size.height - step * 0.5f) {
          var x = step
          while (x < size.width - step * 0.5f) {
            drawCircle(line, 1.4.dp.toPx() * (0.6f + 0.4f * weight.coerceIn(0.3f, 3f)), Offset(x, y))
            x += step
          }
          y += step
        }
      }
      PaperStyle.GRID -> grid(step, ink(Color(0xFFDADADA)), 1f * w, both = true)
      PaperStyle.LINES -> grid(step * 1.4f, ink(Color(0xFFD2D2D2)), 1.2f * w, both = false)
      PaperStyle.ENGINEERING -> {
        grid(step / 2.5f, ink(Color(0xFFEDEDED)), 0.8f * w, both = true)
        grid(step * 2f, ink(Color(0xFFCFCFCF)), 1.2f * w, both = true)
      }
      PaperStyle.ISOMETRIC -> {
        val iso = ink(Color(0xFFDADADA))
        val h = step * 1.2f
        val t = 0.57735026f
        clipRect {
          var x = h
          while (x < size.width) {
            drawLine(iso, Offset(x, 0f), Offset(x, size.height), density * w)
            x += h
          }
          val side = h / 0.8660254f
          var k = -size.width * t
          while (k < size.height + size.width * t) {
            drawLine(iso, Offset(0f, k), Offset(size.width, k - size.width * t), density * w)
            drawLine(iso, Offset(0f, k), Offset(size.width, k + size.width * t), density * w)
            k += side
          }
        }
      }
      PaperStyle.CORNELL, PaperStyle.RULED, PaperStyle.CORNELL_RIGHT, PaperStyle.RULED_RIGHT -> {
        val ruled = ink(Color(0xFFDADADA))
        val strong = ink(Color(0xFFBDBDBD))
        val header = size.height * 0.2f
        val end = if (style.cornell) size.height * 0.74f else size.height
        fun across(f: Float) = if (style.mirrored) size.width * (1f - f) else size.width * f
        var y = header + step
        while (y < end - step * 0.4f) {
          drawLine(ruled, Offset(0f, y), Offset(size.width, y), density * w)
          y += step
        }
        drawLine(strong, Offset(0f, header), Offset(size.width, header),  1.3f * density * w)
        if (style.cornell) {
          drawLine(strong, Offset(across(0.3f), header), Offset(across(0.3f), end),  1.3f * density * w)
          drawLine(strong, Offset(0f, end), Offset(size.width, end),  1.3f * density * w)
        } else {
          drawLine(ink(Color(0xFFF0A0B4)), Offset(across(0.18f), 0f), Offset(across(0.18f), size.height), 1.2f * density * w)
        }
      }
    }
    drawRoundRect(c.line, cornerRadius = CornerRadius(8.dp.toPx()), style = Stroke(1.dp.toPx()))
  }
}

private fun DrawScope.grid(step: Float, color: Color, width: Float, both: Boolean) {
  // Stops half a step short of the edge: adding up the steps drifts, and a line landed right on the
  // swatch's edge (a stray bright line in dark mode).
  var y = step
  while (y < size.height - step * 0.5f) {
    drawLine(color, Offset(0f, y), Offset(size.width, y), width * density)
    y += step
  }
  if (both) {
    var x = step
    while (x < size.width - step * 0.5f) {
      drawLine(color, Offset(x, 0f), Offset(x, size.height), width * density)
      x += step
    }
  }
}

/** Dashed outline used for "add" affordances. */
fun DrawScope.dashedCircle(color: Color, radius: Float) {
  drawCircle(color, radius, style = Stroke(1.5f * density, pathEffect = PathEffect.dashPathEffect(floatArrayOf(4f * density, 3f * density))))
}
