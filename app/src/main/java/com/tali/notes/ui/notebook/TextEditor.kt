package com.tali.notes.ui.notebook

import androidx.compose.ui.res.stringResource
import com.tali.notes.R
import androidx.compose.material.icons.outlined.OpenWith

import androidx.compose.ui.layout.layout

import androidx.compose.foundation.border

import androidx.compose.material3.Icon

import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.outlined.OpenInFull
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.handwriting.handwritingDetector
import androidx.compose.foundation.text.handwriting.handwritingHandler
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.unit.dp
import com.tali.notes.canvas.NoteCanvasView
import com.tali.notes.canvas.TextEdit
import com.tali.notes.ink.Brushes
import com.tali.notes.model.TextItem
import com.tali.notes.theme.Tali
import com.tali.notes.ui.components.CloudCrown
import com.tali.notes.ui.components.ColorDot
import com.tali.notes.ui.components.FloatingBar
import com.tali.notes.ui.components.ToolButton
import kotlin.math.roundToInt
import com.tali.notes.ui.components.colorRing
import com.tali.notes.ui.components.rememberSlidingSelection

/**
 * Typing on the page: a text box laid exactly over the text block (it follows the page when it
 * scrolls or zooms), with a small bar above it for size, colour, delete and done.
 *
 * It acts like a text box: the box has its own size, set by the dots on its sides and the chip at
 * its corner (the text wraps at its width; the box grows if the text needs more room), apart from
 * the text's size (A− / A+). Dragging its frame or the move chip moves it, anywhere, on or off the
 * paper. Tapping elsewhere finishes; tapping another text box opens that one.
 */
@Composable
fun TextEditorOverlay(
  edit: TextEdit,
  canvas: NoteCanvasView,
  cameraTick: Int,
  colors: List<Int>,
  darkPaper: Boolean,
  onChange: (TextEdit) -> Unit,
  onDone: (String) -> Unit,
) {
  val c = Tali.colors
  // The frame and dots lie on the page itself: they go by the paper.
  val onPage = com.tali.notes.theme.pageColors(darkPaper)
  val density = LocalDensity.current
  var value by remember(edit.id) { mutableStateOf(TextFieldValue(edit.text, TextRange(edit.text.length))) }
  val focus = remember { FocusRequester() }
  val keyboard = LocalSoftwareKeyboardController.current
  // A new box opens for typing; an existing one is first just picked up (to move or size it), and
  // a second tap on it brings the keyboard.
  var typing by remember(edit.id) { mutableStateOf(edit.id == null) }
  LaunchedEffect(edit.id, typing) {
    if (typing) {
      // Picked up first and moved, it may now be where the keyboard comes: bring it into view.
      if (edit.id != null) canvas.runSafely { showForTyping(edit.origin.y, edit.fontSize * TextItem.LINE) }
      focus.requestFocus()
      keyboard?.show()
    }
  }
  // Read on every camera move (the tick changes), so the field stays over its block.
  val scale = if (cameraTick >= 0) canvas.pixelsPerUnit else 1f
  // How tall the typed text is, in screen pixels.
  var textHeight by remember(edit.id) { androidx.compose.runtime.mutableIntStateOf(0) }
  // Where the words are across the field (screen pixels from its text's left edge). A box she
  // hasn't sized wraps them: it grows with what she types, up to its width, then the text wraps.
  var wordsLeft by remember(edit.id) { androidx.compose.runtime.mutableFloatStateOf(0f) }
  var wordsRight by remember(edit.id) { androidx.compose.runtime.mutableFloatStateOf(-1f) }
  var multiLine by remember(edit.id) { mutableStateOf(false) }
  // Drags outlive recompositions: they work on the box as it is now.
  val editNow by androidx.compose.runtime.rememberUpdatedState(edit)
  val onChangeNow by androidx.compose.runtime.rememberUpdatedState(onChange)
  val scaleNow: () -> Float = { canvas.pixelsPerUnit }
  // The box's content height in world units: what she set, or the text's own if that's taller.
  val contentNow: (TextEdit) -> Float = { e -> maxOf(e.height, textHeight / scaleNow(), e.fontSize * TextItem.LINE) }
  val at = canvas.screenOf(edit.origin)
  val pad = with(density) { 6.dp.toPx() }
  val w = edit.width * scale
  // The smallest box: about one letter wide, so an empty box still shows where she's typing. A new
  // box stays a line to write on while it's open, typed in or not (the owner, 10 Dec 2026), and hugs her words once put down.
  val least = if (edit.id == null && !edit.sized) minOf(edit.width * scale, edit.fontSize * scale * LINE_LETTERS) else edit.fontSize * scale * 0.9f
  // The box keeps its top-left corner whatever the language: Hebrew lined up on the right of the
  // field moved it across as she typed (the owner, 2 Dec 2026). One line is set from the left (the
  // box hugs it, so the page draws it in the same place); wrapped lines reach the right edge.
  val fitLeft = 0f
  val ready = edit.sized || wordsRight >= 0f || value.text.isEmpty()
  val fitWidth = if (edit.sized) w else wordsRight.coerceIn(least, maxOf(least, w))
  // The box as she sees and sizes it: an unsized one is taken to its words when she starts sizing it.
  val latest by androidx.compose.runtime.rememberUpdatedState(
    if (edit.sized) edit else edit.copy(origin = com.tali.notes.geometry.Pt(edit.origin.x + fitLeft / scale, edit.origin.y), width = (fitWidth / scale).coerceAtLeast(MIN_TEXT_WIDTH))
  )
  val minH = edit.height * scale
  val fontSp = with(density) { (edit.fontSize * scale).toSp() }
  val lineSp = with(density) { (edit.fontSize * scale * TextItem.LINE).toSp() }
  // Just touched (picked up, nothing changed yet): the page goes on drawing the text, so it doesn't
  // move by a hair, and the field's own copy stays invisible. Once she types, moves, sizes or
  // recolours it, the field's text takes over (the owner, 2 Dec 2026: the words jumped on a touch).
  val first = remember(edit.id) { edit }
  // Touched or only moved: the page draws the words (where they're being carried), so they never
  // change by a hair until she types, sizes or recolours the box.
  val untouched = edit.id != null && !typing && edit.copy(origin = first.origin) == first
  androidx.compose.runtime.SideEffect { canvas.runSafely { showTextUnderEditor(edit.id, untouched, com.tali.notes.geometry.Pt(edit.origin.x - first.origin.x, edit.origin.y - first.origin.y)) } }
  val ink = if (untouched) Color.Transparent else Color(if (darkPaper) Brushes.onDarkPaper(edit.color) else edit.color)
  val textNow by androidx.compose.runtime.rememberUpdatedState(value.text)
  val onDoneNow by androidx.compose.runtime.rememberUpdatedState(onDone)
  val finish = {
    keyboard?.hide()
    onDoneNow(textNow)
  }
  androidx.activity.compose.BackHandler(onBack = finish)
  val fieldLeft = at.x - pad
  val fieldW = w + 2 * pad
  val boxLeft = fieldLeft + fitLeft
  val boxTop = at.y - pad
  val boxW = fitWidth + 2 * pad
  val boxH = maxOf(textHeight.toFloat(), minH, edit.fontSize * scale * TextItem.LINE) + 2 * pad
  Box(
    Modifier.fillMaxSize()
      // Unseen until it's laid out with its words measured: its first frame was about two letters
      // wide, then jumped to the box (the owner's video, 2 Dec 2026). The page draws the words meanwhile.
      .graphicsLayer { alpha = if (ready) 1f else 0f }
      // Fingers dragging or pinching over it move the page under the box, as on the iPad (it used to
      // lock the page while the box was open).
      .pointerInput(canvas) {
        detectTransformGestures { centroid, pan, zoom, _ ->
          canvas.runSafely { moveBy(pan.x, pan.y, zoom, centroid.x, centroid.y) }
        }
      }
      .pointerInput(canvas) {
      detectTapGestures { tap ->
        finish()
        // Tapping another text box goes straight on to that one.
        canvas.runSafely { textAt(worldOf(tap.x, tap.y))?.let { editText(it.id) } }
      }
    }
  ) {
    // Round the box while typing: the pen writing there is handwriting turned into text (the
    // owner, 10 Dec 2026: it drew on the page, or made a new box), and a finger tap is a tap away.
    if (typing) {
      val padX = with(density) { 24.dp.toPx() }
      val padY = with(density) { 40.dp.toPx() }
      Box(
        Modifier.placedAt({ boxLeft - padX }, { boxTop - padY })
          .size(with(density) { (maxOf(boxW, fieldW) + 2 * padX).toDp() }, with(density) { (boxH + 2 * padY).toDp() })
          .pointerInput(canvas) {
            detectTapGestures { tap ->
              finish()
              canvas.runSafely { textAt(worldOf(tap.x + boxLeft - padX, tap.y + boxTop - padY))?.let { editText(it.id) } }
            }
          }
          .handwritingDetector { focus.requestFocus() }
      )
    }
    // Its frame: a band round the box that moves it (the text inside is for typing).
    val band = with(density) { 14.dp.toPx() }
    Box(
      Modifier.placedAt({ boxLeft - band }, { boxTop - band })
        .size(with(density) { (boxW + 2 * band).toDp() }, with(density) { (boxH + 2 * band).toDp() })
        .moves(latest = { editNow }, scale = scaleNow, change = { onChangeNow(it) })
        .then(if (typing) Modifier.handwritingDetector { focus.requestFocus() } else Modifier)
    )
    BasicTextField(
      value,
      { value = it },
      // Laid out as the page lays it out (`TextItem.layoutFor`), so the text doesn't move when the box
      // is touched: each line's extra height below its letters (the page's line spacing adds it
      // there; Compose's default shared it above and below, a pixel or more lower), no font padding.
      textStyle = TextStyle(
        color = ink,
        fontSize = fontSp,
        lineHeight = lineSp,
        fontFamily = FontFamily.SansSerif,
        textDirection = androidx.compose.ui.text.style.TextDirection.Content,
        textAlign = if (!edit.sized && !multiLine) androidx.compose.ui.text.style.TextAlign.Left else androidx.compose.ui.text.style.TextAlign.Unspecified,
        lineHeightStyle = androidx.compose.ui.text.style.LineHeightStyle(androidx.compose.ui.text.style.LineHeightStyle.Alignment.Top, androidx.compose.ui.text.style.LineHeightStyle.Trim.None),
        platformStyle = androidx.compose.ui.text.PlatformTextStyle(includeFontPadding = false),
      ),
      cursorBrush = SolidColor(onPage.accent),
      onTextLayout = { r ->
        textHeight = kotlin.math.ceil(r.multiParagraph.height).toInt()
        var l = Float.MAX_VALUE
        var rt = -Float.MAX_VALUE
        for (i in 0 until r.lineCount) {
          if (r.getLineEnd(i) == r.getLineStart(i)) continue
          l = minOf(l, r.getLineLeft(i))
          rt = maxOf(rt, r.getLineRight(i))
        }
        if (l > rt) {
          // Nothing typed yet: the box sits at its top-left corner, whatever the language.
          l = 0f
          rt = 0f
        }
        multiLine = r.lineCount > 1
        wordsLeft = l
        wordsRight = rt
      },
      modifier =
        Modifier.placedAt({ fieldLeft }, { boxTop })
          .width(with(density) { fieldW.toDp() })
          .height(with(density) { boxH.toDp() })
          .drawBehind {
            drawRoundRect(
              onPage.accent.copy(alpha = 0.55f),
              topLeft = Offset(boxLeft - fieldLeft, 0f),
              size = Size(boxW, size.height),
              cornerRadius = CornerRadius(8.dp.toPx()),
              style = Stroke(width = 1.5.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(6.dp.toPx(), 5.dp.toPx()))),
            )
          }
          .padding(6.dp)
          .focusRequester(focus)
          .handwritingHandler(),
      readOnly = !typing,
    )
    // The field is as wide as the text may grow; past the box round the words it's the page, and a
    // tap there finishes like any tap away.
    if (!edit.sized) {
      val away: Modifier = Modifier.pointerInput(canvas) {
        detectTapGestures { tap ->
          finish()
          canvas.runSafely { textAt(worldOf(tap.x, tap.y))?.let { editText(it.id) } }
        }
      }
      val write = if (typing) Modifier.handwritingDetector { focus.requestFocus() } else Modifier
      if (boxLeft > fieldLeft + 1f) Box(Modifier.placedAt({ fieldLeft }, { boxTop }).size(with(density) { (boxLeft - fieldLeft).toDp() }, with(density) { boxH.toDp() }).then(away).then(write))
      if (fieldLeft + fieldW > boxLeft + boxW + 1f) Box(Modifier.placedAt({ boxLeft + boxW }, { boxTop }).size(with(density) { (fieldLeft + fieldW - boxLeft - boxW).toDp() }, with(density) { boxH.toDp() }).then(away).then(write))
    }
    // Picked up, not yet typing: the whole box moves when dragged, and a tap starts typing.
    if (!typing) {
      Box(
        Modifier.placedAt({ boxLeft }, { boxTop })
          .size(with(density) { boxW.toDp() }, with(density) { boxH.toDp() })
          .moves(latest = { editNow }, scale = scaleNow, change = { onChangeNow(it) }, onTap = { typing = true })
      )
    }
    // Sizing the box, like a rectangle: a dot in the middle of each side moves that side (left and
    // right set the width, top and bottom the height), the opposite side staying put; the chip at the
    // corner moves the corner. The text keeps its size. In world units, so it's the same at any zoom.
    SideDot(onPage.accent, boxLeft, boxTop + boxH / 2, { latest }, onChangeNow) { start, d ->
      val nw = (start.width - d.x / scaleNow()).coerceIn(MIN_TEXT_WIDTH, MAX_TEXT_WIDTH)
      start.copy(width = nw, origin = com.tali.notes.geometry.Pt(start.origin.x + (start.width - nw), start.origin.y), sized = true)
    }
    SideDot(onPage.accent, boxLeft + boxW, boxTop + boxH / 2, { latest }, onChangeNow) { start, d ->
      start.copy(width = (start.width + d.x / scaleNow()).coerceIn(MIN_TEXT_WIDTH, MAX_TEXT_WIDTH), sized = true)
    }
    SideDot(onPage.accent, boxLeft + boxW / 2, boxTop, { latest }, onChangeNow) { start, d ->
      val was = contentNow(start)
      // Never smaller than the text in it: the bottom stays where it was.
      val now = (was - d.y / scaleNow()).coerceIn(textHeight / scaleNow(), MAX_TEXT_HEIGHT)
      start.copy(height = now, origin = com.tali.notes.geometry.Pt(start.origin.x, start.origin.y + (was - now)), sized = true)
    }
    SideDot(onPage.accent, boxLeft + boxW / 2, boxTop + boxH, { latest }, onChangeNow) { start, d ->
      start.copy(height = (contentNow(start) + d.y / scaleNow()).coerceIn(0f, MAX_TEXT_HEIGHT), sized = true)
    }
    val chip = with(density) { 30.dp.toPx() }
    val chipGap = with(density) { 10.dp.toPx() }
    // The resize chip at the bottom-right corner: the corner follows the finger.
    EditorChip(Icons.Outlined.OpenInFull, stringResource(R.string.resize_the_text_box), { boxLeft + boxW + chipGap - chip / 2 }, { boxTop + boxH + chipGap - chip / 2 }, rotate = 90f) {
      var total = Offset.Zero
      var start = latest
      var startContent = 0f
      detectDragGestures(
        onDragStart = {
          total = Offset.Zero
          start = latest
          startContent = contentNow(start)
        }
      ) { change, delta ->
        change.consume()
        total += delta
        val k = scaleNow()
        onChangeNow(start.copy(width = (start.width + total.x / k).coerceIn(MIN_TEXT_WIDTH, MAX_TEXT_WIDTH), height = (startContent + total.y / k).coerceIn(0f, MAX_TEXT_HEIGHT), sized = true))
      }
    }
    // The move chip at the bottom-left corner: drags the whole box.
    EditorChip(Icons.Outlined.OpenWith, stringResource(R.string.move_the_text_box), { boxLeft - chipGap - chip / 2 }, { boxTop + boxH + chipGap - chip / 2 }) {
      var start = editNow
      var total = Offset.Zero
      detectDragGestures(onDragStart = {
        start = editNow
        total = Offset.Zero
      }) { change, delta ->
        change.consume()
        total += delta
        val k = scaleNow()
        onChangeNow(start.copy(origin = com.tali.notes.geometry.Pt(start.origin.x + total.x / k, start.origin.y + total.y / k)))
      }
    }
    // The bar sits just above the box, or below the toolbars if the box is near the top.
    val barY = with(density) { (boxTop - 60.dp.toPx()).coerceAtLeast(84.dp.toPx()) }
    Box(Modifier.placedInside({ boxLeft }, { barY }, with(density) { 8.dp.toPx() }).clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) {}) {
      FloatingBar(Modifier.height(48.dp), crown = CloudCrown.NONE) {
        SizeButton("A−") { onChange(edit.copy(fontSize = (edit.fontSize / 1.15f).coerceAtLeast(MIN_TEXT_SIZE))) }
        SizeButton("A+") { onChange(edit.copy(fontSize = (edit.fontSize * 1.15f).coerceAtMost(MAX_TEXT_SIZE))) }
        Box(Modifier.padding(horizontal = 6.dp).width(1.dp).height(24.dp).background(c.line))
        val ring = rememberSlidingSelection()
        // There from the first frame, with the bar (it popped in a moment later, the owner's video).
        Row(Modifier.colorRing(ring, Color(edit.color), popIn = false), verticalAlignment = Alignment.CenterVertically) {
          colors.take(6).forEach { col -> ColorDot(Color(col), selected = col == edit.color, size = 24.dp, selection = ring) { onChange(edit.copy(color = col)) } }
        }
        Box(Modifier.padding(horizontal = 6.dp).width(1.dp).height(24.dp).background(c.line))
        ToolButton(com.tali.notes.ui.components.TaliIcons.Trash, stringResource(R.string.delete_text)) {
          keyboard?.hide()
          onDone("")
        }
        ToolButton(Icons.Outlined.Check, stringResource(R.string.done), onClick = finish)
      }
    }
  }
}

/**
 * Places this at [x], [y] (screen pixels, read at placement) at its own size, even past the
 * screen's edges: a box partly off screen keeps its width instead of being squeezed.
 */
private fun Modifier.placedAt(x: () -> Float, y: () -> Float) =
  layout { m, cs ->
    val p = m.measure(androidx.compose.ui.unit.Constraints())
    layout(cs.maxWidth, cs.maxHeight) { p.place(x().roundToInt(), y().roundToInt()) }
  }

/** Places this at [x], [y] like [placedAt], but kept [margin] inside the screen's sides (the bar of a box by the right edge). */
private fun Modifier.placedInside(x: () -> Float, y: () -> Float, margin: Float) =
  layout { m, cs ->
    val p = m.measure(androidx.compose.ui.unit.Constraints())
    layout(cs.maxWidth, cs.maxHeight) { p.place(x().coerceAtMost(cs.maxWidth - p.width - margin).coerceAtLeast(margin).roundToInt(), y().roundToInt()) }
  }

/** Dragging this moves the text box. */
private fun Modifier.moves(latest: () -> TextEdit, scale: () -> Float, change: (TextEdit) -> Unit, onTap: () -> Unit = {}) =
  pointerInput(Unit) { detectTapGestures { onTap() } }.pointerInput(Unit) {
    var start = latest()
    var total = Offset.Zero
    detectDragGestures(onDragStart = {
      start = latest()
      total = Offset.Zero
    }) { ch, delta ->
      ch.consume()
      total += delta
      val k = scale()
      change(start.copy(origin = com.tali.notes.geometry.Pt(start.origin.x + total.x / k, start.origin.y + total.y / k)))
    }
  }

/** A round white chip by the box's corner, with its own drag. */
@Composable
private fun EditorChip(icon: androidx.compose.ui.graphics.vector.ImageVector, label: String, x: () -> Float, y: () -> Float, rotate: Float = 0f, drag: suspend androidx.compose.ui.input.pointer.PointerInputScope.() -> Unit) {
  val c = Tali.colors
  Box(
    Modifier.placedAt(x, y)
      .size(30.dp)
      .pointerInput(Unit) { detectTapGestures { } }
      .pointerInput(Unit, drag)
      .graphicsLayer {
        shadowElevation = 3.dp.toPx()
        shape = CircleShape
        clip = true
      }
      .background(c.surface),
    contentAlignment = Alignment.Center,
  ) {
    Icon(icon, label, tint = c.accent, modifier = Modifier.size(16.dp).graphicsLayer { rotationZ = rotate })
  }
}

/**
 * A side dot of the text box at [x], [y] (screen pixels): dragging it reshapes the box from how
 * it was when the drag began ([resize] gets that and how far the finger has gone).
 */
@Composable
private fun SideDot(accent: Color, x: Float, y: Float, latest: () -> TextEdit, change: (TextEdit) -> Unit, resize: (start: TextEdit, moved: Offset) -> TextEdit) {
  val c = Tali.colors
  val xs by androidx.compose.runtime.rememberUpdatedState(x)
  val ys by androidx.compose.runtime.rememberUpdatedState(y)
  val half = with(LocalDensity.current) { 16.dp.toPx() }
  Box(
    Modifier.placedAt({ xs - half }, { ys - half })
      .size(32.dp)
      .pointerInput(Unit) { detectTapGestures { } }
      .pointerInput(Unit) {
        var total = Offset.Zero
        var start: TextEdit? = null
        detectDragGestures(onDragStart = {
          total = Offset.Zero
          start = latest()
        }) { ch, delta ->
          ch.consume()
          total += delta
          start?.let { change(resize(it, total)) }
        }
      },
    contentAlignment = Alignment.Center,
  ) {
    Box(Modifier.size(13.dp).clip(CircleShape).background(Color.White).border(2.dp, accent, CircleShape))
  }
}

@Composable
private fun SizeButton(label: String, onClick: () -> Unit) {
  val c = Tali.colors
  Box(Modifier.size(40.dp).clip(RoundedCornerShape(12.dp)).clickable(onClickLabel = if (label == "A+") stringResource(R.string.bigger_text) else stringResource(R.string.smaller_text), onClick = onClick), contentAlignment = Alignment.Center) {
    Text(label, style = MaterialTheme.typography.labelLarge, color = c.ink)
  }
}

/** How narrow and how wide a typed block can be dragged, in world units (A4 is 1322 wide). */
private const val MIN_TEXT_WIDTH = 60f
private const val MAX_TEXT_WIDTH = 2400f

/** The text sizes A−/A+ keep to. */
private const val MIN_TEXT_SIZE = 10f
private const val MAX_TEXT_SIZE = 160f

/** How tall a text box can be set, in world units (an A4 page is 1871 tall). */
private const val MAX_TEXT_HEIGHT = 4000f

/** How long an empty new text box is, in letters of its size. */
private const val LINE_LETTERS = 12f
