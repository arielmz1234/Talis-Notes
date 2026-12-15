package com.tali.notes.ui.notebook

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.keyframes
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.waitForUpOrCancellation
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.Backspace
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.key.utf16CodePoint
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.tali.notes.R
import com.tali.notes.geometry.Pt
import com.tali.notes.geometry.Rect
import com.tali.notes.model.FunctionShape
import com.tali.notes.model.MathEditor
import com.tali.notes.model.MathNode
import com.tali.notes.model.MathParse
import com.tali.notes.model.MathProblem
import com.tali.notes.model.MathRow
import com.tali.notes.model.MathText
import com.tali.notes.theme.Tali
import com.tali.notes.tr
import com.tali.notes.ui.components.ButtonRow
import com.tali.notes.ui.components.PrimaryButton
import com.tali.notes.ui.components.QuietButton
import com.tali.notes.ui.components.Segmented
import com.tali.notes.ui.library.DialogCard
import com.tali.notes.ui.library.PHONE_DP
import com.tali.notes.ui.library.SHORT_DP
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** The function being typed in the card: a new one, or ([itemId]) one already on the page. Kept by the view model, so turning the tablet loses nothing. */
class FunctionEdit(val itemId: String? = null, text: String = "") {
  val editor = MathEditor(text)
}

/** One key of the card's keyboard: what's written on it ([sign], in [MathText]'s writing, or an [icon]) and what it does. */
private class FnKey(val sign: String, val name: String = sign, val icon: ImageVector? = null, val nameRes: Int? = null, val draws: Boolean = false, val repeats: Boolean = false, val row: MathRow = MathRow.of(sign), val press: MathEditor.() -> Unit)

private enum class FnTab(val label: String) { NUMBERS("123"), FUNCTIONS("f(x)"), LETTERS("ABC") }

private fun typed(s: String) = FnKey(s) { type(s) }

private fun named(s: String) = FnKey(s) { function(s) }

private val BACKSPACE = FnKey("", icon = Icons.AutoMirrored.Outlined.Backspace, nameRes = R.string.key_backspace, repeats = true) { backspace() }
private val LEFT = FnKey("", icon = Icons.AutoMirrored.Outlined.KeyboardArrowLeft, nameRes = R.string.key_cursor_left, repeats = true) { left() }
private val RIGHT = FnKey("", icon = Icons.AutoMirrored.Outlined.KeyboardArrowRight, nameRes = R.string.key_cursor_right, repeats = true) { right() }
private val DRAW = FnKey("", icon = Icons.Outlined.Check, nameRes = R.string.draw_function, draws = true) {}

// Laid out like GeoGebra's math keyboard (the owner's pictures), without the keys that do nothing for a curve.
private val NUMBERS_LEFT =
  listOf(
    listOf(typed("x"), typed("y"), typed("π"), typed("e")),
    listOf(FnKey("x^{2}", "x²") { power("2") }, FnKey("x^{}", "xⁿ") { power() }, FnKey("\\r{}{}", "√") { piece(MathNode.root(null)) }, FnKey("\\a{}", "|x|") { piece(MathNode.abs()) }),
    listOf(typed("<"), typed(">"), typed(","), FnKey("\\f{}{}", "a/b") { piece(MathNode.fraction()) }),
    listOf(typed("≤"), typed("≥"), FnKey("(", "( )") { brackets() }, typed(")")),
  )
private val NUMBERS_RIGHT =
  listOf(
    listOf(typed("7"), typed("8"), typed("9"), typed("×"), typed("÷")),
    listOf(typed("4"), typed("5"), typed("6"), typed("+"), typed("−")),
    listOf(typed("1"), typed("2"), typed("3"), typed("="), BACKSPACE),
    listOf(typed("0"), typed("."), LEFT, RIGHT, DRAW),
  )
private val FUNCTIONS_LEFT =
  listOf(
    listOf(named("sin"), named("cos"), named("tan")),
    listOf(FnKey("asin", "sin⁻¹") { function("asin") }, FnKey("acos", "cos⁻¹") { function("acos") }, FnKey("atan", "tan⁻¹") { function("atan") }),
    listOf(named("ln"), FnKey("\\l{10}", "log₁₀") { log("10") }, FnKey("\\l{}", "logₐ") { log() }),
    listOf(FnKey("e^{}", "eˣ") { powerOf("e") }, FnKey("10^{}", "10ˣ") { powerOf("10") }, FnKey("", "ⁿ√", row = MathRow().apply { insert(0, MathNode.root(MathRow())) }) { piece(MathNode.root(MathRow())) }),
  )
private val FUNCTIONS_RIGHT =
  listOf(
    listOf(typed("x"), typed("%"), typed("!"), typed("°")),
    listOf(named("cot"), named("sec"), named("csc"), typed("−")),
    listOf(FnKey("(", "( )") { brackets() }, typed(")"), typed("+"), BACKSPACE),
    listOf(FnKey("x^{}", "xⁿ") { power() }, LEFT, RIGHT, DRAW),
  )
private val LETTERS =
  listOf("qwertyuiop", "asdfghjkl", "zxcvbnm").map { row -> row.map { typed(it.toString()) } }.let { (a, b, c) ->
    listOf(a, b, c + BACKSPACE, listOf(FnKey("(", "( )") { brackets() }, typed(")"), typed("="), typed(","), LEFT, RIGHT, DRAW))
  }

/**
 * Typing a function: the function in real math writing (tap it to move the cursor; powers, roots and
 * fractions are small boxes to fill), what it will look like, and a math keyboard of its own. *Draw*
 * puts it on the page with its axes and the function above them.
 */
@Composable
internal fun FunctionCard(edit: FunctionEdit, onDismiss: () -> Unit, onDraw: (String) -> Unit) {
  val c = Tali.colors
  val screen = LocalConfiguration.current
  val short = screen.screenHeightDp < SHORT_DP
  val phone = screen.smallestScreenWidthDp < PHONE_DP
  val editor = edit.editor
  // The editor is plain: this moves on with every key, so what shows follows it.
  var tick by remember { mutableIntStateOf(0) }
  var tab by remember { mutableStateOf(FnTab.NUMBERS) }
  var trouble by remember { mutableStateOf<MathParse?>(null) }
  val scope = rememberCoroutineScope()

  fun act(key: FnKey) {
    if (key.draws) {
      val text = editor.text
      val found = FunctionShape.problem(text)
      if (found.problem != null) trouble = found else onDraw(text)
      return
    }
    editor.(key.press)()
    trouble = null
    tick++
  }

  val focus = remember { FocusRequester() }
  LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }
  // A phone's card is nearly as wide as the phone: nine keys across need the room.
  DialogCard(onDismiss, width = if (short) 760 else 820, padding = if (short) 12 else if (phone) 12 else 24) {
    Column(
      // A real keyboard types too.
      Modifier.focusRequester(focus).focusable().onPreviewKeyEvent { e ->
        if (e.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
        val key =
          when (e.key) {
            Key.Backspace -> BACKSPACE
            Key.DirectionLeft -> LEFT
            Key.DirectionRight -> RIGHT
            Key.Enter, Key.NumPadEnter -> DRAW
            else -> fromKeyboard(e.utf16CodePoint)
          }
        if (key != null) act(key)
        key != null
      }
    ) {
      if (!short) {
        Text(stringResource(if (edit.itemId != null) R.string.edit_function else R.string.your_own_function), style = MaterialTheme.typography.titleLarge, color = c.ink)
        Spacer(Modifier.height(12.dp))
      }
      // The function and what it looks like: side by side, or on an upright phone one above the other.
      val fieldHeight = if (short) 64.dp else if (phone) 84.dp else 150.dp
      val message = trouble?.let { troubleWords(it) }
      if (phone && !short) {
        FunctionField(editor, tick, Modifier.fillMaxWidth().height(fieldHeight)) { tick++ }
        TroubleLine(message)
        FunctionPreview(editor, tick, Modifier.fillMaxWidth().height(130.dp))
      } else {
        Row {
          FunctionField(editor, tick, Modifier.weight(1f).height(fieldHeight)) { tick++ }
          Spacer(Modifier.width(12.dp))
          FunctionPreview(editor, tick, Modifier.width(if (short) 110.dp else 230.dp).height(fieldHeight))
        }
        TroubleLine(message)
      }
      Spacer(Modifier.height(if (short) 0.dp else 8.dp))
      Row(verticalAlignment = Alignment.CenterVertically) {
        Segmented(FnTab.entries.toList(), tab, { it.label }, { tab = it }, Modifier.width(if (phone && !short) 200.dp else 260.dp))
        Spacer(Modifier.weight(1f))
        if (short) {
          QuietButton(stringResource(R.string.cancel), onClick = onDismiss)
          Spacer(Modifier.width(8.dp))
          PrimaryButton(stringResource(R.string.draw_function), modifier = Modifier.height(44.dp)) { act(DRAW) }
        } else {
          QuietButton(stringResource(R.string.key_clear)) {
            editor.clear()
            trouble = null
            tick++
          }
        }
      }
      Spacer(Modifier.height(if (short) 6.dp else 10.dp))
      val keyHeight = if (short) 38.dp else 46.dp
      AnimatedContent(tab, transitionSpec = { fadeIn(tween(160)) togetherWith fadeOut(tween(90)) }, label = "keys") { t ->
        when (t) {
          FnTab.NUMBERS -> TwoBlocks(NUMBERS_LEFT, 4f, NUMBERS_RIGHT, 5f, keyHeight, ::act, scope)
          FnTab.FUNCTIONS -> TwoBlocks(FUNCTIONS_LEFT, 4.5f, FUNCTIONS_RIGHT, 4.5f, keyHeight, ::act, scope)
          FnTab.LETTERS -> KeyBlock(LETTERS, Modifier.fillMaxWidth(), keyHeight, ::act, scope, across = 10)
        }
      }
      if (!short) {
        Spacer(Modifier.height(16.dp))
        ButtonRow(Modifier.fillMaxWidth()) {
          QuietButton(stringResource(R.string.cancel), onClick = onDismiss)
          PrimaryButton(stringResource(R.string.draw_function)) { act(DRAW) }
        }
      }
    }
  }
}

/** What a character typed on a real keyboard does. */
private fun fromKeyboard(code: Int): FnKey? {
  val ch = code.toChar().lowercaseChar()
  return when (ch) {
    in 'a'..'z', in '0'..'9', '+', '=', '<', '>', ',', '.', '!', '%', ')', 'π', '°' -> typed(ch.toString())
    '(' -> FnKey("(") { brackets() }
    '-' -> typed("−")
    '*' -> typed("×")
    '/' -> typed("÷")
    '^' -> FnKey("^") { power() }
    '|' -> FnKey("|") { piece(MathNode.abs()) }
    else -> null
  }
}

private fun troubleWords(p: MathParse): String =
  when (p.problem) {
    MathProblem.EMPTY, null -> tr(R.string.function_start)
    MathProblem.UNFINISHED -> tr(R.string.function_unfinished)
    MathProblem.BRACKET -> tr(R.string.function_bracket)
    MathProblem.UNKNOWN -> tr(R.string.function_unknown_n, p.detail)
    MathProblem.EQUATION -> tr(R.string.function_equation)
    MathProblem.NOWHERE -> tr(R.string.function_nowhere)
  }

/** What stops it from being drawn, said only when she presses Draw; it keeps its line, so the keys under it never move. */
@Composable
private fun TroubleLine(words: String?) {
  val shown by animateFloatAsState(if (words != null) 1f else 0f, tween(if (words != null) 180 else 120), label = "trouble")
  var last by remember { mutableStateOf("") }
  if (words != null) last = words
  Text(
    last,
    style = MaterialTheme.typography.bodySmall,
    color = Tali.colors.danger,
    minLines = 1,
    maxLines = 2,
    modifier = Modifier.heightIn(min = 24.dp).graphicsLayer { alpha = shown },
  )
}

@Composable
private fun FunctionField(editor: MathEditor, tick: Int, modifier: Modifier, onMoved: () -> Unit) {
  val c = Tali.colors
  val text = remember(tick) { MathText.of(editor.root) }
  val blink by rememberInfiniteTransition(label = "cursor").animateFloat(
    1f, 0f, infiniteRepeatable(keyframes { durationMillis = 1060; 1f at 0; 1f at 560; 0f at 640; 0f at 1060 }, RepeatMode.Restart), label = "blink",
  )
  val written by rememberUpdatedState(text)
  val moved by rememberUpdatedState(onMoved)
  val start = stringResource(R.string.function_start)
  Box(modifier.clip(RoundedCornerShape(16.dp)).background(if (c.isDark) c.sunken else c.paper).border(1.5.dp, c.accent.copy(alpha = 0.45f), RoundedCornerShape(16.dp)).semantics { contentDescription = editor.text.ifEmpty { start } }) {
    Canvas(
      Modifier.fillMaxSize().pointerInput(Unit) {
        detectTapGestures { at ->
          val f = placed(written, size.width.toFloat(), size.height.toFloat(), density)
          written.nearest(Pt((at.x - f.x) / f.k, (at.y - f.y) / f.k))?.let {
            editor.put(it.row, it.index)
            moved()
          }
        }
      }
    ) {
      val f = placed(text, size.width, size.height, density)
      drawMath(text, f, c.ink, c.accent)
      text.caret(editor.row, editor.index)?.let { at ->
        drawLine(c.accent.copy(alpha = blink), Offset(f.x + at.x * f.k, f.y + at.top * f.k), Offset(f.x + at.x * f.k, f.y + at.bottom * f.k), 2.dp.toPx(), cap = StrokeCap.Round)
      }
    }
    if (editor.root.isEmpty) {
      Text(start, style = MaterialTheme.typography.bodyMedium, color = c.inkFaint, modifier = Modifier.align(Alignment.Center))
    }
  }
}

/** Where a written function sits: [k] is a digit's height. */
private class MathPlace(val x: Float, val y: Float, val k: Float)

/** As large as fits, up to a comfortable size, from the left and centred up and down. */
private fun placed(t: MathText, w: Float, h: Float, density: Float): MathPlace {
  val side = 18f * density
  val k = minOf(30f * density, (w - 2 * side) / t.width.coerceAtLeast(0.5f), (h - 16f * density) / (t.above + t.below))
  return MathPlace(side, (h - (t.above + t.below) * k) / 2f + t.above * k, k)
}

private fun DrawScope.drawMath(t: MathText, f: MathPlace, ink: Color, box: Color, weight: Float = 0.085f) {
  val pen = Stroke((f.k * weight).coerceAtLeast(1.2.dp.toPx()), cap = StrokeCap.Round, join = StrokeJoin.Round)
  val path = Path()
  t.lines.forEach { l ->
    if (l.size < 2) return@forEach
    path.moveTo(f.x + l[0].x * f.k, f.y + l[0].y * f.k)
    for (i in 1 until l.size) path.lineTo(f.x + l[i].x * f.k, f.y + l[i].y * f.k)
  }
  drawPath(path, ink, style = pen)
  val dots = Stroke(1.2.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(2.dp.toPx(), 2.dp.toPx())))
  t.boxes.forEach { b -> drawRoundRect(box, Offset(f.x + b.left * f.k, f.y + b.top * f.k), Size(b.width * f.k, b.height * f.k), CornerRadius(2.dp.toPx()), style = dots) }
}

/** The function as it will be drawn; while it's half typed, the last whole one stays, faded. */
@Composable
private fun FunctionPreview(editor: MathEditor, tick: Int, modifier: Modifier) {
  val c = Tali.colors
  val shape by produceState<Pair<List<List<Pt>>, Boolean>?>(null, tick) {
    val text = editor.text
    val drawn = withContext(Dispatchers.Default) { runCatching { FunctionShape.custom(text, Pt.ZERO, 260f)?.let { it.curve() to it.axesOnly() } }.getOrNull() }
    value = if (drawn != null) (drawn.second + drawn.first) to true else if (text.isEmpty()) null else value?.let { it.first to false }
  }
  val strength by animateFloatAsState(if (shape?.second == true) 1f else 0.3f, tween(160), label = "preview")
  Canvas(modifier.clip(RoundedCornerShape(16.dp)).background(if (c.isDark) c.sunken else c.paper).border(1.dp, c.line, RoundedCornerShape(16.dp))) {
    val lines = shape?.first ?: return@Canvas
    val box = Rect.around(lines.flatten()) ?: return@Canvas
    val room = 10.dp.toPx()
    val k = minOf((size.width - 2 * room) / box.width.coerceAtLeast(1f), (size.height - 2 * room) / box.height.coerceAtLeast(1f))
    val x = (size.width - box.width * k) / 2f - box.left * k
    val y = (size.height - box.height * k) / 2f - box.top * k
    lines.forEachIndexed { i, l ->
      if (l.size < 2) return@forEachIndexed
      val path = Path().apply {
        moveTo(x + l[0].x * k, y + l[0].y * k)
        for (p in l.drop(1)) lineTo(x + p.x * k, y + p.y * k)
      }
      val axis = i < AXIS_LINES
      drawPath(path, (if (axis) c.inkFaint else c.accent).copy(alpha = strength), style = Stroke((if (axis) 1.3f else 2.2f).dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
    }
  }
}

/** Two axes, each a line and its head. */
private const val AXIS_LINES = 4

@Composable
private fun TwoBlocks(left: List<List<FnKey>>, leftWeight: Float, right: List<List<FnKey>>, rightWeight: Float, height: Dp, act: (FnKey) -> Unit, scope: kotlinx.coroutines.CoroutineScope) {
  Row(Modifier.fillMaxWidth()) {
    KeyBlock(left, Modifier.weight(leftWeight), height, act, scope)
    Spacer(Modifier.width(if (LocalConfiguration.current.screenWidthDp < PHONE_DP) 8.dp else 16.dp))
    KeyBlock(right, Modifier.weight(rightWeight), height, act, scope)
  }
}

/** Rows of keys; with [across], every key is a share of that many (the letters' rows differ in length and sit centred). */
@Composable
private fun KeyBlock(rows: List<List<FnKey>>, modifier: Modifier, height: Dp, act: (FnKey) -> Unit, scope: kotlinx.coroutines.CoroutineScope, across: Int? = null) {
  val gap = if (LocalConfiguration.current.screenWidthDp < PHONE_DP) 4.dp else 6.dp
  Column(modifier, verticalArrangement = Arrangement.spacedBy(gap)) {
    rows.forEachIndexed { r, row ->
      Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(gap)) {
        val spare = if (across != null && r < rows.lastIndex) across - row.size else 0
        if (spare > 0) Spacer(Modifier.weight(spare / 2f))
        row.forEach { key -> KeyCap(key, Modifier.weight(1f).height(height), act, scope) }
        if (spare > 0) Spacer(Modifier.weight(spare / 2f))
      }
    }
  }
}

@Composable
private fun KeyCap(key: FnKey, modifier: Modifier, act: (FnKey) -> Unit, scope: kotlinx.coroutines.CoroutineScope) {
  val c = Tali.colors
  val interaction = remember { MutableInteractionSource() }
  var down by remember { mutableStateOf(false) }
  val pressed by interaction.collectIsPressedAsState()
  val scale by animateFloatAsState(if (pressed || down) 0.94f else 1f, tween(if (pressed || down) 60 else 140), label = "key")
  // Keys that do something to the writing (delete, the cursor) are a shade apart from those that write.
  val wash = if (key.icon != null) lerp(c.accentSoft, c.accent, if (c.isDark) 0f else 0.1f) else if (c.isDark) c.sunken else c.surface
  val label = key.nameRes?.let { stringResource(it) } ?: key.name
  val run by rememberUpdatedState(act)
  val touch =
    if (!key.repeats) Modifier.clickable(interactionSource = interaction, indication = null, role = Role.Button) { act(key) }
    else
      // Held down, delete and the arrows keep going.
      Modifier.pointerInput(key) {
        awaitEachGesture {
          awaitFirstDown().consume()
          down = true
          run(key)
          val again = scope.launch {
            delay(420)
            while (true) {
              run(key)
              delay(70)
            }
          }
          waitForUpOrCancellation()
          again.cancel()
          down = false
        }
      }.semantics(mergeDescendants = true) {}
  Box(
    modifier.graphicsLayer { scaleX = scale; scaleY = scale }.clip(RoundedCornerShape(11.dp))
      .background(if (key.draws) c.accentBrush else androidx.compose.ui.graphics.SolidColor(wash))
      .then(if (key.icon == null && !c.isDark) Modifier.border(1.dp, c.line.copy(alpha = 0.7f), RoundedCornerShape(11.dp)) else Modifier)
      .then(touch)
      .semantics { contentDescription = label },
    contentAlignment = Alignment.Center,
  ) {
    if (key.icon != null) Icon(key.icon, null, tint = if (key.draws) c.onAccent else c.accent, modifier = Modifier.size(22.dp))
    else {
      val text = remember(key) { MathText.of(key.row) }
      Canvas(Modifier.fillMaxSize()) {
        val k = minOf(15.dp.toPx(), (size.width - 8.dp.toPx()) / text.width, (size.height - 10.dp.toPx()) / (text.above + text.below))
        // A row of plain keys shares one writing line; taller ones (a fraction) are centred by their own height.
        val plain = text.boxes.isEmpty() && text.above <= 1.2f
        val y = if (plain) size.height / 2f + k * 0.42f else (size.height - (text.above + text.below) * k) / 2f + text.above * k
        drawMath(text, MathPlace((size.width - text.width * k) / 2f, y, k), c.ink, c.accent, weight = 0.1f)
      }
    }
  }
}
