package com.tali.notes.ui.components

import com.tali.notes.tr
import com.tali.notes.R
import androidx.compose.ui.graphics.graphicsLayer
import android.graphics.BitmapFactory
import android.text.format.DateUtils
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.tali.notes.theme.Figtree
import com.tali.notes.theme.Tali
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.ui.graphics.SolidColor

fun relativeTime(millis: Long): String {
  val now = System.currentTimeMillis()
  val diff = now - millis
  return when {
    diff < DateUtils.MINUTE_IN_MILLIS -> tr(R.string.just_now)
    diff < DateUtils.HOUR_IN_MILLIS -> tr(R.string.n_min_ago, diff / DateUtils.MINUTE_IN_MILLIS)
    diff < DateUtils.DAY_IN_MILLIS -> tr(R.string.n_h_ago, diff / DateUtils.HOUR_IN_MILLIS)
    diff < 2 * DateUtils.DAY_IN_MILLIS -> tr(R.string.yesterday)
    // In the app's language, not the device's (the owner, 8 Dec 2026).
    else -> com.tali.notes.appLocale().let { java.text.SimpleDateFormat(android.text.format.DateFormat.getBestDateTimePattern(it, "dMMM"), it) }.format(java.util.Date(millis))
  }
}

@Composable
fun rememberThumbnail(file: File, version: Long): ImageBitmap? {
  val bitmap by
    produceState<ImageBitmap?>(null, file, version) {
      value = withContext(Dispatchers.IO) { if (file.exists()) BitmapFactory.decodeFile(file.path)?.asImageBitmap() else null }
    }
  return bitmap
}

/** Floating toolbar surface: a soft white cloud with a pale belly, hairline edge and lilac shadow. */
@Composable
fun FloatingBar(modifier: Modifier = Modifier, crown: CloudCrown = CloudCrown.NONE, content: @Composable RowScope.() -> Unit) {
  Row(
    modifier.cloudSurface(22.dp, crown).padding(horizontal = 6.dp, vertical = 4.dp),
    verticalAlignment = Alignment.CenterVertically,
    content = content,
  )
}

/** A popover panel that drops below the toolbar. */
@Composable
fun Panel(modifier: Modifier = Modifier, content: @Composable () -> Unit) {
  Box(modifier.cloudSurface(22.dp, shadowDepth = 10.dp).padding(18.dp)) {
    content()
  }
}

/** The usual size of a [ToolButton]; a narrow phone's notebook top line makes them a little smaller to stay on one line. */
val LocalToolButtonSize = androidx.compose.runtime.compositionLocalOf { 44.dp }

/**
 * Round icon button with a pressed scale and optional selected tint. Inside a group of choices, pass
 * the group's [selection] and the highlight glides to it rather than appearing under it.
 */
@Composable
fun ToolButton(icon: ImageVector, label: String, selected: Boolean = false, enabled: Boolean = true, size: Dp = LocalToolButtonSize.current, blue: Boolean = false, selection: SlidingSelection? = null, onClick: () -> Unit) {
  val c = Tali.colors
  val interaction = remember { MutableInteractionSource() }
  val pressed by interaction.collectIsPressedAsState()
  val wash by animateColorAsState(if (selected && selection == null) (if (blue) c.blueSoft else c.accentSoft) else (if (blue) c.blueSoft else c.accentSoft).copy(alpha = 0f), tween(200), label = "wash")
  val tint by animateColorAsState(
    when {
      !enabled -> c.inkFaint.copy(alpha = 0.5f)
      selected -> if (blue) c.blue else c.accent
      else -> c.ink
    },
    tween(200),
    label = "tint",
  )
  Box(
    Modifier.then(if (selection != null) Modifier.slidingOption(selection, label) else Modifier)
      .size(size)
      .scale(if (pressed) 0.9f else 1f)
      .clip(RoundedCornerShape(14.dp))
      .background(wash)
      .clickable(interactionSource = interaction, indication = null, enabled = enabled, role = Role.Button, onClickLabel = label, onClick = onClick),
    contentAlignment = Alignment.Center,
  ) {
    Icon(icon, contentDescription = label, tint = tint, modifier = Modifier.size(22.dp))
  }
}

@Composable
fun SectionLabel(text: String, modifier: Modifier = Modifier) {
  Text(text.uppercase(), style = MaterialTheme.typography.labelSmall, color = Tali.colors.inkFaint, modifier = modifier)
}

@Composable
fun ToggleRow(label: String, checked: Boolean, onChange: (Boolean) -> Unit, modifier: Modifier = Modifier, detail: String? = null) {
  val c = Tali.colors
  Row(
    modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).clickable(role = Role.Switch) { onChange(!checked) }.padding(vertical = 6.dp, horizontal = 4.dp),
    verticalAlignment = Alignment.CenterVertically,
  ) {
    Column(Modifier.weight(1f)) {
      Text(label, style = MaterialTheme.typography.bodyMedium, color = c.ink)
      if (detail != null) Text(detail, style = MaterialTheme.typography.bodySmall, color = c.inkMuted)
    }
    Switch(
      checked = checked,
      onCheckedChange = onChange,
      colors = SwitchDefaults.colors(checkedTrackColor = c.accent, checkedThumbColor = c.onAccent, uncheckedTrackColor = c.sunken, uncheckedBorderColor = c.line),
    )
  }
}

/**
 * Segmented control for two to four options; the white pill glides to the chosen one. Each option
 * gets the room its label needs and the rest is shared out evenly, so a longer label ("System
 * default") stays on one line beside short ones. When they can't all fit on one line (a phone),
 * they go on as few rows as let every label show whole.
 */
@Composable
fun <T : Any> Segmented(options: List<T>, selected: T?, label: (T) -> String, onSelect: (T) -> Unit, modifier: Modifier = Modifier) {
  val c = Tali.colors
  val glide = rememberSlidingSelection()
  androidx.compose.ui.layout.Layout(
    content = { SegmentOptions(options, selected, label, onSelect, glide) },
    modifier = modifier.clip(RoundedCornerShape(12.dp)).background(c.sunken).slidingHighlight(glide, selected, SolidColor(c.surface), 10.dp, lift = true).padding(3.dp),
  ) { parts, constraints ->
    val gap = 3.dp.roundToPx()
    val needs = parts.map { it.maxIntrinsicWidth(constraints.maxHeight) }
    val bounded = constraints.hasBoundedWidth
    // As few rows as let every label show whole (a narrow phone: two rows of two, not "B…").
    fun rowsOf(perRow: Int) = parts.indices.chunked(perRow.coerceAtLeast(1))
    fun fits(rows: List<List<Int>>) = rows.all { r -> r.sumOf { needs[it] } + gap * (r.size - 1) <= constraints.maxWidth }
    val rows = if (!bounded) rowsOf(parts.size) else (parts.size downTo 1).map { rowsOf(it) }.firstOrNull { fits(it) } ?: rowsOf(1)
    val full = if (bounded) constraints.maxWidth else rows.maxOf { r -> r.sumOf { needs[it] } + gap * (r.size - 1) }
    val widths = IntArray(parts.size)
    rows.forEach { r ->
      val room = full - gap * (r.size - 1)
      val total = r.sumOf { needs[it] }
      // Each option gets what its label needs and the rest is shared out evenly; squeezed only when even one per row doesn't fit.
      r.forEach { i -> widths[i] = if (total <= room) needs[i] + (room - total) / r.size else (needs[i].toLong() * room / total.coerceAtLeast(1)).toInt() }
    }
    val rowH = rows.map { r -> r.maxOf { parts[it].minIntrinsicHeight(widths[it]) } }
    val placed = parts.mapIndexed { i, m -> m.measure(androidx.compose.ui.unit.Constraints.fixed(widths[i].coerceAtLeast(0), rowH[rows.indexOfFirst { i in it }])) }
    val h = rowH.sum() + gap * (rows.size - 1)
    val w = (rows.maxOf { r -> r.sumOf { widths[it] } + gap * (r.size - 1) }).coerceIn(constraints.minWidth, constraints.maxWidth)
    layout(w, h.coerceIn(constraints.minHeight, constraints.maxHeight)) {
      var y = 0
      rows.forEachIndexed { k, r ->
        var x = 0
        r.forEach { i -> placed[i].placeRelative(x, y); x += placed[i].width + gap }
        y += rowH[k] + gap
      }
    }
  }
}

@Composable
private fun <T : Any> SegmentOptions(options: List<T>, selected: T?, label: (T) -> String, onSelect: (T) -> Unit, glide: SlidingSelection) {
  val c = Tali.colors
  options.forEach { o ->
    val ink by animateColorAsState(if (o == selected) c.ink else c.inkMuted, tween(220), label = "segment")
    Box(
      Modifier
        .slidingOption(glide, o)
        .clip(RoundedCornerShape(10.dp))
        // No ripple: the gliding pill is the feedback, and a grey flash under it looks muddy.
        .clickable(interactionSource = null, indication = null, role = Role.RadioButton) { onSelect(o) }
        .padding(vertical = 8.dp, horizontal = 6.dp),
      contentAlignment = Alignment.Center,
    ) {
      Text(label(o), style = MaterialTheme.typography.labelLarge, color = ink, maxLines = 1, overflow = TextOverflow.Ellipsis, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
    }
  }
}

/**
 * A row of buttons, as at the bottom of a card. Every button keeps its full size. When they all fit
 * side by side they're laid out by [horizontalArrangement] (a `Modifier.weight` item, such as a
 * spacer or a line of text, takes what's left). When they don't (a phone, a large text size, a long
 * translation) they go onto as many lines as they need, and every line fills the whole width, its
 * buttons sharing it, so the lines line up at both edges and read as one set (the owner, 17 Dec
 * 2026: lines lined up on their own each started somewhere else). A weighted item then takes a line
 * of its own, or none if it has nothing to show (a spacer). A plain Row squeezed the last button
 * down to an empty pill.
 */
@Composable
fun ButtonRow(
  modifier: Modifier = Modifier,
  horizontalArrangement: Arrangement.Horizontal = Arrangement.spacedBy(10.dp, Alignment.End),
  verticalAlignment: Alignment.Vertical = Alignment.CenterVertically,
  content: @Composable ButtonRowScope.() -> Unit,
) {
  val lineGap = 8.dp
  androidx.compose.ui.layout.Layout({ ButtonRowScope.content() }, modifier) { measurables, constraints ->
    val gap = horizontalArrangement.spacing.roundToPx()
    val weights = measurables.map { (it.parentData as? ButtonWeight)?.weight ?: 0f }
    val bounded = constraints.hasBoundedWidth
    val most = if (bounded) constraints.maxWidth else Int.MAX_VALUE
    val loose = constraints.copy(minWidth = 0, minHeight = 0)
    // Each button at its own size; weighted items only for whether they fit.
    val natural = measurables.mapIndexed { i, m -> if (weights[i] > 0f) 0 else m.maxIntrinsicWidth(constraints.maxHeight.coerceAtMost(10_000)) }
    val shown = measurables.indices.filter { weights[it] == 0f }
    val together = shown.sumOf { natural[it] } + gap * (measurables.size - 1).coerceAtLeast(0)
    if (!bounded || together <= most) {
      // One line, as a Row.
      val fixed = measurables.indices.associateWith { i -> if (weights[i] > 0f) null else measurables[i].measure(loose) }
      val used = fixed.values.sumOf { it?.width ?: 0 } + gap * (measurables.size - 1).coerceAtLeast(0)
      val totalWeight = weights.sum()
      val width = if (totalWeight > 0f && bounded) most else maxOf(constraints.minWidth, used.coerceAtMost(most))
      val left = (width - used).coerceAtLeast(0)
      val placeables = measurables.indices.map { i ->
        fixed[i] ?: measurables[i].measure(loose.copy(minWidth = 0, maxWidth = (left * weights[i] / totalWeight).toInt()).let { it.copy(minWidth = it.maxWidth) })
      }
      val height = maxOf(constraints.minHeight, placeables.maxOfOrNull { it.height } ?: 0)
      val xs = IntArray(placeables.size)
      with(horizontalArrangement) { arrange(width, placeables.map { it.width }.toIntArray(), layoutDirection, xs) }
      layout(width, height) {
        placeables.forEachIndexed { i, pl -> pl.place(xs[i], verticalAlignment.align(pl.height, height)) }
      }
    } else {
      // Lines that each fill the width. A weighted item with something in it gets a line of its own.
      val lines = mutableListOf<List<Int>>()
      var line = mutableListOf<Int>()
      var lineWidth = 0
      for (i in measurables.indices) {
        if (weights[i] > 0f) {
          if (measurables[i].maxIntrinsicWidth(10_000) == 0) continue
          if (line.isNotEmpty()) lines += line
          lines += listOf(i)
          line = mutableListOf(); lineWidth = 0
          continue
        }
        val w = natural[i].coerceAtMost(most)
        if (line.isNotEmpty() && lineWidth + gap + w > most) {
          lines += line
          line = mutableListOf(); lineWidth = 0
        }
        lineWidth += (if (line.isEmpty()) 0 else gap) + w
        line += i
      }
      if (line.isNotEmpty()) lines += line
      val rowGap = lineGap.roundToPx()
      val placed = lines.map { l ->
        val own = l.sumOf { if (weights[it] > 0f) 0 else natural[it].coerceAtMost(most) }
        val spare = (most - own - gap * (l.size - 1)).coerceAtLeast(0)
        var given = 0
        l.mapIndexed { k, i ->
          // The spare room shared out evenly (the last one takes what rounding left), so the line ends at the far edge.
          val extra = if (k == l.lastIndex) spare - given else spare / l.size
          given += extra
          val w = if (weights[i] > 0f) most else natural[i].coerceAtMost(most) + extra
          measurables[i].measure(loose.copy(minWidth = w, maxWidth = w))
        }
      }
      val heights = placed.map { l -> l.maxOf { it.height } }
      val height = maxOf(constraints.minHeight, heights.sum() + rowGap * (placed.size - 1).coerceAtLeast(0))
      layout(most, height) {
        var y = 0
        placed.forEachIndexed { n, l ->
          var x = 0
          l.forEach { pl ->
            pl.placeRelative(x, y + verticalAlignment.align(pl.height, heights[n]))
            x += pl.width + gap
          }
          y += heights[n] + rowGap
        }
      }
    }
  }
}

/** What a [ButtonRow]'s items can ask for: a share of the room left on its line. */
object ButtonRowScope {
  fun Modifier.weight(weight: Float): Modifier = this.then(ButtonWeight(weight))
}

private class ButtonWeight(val weight: Float) : androidx.compose.ui.layout.ParentDataModifier {
  override fun androidx.compose.ui.unit.Density.modifyParentData(parentData: Any?): Any = this@ButtonWeight
}

@Composable
fun PrimaryButton(text: String, icon: ImageVector? = null, modifier: Modifier = Modifier, side: Dp = 20.dp, onClick: () -> Unit) {
  val c = Tali.colors
  val interaction = remember { MutableInteractionSource() }
  val pressed by interaction.collectIsPressedAsState()
  Row(
    modifier
      .scale(if (pressed) 0.97f else 1f)
      .height(48.dp)
      .clip(RoundedCornerShape(16.dp))
      .background(c.accentBrush)
      .clickable(interactionSource = interaction, indication = null, role = Role.Button, onClick = onClick)
      .padding(horizontal = side),
    verticalAlignment = Alignment.CenterVertically,
    horizontalArrangement = Arrangement.Center,
  ) {
    if (icon != null) {
      Icon(icon, null, tint = c.onAccent, modifier = Modifier.size(20.dp))
      Spacer(Modifier.width(8.dp))
    }
    Text(text, style = MaterialTheme.typography.labelLarge, color = c.onAccent)
  }
}

/** [orElse]: another word this button turns into; it's always wide enough for both, so nothing beside it moves. */
@Composable
fun QuietButton(text: String, modifier: Modifier = Modifier, color: Color = Tali.colors.ink, side: Dp = 18.dp, orElse: String? = null, onClick: () -> Unit) {
  val c = Tali.colors
  // A soft lilac pill (a faint wash of its own colour for a warning like Delete), no outline: a thin
  // grey border all but vanished on the sky and on white cards. It presses in like the main button.
  val interaction = remember { MutableInteractionSource() }
  val pressed by interaction.collectIsPressedAsState()
  val scale by androidx.compose.animation.core.animateFloatAsState(if (pressed) 0.96f else 1f, androidx.compose.animation.core.tween(if (pressed) 90 else 160), label = "quietPress")
  // In light mode a touch deeper than the plain soft accent, which read too faint on the pale sky.
  val wash = if (color == c.ink) (if (c.isDark) c.accentSoft else androidx.compose.ui.graphics.lerp(c.accentSoft, c.accent, 0.12f)) else color.copy(alpha = if (c.isDark) 0.12f else 0.15f)
  Box(
    modifier
      .graphicsLayer { scaleX = scale; scaleY = scale }
      .height(44.dp)
      .clip(RoundedCornerShape(14.dp))
      .background(wash)
      .clickable(interactionSource = interaction, indication = null, role = Role.Button, onClick = onClick)
      .padding(horizontal = side),
    contentAlignment = Alignment.Center,
  ) {
    if (orElse != null) Text(orElse, style = MaterialTheme.typography.labelLarge, maxLines = 1, modifier = Modifier.graphicsLayer { alpha = 0f }.clearAndSetSemantics {})
    Text(text, style = MaterialTheme.typography.labelLarge, color = if (color == c.ink) c.accent else color)
  }
}

/**
 * A colour to pick. In a row of colours, pass the row's [selection] (hosted with [colorRing]) and the
 * ring glides between them; on its own it draws its own ring.
 */
@Composable
fun ColorDot(color: Color, selected: Boolean, size: Dp = 30.dp, selection: SlidingSelection? = null, onLongClick: (() -> Unit)? = null, onClick: () -> Unit) {
  val c = Tali.colors
  Box(
    Modifier.then(if (selection != null) Modifier.slidingOption(selection, color) else Modifier)
      .size(size + 8.dp)
      .clip(CircleShape)
      .then(if (selected && selection == null) Modifier.border(2.dp, c.accent, CircleShape) else Modifier)
      .then(
        if (selection != null) Modifier.combinedClickable(interactionSource = null, indication = null, role = Role.RadioButton, onClick = onClick, onLongClick = onLongClick)
        else Modifier.combinedClickableCompat(onClick, onLongClick)
      )
      .padding(4.dp)
      .clip(CircleShape)
      .background(color)
      .border(1.dp, if (c.isDark) Color(0x59FFFFFF) else Color(0x22000000), CircleShape) // a dark ink still shows on a dark bar
  )
}

/** Hosts the gliding ring for a row of [ColorDot]s; [selected] is the chosen colour. */
@Composable
fun Modifier.colorRing(selection: SlidingSelection, selected: Color?, color: Color = Tali.colors.accent, width: Dp = 2.dp, popIn: Boolean = true): Modifier =
  slidingHighlight(selection, selected, SolidColor(color), corner = 100.dp, ring = width, popIn = popIn)

/**
 * The divider under the library title: an architect's scale ruler, with minor ticks and numbered
 * centimetres, as a quiet nod to civil engineering drawings.
 */
@Composable
fun RulerDivider(modifier: Modifier = Modifier) {
  val c = Tali.colors
  val measurer = rememberTextMeasurer()
  val labelStyle = MaterialTheme.typography.labelSmall.copy(fontFamily = Figtree, fontSize = 9.sp, color = c.inkFaint)
  Canvas(modifier.fillMaxWidth().height(22.dp)) {
    val mm = 6.3f * density / 1.6f
    val baseY = size.height - 1f
    drawLine(c.line, Offset(0f, baseY), Offset(size.width, baseY), 1f * density)
    var i = 0
    var x = 0f
    while (x <= size.width) {
      val h = when {
        i % 10 == 0 -> 9f
        i % 5 == 0 -> 6f
        else -> 3.5f
      } * density
      drawLine(if (i % 10 == 0) c.blue.copy(alpha = 0.55f) else c.line, Offset(x, baseY), Offset(x, baseY - h), 1f * density)
      if (i % 10 == 0 && i > 0) drawText(measurer, (i / 10).toString(), Offset(x + 3f * density, 0f), labelStyle)
      i++
      x += mm
    }
  }
}

fun Modifier.combinedClickableCompat(onClick: () -> Unit, onLongClick: (() -> Unit)?): Modifier =
  combinedClickable(onClick = onClick, onLongClick = onLongClick)

/**
 * One line of text that shrinks (down to [minScale] of its size) rather than cut off when it's too
 * wide, then ends with "…" if it still doesn't fit: for big headings, whose words are longer in some
 * languages ("Todos los cuadernos").
 */
@Composable
fun FitText(text: String, style: androidx.compose.ui.text.TextStyle, color: Color, modifier: Modifier = Modifier, minScale: Float = 0.62f) {
  val measurer = rememberTextMeasurer()
  androidx.compose.foundation.layout.BoxWithConstraints(modifier) {
    val room = constraints.maxWidth
    val fitted =
      remember(text, style, room) {
        var scale = 1f
        var s = style
        while (room != androidx.compose.ui.unit.Constraints.Infinity && scale > minScale && measurer.measure(text, s, maxLines = 1, softWrap = false).size.width > room) {
          scale -= 0.04f
          s = style.copy(fontSize = style.fontSize * scale, lineHeight = style.lineHeight * scale)
        }
        s
      }
    Text(text, style = fitted, color = color, maxLines = 1, overflow = TextOverflow.Ellipsis)
  }
}
