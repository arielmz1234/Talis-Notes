package com.tali.notes.ui.components

import android.graphics.Bitmap
import kotlinx.coroutines.withContext
import kotlinx.coroutines.Dispatchers
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.draw.drawBehind
import androidx.compose.runtime.produceState
import androidx.compose.animation.core.animateFloatAsState
import android.util.LruCache
import android.graphics.BlurMaskFilter
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import kotlinx.coroutines.delay
import androidx.compose.runtime.withFrameMillis
import androidx.compose.runtime.setValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.tali.notes.theme.Tali
import kotlinx.coroutines.launch
import kotlinx.coroutines.coroutineScope
import kotlin.math.roundToInt
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.BlurEffect
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.Animatable
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.unit.toSize

/**
 * A cartoon cloud recipe: puffs as (x, y, r) in units of the cloud's width. The first [crown] puffs
 * make the sunlit top; the rest are the small scallops along the base. [base] is a rounded bar
 * (left, top, right, bottom) that fills the gaps between them, so the underside stays calm.
 */
private class CloudRecipe(val crown: Int, val puffs: List<Triple<Float, Float, Float>>, val base: RectF)

private fun p(x: Float, y: Float, r: Float) = Triple(x, y, r)

private val RECIPES =
  listOf(
    // Big cumulus.
    CloudRecipe(
      5,
      listOf(
        p(0.31f, 0.25f, 0.12f), p(0.49f, 0.17f, 0.165f), p(0.68f, 0.235f, 0.135f), p(0.83f, 0.32f, 0.09f), p(0.17f, 0.33f, 0.085f),
        p(0.12f, 0.405f, 0.06f), p(0.25f, 0.40f, 0.075f), p(0.38f, 0.405f, 0.08f), p(0.51f, 0.40f, 0.085f), p(0.64f, 0.405f, 0.08f), p(0.77f, 0.40f, 0.075f), p(0.88f, 0.41f, 0.055f),
      ),
      RectF(0.12f, 0.28f, 0.88f, 0.47f),
    ),
    // Long, low cloud.
    CloudRecipe(
      5,
      listOf(
        p(0.25f, 0.30f, 0.10f), p(0.42f, 0.235f, 0.14f), p(0.61f, 0.27f, 0.12f), p(0.78f, 0.33f, 0.085f), p(0.11f, 0.36f, 0.07f),
        p(0.08f, 0.415f, 0.045f), p(0.18f, 0.41f, 0.06f), p(0.30f, 0.41f, 0.065f), p(0.43f, 0.41f, 0.07f), p(0.56f, 0.41f, 0.07f), p(0.69f, 0.41f, 0.065f), p(0.81f, 0.41f, 0.06f), p(0.90f, 0.415f, 0.045f),
      ),
      RectF(0.08f, 0.30f, 0.90f, 0.47f),
    ),
    // Small, round puff.
    CloudRecipe(
      4,
      listOf(
        p(0.36f, 0.22f, 0.17f), p(0.62f, 0.24f, 0.16f), p(0.20f, 0.34f, 0.11f), p(0.82f, 0.35f, 0.10f),
        p(0.14f, 0.41f, 0.06f), p(0.27f, 0.405f, 0.08f), p(0.42f, 0.405f, 0.085f), p(0.58f, 0.405f, 0.085f), p(0.73f, 0.405f, 0.08f), p(0.87f, 0.41f, 0.06f),
      ),
      RectF(0.14f, 0.28f, 0.87f, 0.47f),
    ),
  )

/** Cloud colours: the lit white, the shaded underside and its deepest tone, and the floating shadow. */
private class CloudTones(val light: Int, val shade: Int, val deep: Int, val shadow: Int)

/**
 * Paints one cloud into a bitmap. The body fades from white into a blue-lilac belly; a heavily
 * blurred white mass over the crown makes the top glow without showing any single circle, and soft
 * creases under the crown puffs hint at the lobes. A soft oval shadow floats below.
 */
private fun paintCloud(recipe: CloudRecipe, w: Float, tones: CloudTones): Bitmap {
  val bmp = Bitmap.createBitmap(w.toInt().coerceAtLeast(1), (w * CLOUD_BITMAP_ASPECT).toInt().coerceAtLeast(1), Bitmap.Config.ARGB_8888)
  val canvas = android.graphics.Canvas(bmp)
  val shadow =
    Paint(Paint.ANTI_ALIAS_FLAG).apply {
      color = tones.shadow
      maskFilter = BlurMaskFilter(w * 0.03f, BlurMaskFilter.Blur.NORMAL)
    }
  canvas.drawOval(RectF(w * 0.12f, w * 0.47f, w * 0.88f, w * 0.53f), shadow)

  val body = android.graphics.Path()
  for ((x, y, r) in recipe.puffs) body.addCircle(x * w, y * w, r * w, android.graphics.Path.Direction.CW)
  val b = recipe.base
  body.addRoundRect(b.left * w, b.top * w, b.right * w, b.bottom * w, (b.bottom - b.top) * w / 2, (b.bottom - b.top) * w / 2, android.graphics.Path.Direction.CW)
  val top = recipe.puffs.minOf { it.second - it.third } * w
  val bottom = recipe.puffs.maxOf { it.second + it.third } * w
  canvas.drawPath(
    body,
    Paint(Paint.ANTI_ALIAS_FLAG).apply {
      shader = LinearGradient(0f, top, 0f, bottom, intArrayOf(tones.light, tones.light, tones.shade, tones.deep), floatArrayOf(0f, 0.42f, 0.78f, 1f), Shader.TileMode.CLAMP)
    },
  )

  canvas.save()
  canvas.clipPath(body)
  // The glow: crown puffs lifted a touch and blurred so far that no circle edge survives.
  val glow = android.graphics.Path()
  for (i in 0 until recipe.crown) {
    val (x, y, r) = recipe.puffs[i]
    glow.addCircle((x - r * 0.05f) * w, (y - r * 0.12f) * w, r * w * 0.92f, android.graphics.Path.Direction.CW)
  }
  canvas.drawPath(
    glow,
    Paint(Paint.ANTI_ALIAS_FLAG).apply {
      color = tones.light
      alpha = 242
      maskFilter = BlurMaskFilter(w * 0.045f, BlurMaskFilter.Blur.NORMAL)
    },
  )
  // Creases: a soft shade along the lower rim of each crown puff, curving away from the centre.
  val crease =
    Paint(Paint.ANTI_ALIAS_FLAG).apply {
      style = Paint.Style.STROKE
      strokeWidth = w * 0.022f
      strokeCap = Paint.Cap.ROUND
      color = tones.shade
      alpha = 140
      maskFilter = BlurMaskFilter(w * 0.014f, BlurMaskFilter.Blur.NORMAL)
    }
  for (i in 1 until recipe.crown) {
    val (x, y, r) = recipe.puffs[i]
    val rr = r * w * 0.97f
    canvas.drawArc(RectF(x * w - rr, y * w - rr, x * w + rr, y * w + rr), if (x < 0.5f) 63f else 27f, 90f, false, crease)
  }
  canvas.restore()
  return bmp
}

/** The cloud bitmap is a little taller than the layout box so the floating shadow has room. */
private const val CLOUD_BITMAP_ASPECT = 0.56f

/** Painted clouds, shared across screens so coming back to the library costs nothing. */
private val cloudCache = LruCache<String, ImageBitmap>(24)

/**
 * One fluffy cartoon cloud: white, sunlit puffs on top, a soft blue-lilac underside with little
 * scallops, and a gentle shadow floating beneath. It is painted once, off the main thread, and
 * fades in when ready; after that drifting and scrolling cost nothing.
 */
@Composable
fun Cloud(modifier: Modifier = Modifier, width: Dp = 160.dp, variant: Int = 0, alpha: Float = 1f, burstable: Boolean = false) {
  val c = Tali.colors
  val px = with(LocalDensity.current) { width.toPx() }
  val dark = c.isDark
  val key = "$variant/${px.toInt()}/$dark/${c.skyCloudMid}"
  val image by
    produceState(cloudCache.get(key), key) {
      // A new key (another size, dark mode or colour family) paints its own cloud; the old one stays until then.
      val cached = cloudCache.get(key)
      if (cached != null) value = cached
      else {
        val tones = CloudTones(c.skyCloudTop, c.skyCloudMid, c.skyCloudLow, c.skyCloudShadow)
        value =
          withContext(Dispatchers.Default) {
            val bmp = paintCloud(RECIPES[variant % RECIPES.size], px, tones)
            bmp.prepareToDraw()
            bmp.asImageBitmap().also { cloudCache.put(key, it) }
          }
      }
    }
  val shown by animateFloatAsState(if (image != null) 1f else 0f, tween(700), label = "cloud")
  if (!burstable) {
    Spacer(
      modifier.size(width, width * 0.5f).graphicsLayer { this.alpha = alpha * shown }.drawBehind { image?.let { drawImage(it) } }
    )
    return
  }
  // Tapped, it bursts: swells a touch and melts into the same mist things leave on, then quietly
  // forms again a few seconds later.
  val gone = remember { Animatable(0f) }
  val puff = remember { Animatable(1f) }
  var bursts by remember { mutableIntStateOf(0) }
  // In a sky, it forms again somewhere else: [shift] from where it was laid out, in pixels.
  val room = LocalSkyRoom.current
  val me = remember { Any() }
  var shift by remember { mutableStateOf(Offset.Zero) }
  var laidOut by remember { mutableStateOf<Rect?>(null) }
  val density = LocalDensity.current
  androidx.compose.runtime.DisposableEffect(room) { onDispose { room?.spots?.remove(me) } }
  LaunchedEffect(bursts) {
    if (bursts == 0) return@LaunchedEffect
    coroutineScope {
      launch {
        puff.snapTo(0f)
        puff.animateTo(1f, tween(BURST_MIST_MS, easing = LinearEasing))
      }
      gone.animateTo(1f, tween(ELEMENT_LEAVE_MS, easing = EaseOutStrong))
    }
    delay(REFORM_AFTER_MS)
    val base = laidOut
    if (room != null && base != null) {
      room.newPlace(me, base, shift, density)?.let {
        shift = it
        room.spots[me] = base.translate(it)
      }
    }
    gone.animateTo(0f, tween(1100, easing = EaseOutStrong))
  }
  Box(
    modifier
      .onGloballyPositioned {
        val r = Rect(it.positionInRoot(), it.size.toSize())
        laidOut = r
        room?.spots?.set(me, r.translate(shift))
      }
      // Moved by a layer, so taps follow it: Compose hit-tests through layer translations.
      .graphicsLayer {
        translationX = shift.x
        translationY = shift.y
      }
      .size(width, width * 0.5f)
  ) {
    Spacer(
      Modifier.matchParentSize()
        .layerWithRoom(width * 0.12f) {
          val g = gone.value
          this.alpha = alpha * shown * (1f - g)
          val sc = 1f + 0.08f * g
          scaleX = sc
          scaleY = sc
          renderEffect =
            if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.S && g > 0.02f && g < 0.98f) {
              val r = (8.dp.toPx() * g).roundToInt().toFloat().coerceAtLeast(1f)
              BlurEffect(r, r, TileMode.Decal)
            } else null
        }
        .drawBehind { image?.let { drawImage(it) } }
    )
    CloudPuff({ puff.value }, Modifier.matchParentSize())
    // Taps land only on the cloud and just round it (an oval), never the far corners of its box: a
    // layer's shape limits where it's hit, so two clouds whose boxes overlap at the corners can
    // both still be burst. Not while it's still away.
    Spacer(
      Modifier.matchParentSize()
        .graphicsLayer {
          clip = true
          shape = CloudHitShape
        }
        .pointerInput(Unit) { detectTapGestures { if (gone.value < 0.3f) bursts++ } }
    )
  }
}

/** Where a cloud takes taps: an oval a little wider than its box ((x² + y²) ≤ 1.3 of its half sizes), cut to the box. */
private val CloudHitShape = androidx.compose.foundation.shape.GenericShape { size, _ ->
  val k = kotlin.math.sqrt(HIT_REACH)
  val w = size.width * k
  val h = size.height * k
  addOval(Rect(size.width / 2f - w / 2f, size.height / 2f - h / 2f, size.width / 2f + w / 2f, size.height / 2f + h / 2f))
}

/** How far round a cloud a tap still bursts it, as (x² + y²) of its half sizes. */
private const val HIT_REACH = 1.3f

/** Whether the tap ovals of clouds in boxes [a] and [b] (each grown by [gap]) meet. */
private fun ovalsMeet(a: Rect, b: Rect, gap: Float): Boolean {
  if (!a.inflate(gap).overlaps(b.inflate(gap))) return false
  val k = kotlin.math.sqrt(HIT_REACH)
  fun inside(r: Rect, x: Float, y: Float): Boolean {
    val rx = r.width / 2f * k + gap
    val ry = r.height / 2f * k + gap
    val dx = (x - r.center.x) / rx
    val dy = (y - r.center.y) / ry
    return dx * dx + dy * dy <= 1f
  }
  // Points round each oval (and its middle) inside the other.
  for (i in 0 until 32) {
    val t = i / 32f * 2f * Math.PI.toFloat()
    val c = kotlin.math.cos(t)
    val s = kotlin.math.sin(t)
    if (inside(b, a.center.x + c * a.width / 2f * k, a.center.y + s * a.height / 2f * k)) return true
    if (inside(a, b.center.x + c * b.width / 2f * k, b.center.y + s * b.height / 2f * k)) return true
  }
  return inside(a, b.center.x, b.center.y) || inside(b, a.center.x, a.center.y)
}

/**
 * The sky the clouds share, so one that bursts can form again somewhere else without sitting on
 * another cloud (a cloud covered by another's box couldn't be tapped) or on [keepClear] (☰).
 * Everything is in root pixels; [spots] is where each cloud is now.
 */
class SkyRoom {
  var area: Rect? = null
  var keepClear: Rect? = null
  val spots = mutableMapOf<Any, Rect>()

  /**
   * A new place for the cloud laid out at [base] (now moved by [shift]): anywhere across the sky,
   * at about its own height (big clouds stay high, far ones low), clear of the others and of
   * [keepClear], and far enough from where it was to notice. Null when there's no such place.
   */
  fun newPlace(me: Any, base: Rect, shift: Offset, density: androidx.compose.ui.unit.Density): Offset? {
    val a = area ?: return null
    val gap = with(density) { 6.dp.toPx() }
    val rise = with(density) { 22.dp.toPx() }
    val bleed = with(density) { 20.dp.toPx() }
    val w = base.width
    val h = base.height
    val minX = a.left - bleed
    val maxX = a.right + bleed - w
    if (maxX <= minX) return null
    val minY = maxOf(a.top, base.top - rise)
    val maxY = maxOf(minY, minOf(a.bottom - h, base.top + rise))
    val now = base.translate(shift)
    val others = spots.filterKeys { it !== me }.values
    val random = kotlin.random.Random
    repeat(200) {
      val x = minX + random.nextFloat() * (maxX - minX)
      val y = minY + random.nextFloat() * (maxY - minY)
      val spot = Rect(x, y, x + w, y + h)
      if (kotlin.math.abs(x - now.left) < w * 0.5f) return@repeat
      if (others.any { ovalsMeet(it, spot, gap) }) return@repeat
      if (keepClear?.overlaps(spot) == true) return@repeat
      return Offset(x - base.left, y - base.top)
    }
    return null
  }
}

val LocalSkyRoom = androidx.compose.runtime.staticCompositionLocalOf<SkyRoom?> { null }

/** How long a burst cloud's mist lasts, and how long before the cloud forms again. */
private const val BURST_MIST_MS = 640
private const val REFORM_AFTER_MS = 4000L

/**
 * A cloud that drifts sideways [driftDp] each way, out and back once per [periodMs], on its own GPU
 * layer (no re-layout, no re-draw). About 30 updates a second look smooth at this speed and keep the
 * tablet cool while the library sits open; it follows the frame clock, so it stops in the background.
 */
@Composable
fun DriftingCloud(modifier: Modifier = Modifier, width: Dp, variant: Int = 0, driftDp: Float = 10f, periodMs: Int = 9000, alpha: Float = 1f, burstable: Boolean = false) {
  // The minimal look has no decorative clouds.
  if (com.tali.notes.theme.LocalMinimal.current) return
  var x by remember { mutableFloatStateOf(0f) }
  LaunchedEffect(periodMs) {
    val start = withFrameMillis { it }
    val ease = androidx.compose.animation.core.CubicBezierEasing(0.42f, 0f, 0.58f, 1f)
    while (true) {
      // Out and back once per period, eased in and out each way (the iPad app's drift).
      val phase = ((withFrameMillis { it } - start) % periodMs) / periodMs.toFloat() * 2f
      x = if (phase < 1f) -1f + 2f * ease.transform(phase) else 1f - 2f * ease.transform(phase - 1f)
      delay(32)
    }
  }
  Cloud(modifier.graphicsLayer { translationX = x * driftDp * density }, width = width, variant = variant, alpha = alpha, burstable = burstable)
}

/** The sky that sits behind the top of a screen: blue into lilac, fading into the page below. */
@Composable
fun SkyBand(modifier: Modifier = Modifier, height: Dp = 320.dp, fadeTo: Color = Tali.colors.background) {
  val c = Tali.colors
  val left = c.skyFrom
  val right = c.skyTo
  Canvas(modifier.fillMaxWidth().height(height)) {
    drawRect(Brush.linearGradient(listOf(left, right), start = Offset.Zero, end = Offset(size.width, size.height * 0.6f)))
    drawRect(Brush.verticalGradient(0.35f to Color.Transparent, 1f to fadeTo))
  }
}

/** Clouds scattered across a sky band. [clearOfMenu]: a phone on its side, where the top-left cloud would sit on ☰. */
@Composable
fun BoxScope.SkyClouds(widthDp: Int = 1334, clearOfMenu: Boolean = false) {
  val room = remember { SkyRoom() }
  val density = LocalDensity.current
  // The sky's own box, so a cloud that bursts forms again inside it.
  Spacer(
    Modifier.matchParentSize().onGloballyPositioned {
      val r = Rect(it.positionInRoot(), it.size.toSize())
      room.area = r
      room.keepClear = if (clearOfMenu) with(density) { Rect(r.left, r.top, r.left + 96.dp.toPx(), r.top + 120.dp.toPx()) } else null
    }
  )
  androidx.compose.runtime.CompositionLocalProvider(LocalSkyRoom provides room) { SkyCloudsIn(widthDp, clearOfMenu) }
}

@Composable
private fun BoxScope.SkyCloudsIn(widthDp: Int, clearOfMenu: Boolean) {
  if (widthDp < 1100) {
    CompactSkyClouds(widthDp, clearOfMenu)
    return
  }
  // Two small, faded clouds further away, drifting slower: a little depth behind the big ones.
  DriftingCloud(Modifier.align(Alignment.TopStart).offset(x = 196.dp, y = 104.dp), width = 96.dp, variant = 1, driftDp = 5f, periodMs = 23000, alpha = 0.55f, burstable = true)
  DriftingCloud(Modifier.align(Alignment.TopEnd).offset(x = (-196).dp, y = 118.dp), width = 84.dp, variant = 2, driftDp = 4f, periodMs = 26000, alpha = 0.5f, burstable = true)
  DriftingCloud(Modifier.align(Alignment.TopStart).offset(x = (-24).dp, y = 18.dp), width = 190.dp, variant = 2, driftDp = 8f, periodMs = 14000, burstable = true)
  DriftingCloud(Modifier.align(Alignment.TopStart).offset(x = 300.dp, y = 8.dp), width = 230.dp, variant = 1, driftDp = 12f, periodMs = 17000, burstable = true)
  DriftingCloud(Modifier.align(Alignment.TopCenter).offset(x = 170.dp, y = 12.dp), width = 260.dp, variant = 0, driftDp = 14f, periodMs = 20000, burstable = true)
  DriftingCloud(Modifier.align(Alignment.TopEnd).offset(x = (-20).dp, y = 26.dp), width = 170.dp, variant = 2, driftDp = 8f, periodMs = 12000, burstable = true)
  Sparkle(Modifier.align(Alignment.TopStart).offset(x = 230.dp, y = 40.dp), size = 11.dp, color = Color.White)
  Sparkle(Modifier.align(Alignment.TopCenter).offset(x = (-60).dp, y = 26.dp), size = 13.dp, color = Color.White)
  Sparkle(Modifier.align(Alignment.TopEnd).offset(x = (-230).dp, y = 76.dp), size = 9.dp, color = Color.White.copy(alpha = 0.85f))
}

/** The same sky for a narrow screen (a tablet held upright): three big clouds spread by width, one small one far away. */
@Composable
private fun BoxScope.CompactSkyClouds(widthDp: Int, clearOfMenu: Boolean) {
  if (widthDp < 600) {
    // A phone: just three, none over another (a tap on one covered by another's box did nothing).
    DriftingCloud(Modifier.align(Alignment.TopStart).offset(x = (-22).dp, y = 20.dp), width = (widthDp * 0.4f).dp, variant = 2, driftDp = 5f, periodMs = 14000, burstable = true)
    DriftingCloud(Modifier.align(Alignment.TopStart).offset(x = (widthDp * 0.4f).dp, y = 14.dp), width = (widthDp * 0.58f).dp, variant = 0, driftDp = 7f, periodMs = 19000, burstable = true)
    DriftingCloud(Modifier.align(Alignment.TopStart).offset(x = (widthDp * 0.46f).dp, y = (18f + widthDp * 0.29f).dp), width = 90.dp, variant = 1, driftDp = 5f, periodMs = 23000, alpha = 0.55f, burstable = true)
    Sparkle(Modifier.align(Alignment.TopStart).offset(x = (widthDp * 0.4f).dp, y = 96.dp), size = 11.dp, color = Color.White)
    return
  }
  DriftingCloud(Modifier.align(Alignment.TopStart).offset(x = 170.dp, y = 110.dp), width = 90.dp, variant = 1, driftDp = 5f, periodMs = 23000, alpha = 0.55f, burstable = true)
  if (!clearOfMenu) DriftingCloud(Modifier.align(Alignment.TopStart).offset(x = (-24).dp, y = 18.dp), width = 180.dp, variant = 2, driftDp = 8f, periodMs = 14000, burstable = true)
  DriftingCloud(Modifier.align(Alignment.TopStart).offset(x = (widthDp * 0.36f).dp, y = 10.dp), width = 230.dp, variant = 0, driftDp = 12f, periodMs = 19000, burstable = true)
  DriftingCloud(Modifier.align(Alignment.TopEnd).offset(x = (-16).dp, y = 30.dp), width = 160.dp, variant = 2, driftDp = 8f, periodMs = 12000, burstable = true)
  Sparkle(Modifier.align(Alignment.TopStart).offset(x = 214.dp, y = 42.dp), size = 11.dp, color = Color.White)
  Sparkle(Modifier.align(Alignment.TopEnd).offset(x = (-190).dp, y = 96.dp), size = 9.dp, color = Color.White.copy(alpha = 0.85f))
}

/** A four-point sparkle. */
@Composable
fun Sparkle(modifier: Modifier = Modifier, size: Dp = 10.dp, color: Color) {
  Canvas(modifier.size(size)) {
    val w = this.size.width
    val cx = w / 2
    val p = Path().apply {
      moveTo(cx, 0f)
      quadraticTo(cx, cx, w, cx)
      quadraticTo(cx, cx, cx, w)
      quadraticTo(cx, cx, 0f, cx)
      quadraticTo(cx, cx, cx, 0f)
      close()
    }
    drawPath(p, color)
  }
}
