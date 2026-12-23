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
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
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
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.animateScrollBy
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.scrollBy
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.composed
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.zIndex
import com.tali.notes.tr
import com.tali.notes.ui.components.TaliIcons
import com.tali.notes.ui.library.HoldMenuColumns
import com.tali.notes.ui.library.HoldMenuItem
import com.tali.notes.ui.library.LibraryHold
import com.tali.notes.ui.library.LocalLibraryHold
import com.tali.notes.ui.library.holdMenu
import androidx.compose.ui.layout.positionInWindow
import androidx.compose.ui.unit.toSize
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

/**
 * The strip of pages down the left of a notebook with pages, a PDF, slides or pictures: every page
 * small, the one in view ringed, tap one to glide to it. About 15% of a tablet's width, and the
 * pages are fitted beside it ([onRoom]) instead of under it. While writing ([actions]), holding a
 * page opens its menu, holding and moving on carries it to another place, and the last tile adds a page.
 *
 * It closes by sliding it away to the left (or its ‹), leaving a small tab at the edge that brings
 * it back (tap, or pull it out); the strip follows the finger either way and settles with a strong
 * ease-out, quicker leaving than arriving. Open or closed is kept for next time, per device, apart
 * for notebooks (closed at first), files (open at first) and files of one page (closed at first). On a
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
  /** What can be done to a page, or null while just looking. */
  actions: StripActions?,
  onLook: (Int) -> Unit,
  onOpenInPages: (Int) -> Unit,
  onGo: (Int) -> Unit,
  onRoom: (px: Float, glide: Boolean) -> Unit,
  modifier: Modifier = Modifier,
  // Where the strip shows on screen (root px): the panel while it's out, the small tab while it's
  // away. The toolbars' mist plays there: this composable fills the screen's height, and its own
  // bounds put mist down the whole left side even with only the tab showing (the owner, 1 Dec 2026).
  onFrame: (androidx.compose.ui.geometry.Rect) -> Unit = {},
  // A page deleted from its preview: it goes into mist here too, then [StripActions.onDelete] is called.
  deletePage: Int? = null,
  onDeleteTaken: () -> Unit = {},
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
  val shown = remember { Animatable(if (!phone && stripOpen(prefs, kind, count)) 1f else 0f) }
  val scope = rememberCoroutineScope()
  fun settle(open: Boolean) {
    if (!phone) prefs.edit().putBoolean(stripKey(kind, count), open).apply()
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
  // A deleted page's mist drifts over the strip's edges instead of being cut off by its list.
  com.tali.notes.ui.components.PuffLayerHost(modifier.fillMaxHeight()) {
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
        StripPages(vm, doc, count, current, version, Modifier.weight(1f), actions, onLook, onOpenInPages, deletePage, onDeleteTaken) { i ->
          onGo(i)
          if (phone) settle(false)
        }
      }
    }
  }
}

/** How far the strip scrolls (px, down is more) to show a page at [top], [size] tall, with some of its neighbour, between [from] and [to]. */
internal fun stripFollow(top: Float, size: Float, from: Float, to: Float): Float {
  val room = (size * 0.4f).coerceAtMost((to - from - size) / 2).coerceAtLeast(0f)
  return when {
    top - room < from -> top - room - from
    top + size + room > to -> top + size + room - to
    else -> 0f
  }
}

/** What the page strip can do to a page (0 is the first); [onMove] takes the pages' new order and what to say. */
class StripActions(
  val onAddAfter: (Int) -> Unit,
  val onDuplicate: (Int) -> Unit,
  val canClear: (Int) -> Boolean,
  val onClear: (Int) -> Unit,
  val onDelete: (Int) -> Unit,
  val onMove: (order: List<Int>, message: String) -> Unit,
)

/** A page in the strip: it keeps its key and picture as pages are added, moved and taken away round it. */
private class Slot(val key: Long, page: Int, image: ImageBitmap? = null) {
  /** Which page it is in the notebook. */
  var page by mutableIntStateOf(page)
  var image by mutableStateOf(image)
  /** Deleted: it's turning into mist, and goes when that has cleared. */
  var leaving by mutableStateOf(false)
}

@Composable
private fun StripPages(vm: NotebookViewModel, doc: Document, count: Int, current: Int, version: Int, modifier: Modifier, actions: StripActions?, onLook: (Int) -> Unit, onOpenInPages: (Int) -> Unit, deletePage: Int?, onDeleteTaken: () -> Unit, onGo: (Int) -> Unit) {
  val c = Tali.colors
  val list = rememberLazyListState(initialFirstVisibleItemIndex = (current - 1).coerceIn(0, (count - 1).coerceAtLeast(0)))
  val density = LocalDensity.current.density
  val keys = remember { longArrayOf(0L) }
  val slots = remember { mutableStateListOf<Slot>() }
  fun slot(page: Int, image: ImageBitmap? = null) = Slot(keys[0]++, page, image)
  // The page she's on keeps its outline while the notebook is laid out anew after a page is dropped:
  // its number changes a moment before the notebook says which page is in view.
  val now by rememberUpdatedState(current)
  var outlined by remember { mutableStateOf<Slot?>(null) }
  LaunchedEffect(outlined) {
    if (outlined == null) return@LaunchedEffect
    kotlinx.coroutines.delay(400)
    outlined = null
  }
  /** Slots stand for the pages in the order they show now. */
  fun renumber() = slots.forEachIndexed { i, s -> s.page = i }

  // ---- Carrying a page: it follows the finger, the others make way, and it lands where it shows.
  var held by remember { mutableStateOf<Slot?>(null) }
  // The carried page's top in the list's view, following the finger; and where on it the finger is.
  var top by remember { mutableFloatStateOf(0f) }
  var grab by remember { mutableFloatStateOf(0f) }
  var landing by remember { mutableStateOf(false) }
  val glide = remember { Animatable(0f) }
  val scope = rememberCoroutineScope()

  // Pages added or gone elsewhere (an undo, the pages card, writing past the end).
  if (slots.size != count && held == null) {
    while (slots.size > count) slots.removeAt(slots.lastIndex)
    while (slots.size < count) slots += slot(slots.size)
    renumber()
  }
  // The page in view stays in view in the strip, also when the strip gets shorter (the toolbars arriving on a phone).
  val tall by remember { androidx.compose.runtime.derivedStateOf { list.layoutInfo.viewportSize.height } }
  LaunchedEffect(current, tall) {
    if (held != null) return@LaunchedEffect
    // Only as far as it takes to show it with some of its neighbour: bringing the page before it to the
    // top jumped by most of the strip each time the notebook reached the next page (the owner, 23 Dec 2026).
    val info = list.layoutInfo
    val any = info.visibleItemsInfo.firstOrNull { it.key is Long } ?: return@LaunchedEffect
    val step = any.size + info.mainAxisItemSpacing
    val move = stripFollow((any.offset + (current - any.index) * step).toFloat(), any.size.toFloat(), info.viewportStartOffset.toFloat(), info.viewportEndOffset.toFloat())
    if (move == 0f) return@LaunchedEffect
    // Far away, it starts from close by instead of running past every page between.
    val far = 2f * info.viewportSize.height
    if (kotlin.math.abs(move) > far) list.scrollBy(move - far * kotlin.math.sign(move))
    list.animateScrollBy(move.coerceIn(-far, far), tween(320, easing = EaseOutStrong))
  }
  fun info(s: Slot) = list.layoutInfo.visibleItemsInfo.firstOrNull { it.key == s.key }
  fun lift(s: Slot): Float {
    val me = info(s) ?: return 0f
    return (top - me.offset) * if (landing) glide.value else 1f
  }
  fun reorder() {
    val s = held ?: return
    if (landing) return
    val me = info(s) ?: return
    val middle = top + me.size / 2f
    val over = list.layoutInfo.visibleItemsInfo.firstOrNull { i -> i.key is Long && i.key != s.key && middle >= i.offset && middle <= i.offset + i.size } ?: return
    val to = slots.indexOfFirst { it.key == over.key }
    val from = slots.indexOf(s)
    if (to < 0 || from < 0) return
    // The list keeps its place by the first page on screen: it stays put when that one moves.
    list.requestScrollToItem(list.firstVisibleItemIndex, list.firstVisibleItemScrollOffset)
    slots.removeAt(from)
    slots.add(to, s)
  }
  /** The carried page is in its place: now the notebook is laid out that way too. */
  fun land() {
    val s = held ?: return
    held = null
    landing = false
    val order = slots.map { it.page }
    val was = s.page
    val to = slots.indexOf(s)
    if (order != order.sorted()) outlined = slots.firstOrNull { it.page == now }
    renumber()
    if (order != order.sorted()) actions?.onMove?.invoke(order, tr(R.string.page_n_moved_to_n, was + 1, to + 1))
  }
  fun drop() {
    if (held == null || landing) return
    landing = true
    scope.launch {
      glide.snapTo(1f)
      glide.animateTo(0f, tween(220, easing = EaseOutStrong))
      // Laying the notebook out holds the screen up for a moment: once everything's at rest.
      kotlinx.coroutines.delay(120)
      if (landing) land()
    }
  }
  // A deleted page turns into mist where it is, and is deleted for real when that has cleared.
  var going by remember { mutableStateOf<Slot?>(null) }
  fun finishGoing() {
    val s = going ?: return
    going = null
    if (slots.size < 2 || !slots.remove(s)) return
    val page = s.page
    renumber()
    actions?.onDelete?.invoke(page)
  }
  fun vanish(s: Slot) {
    finishGoing()
    s.leaving = true
    going = s
  }
  LaunchedEffect(going) {
    if (going == null) return@LaunchedEffect
    kotlinx.coroutines.delay(com.tali.notes.ui.components.PUFF_LEAVE_MS.toLong())
    // Never while another page is being carried: that one lands first.
    snapshotFlow { held }.first { it == null }
    finishGoing()
  }
  LaunchedEffect(deletePage) {
    val s = slots.getOrNull(deletePage ?: return@LaunchedEffect)
    onDeleteTaken()
    if (s != null) vanish(s)
  }
  // Left, closed or hidden while a page is still landing or vanishing: it's done all the same.
  fun finishAll() {
    land()
    finishGoing()
  }
  androidx.lifecycle.compose.LifecycleEventEffect(androidx.lifecycle.Lifecycle.Event.ON_PAUSE) { finishAll() }
  val finishNow by rememberUpdatedState(::finishAll)
  DisposableEffect(Unit) { onDispose { finishNow() } }
  // By the strip's top or bottom it scrolls along, while the finger rests there too.
  LaunchedEffect(held, landing) {
    if (held == null || landing) return@LaunchedEffect
    val from = top
    var last = 0L
    var moved = false
    while (true) {
      androidx.compose.runtime.withFrameNanos { now ->
        val dt = if (last == 0L) 0f else ((now - last) / 1e9f).coerceAtMost(0.032f)
        last = now
        if (kotlin.math.abs(top - from) > 12f * density) moved = true
        val view = list.layoutInfo.viewportSize.height.toFloat()
        if (moved && view > 0f) {
          val speed = com.tali.notes.canvas.pagesEdgeSpeed(top + grab - list.layoutInfo.viewportStartOffset, view, density)
          if (speed != 0f && dt > 0f) list.dispatchRawDelta(speed * dt)
          reorder()
        }
      }
    }
  }

  // ---- The hold menu's actions; clearing and deleting ask first.
  var clearing by remember { mutableStateOf<Slot?>(null) }
  var deleting by remember { mutableStateOf<Slot?>(null) }
  fun add(after: Int) {
    slots.add(after + 1, slot(after + 1))
    renumber()
    actions?.onAddAfter?.invoke(after)
  }
  clearing?.let { s ->
    ClearPagesDialog(setOf(s.page), onDismiss = { clearing = null }) {
      clearing = null
      actions?.onClear?.invoke(s.page)
    }
  }
  deleting?.let { s ->
    DeletePageDialog(s.page, onDismiss = { deleting = null }) {
      deleting = null
      vanish(s)
    }
  }

  // Pages glide to new places only while they're really changing places. Left on, the strip following
  // the notebook ended with its pages dropping back and gliding up a second time (the owner's
  // tablet, 23 Dec 2026).
  val order = slots.map { it.key }
  var settled by remember { mutableStateOf(order) }
  LaunchedEffect(order) {
    kotlinx.coroutines.delay(600)
    settled = order
  }
  val place = if (held != null || order != settled) androidx.compose.animation.core.spring(dampingRatio = 0.85f, stiffness = 500f, visibilityThreshold = androidx.compose.ui.unit.IntOffset(1, 1)) else null

  val hold = remember { LibraryHold() }
  hold.haptic = androidx.compose.ui.platform.LocalHapticFeedback.current
  val listAt = remember { arrayOfNulls<LayoutCoordinates>(1) }
  val items = remember(version, count) { doc.all.toList() }
  val aspect = vm.pageLayout.aspect
  val fade = c.surface
  CompositionLocalProvider(LocalLibraryHold provides hold) {
    LazyColumn(
      state = list,
      // While a page is carried only its nearness to an edge scrolls.
      userScrollEnabled = held == null,
      modifier = modifier.fillMaxWidth().onGloballyPositioned { listAt[0] = it }.drawWithContent {
        drawContent()
        // A soft fade at the bottom while there's more to scroll to.
        if (list.canScrollForward) drawRect(Brush.verticalGradient(listOf(Color.Transparent, fade), startY = size.height - 28.dp.toPx(), endY = size.height), topLeft = Offset(0f, size.height - 28.dp.toPx()))
      },
      contentPadding = PaddingValues(start = 6.dp, end = 12.dp, top = 6.dp, bottom = 14.dp),
      verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
      items(slots, key = { it.key }) { s ->
        val carried = s === held
        StripPage(
          vm, items, s, version, aspect,
          number = slots.indexOf(s) + 1,
          count = count,
          selected = outlined?.let { it === s } ?: (s.page == current),
          lifted = carried && !landing,
          actions = actions,
          onAdd = { add(s.page) },
          onDuplicate = {
            val page = s.page
            slots.add(page + 1, slot(page + 1, s.image))
            renumber()
            actions?.onDuplicate?.invoke(page)
          },
          onClear = { clearing = s },
          onDelete = { deleting = s },
          onLook = { onLook(s.page) },
          onOpenInPages = { onOpenInPages(s.page) },
          onCarry = { window ->
            val y = (listAt[0]?.windowToLocal(window)?.y ?: 0f) + list.layoutInfo.viewportStartOffset
            if (held == null) {
              info(s)?.let {
                grab = y - it.offset
                top = it.offset.toFloat()
                held = s
              }
            } else if (!landing) top = y - grab
          },
          onDrop = { drop() },
          modifier = if (carried) Modifier.zIndex(2f).graphicsLayer { translationY = lift(s) } else Modifier.animateItem(fadeInSpec = tween(220), fadeOutSpec = tween(150), placementSpec = place),
        ) {
          if (held == null) {
            outlined = null
            onGo(s.page)
          }
        }
      }
      // At the end, a page with a plus: a new page there.
      if (actions != null) item(key = "add") {
        StripAdd(aspect, Modifier.animateItem(placementSpec = place)) { if (held == null) add(slots.lastIndex) }
      }
    }
  }
}

/** The strip's last tile: a dashed page with a plus that adds a page at the end. */
@Composable
private fun StripAdd(aspect: Float, modifier: Modifier, onAdd: () -> Unit) {
  val c = Tali.colors
  val interaction = remember { MutableInteractionSource() }
  val pressed by interaction.collectIsPressedAsState()
  val press by androidx.compose.animation.core.animateFloatAsState(if (pressed) 0.96f else 1f, tween(if (pressed) 90 else 160, easing = EaseOutStrong), label = "stripAddPress")
  Row(modifier) {
    Spacer(Modifier.width(24.dp))
    Box(
      Modifier.weight(1f)
        .aspectRatio(aspect)
        .graphicsLayer { scaleX = press; scaleY = press }
        .clip(RoundedCornerShape(8.dp))
        .drawBehind {
          val w = 1.5.dp.toPx()
          drawRoundRect(
            c.inkFaint.copy(alpha = 0.6f),
            topLeft = Offset(w / 2, w / 2),
            size = androidx.compose.ui.geometry.Size(size.width - w, size.height - w),
            cornerRadius = androidx.compose.ui.geometry.CornerRadius(8.dp.toPx()),
            style = androidx.compose.ui.graphics.drawscope.Stroke(width = w, pathEffect = androidx.compose.ui.graphics.PathEffect.dashPathEffect(floatArrayOf(6.dp.toPx(), 5.dp.toPx()))),
          )
        }
        .clickable(interactionSource = interaction, indication = null, onClickLabel = stringResource(R.string.add_a_page), onClick = onAdd),
      contentAlignment = Alignment.Center,
    ) { Icon(Icons.Outlined.Add, stringResource(R.string.add_a_page), tint = c.accent, modifier = Modifier.size(26.dp)) }
  }
}

@Composable
private fun StripPage(
  vm: NotebookViewModel,
  items: List<CanvasItem>,
  slot: Slot,
  version: Int,
  aspect: Float,
  number: Int,
  count: Int,
  selected: Boolean,
  lifted: Boolean,
  actions: StripActions?,
  onAdd: () -> Unit,
  onDuplicate: () -> Unit,
  onClear: () -> Unit,
  onDelete: () -> Unit,
  onLook: () -> Unit,
  onOpenInPages: () -> Unit,
  /** The finger (window px) carrying the page; the first call picks it up. */
  onCarry: (Offset) -> Unit,
  onDrop: () -> Unit,
  modifier: Modifier,
  onClick: () -> Unit,
) {
  val c = Tali.colors
  val fresh = rememberPage(vm, items, slot.page, version, 360)
  // The last picture stays until the new one is ready.
  LaunchedEffect(fresh) { if (fresh != null) slot.image = fresh }
  val image = fresh ?: slot.image
  val meta by vm.meta.collectAsState()
  var menu by remember { mutableStateOf(false) }
  // Held, with its menu open or carried, it lifts off the strip; the outline only ever means the page she's on.
  val up = menu || lifted
  val interaction = remember { MutableInteractionSource() }
  val pressed by interaction.collectIsPressedAsState()
  val press by androidx.compose.animation.core.animateFloatAsState(if (up) 1.07f else if (pressed) 0.96f else 1f, tween(if (up) 220 else if (pressed) 90 else 160, easing = EaseOutStrong), label = "stripPress")
  val ring by androidx.compose.animation.animateColorAsState(if (selected) c.accent else c.line, tween(180, easing = EaseOutStrong), label = "stripRing")
  val ringW by androidx.compose.animation.core.animateDpAsState(if (selected) 2.5.dp else 1.dp, tween(180, easing = EaseOutStrong), label = "stripRingW")
  val shade by androidx.compose.animation.core.animateDpAsState(if (up) 16.dp else if (selected) 6.dp else 2.dp, tween(220, easing = EaseOutStrong), label = "stripShade")
  val deep by androidx.compose.animation.core.animateFloatAsState(if (up) 1f else 0f, tween(220, easing = EaseOutStrong), label = "stripDeep")
  val shape = RoundedCornerShape(8.dp)
  val label = stringResource(R.string.look_at_page_n, number)
  val numberAlpha by androidx.compose.animation.core.animateFloatAsState(if (slot.leaving) 0f else 1f, tween(200, easing = EaseOutStrong), label = "stripNumber")
  // Lifted, it's over its neighbours.
  Row(if (menu) Modifier.zIndex(1f).then(modifier) else modifier, verticalAlignment = Alignment.Top) {
    Text(
      "$number",
      style = MaterialTheme.typography.labelMedium,
      color = if (selected) c.accent else c.inkFaint,
      textAlign = TextAlign.End,
      maxLines = 1,
      modifier = Modifier.width(24.dp).padding(end = 6.dp, top = 2.dp).graphicsLayer { alpha = numberAlpha },
    )
    com.tali.notes.ui.components.PuffBox(leaving = slot.leaving, appearing = false, modifier = Modifier.weight(1f)) { Box {
      Box(
        Modifier.fillMaxWidth()
          .aspectRatio(aspect)
          .holdPage(carries = actions != null && count > 1, menuOpen = { menu }, closeMenu = { menu = false }, onCarry = onCarry, onDrop = onDrop)
          .graphicsLayer {
            scaleX = press
            scaleY = press
          }
          .shadow(shade, shape, ambientColor = c.blue.copy(alpha = 0.12f + 0.2f * deep), spotColor = c.accent.copy(alpha = 0.18f + 0.5f * deep))
          .clip(shape)
          .background(if (meta?.dark == true) Color(com.tali.notes.canvas.PaperRenderer.DARK_PAPER) else Color.White)
          .border(ringW, ring, shape)
          .combinedClickable(interactionSource = interaction, indication = null, onClickLabel = label, onLongClick = { menu = true }, onClick = onClick)
      ) {
        image?.let { Image(it, null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize()) }
      }
      // The menu opens beside the page, moved up as far as it takes to show whole.
      var anchor by remember { mutableStateOf(androidx.compose.ui.geometry.Rect.Zero) }
      Box(Modifier.matchParentSize().onGloballyPositioned { anchor = androidx.compose.ui.geometry.Rect(it.positionInWindow(), it.size.toSize()) })
      val screenH = androidx.compose.ui.platform.LocalWindowInfo.current.containerSize.height
      val beside = with(LocalDensity.current) {
        val tall = menuRows(actions, count).let { if (columnsNeeded(it, screenH.toDp().value)) (it + 1) / 2 else it } * 48.dp.toPx() + 20.dp.toPx()
        val at = minOf(anchor.top, screenH - 52.dp.toPx() - tall).coerceAtLeast(48.dp.toPx())
        androidx.compose.ui.unit.DpOffset(anchor.width.toDp() + 8.dp, (at - anchor.bottom).toDp())
      }
      PageMenu(menu, { menu = false }, beside, count, actions, slot, onAdd, onDuplicate, onClear, onDelete, onLook, onOpenInPages)
    } }
  }
}

private fun menuRows(actions: StripActions?, count: Int) = if (actions == null) 2 else if (count > 1) 6 else 5

/** Whether [HoldMenuColumns] puts this many rows in two columns on a screen [heightDp] tall. */
private fun columnsNeeded(rows: Int, heightDp: Float) = rows * 48 + 24 > heightDp - 80

/** A held page's menu: the same look as the library's hold menus. */
@Composable
private fun PageMenu(
  open: Boolean,
  onDismiss: () -> Unit,
  offset: androidx.compose.ui.unit.DpOffset,
  count: Int,
  actions: StripActions?,
  slot: Slot,
  onAdd: () -> Unit,
  onDuplicate: () -> Unit,
  onClear: () -> Unit,
  onDelete: () -> Unit,
  onLook: () -> Unit,
  onOpenInPages: () -> Unit,
) {
  val c = Tali.colors
  val ring = com.tali.notes.ui.components.rememberSlidingSelection()
  DropdownMenu(expanded = open, onDismissRequest = onDismiss, offset = offset, shape = RoundedCornerShape(16.dp), containerColor = c.surface, modifier = Modifier.holdMenu(ring)) {
    @Composable
    fun Item(key: String, icon: androidx.compose.ui.graphics.vector.ImageVector, words: Int, tint: Color? = null, act: () -> Unit) =
      HoldMenuItem(key, ring, text = { Text(stringResource(words), color = tint ?: Color.Unspecified) }, leadingIcon = { if (tint != null) Icon(icon, null, tint = tint) else Icon(icon, null) }, onClick = {
        onDismiss()
        act()
      })
    // A page with nothing added to it has nothing to clear: the row is there, faint.
    val clears = remember(open) { actions?.canClear?.invoke(slot.page) == true }
    HoldMenuColumns(rows = menuRows(actions, count), actions = {
      Item("p1", TaliIcons.LookCloser, R.string.look_closer, act = onLook)
      if (actions != null) {
        Item("p2", TaliIcons.PageAdd, R.string.add_a_page_after, act = onAdd)
        Item("p3", TaliIcons.DuplicatePage, R.string.duplicate, act = onDuplicate)
      }
    }, side = {
      Item("p4", TaliIcons.Grid, R.string.open_in_pages, act = onOpenInPages)
      if (clears) Item("p5", TaliIcons.Eraser, R.string.clear_page, act = onClear)
      else if (actions != null) DropdownMenuItem(text = { Text(stringResource(R.string.clear_page)) }, leadingIcon = { Icon(TaliIcons.Eraser, null) }, enabled = false, onClick = {})
      if (actions != null && count > 1) {
        HorizontalDivider(color = c.line)
        Item("p6", TaliIcons.Trash, R.string.delete_page, tint = c.danger, act = onDelete)
      }
    })
  }
}

/** Whether a held finger is heading for the menu, which is always to the page's right; up and down is carrying it. */
private fun toMenu(from: Offset, to: Offset): Boolean = to.x - from.x > kotlin.math.abs(to.y - from.y) * 0.7f

/**
 * Follows a finger that held a page until its menu opened, as the library's cards do
 * (`holdToCarry`): onto the menu it slides from row to row and chooses by lifting; moving on instead
 * closes the menu and carries the page ([carries]).
 */
private fun Modifier.holdPage(carries: Boolean, menuOpen: () -> Boolean, closeMenu: () -> Unit, onCarry: (Offset) -> Unit, onDrop: () -> Unit): Modifier = composed {
  val hold = LocalLibraryHold.current ?: return@composed this
  val open by rememberUpdatedState(menuOpen)
  val close by rememberUpdatedState(closeMenu)
  val carry by rememberUpdatedState(onCarry)
  val let by rememberUpdatedState(onDrop)
  val may by rememberUpdatedState(carries)
  val place = remember { arrayOfNulls<LayoutCoordinates>(1) }
  val after = with(LocalDensity.current) { 14.dp.toPx() }
  onGloballyPositioned { place[0] = it }.pointerInput(hold) {
    awaitEachGesture {
      val down = awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
      // 0: waiting for the menu, 1: sliding on it, 2: carrying.
      var mode = 0
      var start: Offset? = null
      var mayChoose = false
      try {
        while (true) {
          val ev = awaitPointerEvent(PointerEventPass.Initial)
          val change = ev.changes.firstOrNull { it.id == down.id } ?: break
          val at = place[0]?.takeIf { it.isAttached } ?: break
          if (mode == 0 && !open()) {
            if (!change.pressed) break
            continue
          }
          val screen = at.localToScreen(change.position)
          if (!change.pressed) {
            if (mode == 1) hold.release()
            change.consume()
            break
          }
          when (mode) {
            0 -> hold.gapToMenu(screen)?.let { gap ->
              val from = start ?: screen.also { start = it }
              val gone = (screen - from).getDistance() > after
              // A menu that opened under a still finger never chooses as it lifts.
              if (gap > 0f || gone) mayChoose = true
              if (gap <= 0f && mayChoose) {
                mode = 1
                hold.slide(screen)
              } else if (gone && may && !toMenu(from, screen)) {
                mode = 2
                close()
                carry(at.localToWindow(change.position))
              }
            }
            1 -> hold.slide(screen)
            2 -> carry(at.localToWindow(change.position))
          }
          change.consume()
        }
      } finally {
        if (mode == 1) hold.clearSlide()
        if (mode == 2) let()
      }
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
fun expectedStripRoom(phone: Boolean, kind: DocKind, count: Int): Float {
  val context = LocalContext.current
  val density = LocalDensity.current
  val screen = LocalConfiguration.current.screenWidthDp
  // Without pages (an endless canvas) there's no strip.
  if (count < 1) return 0f
  return remember(phone, screen, kind, count) {
    val open = stripOpen(context.getSharedPreferences(PREFS, Context.MODE_PRIVATE), kind, count)
    if (phone || !open) 0f else with(density) { stripWidth(screen, false).toPx() + EDGE.toPx() + GAP.toPx() }
  }
}

/** Where open or closed is kept: apart for notebooks, files, and files of just one page. */
private fun stripKey(kind: DocKind, count: Int) = if (kind == DocKind.NOTEBOOK) "strip_open_notebook" else if (count == 1) "strip_open_single" else KEY_OPEN

/** Whether the strip starts open: as it was left, else open only for a file of several pages. */
private fun stripOpen(prefs: android.content.SharedPreferences, kind: DocKind, count: Int): Boolean = stripKey(kind, count).let { prefs.getBoolean(it, it == KEY_OPEN) }

private val EDGE = 12.dp
private val GAP = 8.dp
private const val PREFS = "viewer"
private const val KEY_OPEN = "strip_open"
