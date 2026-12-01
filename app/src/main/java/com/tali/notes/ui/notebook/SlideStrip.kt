package com.tali.notes.ui.notebook

import android.content.Context
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.systemGestureExclusion
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.util.VelocityTracker
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.tali.notes.R
import com.tali.notes.canvas.Document
import com.tali.notes.data.DocKind
import com.tali.notes.model.CanvasItem
import com.tali.notes.theme.Tali
import com.tali.notes.ui.components.EaseOutStrong
import com.tali.notes.ui.components.cloudSurface
import kotlinx.coroutines.launch

/**
 * The strip of pages down the left of the viewer (a PDF, slides or pictures, just looking): every
 * page small, the one in view ringed, tap one to glide to it. About 15% of a tablet's width, and
 * the pages are fitted beside it ([onRoom]) instead of under it.
 *
 * It closes by sliding it away to the left (or its ‹), leaving a small tab at the edge that brings
 * it back (tap, or pull it out); the strip follows the finger either way and settles with a strong
 * ease-out, quicker leaving than arriving. Open or closed is kept for next time, per device. On a
 * phone it starts closed and floats over the page (no room to share), closing after a page is chosen.
 */
@Composable
fun SlideStrip(
  vm: NotebookViewModel,
  doc: Document,
  count: Int,
  current: Int,
  version: Int,
  kind: DocKind,
  phone: Boolean,
  onGo: (Int) -> Unit,
  onRoom: (px: Float, glide: Boolean) -> Unit,
  modifier: Modifier = Modifier,
  // Where the strip shows on screen (root px): the panel while it's out, the small tab while it's
  // away. The toolbars' mist plays there: this composable fills the screen's height, and its own
  // bounds put mist down the whole left side even with only the tab showing (the owner, 1 Dec 2026).
  onFrame: (androidx.compose.ui.geometry.Rect) -> Unit = {},
) {
  val c = Tali.colors
  val context = LocalContext.current
  val prefs = remember { context.getSharedPreferences(PREFS, Context.MODE_PRIVATE) }
  val density = LocalDensity.current
  val screen = LocalConfiguration.current.screenWidthDp
  val stripW: Dp = stripWidth(screen, phone)
  val stripPx = with(density) { stripW.toPx() }
  val edgePx = with(density) { EDGE.toPx() }
  // 1 = open, 0 = tucked away. Follows the finger while dragged.
  val shown = remember { Animatable(if (!phone && prefs.getBoolean(KEY_OPEN, true)) 1f else 0f) }
  val scope = rememberCoroutineScope()
  fun settle(open: Boolean) {
    if (!phone) prefs.edit().putBoolean(KEY_OPEN, open).apply()
    // The pages make room (or take it back) as the strip moves.
    onRoom(if (open && !phone) stripPx + edgePx + with(density) { GAP.toPx() } else 0f, true)
    scope.launch { shown.animateTo(if (open) 1f else 0f, tween(if (open) 260 else 200, easing = EaseOutStrong)) }
  }
  // Its room on arriving is taken at once (the page opens in place); moving it glides the pages.
  LaunchedEffect(Unit) { onRoom(if (shown.value == 1f && !phone) stripPx + edgePx + with(density) { GAP.toPx() } else 0f, false) }
  DisposableEffect(Unit) { onDispose { onRoom(0f, true) } }
  val frames = remember { arrayOfNulls<androidx.compose.ui.geometry.Rect>(2) } // tab, panel
  fun report() {
    val out = shown.value > 0.5f
    (if (out) frames[1] else frames[0])?.let(onFrame)
  }
  LaunchedEffect(Unit) { snapshotFlow { shown.value > 0.5f }.collect { report() } }
  val tracker = remember { VelocityTracker() }
  // A horizontal drag on the strip or the tab moves it; let go and it settles by where and how fast.
  val drag =
    Modifier.pointerInput(stripPx) {
      detectHorizontalDragGestures(
        onDragStart = { tracker.resetTracking() },
        onDragEnd = {
          val v = tracker.calculateVelocity().x
          val open = if (kotlin.math.abs(v) > 600f) v > 0 else shown.value > 0.5f
          settle(open)
        },
        onDragCancel = { settle(shown.value > 0.5f) },
      ) { change, dx ->
        tracker.addPosition(change.uptimeMillis, change.position)
        change.consume()
        scope.launch { shown.snapTo((shown.value + dx / (stripPx + edgePx)).coerceIn(0f, 1f)) }
      }
    }
  Box(modifier.fillMaxHeight()) {
    // The tab left at the edge while the strip is away.
    val tabAlpha = (1f - shown.value * 1.6f).coerceIn(0f, 1f)
    if (tabAlpha > 0f) {
      val showLabel = stringResource(R.string.show_pages)
      Column(
        Modifier.align(Alignment.CenterStart)
          .graphicsLayer {
            alpha = tabAlpha
            translationX = -shown.value * 24.dp.toPx()
          }
          // Pulled from the screen's edge, not Android's back gesture.
          .systemGestureExclusion()
          .then(drag)
          .width(30.dp)
          .height(86.dp)
          .onGloballyPositioned { frames[0] = it.boundsInRoot(); report() }
          .cloudSurface(radius = 14.dp, shadowDepth = 5.dp)
          .clickable(onClickLabel = showLabel) { settle(true) }
          .semantics { contentDescription = showLabel },
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
      ) {
        Icon(Icons.AutoMirrored.Outlined.KeyboardArrowRight, null, tint = c.accent, modifier = Modifier.size(22.dp))
        Text("${current + 1}", style = MaterialTheme.typography.labelSmall, color = c.inkMuted, textAlign = TextAlign.Center)
      }
    }
    if (shown.value > 0f) {
      Column(
        Modifier.padding(start = EDGE)
          .width(stripW)
          .fillMaxHeight()
          .graphicsLayer {
            translationX = -(1f - shown.value) * (stripPx + edgePx * 2)
            alpha = (shown.value * 1.4f).coerceAtMost(1f)
          }
          .then(drag)
          .onGloballyPositioned { frames[1] = it.boundsInRoot(); report() }
          .cloudSurface(radius = 20.dp, shadowDepth = 7.dp),
      ) {
        Row(Modifier.fillMaxWidth().padding(start = 14.dp, end = 4.dp, top = 6.dp), verticalAlignment = Alignment.CenterVertically) {
          Column(Modifier.weight(1f)) {
            // Shrinks rather than cutting off: "Diapositives" lost its last letter at the strip's narrowest.
            com.tali.notes.ui.components.FitText(
              stringResource(if (kind == DocKind.SLIDES) R.string.slides else R.string.pages),
              style = MaterialTheme.typography.titleSmall,
              color = c.ink,
            )
            Text("${current + 1} / $count", style = MaterialTheme.typography.labelSmall, color = c.inkFaint, maxLines = 1)
          }
          val hideLabel = stringResource(R.string.hide_pages)
          Box(
            Modifier.size(40.dp).clip(RoundedCornerShape(12.dp)).clickable(onClickLabel = hideLabel) { settle(false) }.semantics { contentDescription = hideLabel },
            contentAlignment = Alignment.Center,
          ) {
            Icon(Icons.AutoMirrored.Outlined.KeyboardArrowLeft, null, tint = c.inkMuted, modifier = Modifier.size(24.dp))
          }
        }
        StripPages(vm, doc, count, current, version, Modifier.weight(1f)) { i ->
          onGo(i)
          if (phone) settle(false)
        }
      }
    }
  }
}

@Composable
private fun StripPages(vm: NotebookViewModel, doc: Document, count: Int, current: Int, version: Int, modifier: Modifier, onGo: (Int) -> Unit) {
  val c = Tali.colors
  val list = rememberLazyListState(initialFirstVisibleItemIndex = (current - 1).coerceIn(0, (count - 1).coerceAtLeast(0)))
  // The page in view stays in view in the strip.
  LaunchedEffect(current) {
    val visible = list.layoutInfo.visibleItemsInfo
    val fully = visible.filter { it.offset >= 0 && it.offset + it.size <= list.layoutInfo.viewportEndOffset }.map { it.index }
    if (current !in fully) list.animateScrollToItem((current - 1).coerceAtLeast(0))
  }
  val items = remember(version, count) { doc.all.toList() }
  val aspect = vm.pageLayout.aspect
  val fade = c.surface
  LazyColumn(
    state = list,
    modifier = modifier.fillMaxWidth().drawWithContent {
      drawContent()
      // A soft fade at the bottom while there's more to scroll to.
      if (list.canScrollForward) drawRect(Brush.verticalGradient(listOf(Color.Transparent, fade), startY = size.height - 28.dp.toPx(), endY = size.height), topLeft = Offset(0f, size.height - 28.dp.toPx()))
    },
    contentPadding = PaddingValues(start = 6.dp, end = 12.dp, top = 6.dp, bottom = 14.dp),
    verticalArrangement = Arrangement.spacedBy(10.dp),
  ) {
    items(count, key = { it }) { i ->
      StripPage(vm, items, i, version, aspect, selected = i == current) { onGo(i) }
    }
  }
}

@Composable
private fun StripPage(vm: NotebookViewModel, items: List<CanvasItem>, index: Int, version: Int, aspect: Float, selected: Boolean, onClick: () -> Unit) {
  val c = Tali.colors
  val image by produceState<ImageBitmap?>(null, index, version, items) { value = vm.pageThumbnail(items, index, 360)?.asImageBitmap() }
  val interaction = remember { MutableInteractionSource() }
  val pressed by interaction.collectIsPressedAsState()
  val press by androidx.compose.animation.core.animateFloatAsState(if (pressed) 0.96f else 1f, tween(if (pressed) 90 else 160, easing = EaseOutStrong), label = "stripPress")
  val ring by androidx.compose.animation.animateColorAsState(if (selected) c.accent else c.line, tween(180, easing = EaseOutStrong), label = "stripRing")
  val ringW by androidx.compose.animation.core.animateDpAsState(if (selected) 2.5.dp else 1.dp, tween(180, easing = EaseOutStrong), label = "stripRingW")
  val shape = RoundedCornerShape(8.dp)
  val label = stringResource(R.string.look_at_page_n, index + 1)
  Row(verticalAlignment = Alignment.Top) {
    Text(
      "${index + 1}",
      style = MaterialTheme.typography.labelMedium,
      color = if (selected) c.accent else c.inkFaint,
      textAlign = TextAlign.End,
      maxLines = 1,
      modifier = Modifier.width(24.dp).padding(end = 6.dp, top = 2.dp),
    )
    Box(
      Modifier.weight(1f)
        .aspectRatio(aspect)
        .graphicsLayer {
          scaleX = press
          scaleY = press
        }
        .shadow(if (selected) 6.dp else 2.dp, shape, ambientColor = c.blue.copy(alpha = 0.12f), spotColor = c.accent.copy(alpha = 0.18f))
        .clip(shape)
        .background(Color.White)
        .border(ringW, ring, shape)
        .clickable(interactionSource = interaction, indication = null, onClickLabel = label, onClick = onClick)
    ) {
      image?.let { Image(it, null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize()) }
    }
  }
}

private fun stripWidth(screenDp: Int, phone: Boolean): Dp =
  if (phone) (screenDp * 0.34f).coerceIn(104f, 150f).dp else (screenDp * 0.15f).coerceIn(132f, 212f).dp

/**
 * The room (px) the strip will take when it arrives, so a PDF or slides open already fitted beside
 * it instead of fitting the whole width first and then jumping (or gliding) over.
 */
@Composable
fun expectedStripRoom(phone: Boolean): Float {
  val context = LocalContext.current
  val density = LocalDensity.current
  val screen = LocalConfiguration.current.screenWidthDp
  return remember(phone, screen) {
    val open = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean(KEY_OPEN, true)
    if (phone || !open) 0f else with(density) { stripWidth(screen, false).toPx() + EDGE.toPx() + GAP.toPx() }
  }
}

private val EDGE = 12.dp
private val GAP = 8.dp
private const val PREFS = "viewer"
private const val KEY_OPEN = "strip_open"
