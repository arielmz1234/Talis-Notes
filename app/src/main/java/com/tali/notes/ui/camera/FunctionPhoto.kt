package com.tali.notes.ui.camera

import android.content.Context
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.drag
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.RotateRight
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.PhotoLibrary
import androidx.compose.material.icons.outlined.Replay
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.lerp
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import com.tali.notes.R
import com.tali.notes.camera.PageImage
import com.tali.notes.reader.FunctionPictures
import com.tali.notes.theme.Tali
import com.tali.notes.ui.components.EaseOutStrong
import com.tali.notes.ui.components.PrimaryButton
import com.tali.notes.ui.components.WorkingText
import com.tali.notes.ui.notebook.WrittenFunction
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** What the picture says so far. */
private sealed interface Reading {
  data object Working : Reading

  data object Nothing : Reading

  data class Found(val text: String) : Reading
}

/**
 * A function read from a picture, for the function card: taken with the app's camera, or ([chosen])
 * from the gallery. The picture is always shown with a frame to crop it by, so only the function is
 * inside; the frame starts round the writing nearest the middle. What's read shows under it and
 * follows the frame, and [onUse] gets it to put in the card, where anything wrong can be fixed.
 * It's all read on the device ([FunctionPictures]).
 */
@Composable
fun FunctionPhoto(chosen: Uri?, onClose: () -> Unit, onUse: (String) -> Unit) {
  CameraWindow {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val gallery = chosen != null
    var uri by remember { mutableStateOf(chosen) }
    var picture by remember { mutableStateOf<Bitmap?>(null) }
    // How the device was held, and how far she turned the picture: a half turn is remembered, as in the camera.
    var held by remember { mutableStateOf<Int?>(null) }
    var turns by remember { mutableStateOf(0) }
    var unreadable by remember { mutableStateOf(false) }
    val another = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { if (it != null) uri = it }
    LaunchedEffect(uri) {
      val from = uri ?: return@LaunchedEffect
      picture = null
      unreadable = false
      val p = withContext(Dispatchers.IO) { opened(context, from) }
      if (p == null) unreadable = true
      turns = 0
      picture = p
    }
    val shown = remember { Animatable(0f) }
    LaunchedEffect(Unit) { shown.animateTo(1f, tween(240, easing = EaseOutStrong)) }
    var closing by remember { mutableStateOf(false) }
    fun close(then: () -> Unit) {
      if (closing) return
      closing = true
      scope.launch {
        shown.animateTo(0f, tween(150))
        then()
      }
    }
    fun back() {
      if (picture != null && !gallery) picture = null else close(onClose)
    }
    BackHandler(onBack = ::back)
    val glow = remember { Animatable(0f) }
    Box(
      Modifier.fillMaxSize()
        .graphicsLayer {
          alpha = shown.value
          scaleX = 0.97f + 0.03f * shown.value
          scaleY = scaleX
        }
        .background(NIGHT)
    ) {
      if (!gallery)
        CameraPart(
          pages = emptyList(),
          glow = glow,
          onClose = ::back,
          onTaken = {
            held = it.held
            turns = 0
            picture = it.picture
          },
          onSave = {},
        )
      AnimatedVisibility(gallery || picture != null, enter = fadeIn(tween(180)), exit = fadeOut(tween(140))) {
        // Keeps showing the last picture while it fades out.
        var last by remember { mutableStateOf<Bitmap?>(null) }
        if (picture != null) last = picture
        CropPart(
          picture = if (gallery) picture else last,
          unreadable = unreadable,
          gallery = gallery,
          onClose = ::back,
          onAgain = { if (gallery) another.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) else picture = null },
          onTurned = {
            turns++
            picture = it
          },
          onUse = { text ->
            held?.let { if (turns % 4 == 2) learnTurn(context, it) }
            close { onUse(text) }
          },
        )
      }
      if (glow.value > 0f) Box(Modifier.fillMaxSize().graphicsLayer { alpha = glow.value }.background(Color(0xFFFFFBF3)))
    }
  }
}

/** A picture from the gallery the right way up, at most as large as one from the camera. */
private fun opened(context: Context, uri: Uri): Bitmap? =
  runCatching {
      ImageDecoder.decodeBitmap(ImageDecoder.createSource(context.contentResolver, uri)) { decoder, info, _ ->
        decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
        val s = MAX_SIDE.toFloat() / maxOf(info.size.width, info.size.height)
        if (s < 1f) decoder.setTargetSize((info.size.width * s).toInt().coerceAtLeast(1), (info.size.height * s).toInt().coerceAtLeast(1))
      }
    }
    .getOrNull()

/** Where the frame starts until the writing's been found: a wide strip across the middle. */
private val START = Rect(0.08f, 0.3f, 0.92f, 0.7f)

@Composable
private fun CropPart(picture: Bitmap?, unreadable: Boolean, gallery: Boolean, onClose: () -> Unit, onAgain: () -> Unit, onTurned: (Bitmap) -> Unit, onUse: (String) -> Unit) {
  val context = LocalContext.current
  val scope = rememberCoroutineScope()
  var frame by remember { mutableStateOf(START) }
  var dragging by remember { mutableStateOf(false) }
  var touched by remember(picture) { mutableStateOf(false) }
  var placed by remember(picture) { mutableStateOf(false) }
  var turning by remember { mutableStateOf(false) }
  var reading by remember { mutableStateOf<Reading>(Reading.Working) }
  val view = remember(picture) { picture?.let { PageImage.scaledTo(it, 1600).asImageBitmap() } }

  // Round the writing nearest the middle, unless she's already dragging the frame herself.
  LaunchedEffect(picture) {
    frame = START
    reading = Reading.Working
    val p = picture ?: return@LaunchedEffect
    val found = withContext(Dispatchers.Default) { FunctionPictures.find(context, p) }
    if (found != null && !touched) {
      val from = frame
      val to = Rect(found.left, found.top, found.right, found.bottom)
      val t = Animatable(0f)
      t.animateTo(1f, tween(300, easing = EaseOutStrong)) { if (!touched) frame = lerp(from, to, value) }
    }
    placed = true
  }
  // Read again whenever the frame comes to rest.
  LaunchedEffect(picture, frame, dragging, placed) {
    val p = picture ?: return@LaunchedEffect
    if (dragging || !(placed || touched)) return@LaunchedEffect
    delay(120)
    val f = frame
    val text = withContext(Dispatchers.Default) { FunctionPictures.read(context, p, com.tali.notes.geometry.Rect(f.left, f.top, f.right, f.bottom)) }
    reading = if (text.isNullOrEmpty()) Reading.Nothing else Reading.Found(text)
  }

  fun turn() {
    val p = picture ?: return
    if (turning) return
    turning = true
    scope.launch {
      val t = withContext(Dispatchers.Default) { PageImage.turned(p, 1) }
      turning = false
      onTurned(t)
    }
  }

  BoxWithConstraints(Modifier.fillMaxSize().background(NIGHT).windowInsetsPadding(WindowInsets.safeDrawing)) {
    val wide = maxWidth > maxHeight
    val short = maxHeight < 500.dp
    val pane: @Composable (Modifier) -> Unit = { m ->
      // Clear of the × in the corner.
      val edge = if (short) 12.dp else 20.dp
      val close = edge + 60.dp
      Box(m.padding(start = if (wide) close else edge, top = if (wide) edge else close, end = edge, bottom = edge), contentAlignment = Alignment.Center) {
        if (view != null) Frame(view, frame, onFrame = { frame = it }, onDragging = { on ->
          if (on) {
            touched = true
            reading = Reading.Working
          }
          dragging = on
        })
        else if (unreadable) Text(stringResource(R.string.function_photo_unreadable), style = MaterialTheme.typography.bodyLarge, color = Tali.colors.inkMuted, textAlign = TextAlign.Center)
      }
    }
    val panel: @Composable (Modifier) -> Unit = { m -> ReadPanel(m, wide, short, if (unreadable) null else reading, gallery, onAgain, ::turn, onUse) }
    if (wide)
      Row(Modifier.fillMaxSize()) {
        pane(Modifier.weight(1f).fillMaxHeight())
        Box(Modifier.fillMaxHeight(), contentAlignment = Alignment.Center) { panel(Modifier.padding(if (short) 8.dp else 16.dp).width(if (short) 280.dp else 320.dp)) }
      }
    else
      Column(Modifier.fillMaxSize()) {
        pane(Modifier.weight(1f).fillMaxWidth())
        panel(Modifier.padding(16.dp).fillMaxWidth())
      }
    Box(Modifier.align(Alignment.TopStart).padding(if (short) 10.dp else 20.dp)) { RoundButton(Icons.Outlined.Close, stringResource(R.string.close), onClick = onClose) }
  }
}

/** What to do, what it read, and the buttons. [reading] is null when the picture couldn't be opened. */
@Composable
private fun ReadPanel(modifier: Modifier, wide: Boolean, short: Boolean, reading: Reading?, gallery: Boolean, onAgain: () -> Unit, onTurn: () -> Unit, onUse: (String) -> Unit) {
  val c = Tali.colors
  Column(modifier.quietSurface().padding(if (short) 14.dp else 20.dp), verticalArrangement = Arrangement.spacedBy(if (short) 8.dp else 12.dp)) {
    Text(stringResource(R.string.function_photo_title), style = if (short) MaterialTheme.typography.titleMedium else MaterialTheme.typography.titleLarge, color = c.ink)
    Text(stringResource(R.string.function_photo_hint), style = if (short) MaterialTheme.typography.bodySmall else MaterialTheme.typography.bodyMedium, color = c.inkMuted)
    Box(
      Modifier.fillMaxWidth().height(if (short) 64.dp else if (wide) 110.dp else 92.dp).clip(RoundedCornerShape(16.dp)).background(c.sunken).padding(horizontal = 12.dp, vertical = 6.dp),
      contentAlignment = Alignment.Center,
    ) {
      AnimatedContent(reading, transitionSpec = { fadeIn(tween(180)) togetherWith fadeOut(tween(110)) }, label = "reading", contentAlignment = Alignment.Center) { r ->
        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
          when (r) {
            is Reading.Found -> WrittenFunction(r.text, c.ink, Modifier.fillMaxSize().semantics { contentDescription = r.text })
            // The dots hop at the end of the word, which in Hebrew and Arabic is its left.
            Reading.Working ->
              CompositionLocalProvider(LocalLayoutDirection provides languageDirection()) {
                WorkingText(stringResource(R.string.function_photo_reading), MaterialTheme.typography.bodyMedium, c.inkMuted)
              }
            else -> Text(stringResource(R.string.function_photo_none), style = MaterialTheme.typography.bodySmall, color = c.inkMuted, textAlign = TextAlign.Center)
          }
        }
      }
    }
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
      if (gallery) SmallTool(Icons.Outlined.PhotoLibrary, stringResource(R.string.function_photo_another), Modifier.weight(1f), onAgain)
      else SmallTool(Icons.Outlined.Replay, stringResource(R.string.cam_retake), Modifier.weight(1f), onAgain)
      SmallTool(Icons.AutoMirrored.Outlined.RotateRight, stringResource(R.string.cam_turn), Modifier.weight(1f), onTurn)
    }
    val text = (reading as? Reading.Found)?.text
    val strength by animateFloatAsState(if (text != null) 1f else 0.4f, tween(160), label = "use")
    PrimaryButton(stringResource(R.string.function_photo_use), Icons.Outlined.Check, Modifier.fillMaxWidth().graphicsLayer { alpha = strength }) { if (text != null) onUse(text) }
    if (!short) Text(stringResource(R.string.function_photo_fix), style = MaterialTheme.typography.bodySmall, color = c.inkFaint, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth())
  }
}

/** The picture with a frame to crop it by: its corners and sides resize it, inside it's moved. [frame] is in parts of the picture. */
@Composable
private fun Frame(picture: ImageBitmap, frame: Rect, onFrame: (Rect) -> Unit, onDragging: (Boolean) -> Unit) {
  val accent = Tali.colors.accent
  val current by rememberUpdatedState(frame)
  val change by rememberUpdatedState(onFrame)
  val dragging by rememberUpdatedState(onDragging)
  Canvas(
    Modifier.fillMaxSize().pointerInput(picture) {
      val reach = 36.dp.toPx()
      val least = 28.dp.toPx()
      awaitEachGesture {
        val down = awaitFirstDown()
        val r = fitted(size.width.toFloat(), size.height.toFloat(), picture.width.toFloat() / picture.height)
        fun on(f: Rect) = Rect(r.left + f.left * r.width, r.top + f.top * r.height, r.left + f.right * r.width, r.top + f.bottom * r.height)
        val start = on(current)
        val at = down.position
        // The nearer of two sides, when the frame is narrow.
        fun side(p: Float, a: Float, b: Float): Int = if (kotlin.math.abs(p - a) < reach && kotlin.math.abs(p - a) <= kotlin.math.abs(p - b)) -1 else if (kotlin.math.abs(p - b) < reach) 1 else 0
        val acrossReach = at.x > start.left - reach && at.x < start.right + reach
        val downReach = at.y > start.top - reach && at.y < start.bottom + reach
        if (!acrossReach || !downReach) return@awaitEachGesture
        // Well inside a small frame moves it, rather than any side.
        val inner = Rect(start.left + start.width * 0.3f, start.top + start.height * 0.3f, start.right - start.width * 0.3f, start.bottom - start.height * 0.3f)
        val inside = inner.contains(at)
        val sx = if (inside) 0 else side(at.x, start.left, start.right)
        val sy = if (inside) 0 else side(at.y, start.top, start.bottom)
        down.consume()
        dragging(true)
        drag(down.id) { p ->
          p.consume()
          val d = p.position - at
          var l = start.left
          var t = start.top
          var rr = start.right
          var b = start.bottom
          if (sx == 0 && sy == 0) {
            val dx = d.x.coerceIn(r.left - start.left, r.right - start.right)
            val dy = d.y.coerceIn(r.top - start.top, r.bottom - start.bottom)
            l += dx
            rr += dx
            t += dy
            b += dy
          } else {
            if (sx < 0) l = (l + d.x).coerceIn(r.left, maxOf(r.left, rr - least))
            if (sx > 0) rr = (rr + d.x).coerceIn(minOf(r.right, l + least), r.right)
            if (sy < 0) t = (t + d.y).coerceIn(r.top, maxOf(r.top, b - least))
            if (sy > 0) b = (b + d.y).coerceIn(minOf(r.bottom, t + least), r.bottom)
          }
          change(Rect((l - r.left) / r.width, (t - r.top) / r.height, (rr - r.left) / r.width, (b - r.top) / r.height))
        }
        dragging(false)
      }
    }
  ) {
    val r = fitted(size.width, size.height, picture.width.toFloat() / picture.height)
    drawImage(picture, dstOffset = IntOffset(r.left.toInt(), r.top.toInt()), dstSize = IntSize(r.width.toInt(), r.height.toInt()))
    val f = Rect(r.left + frame.left * r.width, r.top + frame.top * r.height, r.left + frame.right * r.width, r.top + frame.bottom * r.height)
    val shade = Color.Black.copy(alpha = 0.55f)
    drawRect(shade, r.topLeft, Size(r.width, f.top - r.top))
    drawRect(shade, Offset(r.left, f.bottom), Size(r.width, r.bottom - f.bottom))
    drawRect(shade, Offset(r.left, f.top), Size(f.left - r.left, f.height))
    drawRect(shade, Offset(f.right, f.top), Size(r.right - f.right, f.height))
    drawRect(accent, f.topLeft, f.size, style = Stroke(1.5.dp.toPx()))
    // Marks at the corners and in the middle of each side.
    val w = 4.dp.toPx()
    val arm = minOf(20.dp.toPx(), f.width / 3f, f.height / 3f)
    fun line(x0: Float, y0: Float, x1: Float, y1: Float) = drawLine(accent, Offset(x0, y0), Offset(x1, y1), w, StrokeCap.Round)
    for ((x, dx) in listOf(f.left to arm, f.right to -arm)) for ((y, dy) in listOf(f.top to arm, f.bottom to -arm)) {
      line(x, y, x + dx, y)
      line(x, y, x, y + dy)
    }
    line(f.center.x - arm / 2, f.top, f.center.x + arm / 2, f.top)
    line(f.center.x - arm / 2, f.bottom, f.center.x + arm / 2, f.bottom)
    line(f.left, f.center.y - arm / 2, f.left, f.center.y + arm / 2)
    line(f.right, f.center.y - arm / 2, f.right, f.center.y + arm / 2)
  }
}
