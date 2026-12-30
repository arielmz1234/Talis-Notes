package com.tali.notes.ui.notebook

import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.OffsetMapping
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.input.TransformedText
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import com.tali.notes.R
import com.tali.notes.theme.Tali
import com.tali.notes.ui.components.PrimaryButton
import java.util.Locale
import kotlin.math.roundToInt

/**
 * The saturation/brightness square for one hue, painted in software with rounded corners. The
 * picker draws it scaled up with smoothing, so a small bitmap is plenty and nothing depends on GPU
 * gradient support.
 */
private fun svSquare(hue: Float): ImageBitmap {
  // Roughly the square's on-screen aspect, so the baked corners stay round when scaled.
  val w = 96
  val h = 40
  val pixels = IntArray(w * h)
  val hsv = floatArrayOf(hue, 0f, 0f)
  for (y in 0 until h) for (x in 0 until w) {
    hsv[1] = x / (w - 1f)
    hsv[2] = 1f - y / (h - 1f)
    pixels[y * w + x] = android.graphics.Color.HSVToColor(hsv)
  }
  return rounded(pixels, w, h, 3.2f)
}

/** The hue strip as a rounded pill. */
private val hueStrip: ImageBitmap by lazy {
  val w = 360
  val h = 22
  val pixels = IntArray(w * h)
  for (x in 0 until w) {
    val c = android.graphics.Color.HSVToColor(floatArrayOf(x.toFloat(), 1f, 1f))
    for (y in 0 until h) pixels[y * w + x] = c
  }
  rounded(pixels, w, h, h / 2f)
}

private fun rounded(pixels: IntArray, w: Int, h: Int, radius: Float): ImageBitmap {
  val src = Bitmap.createBitmap(pixels, w, h, Bitmap.Config.ARGB_8888)
  val out = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
  val canvas = android.graphics.Canvas(out)
  val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply { shader = BitmapShader(src, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP) }
  canvas.drawRoundRect(RectF(0f, 0f, w.toFloat(), h.toFloat()), radius, radius, paint)
  return out.asImageBitmap()
}

/**
 * Saturation/brightness square plus a hue strip, and the colour's code, which can be typed too
 * ([ColorCodeField]). [onChange] fires live; [onSave] adds to the palette.
 */
@Composable
fun ColorPicker(initial: Int, onChange: (Int) -> Unit, onSave: (Int) -> Unit) {
  val c = Tali.colors
  val focus = LocalFocusManager.current
  val hsv = remember(initial) { FloatArray(3).also { android.graphics.Color.colorToHSV(initial, it) } }
  var hue by remember(initial) { mutableFloatStateOf(hsv[0]) }
  var sat by remember(initial) { mutableFloatStateOf(hsv[1]) }
  var value by remember(initial) { mutableFloatStateOf(hsv[2]) }
  // The colour itself until the square or the strip is touched: going through hue and back can be a step off.
  var exact by remember(initial) { mutableStateOf<Int?>(initial or 0xFF000000.toInt()) }
  val current = exact ?: android.graphics.Color.HSVToColor(floatArrayOf(hue, sat, value))
  val square = remember(hue) { svSquare(hue) }
  fun emit() {
    exact = null
    focus.clearFocus()
    onChange(android.graphics.Color.HSVToColor(floatArrayOf(hue, sat, value)))
  }

  Column(Modifier.fillMaxWidth()) {
    Canvas(
      Modifier.fillMaxWidth()
        .height(150.dp)
        .pointerInput(Unit) {
          fun set(o: Offset) {
            sat = (o.x / size.width).coerceIn(0f, 1f)
            value = 1f - (o.y / size.height).coerceIn(0f, 1f)
            emit()
          }
          detectTapGestures { set(it) }
        }
        .pointerInput(Unit) {
          detectDragGestures(onDragStart = { o ->
            sat = (o.x / size.width).coerceIn(0f, 1f)
            value = 1f - (o.y / size.height).coerceIn(0f, 1f)
            emit()
          }) { change, _ ->
            sat = (change.position.x / size.width).coerceIn(0f, 1f)
            value = 1f - (change.position.y / size.height).coerceIn(0f, 1f)
            emit()
          }
        }
    ) {
      drawImage(square, dstSize = IntSize(size.width.roundToInt(), size.height.roundToInt()), filterQuality = FilterQuality.Low)
      val p = Offset(sat * size.width, (1f - value) * size.height)
      drawCircle(Color.White, 9.dp.toPx(), p, style = Stroke(2.5.dp.toPx()))
      drawCircle(Color(0x55000000), 10.5.dp.toPx(), p, style = Stroke(1.dp.toPx()))
    }
    Spacer(Modifier.height(12.dp))
    Canvas(
      Modifier.fillMaxWidth()
        .height(22.dp)
        .pointerInput(Unit) {
          detectTapGestures {
            hue = (it.x / size.width).coerceIn(0f, 1f) * 360f
            emit()
          }
        }
        .pointerInput(Unit) {
          detectDragGestures { change, _ ->
            hue = (change.position.x / size.width).coerceIn(0f, 1f) * 360f
            emit()
          }
        }
    ) {
      drawImage(hueStrip, dstSize = IntSize(size.width.roundToInt(), size.height.roundToInt()), filterQuality = FilterQuality.Low)
      val x = hue / 360f * size.width
      drawCircle(Color.White, size.height / 2 + 1.dp.toPx(), Offset(x.coerceIn(size.height / 2, size.width - size.height / 2), size.height / 2), style = Stroke(3.dp.toPx()))
    }
    Spacer(Modifier.height(14.dp))
    Row(verticalAlignment = Alignment.CenterVertically) {
      Box(Modifier.size(34.dp).clip(CircleShape).background(Color(current)).border(1.dp, c.line, CircleShape))
      Spacer(Modifier.width(12.dp))
      ColorCodeField(current) { typed ->
        val to = FloatArray(3).also { android.graphics.Color.colorToHSV(typed, it) }
        // A grey has no hue of its own: the strip stays where it is.
        if (to[1] > 0f) hue = to[0]
        sat = to[1]
        value = to[2]
        exact = typed
        onChange(typed)
      }
      Spacer(Modifier.weight(1f))
      PrimaryButton(stringResource(R.string.save_colour)) { onSave(Color(current).toArgb()) }
    }
  }
}

/**
 * The colour's code with a pencil beside it: a tap opens the keyboard to type or paste another. It
 * takes the colour ([onColor]) as soon as the code is whole; one left unfinished goes back to the
 * colour in use.
 */
@Composable
private fun ColorCodeField(color: Int, onColor: (Int) -> Unit) {
  val c = Tali.colors
  val focusManager = LocalFocusManager.current
  val keyboard = LocalSoftwareKeyboardController.current
  val density = LocalDensity.current
  val requester = remember { FocusRequester() }
  val inView = remember { BringIntoViewRequester() }
  val label = stringResource(R.string.colour_code)
  var focused by remember { mutableStateOf(false) }
  var typed by remember { mutableStateOf(TextFieldValue("")) }
  var width by remember { mutableFloatStateOf(0f) }
  val shown = if (focused) typed else TextFieldValue(ColorCode.of(color))

  // Put away with Back, the keyboard leaves the field too.
  val ime = WindowInsets.ime.getBottom(density)
  var keyboardUp by remember { mutableStateOf(false) }
  LaunchedEffect(focused, ime) {
    if (ime > 0) keyboardUp = focused
    else if (keyboardUp) {
      keyboardUp = false
      focusManager.clearFocus()
    }
    // Clear of the keyboard, and of the fade at the panel's bottom.
    if (focused) with(density) { inView.bringIntoView(Rect(0f, -8.dp.toPx(), width, 72.dp.toPx())) }
  }

  val shape = RoundedCornerShape(12.dp)
  val start = {
    requester.requestFocus()
    keyboard?.show()
    Unit
  }
  Box(
    Modifier.bringIntoViewRequester(inView)
      .onSizeChanged { width = it.width.toFloat() }
      .height(40.dp)
      .clip(shape)
      .background(c.accentSoft)
      .border(1.5.dp, if (focused) c.accent else Color.Transparent, shape)
  ) {
    Row(Modifier.fillMaxHeight().padding(start = 12.dp, end = 10.dp), verticalAlignment = Alignment.CenterVertically) {
      val style = MaterialTheme.typography.titleSmall.copy(color = c.ink, textDirection = TextDirection.Ltr)
      Text("#", style = style, color = c.inkMuted)
      BasicTextField(
        shown,
        onValueChange = { new ->
          if (!focused) return@BasicTextField
          val text = ColorCode.typed(new.text)
          // Untouched text keeps what the keyboard is composing.
          val next = if (text == new.text) new else TextFieldValue(text, TextRange(minOf(new.selection.end, text.length)))
          val changed = next.text != typed.text
          typed = next
          if (changed) ColorCode.color(text)?.let(onColor)
        },
        singleLine = true,
        textStyle = style,
        cursorBrush = SolidColor(c.accent),
        // Shown in capitals; what's typed is left as it is, so the keyboard never loses its place.
        visualTransformation = { TransformedText(AnnotatedString(it.text.uppercase(Locale.ROOT)), OffsetMapping.Identity) },
        keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Characters, autoCorrectEnabled = false, keyboardType = KeyboardType.Ascii, imeAction = ImeAction.Done),
        keyboardActions = KeyboardActions(onDone = {
          // Three characters are short for six (F0A is FF00AA), once she says she's done.
          ColorCode.color(ColorCode.whole(typed.text))?.let(onColor)
          keyboard?.hide()
          focusManager.clearFocus()
        }),
        modifier = Modifier.width(66.dp).focusRequester(requester).testTag("colour-code").semantics { contentDescription = label }.onFocusChanged {
          if (it.isFocused && !focused) typed = ColorCode.of(color).let { code -> TextFieldValue(code, TextRange(0, code.length)) }
          focused = it.isFocused
        },
      )
      Spacer(Modifier.width(6.dp))
      // Pressed again with the keyboard put away, it brings it back.
      Icon(Icons.Outlined.Edit, contentDescription = null, tint = c.accent, modifier = Modifier.clickable(interactionSource = null, indication = null, onClick = start).size(16.dp))
    }
    // Over it until it's being typed in: the first tap picks out the whole code (reaching the field, it
    // would only put the cursor among the letters).
    if (!focused) Box(Modifier.matchParentSize().clickable(onClickLabel = label, onClick = start))
  }
}

/** A colour written as six characters, as on the web: 2F6FE0. */
internal object ColorCode {
  fun of(color: Int): String = String.format(Locale.ROOT, "%06X", color and 0xFFFFFF)

  /** What's kept of what was typed or pasted: up to six of 0-9 and A-F, after the # if there's one. */
  fun typed(text: String): String = text.substringAfterLast('#').filter { it in '0'..'9' || it in 'a'..'f' || it in 'A'..'F' }.take(6)

  /** F0A, the web's short way, as FF00AA. */
  fun whole(code: String): String = if (code.length == 3) code.map { "$it$it" }.joinToString("") else code

  /** The colour of a whole code, null while it's unfinished. */
  fun color(code: String): Int? = if (code.length != 6) null else code.toIntOrNull(16)?.let { it or 0xFF000000.toInt() }
}
