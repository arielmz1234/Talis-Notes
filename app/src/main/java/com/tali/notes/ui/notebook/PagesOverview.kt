package com.tali.notes.ui.notebook

import com.tali.notes.tr
import androidx.compose.ui.res.stringResource
import com.tali.notes.R
import androidx.compose.animation.togetherWith
import androidx.compose.material.icons.outlined.Check
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.VisibilityThreshold
import androidx.compose.animation.core.spring
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.zIndex
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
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
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Add
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import kotlinx.coroutines.launch
import com.tali.notes.canvas.Document
import com.tali.notes.model.CanvasItem
import com.tali.notes.theme.Tali
import com.tali.notes.ui.components.PrimaryButton
import com.tali.notes.ui.components.QuietButton
import com.tali.notes.ui.components.cloudSurface

/** Width over height of this notebook's pages (portrait or landscape A4), set by [PagesOverview]. */
private val LocalPageAspect = androidx.compose.runtime.staticCompositionLocalOf { com.tali.notes.canvas.Pages.PORTRAIT.aspect }

private val PAGE_ASPECT: Float
  @Composable get() = LocalPageAspect.current

/**
 * Every page of a paged notebook at a glance, in a popup of its own. Tapping a page lifts it up
 * large (like peeking at a photo), with Delete and Go to underneath; the last tile adds a page.
 */
@Composable
fun PagesOverview(
  vm: NotebookViewModel,
  doc: Document,
  count: Int,
  current: Int,
  version: Int,
  onDismiss: () -> Unit,
  onGo: (Int) -> Unit,
  onAdd: () -> Unit,
  onDelete: (Int) -> Unit,
  onRearrange: (order: List<Int>, message: String) -> Unit,
  onAddAfter: (Int) -> Unit,
  onClear: (Set<Int>) -> Unit,
  canClear: (Set<Int>) -> Boolean,
  /** A page to open with, already picked (*Open in Pages* in the page strip's menu). */
  startPicked: Int? = null,
) = androidx.compose.runtime.CompositionLocalProvider(LocalPageAspect provides vm.pageLayout.aspect) {
  val c = Tali.colors
  var peek by remember { mutableStateOf<Int?>(null) }
  // The last page peeked at, so it stays drawn while the peek fades away.
  var lastPeek by remember { mutableIntStateOf(0) }
  var removing by remember { mutableStateOf<Int?>(null) }
  // Deleting a page asks first.
  var confirming by remember { mutableStateOf<Int?>(null) }
  // Picking several pages (to duplicate or delete them together); null when not picking.
  var picked by remember { mutableStateOf(startPicked?.let { setOf(it) }) }
  var deletingPicked by remember { mutableStateOf(false) }
  // Clearing pages asks first.
  var clearing by remember { mutableStateOf<Set<Int>?>(null) }
  // Pages puffing away together after a multi-delete, then the new order to lay them out in.
  var vanishing by remember { mutableStateOf(emptySet<Int>()) }
  var pendingOrder by remember { mutableStateOf<Pair<List<Int>, String>?>(null) }
  LaunchedEffect(pendingOrder) {
    val (order, message) = pendingOrder ?: return@LaunchedEffect
    kotlinx.coroutines.delay(com.tali.notes.ui.components.PUFF_LEAVE_MS.toLong())
    onRearrange(order, message)
    vanishing = emptySet()
    pendingOrder = null
  }
  // Other pages than were picked from: nothing's picked (not as the card opens, with a page picked already).
  var pickedFrom by remember { mutableIntStateOf(count) }
  LaunchedEffect(count) {
    if (pickedFrom != count) picked = null
    pickedFrom = count
  }
  LaunchedEffect(removing) {
    val i = removing ?: return@LaunchedEffect
    kotlinx.coroutines.delay(com.tali.notes.ui.components.PUFF_LEAVE_MS.toLong())
    onDelete(i)
    removing = null
  }
  // A snapshot of the notebook for the background renderer; refreshed after every edit.
  val items = remember(version, count) { doc.all.toList() }
  val grid = rememberLazyGridState()
  LaunchedEffect(Unit) { grid.scrollToItem((startPicked ?: current).coerceIn(0, count - 1)) }
  // Hold a page (finger or pen) and drag it to a new place: the others make way as it passes, and
  // it moves for real when let go (picked pages in an unbroken run move together). `order` is the
  // pages as shown, by their real index. (Not made anew with each version: a page's touch handling
  // keeps the one it started with, so after one move the next moved nothing on screen.)
  var order by remember(count) { mutableStateOf((0 until count).toList()) }
  // The page held (its real index), and the pages carried with it: just it, or a picked unbroken
  // run of pages, which move together.
  var dragging by remember { mutableStateOf<Int?>(null) }
  // The page last held (not just tapped), so letting go of it doesn't count as a tap.
  var heldTile by remember { mutableStateOf<Int?>(null) }
  var carried by remember { mutableStateOf(emptyList<Int>()) }
  // Where the held tile should be drawn (its top-left in the grid's view): it follows the finger,
  // whatever slot the tile has moved to in the meantime, and through scrolling.
  var dragPos by remember { mutableStateOf(androidx.compose.ui.geometry.Offset.Zero) }
  // Each page's latest picture, so after a move the tiles keep showing the right page while
  // their new pictures are made (instead of flashing blank).
  val thumbs = remember(count) { androidx.compose.runtime.mutableStateMapOf<Int, ImageBitmap>() }
  // Right after a drop the tiles settle in place without sliding back and forth.
  var settling by remember { mutableStateOf(false) }
  LaunchedEffect(version) { settling = false }
  // Let go, the carried pages glide from under the finger into their places (`glide` is the share of
  // the way left) before the notebook itself is laid out again: that holds the screen up for a moment,
  // which shows only while something is moving.
  val scope = androidx.compose.runtime.rememberCoroutineScope()
  val glide = remember { androidx.compose.animation.core.Animatable(0f) }
  var landing by remember { mutableStateOf<Landing?>(null) }
  // A touch that began while moved pages were landing: it does nothing (they change places under it).
  var tooSoon by remember { mutableStateOf(false) }
  val density = androidx.compose.ui.platform.LocalDensity.current.density
  // Where on the held tile the finger is, and how far it has moved since taking hold.
  var grab by remember { mutableStateOf(androidx.compose.ui.geometry.Offset.Zero) }
  var travelled by remember { mutableStateOf(0f) }
  fun itemInfo(key: Any) = grid.layoutInfo.visibleItemsInfo.firstOrNull { it.key == key }
  /** How far the carried tiles are drawn from their slots: the held tile's drawn place minus its slot. */
  fun lift(): androidx.compose.ui.geometry.Offset {
    val me = itemInfo(dragging ?: return androidx.compose.ui.geometry.Offset.Zero) ?: return androidx.compose.ui.geometry.Offset.Zero
    val away = dragPos - androidx.compose.ui.geometry.Offset(me.offset.x.toFloat(), me.offset.y.toFloat())
    return if (landing == null) away else away * glide.value
  }
  /** Picked pages that sit together with no gap (and include [page]), else just [page]. */
  fun runWith(page: Int): List<Int> {
    val chosen = picked ?: return listOf(page)
    if (page !in chosen) return listOf(page)
    val sorted = chosen.sorted()
    return if (sorted.last() - sorted.first() == sorted.size - 1) sorted else listOf(page)
  }
  /** Holding a page picks it (and starts picking if she wasn't): Notewise and Samsung Notes do the same. */
  fun pickByHold(page: Int) {
    val chosen = picked.orEmpty()
    if (page !in chosen) picked = chosen + page
  }
  fun startDrag(page: Int, at: androidx.compose.ui.geometry.Offset) {
    pickByHold(page)
    val me = itemInfo(page) ?: return
    grab = at
    travelled = 0f
    dragging = page
    carried = runWith(page)
    dragPos = androidx.compose.ui.geometry.Offset(me.offset.x.toFloat(), me.offset.y.toFloat())
  }
  fun dragBy(delta: androidx.compose.ui.geometry.Offset) {
    val key = dragging ?: return
    dragPos += delta
    travelled += delta.getDistance()
    val me = itemInfo(key) ?: return
    val centre = androidx.compose.ui.geometry.Offset(dragPos.x + me.size.width / 2f, dragPos.y + me.size.height / 2f)
    val target = grid.layoutInfo.visibleItemsInfo.firstOrNull { info ->
      info.key is Int && info.key !in carried &&
        centre.x >= info.offset.x && centre.x <= info.offset.x + info.size.width &&
        centre.y >= info.offset.y && centre.y <= info.offset.y + info.size.height
    }
    if (target != null) {
      // The carried pages move as one block to where the target is.
      val t = target.key as Int
      val from = order.indexOf(carried.first())
      val rest = order.filterNot { it in carried }
      val at = rest.indexOf(t).let { if (order.indexOf(t) > from) it + 1 else it }
      // The grid keeps its place by the first page on screen; when that page is one changing
      // places, it would scroll to follow it, and the pages flipped back and forth under the
      // finger (one page to a row on a phone, dragging to the top). It stays where it is instead.
      grid.requestScrollToItem(grid.firstVisibleItemIndex, grid.firstVisibleItemScrollOffset)
      order = rest.toMutableList().apply { addAll(at.coerceIn(0, rest.size), carried) }
    }
  }
  // With the finger near the grid's top or bottom (or past it), the grid scrolls along every frame,
  // faster the deeper in, while it rests there too; only once the page has really been moved, so
  // holding a page in the bottom row doesn't set it off.
  LaunchedEffect(dragging, landing) {
    if (dragging == null || landing != null) return@LaunchedEffect
    var last = 0L
    while (true) {
      androidx.compose.runtime.withFrameNanos { now ->
        val dt = if (last == 0L) 0f else ((now - last) / 1e9f).coerceAtMost(0.032f)
        last = now
        val view = grid.layoutInfo.viewportSize.height.toFloat()
        if (travelled >= 12f * density && view > 0f) {
          val speed = com.tali.notes.canvas.pagesEdgeSpeed(dragPos.y + grab.y, view, density)
          if (speed != 0f && dt > 0f && grid.dispatchRawDelta(speed * dt) != 0f) dragBy(androidx.compose.ui.geometry.Offset.Zero)
        }
      }
    }
  }
  /** The carried pages are in their places: now the notebook is laid out that way too. */
  fun land() {
    val l = landing ?: return
    landing = null
    dragging = null
    carried = emptyList()
    if (l.moves) {
      // The pictures follow their pages to their new places.
      val moved = l.order.mapIndexed { pos, page -> pos to thumbs[page] }
      moved.forEach { (pos, img) -> if (img != null) thumbs[pos] = img else thumbs.remove(pos) }
      settling = true
      onRearrange(l.order, if (l.block.size > 1) tr(R.string.n_pages_moved, l.block.size) else tr(R.string.page_n_moved_to_n, l.held + 1, l.order.indexOf(l.held) + 1))
      // Laid out afresh: blank pages moved change nothing in the notebook (so no new version), and
      // the old order then counted as a move again on the next hold.
      order = (0 until count).toList()
    }
  }
  fun drop() {
    val held = dragging ?: return
    if (landing != null) return
    val l = Landing(held, carried, order.toList())
    landing = l
    // At once: after the move the ticks would fade on whichever pages now have those numbers.
    if (l.moves) picked = null
    scope.launch {
      glide.snapTo(1f)
      glide.animateTo(0f, tween(GLIDE_MS, easing = com.tali.notes.ui.components.EaseOutStrong))
      // The other pages and the header come to rest too.
      kotlinx.coroutines.delay(REST_MS)
      if (landing === l) land()
    }
  }
  // Left while pages are still landing: the move is kept (animations stop while the app is away).
  androidx.lifecycle.compose.LifecycleEventEffect(androidx.lifecycle.Lifecycle.Event.ON_PAUSE) { land() }
  /** Closed while pages are still landing: they're put in their places first. */
  fun close() {
    land()
    onDismiss()
  }
  @Composable
  fun SelectAll() {
    val chosen = picked.orEmpty()
    QuietButton(if (chosen.size == count) stringResource(R.string.select_none) else stringResource(R.string.select_all)) { picked = if (chosen.size == count) emptySet() else (0 until count).toSet() }
  }
  // What can be done with the picked pages.
  fun addAfterPicked() {
    val one = picked?.singleOrNull() ?: return
    picked = null
    onAddAfter(one)
  }
  fun duplicatePicked() {
    val chosen = picked.orEmpty()
    onRearrange(com.tali.notes.canvas.Pages.withCopies(count, chosen), if (chosen.size == 1) tr(R.string.page_duplicated) else tr(R.string.n_pages_duplicated, chosen.size))
    picked = null
  }
  val clears = remember(picked, version) { picked?.let { canClear(it) } == true }
  /** On a tablet, beside the title: add one after (just one picked), duplicate, clear and delete. */
  @Composable
  fun PickedTools() {
    val chosen = picked.orEmpty()
    Row(Modifier.clip(RoundedCornerShape(16.dp)).background(c.sunken.copy(alpha = 0.7f)).padding(horizontal = 4.dp).animateContentSize(tween(180, easing = com.tali.notes.ui.components.EaseOutStrong)), verticalAlignment = Alignment.CenterVertically) {
      if (chosen.size == 1) com.tali.notes.ui.components.ToolButton(com.tali.notes.ui.components.TaliIcons.PageAdd, stringResource(R.string.add_a_page_after), onClick = ::addAfterPicked)
      com.tali.notes.ui.components.ToolButton(com.tali.notes.ui.components.TaliIcons.DuplicatePage, stringResource(R.string.duplicate), enabled = chosen.isNotEmpty(), onClick = ::duplicatePicked)
      com.tali.notes.ui.components.ToolButton(com.tali.notes.ui.components.TaliIcons.Eraser, stringResource(if (chosen.size > 1) R.string.clear_pages else R.string.clear_page), enabled = clears) { clearing = chosen }
      if (count > 1) com.tali.notes.ui.components.ToolButton(com.tali.notes.ui.components.TaliIcons.Trash, stringResource(R.string.delete), enabled = chosen.isNotEmpty()) { deletingPicked = true }
    }
  }
  Dialog(onDismissRequest = { if (peek != null) peek = null else if (picked != null) picked = null else close() }, properties = DialogProperties(usePlatformDefaultWidth = false)) {
    com.tali.notes.ui.components.KeepFullScreen()
    // A deleted page's puff drifts out over the panel's edge freely instead of being cut off by the grid.
    com.tali.notes.ui.components.PuffLayerHost(Modifier.fillMaxSize().clickable(interactionSource = remember { MutableInteractionSource() }, indication = null, onClick = ::close), contentAlignment = Alignment.Center) {
      Column(
        Modifier.fillMaxWidth(0.86f)
          .fillMaxHeight(0.88f)
          .cloudSurface(26.dp, shadowDepth = 12.dp)
          .pointerInput(Unit) {
            awaitEachGesture {
              val down = awaitFirstDown(requireUnconsumed = false, pass = androidx.compose.ui.input.pointer.PointerEventPass.Initial)
              tooSoon = landing?.moves == true
              if (!tooSoon) return@awaitEachGesture
              down.consume()
              do {
                val e = awaitPointerEvent(androidx.compose.ui.input.pointer.PointerEventPass.Initial)
                e.changes.forEach { it.consume() }
              } while (e.changes.any { it.pressed })
            }
          }
          .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) {}
          .padding(start = 28.dp, end = 28.dp, top = 24.dp)
      ) {
        if (androidx.compose.ui.platform.LocalConfiguration.current.screenWidthDp < com.tali.notes.ui.library.PHONE_DP) {
          // On a phone Select all and Done sit beside how many are picked, and what can be done with them
          // takes the hint's place under it, at the same height: holding a page picks it, and the pages
          // must stay under the finger.
          val picking = picked != null
          val shown by androidx.compose.animation.core.animateFloatAsState(if (picking) 1f else 0f, tween(180), label = "pagesPicking")
          Row(Modifier.height(48.dp), verticalAlignment = Alignment.CenterVertically) {
            val n = picked?.size
            com.tali.notes.ui.components.FitText(
              if (n == null) stringResource(R.string.pages) else if (n == 1) stringResource(R.string.t_1_selected) else stringResource(R.string.n_selected, n),
              style = MaterialTheme.typography.titleLarge,
              color = c.ink,
              modifier = Modifier.weight(1f),
            )
            Spacer(Modifier.width(8.dp))
            if (picking) {
              PickEnds(all = picked?.size == count, onAll = { picked = if (picked?.size == count) emptySet() else (0 until count).toSet() }, onDone = { picked = null })
            } else {
              if (count > 1) {
                QuietButton(stringResource(R.string.select)) { picked = emptySet() }
                Spacer(Modifier.width(8.dp))
              }
              QuietButton(stringResource(R.string.done), onClick = ::close)
            }
          }
          Box(Modifier.fillMaxWidth().heightIn(min = 48.dp), contentAlignment = Alignment.CenterStart) {
            Text(
              (if (count == 1) stringResource(R.string.t_1_page) else stringResource(R.string.n_pages, count)) + stringResource(R.string.tap_a_page_to_look_closer),
              style = MaterialTheme.typography.bodyMedium,
              color = c.inkMuted,
              modifier = Modifier.graphicsLayer { alpha = 1f - shown },
            )
            if (picking) {
              val chosen = picked.orEmpty()
              Row(Modifier.fillMaxWidth().height(48.dp).padding(top = 5.dp).graphicsLayer { alpha = shown }.clip(RoundedCornerShape(16.dp)).background(c.sunken.copy(alpha = 0.7f))) {
                // Only for one page: with more it makes way for the others.
                val one by androidx.compose.animation.core.animateFloatAsState(if (chosen.size == 1) 1f else 0f, tween(180, easing = com.tali.notes.ui.components.EaseOutStrong), label = "pagesAddAfter")
                if (one > 0.01f) NamedTool(com.tali.notes.ui.components.TaliIcons.PageAdd, stringResource(R.string.add_after), stringResource(R.string.add_a_page_after), chosen.size == 1, Modifier.weight(one).graphicsLayer { alpha = one }, onClick = ::addAfterPicked)
                NamedTool(com.tali.notes.ui.components.TaliIcons.DuplicatePage, stringResource(R.string.duplicate), stringResource(R.string.duplicate), chosen.isNotEmpty(), Modifier.weight(1f), onClick = ::duplicatePicked)
                NamedTool(com.tali.notes.ui.components.TaliIcons.Eraser, stringResource(R.string.clear_short), stringResource(if (chosen.size > 1) R.string.clear_pages else R.string.clear_page), clears, Modifier.weight(1f)) { clearing = chosen }
                if (count > 1) NamedTool(com.tali.notes.ui.components.TaliIcons.Trash, stringResource(R.string.delete), stringResource(R.string.delete), chosen.isNotEmpty(), Modifier.weight(1f), tint = c.danger) { deletingPicked = true }
              }
            }
          }
        } else {
          Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
              Text(stringResource(R.string.pages), style = MaterialTheme.typography.titleLarge, color = c.ink)
              Text(
                if (picked != null) stringResource(R.string.tap_pages_to_pick_them)
                else (if (count == 1) stringResource(R.string.t_1_page) else stringResource(R.string.n_pages, count)) + stringResource(R.string.tap_a_page_to_look_closer),
                style = MaterialTheme.typography.bodyMedium,
                color = c.inkMuted,
              )
            }
            androidx.compose.animation.AnimatedContent(
              targetState = picked != null,
              transitionSpec = { (fadeIn(tween(180, delayMillis = 60)) + androidx.compose.animation.slideInVertically(tween(220, easing = com.tali.notes.ui.components.EaseOutStrong)) { it / 3 }).togetherWith(fadeOut(tween(120))) },
              label = "pagesActions",
            ) { picking ->
              Row(verticalAlignment = Alignment.CenterVertically) {
                if (picking) {
                  val chosen = picked.orEmpty()
                  Text(if (chosen.size == 1) stringResource(R.string.t_1_selected) else stringResource(R.string.n_selected, chosen.size), style = MaterialTheme.typography.titleMedium, color = c.ink)
                  Spacer(Modifier.width(12.dp))
                  SelectAll()
                  Spacer(Modifier.width(10.dp))
                  PickedTools()
                  Spacer(Modifier.width(10.dp))
                  PrimaryButton(stringResource(R.string.done)) { picked = null }
                } else {
                  if (count > 1) {
                    QuietButton(stringResource(R.string.select)) { picked = emptySet() }
                    Spacer(Modifier.width(8.dp))
                  }
                  QuietButton(stringResource(R.string.done), onClick = ::close)
                }
              }
            }
          }
        }
        Spacer(Modifier.height(18.dp))
        LazyVerticalGrid(
          columns = pageColumns(),
          state = grid,
          horizontalArrangement = Arrangement.spacedBy(20.dp),
          verticalArrangement = Arrangement.spacedBy(20.dp),
          contentPadding = PaddingValues(bottom = 28.dp, top = 4.dp, start = 4.dp, end = 4.dp),
          modifier = Modifier.weight(1f),
        ) {
          items(order, key = { it }) { i ->
            // Let go, it sinks back onto the grid as it glides into its place.
            val lifted = i in carried && landing == null
            val pos = order.indexOf(i)
            val chosen = picked
            PageTile(
              vm, items, i, version,
              number = pos + 1,
              // While picking, the page she's on isn't marked: it looked picked.
              selected = pos == current && chosen == null,
              leaving = i == removing || i in vanishing,
              picking = chosen != null,
              picked = chosen?.contains(i) == true,
              lifted = lifted,
              cached = thumbs[i],
              onPicture = { thumbs[i] = it },
              modifier = (if (i in carried) Modifier.zIndex(if (lifted) 3f else 2f).graphicsLayer { val l = lift(); translationX = l.x; translationY = l.y }
                else Modifier.animateItem(placementSpec = if (settling) null else spring(dampingRatio = 0.85f, stiffness = 500f, visibilityThreshold = androidx.compose.ui.unit.IntOffset.VisibilityThreshold)))
                // Not keyed on what's picked: the hold itself picks the page, and the drag goes on.
                .pointerInput(i) {
                  // A new press: whatever an earlier hold left behind no longer counts.
                  awaitEachGesture {
                    awaitFirstDown(requireUnconsumed = false, pass = androidx.compose.ui.input.pointer.PointerEventPass.Initial)
                    if (heldTile == i) heldTile = null
                  }
                }
                .pointerInput(i, count) {
                  // Held, the page is picked; moved on, it's carried (with its unbroken run of picked pages).
                  detectDragGesturesAfterLongPress(
                    onDragStart = {
                      if (!tooSoon) {
                        land()
                        heldTile = i
                        startDrag(i, it)
                      }
                    },
                    onDrag = { change, delta -> change.consume(); dragBy(delta) },
                    onDragEnd = { drop() },
                    onDragCancel = { drop() },
                  )
                },
            ) {
              // Let go after a hold: the hold picked the page, so the release doesn't open it (or untick it).
              if (heldTile == i) {
                heldTile = null
                return@PageTile
              }
              if (chosen != null) picked = (if (i in chosen) chosen - i else chosen + i)
              else {
                lastPeek = i
                peek = i
              }
            }
          }
          item(key = "add") { Box(Modifier.animateItem()) { AddPageTile(onAdd) } }
        }
      }
      AnimatedVisibility(
        visible = peek != null,
        enter = fadeIn(tween(160)) + scaleIn(tween(220), initialScale = 0.86f),
        exit = fadeOut(tween(130)) + scaleOut(tween(130), targetScale = 0.92f),
      ) {
        PagePeek(
          vm, items, lastPeek, version,
          onClose = { peek = null },
          onGo = { onGo(lastPeek) },
          onAddAfter = {
            peek = null
            onAddAfter(lastPeek)
          },
          onClear = remember(lastPeek, version) { canClear(setOf(lastPeek)) }.let { can -> if (can) ({ clearing = setOf(lastPeek) }) else null },
          onDelete = if (count > 1) ({ confirming = lastPeek }) else null,
        )
      }
    }
    if (deletingPicked) {
      val gone = picked.orEmpty()
      val all = gone.size == count
      com.tali.notes.ui.library.ConfirmDialog(
        title = if (all) stringResource(R.string.clear_every_page) else if (gone.size == 1) stringResource(R.string.delete_1_page) else stringResource(R.string.delete_n_pages, gone.size),
        body = if (all) stringResource(R.string.everything_on_them_is_removed_and) else stringResource(R.string.they_go_with_everything_on_them),
        confirm = if (all) stringResource(R.string.clear_pages) else stringResource(R.string.delete),
        destructive = true,
        onDismiss = { deletingPicked = false },
      ) {
        deletingPicked = false
        picked = null
        // The pages lift away in a puff together, then go.
        vanishing = gone
        pendingOrder = com.tali.notes.canvas.Pages.withoutPages(count, gone) to (if (all) tr(R.string.pages_cleared_undo_brings_them_back) else if (gone.size == 1) tr(R.string.page_deleted_undo_brings_it_back) else tr(R.string.n_pages_deleted_undo_brings_them, gone.size))
      }
    }
    clearing?.let { which ->
      ClearPagesDialog(which, onDismiss = { clearing = null }) {
        clearing = null
        picked = null
        onClear(which)
      }
    }
    confirming?.let { i ->
      DeletePageDialog(i, onDismiss = { confirming = null }) {
        // The peek closes, then the page's tile lifts away before it's removed.
        confirming = null
        peek = null
        removing = i
      }
    }
  }
}

/** Asks before everything added to [pages] is taken off them. */
@Composable
internal fun ClearPagesDialog(pages: Set<Int>, onDismiss: () -> Unit, onClear: () -> Unit) =
  com.tali.notes.ui.library.ConfirmDialog(
    title = if (pages.size == 1) stringResource(R.string.clear_this_page) else stringResource(R.string.clear_n_pages, pages.size),
    body = stringResource(R.string.everything_you_added_is_removed),
    confirm = stringResource(if (pages.size == 1) R.string.clear_page else R.string.clear_pages),
    destructive = true,
    onDismiss = onDismiss,
    onConfirm = onClear,
  )

/** Asks before page [index] goes. */
@Composable
internal fun DeletePageDialog(index: Int, onDismiss: () -> Unit, onDelete: () -> Unit) =
  com.tali.notes.ui.library.ConfirmDialog(
    title = stringResource(R.string.delete_page_n, index + 1),
    body = stringResource(R.string.the_page_and_everything_on_it),
    confirm = stringResource(R.string.delete_page),
    destructive = true,
    onDismiss = onDismiss,
    onConfirm = onDelete,
  )

/** One page looked at up close from the page strip, over the notebook, with the same actions as in the pages card (null: not offered). */
@Composable
internal fun PageCloser(
  vm: NotebookViewModel,
  doc: Document,
  index: Int,
  count: Int,
  version: Int,
  onClose: () -> Unit,
  onGo: () -> Unit,
  onAddAfter: (() -> Unit)?,
  onClear: (() -> Unit)?,
  onDelete: (() -> Unit)?,
) = androidx.compose.runtime.CompositionLocalProvider(LocalPageAspect provides vm.pageLayout.aspect) {
  val items = remember(version, count) { doc.all.toList() }
  var clearing by remember { mutableStateOf(false) }
  var deleting by remember { mutableStateOf(false) }
  val shown = remember { androidx.compose.animation.core.MutableTransitionState(false).apply { targetState = true } }
  // Closed, it sinks back before the window goes.
  LaunchedEffect(shown.isIdle, shown.currentState) { if (shown.isIdle && !shown.currentState) onClose() }
  Dialog(onDismissRequest = { shown.targetState = false }, properties = DialogProperties(usePlatformDefaultWidth = false)) {
    com.tali.notes.ui.components.KeepFullScreen()
    AnimatedVisibility(
      visibleState = shown,
      enter = fadeIn(tween(160)) + scaleIn(tween(220, easing = com.tali.notes.ui.components.EaseOutStrong), initialScale = 0.9f),
      exit = fadeOut(tween(130)) + scaleOut(tween(130), targetScale = 0.95f),
    ) {
      PagePeek(vm, items, index, version, onClose = { shown.targetState = false }, onGo = onGo, onAddAfter = onAddAfter, onClear = onClear?.let { { clearing = true } }, onDelete = onDelete?.let { { deleting = true } })
    }
    if (clearing) ClearPagesDialog(setOf(index), onDismiss = { clearing = false }) {
      clearing = false
      onClear?.invoke()
    }
    if (deleting) DeletePageDialog(index, onDismiss = { deleting = false }) {
      deleting = false
      onDelete?.invoke()
    }
  }
}

/**
 * The pages of a notebook, to pick which ones to export: the same card and tiles as [PagesOverview],
 * but a tap only picks. Done hands back what's picked.
 */
@Composable
internal fun ChoosePages(vm: NotebookViewModel, doc: Document, count: Int, current: Int, version: Int, already: Set<Int>, onClose: () -> Unit, onChoose: (Set<Int>) -> Unit) =
  androidx.compose.runtime.CompositionLocalProvider(LocalPageAspect provides vm.pageLayout.aspect) {
    val c = Tali.colors
    var picked by remember { mutableStateOf(already) }
    val items = remember(version, count) { doc.all.toList() }
    val grid = rememberLazyGridState()
    LaunchedEffect(Unit) { grid.scrollToItem((already.minOrNull() ?: current).coerceIn(0, count - 1)) }
    val phone = androidx.compose.ui.platform.LocalConfiguration.current.screenWidthDp < com.tali.notes.ui.library.PHONE_DP
    val all = picked.size == count
    val buttons = @Composable {
      QuietButton(if (all) stringResource(R.string.select_none) else stringResource(R.string.select_all), side = if (phone) 10.dp else 18.dp) { picked = if (all) emptySet() else (0 until count).toSet() }
      Spacer(Modifier.width(if (phone) 6.dp else 10.dp))
      QuietButton(stringResource(R.string.cancel), side = if (phone) 10.dp else 18.dp, onClick = onClose)
      Spacer(Modifier.width(if (phone) 6.dp else 10.dp))
      PrimaryButton(stringResource(R.string.done), side = if (phone) 14.dp else 20.dp) { onChoose(picked) }
    }
    Dialog(onDismissRequest = onClose, properties = DialogProperties(usePlatformDefaultWidth = false)) {
      com.tali.notes.ui.components.KeepFullScreen()
      Box(Modifier.fillMaxSize().clickable(interactionSource = remember { MutableInteractionSource() }, indication = null, onClick = onClose), contentAlignment = Alignment.Center) {
        Column(
          Modifier.fillMaxWidth(0.86f)
            .fillMaxHeight(0.88f)
            .cloudSurface(26.dp, shadowDepth = 12.dp)
            .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) {}
            .padding(start = 28.dp, end = 28.dp, top = 24.dp)
        ) {
          val title = @Composable { modifier: Modifier ->
            Column(modifier) {
              com.tali.notes.ui.components.FitText(stringResource(R.string.pages_to_export), style = MaterialTheme.typography.titleLarge, color = c.ink)
              Text(
                if (picked.isEmpty()) stringResource(R.string.tap_pages_to_pick_them) else if (picked.size == 1) stringResource(R.string.t_1_selected) else stringResource(R.string.n_selected, picked.size),
                style = MaterialTheme.typography.bodyMedium,
                color = c.inkMuted,
              )
            }
          }
          if (phone) {
            title(Modifier.fillMaxWidth())
            Spacer(Modifier.height(10.dp))
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween) { buttons() }
          } else Row(verticalAlignment = Alignment.CenterVertically) {
            title(Modifier.weight(1f))
            buttons()
          }
          Spacer(Modifier.height(18.dp))
          LazyVerticalGrid(
            columns = pageColumns(),
            state = grid,
            horizontalArrangement = Arrangement.spacedBy(20.dp),
            verticalArrangement = Arrangement.spacedBy(20.dp),
            contentPadding = PaddingValues(bottom = 28.dp, top = 4.dp, start = 4.dp, end = 4.dp),
            modifier = Modifier.weight(1f),
          ) {
            items(count, key = { it }) { i ->
              PageTile(vm, items, i, version, number = i + 1, selected = false, leaving = false, picking = true, picked = i in picked, lifted = false, cached = null, onPicture = {}) {
                picked = if (i in picked) picked - i else picked + i
              }
            }
          }
        }
      }
    }
  }

/** As many pages across as fit. */
@Composable
private fun pageColumns(): GridCells {
  // Landscape pages get wider tiles, so both kinds show a page at a readable size.
  // On a phone, as the iPhone: smaller tiles so two fit across (landscape pages showed one to a row).
  val wide = androidx.compose.ui.platform.LocalConfiguration.current.screenWidthDp
  return GridCells.Adaptive(
    when {
      wide < com.tali.notes.ui.library.PHONE_DP -> if (wide < 400) 112.dp else 132.dp
      PAGE_ASPECT > 1f -> 196.dp
      else -> 132.dp
    }
  )
}

/** Pages let go of, on their way to their places: the one held, those carried with it, and every page's new order. */
private class Landing(val held: Int, val block: List<Int>, val order: List<Int>) {
  /** Not just held and let go: pages change places. */
  val moves = order != order.sorted()
}

private const val GLIDE_MS = 220
private const val REST_MS = 180L

@Composable
internal fun rememberPage(vm: NotebookViewModel, items: List<CanvasItem>, index: Int, version: Int, widthPx: Int): ImageBitmap? {
  // A state of its own for each version: the old page doesn't show, not even for a frame, while the
  // new picture is made (after a delete or a move, say).
  // The paper counts too: another one, dark paper or its own colours and lines, and it's drawn again.
  val m by vm.meta.collectAsState()
  val s by vm.settings.collectAsState()
  val paper = listOf(m?.paper, m?.dark, vm.customPaperOf(m, s), s.paperLooks, s.paperWeights, s.paperLineWeight)
  return androidx.compose.runtime.key(index, version, items, widthPx, paper) {
    produceState<ImageBitmap?>(null) { value = vm.pageThumbnail(items, index, widthPx)?.asImageBitmap() }.value
  }
}

@Composable
private fun PageTile(
  vm: NotebookViewModel,
  items: List<CanvasItem>,
  index: Int,
  version: Int,
  number: Int,
  selected: Boolean,
  leaving: Boolean,
  picking: Boolean = false,
  picked: Boolean = false,
  lifted: Boolean,
  cached: ImageBitmap?,
  onPicture: (ImageBitmap) -> Unit,
  modifier: Modifier = Modifier,
  onClick: () -> Unit,
) {
  val c = Tali.colors
  val fresh = rememberPage(vm, items, index, version, 480)
  LaunchedEffect(fresh) { fresh?.let(onPicture) }
  val image = fresh ?: cached
  // Picked up: it lifts a little (bigger shadow, a touch larger) while it's carried.
  val lift by androidx.compose.animation.core.animateFloatAsState(if (lifted) 1f else 0f, tween(160), label = "pageLift")
  val shape = RoundedCornerShape(10.dp)
  // A deleted page dissolves into a small puff of cloud.
  com.tali.notes.ui.components.PuffBox(leaving = leaving, appearing = false, modifier = modifier) {
  Column(horizontalAlignment = Alignment.CenterHorizontally) {
    Box(
      Modifier.fillMaxWidth()
        .aspectRatio(PAGE_ASPECT)
        .graphicsLayer { scaleX = 1f + 0.05f * lift; scaleY = 1f + 0.05f * lift }
        .shadow((if (selected) 10.dp else 5.dp) + 14.dp * lift, shape, ambientColor = Tali.colors.blue.copy(alpha = 0.13f), spotColor = Tali.colors.accent.copy(alpha = 0.2f))
        .clip(shape)
        .background(Color.White)
        .border(if (selected || picked) 2.5.dp else 1.dp, if (selected || picked) c.accent else c.line, shape)
        .clickable(onClickLabel = if (picking) stringResource(R.string.pick_page_n, number) else stringResource(R.string.look_at_page_n, number), onClick = onClick)
    ) {
      if (image != null) Image(image, null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
      // While picking, a check circle in the corner: filled when picked.
      androidx.compose.animation.AnimatedVisibility(
        picking,
        modifier = Modifier.align(Alignment.TopEnd).padding(8.dp),
        enter = fadeIn(tween(160)) + scaleIn(tween(200, easing = com.tali.notes.ui.components.EaseOutStrong), initialScale = 0.7f),
        exit = fadeOut(tween(110)) + scaleOut(tween(110), targetScale = 0.85f),
      ) {
        val fill by androidx.compose.animation.animateColorAsState(if (picked) c.accent else Color.White.copy(alpha = 0.9f), tween(150), label = "pagePick")
        Box(
          Modifier.size(26.dp).shadow(3.dp, CircleShape).clip(CircleShape).background(fill).border(1.5.dp, if (picked) c.accent else c.inkFaint, CircleShape),
          contentAlignment = Alignment.Center,
        ) {
          if (picked) Icon(Icons.Outlined.Check, stringResource(R.string.picked), tint = Color.White, modifier = Modifier.size(16.dp))
        }
      }
    }
    Spacer(Modifier.height(8.dp))
    Text(
      "$number",
      style = MaterialTheme.typography.labelLarge,
      color = if (selected) c.onAccent else c.inkMuted,
      modifier = Modifier.clip(RoundedCornerShape(10.dp)).background(if (selected) c.accent else Color.Transparent).padding(horizontal = 10.dp, vertical = 2.dp),
    )
  }
  }
}

@Composable
private fun AddPageTile(onAdd: () -> Unit) {
  val c = Tali.colors
  val line = c.inkFaint
  Column(horizontalAlignment = Alignment.CenterHorizontally) {
    Box(
      Modifier.fillMaxWidth()
        .aspectRatio(PAGE_ASPECT)
        .clip(RoundedCornerShape(10.dp))
        .drawBehind {
          drawRoundRect(
            line.copy(alpha = 0.6f),
            cornerRadius = CornerRadius(10.dp.toPx()),
            style = Stroke(width = 1.5.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(8.dp.toPx(), 6.dp.toPx()))),
          )
        }
        .clickable(onClickLabel = stringResource(R.string.add_a_page), onClick = onAdd),
      contentAlignment = Alignment.Center,
    ) {
      Icon(Icons.Outlined.Add, null, tint = c.accent, modifier = Modifier.size(30.dp))
    }
    Spacer(Modifier.height(8.dp))
    Text(stringResource(R.string.add_page), style = MaterialTheme.typography.labelLarge, color = c.inkMuted, modifier = Modifier.padding(vertical = 2.dp))
  }
}

/**
 * One page lifted up large over the dimmed overview. Its number sits above it in a soft grey, with
 * round buttons at the end of that line: add a page after, clear, delete, and go to the page.
 */
@Composable
private fun PagePeek(
  vm: NotebookViewModel,
  items: List<CanvasItem>,
  index: Int,
  version: Int,
  onClose: () -> Unit,
  onGo: () -> Unit,
  onAddAfter: (() -> Unit)?,
  onClear: (() -> Unit)?,
  onDelete: (() -> Unit)?,
) {
  val c = Tali.colors
  val small = rememberPage(vm, items, index, version, 480)
  val large = rememberPage(vm, items, index, version, 1100)
  BoxWithConstraints(
    Modifier.fillMaxSize().clickable(interactionSource = remember { MutableInteractionSource() }, indication = null, onClick = onClose),
    contentAlignment = Alignment.Center,
  ) {
    // As tall as the screen allows lying down; held upright the width decides, so it never fills it.
    val pageWidth = minOf((maxHeight - 72.dp) * 0.92f * PAGE_ASPECT, maxWidth * 0.8f)
    Column(Modifier.width(pageWidth)) {
      Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth().padding(bottom = 10.dp)) {
        Text(stringResource(R.string.page_n, index + 1), style = MaterialTheme.typography.titleMedium, color = c.inkFaint, modifier = Modifier.weight(1f).padding(start = 2.dp))
        onAddAfter?.let { PeekButton(com.tali.notes.ui.components.TaliIcons.PageAdd, stringResource(R.string.add_a_page_after), c.accent, it); Spacer(Modifier.width(8.dp)) }
        onClear?.let { PeekButton(com.tali.notes.ui.components.TaliIcons.Eraser, stringResource(R.string.clear_page), c.accent, it); Spacer(Modifier.width(8.dp)) }
        onDelete?.let { PeekButton(com.tali.notes.ui.components.TaliIcons.Trash, stringResource(R.string.delete_page), c.danger, it); Spacer(Modifier.width(8.dp)) }
        PeekButton(com.tali.notes.ui.components.TaliIcons.GoTo, stringResource(R.string.go_to_page), c.accent, onGo)
      }
      Box(
        Modifier.fillMaxWidth()
          .aspectRatio(PAGE_ASPECT)
          .shadow(24.dp, RoundedCornerShape(14.dp))
          .clip(RoundedCornerShape(14.dp))
          .background(Color.White)
          .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) {}
      ) {
        // The small picture stands in until the sharp one is ready.
        (large ?: small)?.let { Image(it, stringResource(R.string.page_n, index + 1), contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize()) }
      }
    }
  }
}

@Composable
private fun PeekButton(icon: ImageVector, label: String, tint: Color, onClick: () -> Unit) {
  Box(
    Modifier.size(44.dp).shadow(6.dp, CircleShape).clip(CircleShape).background(Color.White).clickable(onClickLabel = label, role = Role.Button, onClick = onClick),
    contentAlignment = Alignment.Center,
  ) {
    Icon(icon, label, tint = tint, modifier = Modifier.size(22.dp))
  }
}

/** Select all (or none) and Done, beside a phone's title while picking. Where the words are too long, just All and None. */
@Composable
private fun PickEnds(all: Boolean, onAll: () -> Unit, onDone: () -> Unit) {
  val long = stringResource(R.string.select_all) to stringResource(R.string.select_none)
  val done = stringResource(R.string.done)
  val measurer = androidx.compose.ui.text.rememberTextMeasurer()
  val label = MaterialTheme.typography.labelLarge
  val density = androidx.compose.ui.platform.LocalDensity.current
  // Room for the buttons, leaving some 68 dp for how many are picked.
  val room = androidx.compose.ui.platform.LocalConfiguration.current.screenWidthDp.dp * 0.86f - 56.dp - 68.dp - 16.dp
  val fits = remember(long, done, label, density, room) {
    fun w(s: String) = measurer.measure(s, label, maxLines = 1, softWrap = false).size.width
    with(density) { (maxOf(w(long.first), w(long.second)) + w(done)).toDp() } + 48.dp <= room
  }
  val words = if (fits) long else stringResource(R.string.all_short) to stringResource(R.string.none_short)
  QuietButton(if (all) words.second else words.first, side = 10.dp, orElse = if (all) words.first else words.second, onClick = onAll)
  Spacer(Modifier.width(8.dp))
  PrimaryButton(done, side = 14.dp, onClick = onDone)
}

/** An icon with its name under it. */
@Composable
private fun NamedTool(icon: androidx.compose.ui.graphics.vector.ImageVector, name: String, description: String, enabled: Boolean, modifier: Modifier, tint: Color = Tali.colors.ink, onClick: () -> Unit) {
  Column(
    modifier.fillMaxHeight().clickable(enabled = enabled, onClickLabel = description, onClick = onClick).graphicsLayer { alpha = if (enabled) 1f else 0.35f }.padding(horizontal = 3.dp),
    horizontalAlignment = Alignment.CenterHorizontally,
    verticalArrangement = Arrangement.Center,
  ) {
    Icon(icon, null, tint = tint, modifier = Modifier.size(20.dp))
    com.tali.notes.ui.components.FitText(name, style = MaterialTheme.typography.labelSmall, color = tint)
  }
}
