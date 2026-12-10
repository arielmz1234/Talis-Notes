package com.tali.notes.ui.library

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.absoluteOffset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.AbsoluteAlignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.layout.positionInParent
import androidx.compose.animation.core.VectorConverter
import androidx.compose.ui.layout.positionInWindow
import androidx.compose.ui.layout.positionOnScreen
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.zIndex
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.toSize
import com.tali.notes.theme.Tali
import com.tali.notes.ui.components.SlidingSelection
import com.tali.notes.ui.components.slidingHighlight
import com.tali.notes.ui.components.slidingOption
import kotlinx.coroutines.launch
import kotlin.math.roundToInt

/**
 * Holding a notebook or folder in the library, then moving on without lifting (the iPad app's, 6 Dec
 * 2026): the hold opens the card's menu as before; sliding onto the menu lights its rows and letting
 * go on one chooses it; moving away from the menu instead closes it and carries a copy of the card,
 * to drop on a folder tile, a folder in the side menu, or *All notebooks* (out of its folder).
 */
sealed interface HoldItem {
  data class Notebook(val id: String) : HoldItem
  data class Folder(val id: String) : HoldItem
}

/** Where a carried card is let go: All notebooks (out of any folder) or a folder. */
sealed interface DropTarget {
  val folderId: String?

  data object All : DropTarget {
    override val folderId: String? = null
  }

  data class Folder(override val folderId: String) : DropTarget

  /**
   * A carried folder let go by the edge of another: it takes that folder's place among the folders
   * beside it (in [parentId]), just before or [after] it. The middle of a folder still puts it inside.
   */
  data class Beside(val neighbour: String, val after: Boolean, val parentId: String?) : DropTarget {
    override val folderId: String?
      get() = parentId
  }
}

/** Which edges of a folder's drop spot set a carried folder beside it: none, top and bottom (a row
 *  in the side menu), or start and end (a tile in the grid). */
enum class DropEdges { NONE, ROW, TILE }

/** A spot that takes drops, where it is on screen, and what its edges do. */
private class Spot(val target: DropTarget, val rect: Rect, val edges: DropEdges, val parentId: String?, val after: Boolean, val rtl: Boolean, val gap: Float)

/** The library's one hold: the open menu's rows, and what's being carried. */
@Stable
class LibraryHold {
  var haptic: HapticFeedback? = null

  // ---- The hold menu: its own window, so its rows are kept in screen coordinates.
  private val rows = HashMap<Any, Pair<Rect, () -> Unit>>()
  private var menuArea: Rect? = null
  /** The menu row under the sliding finger. */
  var lit by mutableStateOf<Any?>(null)
    private set

  fun placeRow(key: Any, rect: Rect, action: () -> Unit) {
    rows[key] = rect to action
  }

  fun dropRow(key: Any) {
    rows.remove(key)
  }

  fun placeMenu(rect: Rect?) {
    menuArea = rect
  }

  /** How far [screen] is from the open menu, or null while none is laid out. */
  fun gapToMenu(screen: Offset): Float? {
    val r = menuArea ?: return null
    val dx = maxOf(r.left - screen.x, 0f, screen.x - r.right)
    val dy = maxOf(r.top - screen.y, 0f, screen.y - r.bottom)
    return kotlin.math.hypot(dx, dy)
  }

  /** Whether the finger, gone from [from] to [to], is heading for the open menu (within 45° of it). */
  fun headingForMenu(from: Offset, to: Offset): Boolean {
    val r = menuArea ?: return false
    val near = Offset(from.x.coerceIn(r.left, r.right), from.y.coerceIn(r.top, r.bottom))
    val d = near - from
    val v = to - from
    val len = d.getDistance() * v.getDistance()
    if (len == 0f) return true
    return (d.x * v.x + d.y * v.y) / len > 0.707f
  }

  fun slide(screen: Offset) {
    val now = rows.entries.firstOrNull { it.value.first.contains(screen) }?.key
    if (now != lit) {
      lit = now
      if (now != null) haptic?.performHapticFeedback(HapticFeedbackType.TextHandleMove)
    }
  }

  /** The finger lifted while sliding: chooses the lit row, if any. */
  fun release() {
    val key = lit ?: return
    lit = null
    rows[key]?.second?.invoke()
  }

  fun clearSlide() {
    lit = null
  }

  // ---- Carrying, in window coordinates.
  var item by mutableStateOf<HoldItem?>(null)
    private set
  var image by mutableStateOf<ImageBitmap?>(null)
  /** The finger. */
  var at by mutableStateOf(Offset.Zero)
    private set
  /** From the finger to the card's top-left corner. */
  var grab = Offset.Zero
    private set
  var over by mutableStateOf<DropTarget?>(null)
    private set
  /** Every spot that takes drops, by its own key: a folder is both a tile and a side-menu row, and
   *  keyed by the folder alone the row's place overwrote the tile's (dropping on a folder tile
   *  failed on tablets, where the side menu shows). */
  private val targets = HashMap<Any, Spot>()
  /** Whether [HoldItem] may go to [DropTarget] (not into itself, not where it already is). */
  var accepts: (HoldItem, DropTarget) -> Boolean = { _, _ -> true }
  var onDrop: (HoldItem, DropTarget) -> Unit = { _, _ -> }

  fun placeTarget(spot: Any, target: DropTarget, rect: Rect, edges: DropEdges = DropEdges.NONE, parentId: String? = null, after: Boolean = true, rtl: Boolean = false, gap: Float = 0f) {
    targets[spot] = Spot(target, rect, edges, parentId, after, rtl, gap)
  }

  /**
   * Where the carried folder shows among the folders beside it, while it's carried along them: they
   * make way live (the owner, 10 Dec 2026), and it lands there when let go. It stays put while the
   * finger is over the folder's own place or the middle of another (no flip-flopping as they move).
   */
  var shuffle by mutableStateOf<DropTarget.Beside?>(null)
    private set

  fun dropTarget(spot: Any) {
    targets.remove(spot)
  }

  fun start(what: HoldItem, finger: Offset, card: Rect) {
    grab = card.topLeft - finger
    at = finger
    over = null
    shuffle = null
    pending = null
    image = null
    item = what
    haptic?.performHapticFeedback(HapticFeedbackType.LongPress)
  }

  fun move(finger: Offset) {
    at = finger
    val what = item ?: return
    // Visible targets only: a list clips a row scrolled away to nothing.
    // A folder tile reaches half the grid's gap round it, so the folders make way from any side.
    val hit = targets.values.firstNotNullOfOrNull { s -> if (s.rect.width > 0f && s.rect.height > 0f && s.reach().contains(finger)) aim(what, s, finger)?.let { s to it } else null }
    val now = hit?.second
    // By a folder's edge: the folders there make way for it (no line any more, the owner), once the
    // finger has stayed there a moment, so a quick pass over a tile moves nothing (the owner: calmer).
    val beside = now as? DropTarget.Beside
    if (beside == null || beside == shuffle) {
      pending = null
      waiter.removeCallbacksAndMessages(null)
    } else if (beside != pending) {
      pending = beside
      waiter.removeCallbacksAndMessages(null)
      waiter.postDelayed({ if (item != null && pending == beside) { shuffle = beside; pending = null } }, SHUFFLE_WAIT_MS)
    }
    if (now != over) {
      over = now
      if (now != null) haptic?.performHapticFeedback(HapticFeedbackType.TextHandleMove)
    }
  }

  /** A place the finger stopped by, waiting [SHUFFLE_WAIT_MS] before the folders make way there. */
  private var pending: DropTarget.Beside? = null
  private val waiter = android.os.Handler(android.os.Looper.getMainLooper())

  private fun Spot.reach(): Rect = if (edges == DropEdges.TILE) rect.inflate(gap) else rect

  /** What [what] let go at [finger] on [s] would do, if it's allowed. A folder by a folder's edge goes
   *  beside it; anywhere else on a spot, inside it. Nothing where going beside would change nothing. */
  private fun aim(what: HoldItem, s: Spot, finger: Offset): DropTarget? {
    val t = s.target
    if (what is HoldItem.Folder && t is DropTarget.Folder && s.edges == DropEdges.TILE) {
      // A tile: its middle puts it inside; anywhere else round it (from the side, above or below) sets
      // it beside, before on the tile's start half, after on its end half.
      val fx = ((finger.x - s.rect.left) / s.rect.width).let { if (s.rtl) 1f - it else it }
      val fy = (finger.y - s.rect.top) / s.rect.height
      val middle = fx in TILE_MIDDLE_X..(1f - TILE_MIDDLE_X) && fy in TILE_MIDDLE_Y..(1f - TILE_MIDDLE_Y)
      if (!middle) {
        val beside = atRowBreak(what, s, after = fx > 0.5f, upper = fy < 0.5f) ?: DropTarget.Beside(t.folderId, after = fx > 0.5f, parentId = s.parentId)
        return beside.takeIf { accepts(what, it) }
      }
      return t.takeIf { accepts(what, it) }
    }
    if (what is HoldItem.Folder && t is DropTarget.Folder && s.edges != DropEdges.NONE) {
      val along =
        if (s.edges == DropEdges.ROW) (finger.y - s.rect.top) / s.rect.height
        else ((finger.x - s.rect.left) / s.rect.width).let { if (s.rtl) 1f - it else it }
      val edge = ROW_EDGE
      val beside =
        when {
          along < edge -> DropTarget.Beside(t.folderId, after = false, parentId = s.parentId)
          along > 1f - edge && s.after -> DropTarget.Beside(t.folderId, after = true, parentId = s.parentId)
          else -> null
        }
      if (beside != null) return beside.takeIf { accepts(what, it) }
    }
    return t.takeIf { accepts(what, it) }
  }

  /**
   * Where the rows of the grid wrap, "after the last folder of a row" and "before the first of the
   * next" are one place in the order, shown at the start of the lower row or the end of the upper one
   * depending on where the carried folder came from. So by the first folder of a row the finger's
   * height chooses (the owner, 10 Dec 2026): its upper half puts the carried folder at the end of the
   * row above, its lower half at the start of this row; and by the last folder of a row, its lower half
   * the start of the row below, its upper half the end of this row. The carried folder takes that place
   * on screen and the others make way. Nil anywhere else (just before or after the folder).
   */
  private fun atRowBreak(what: HoldItem, s: Spot, after: Boolean, upper: Boolean): DropTarget.Beside? {
    val carried = (what as? HoldItem.Folder)?.id ?: return null
    val rows = tileRows(s.parentId, s.rtl)
    val ri = rows.indexOfFirst { r -> r.any { it === s } }
    if (ri < 0) return null
    val row = rows[ri]
    val q =
      when {
        !after && row.first() === s && ri > 0 -> if (upper) rows[ri - 1].last() else s
        after && row.last() === s && ri < rows.lastIndex -> if (upper) s else rows[ri + 1].first()
        else -> return null
      }
    // The carried folder shows in q's place: before q if it comes from after it (or from elsewhere),
    // after q if it comes from before it (then q moves back one).
    val flat = rows.flatten()
    val from = flat.indexOfFirst { it.target.folderId == carried }
    val at = flat.indexOf(q)
    val id = q.target.folderId ?: return null
    return DropTarget.Beside(id, after = from in 0 until at, parentId = s.parentId)
  }

  /** The folder tiles on screen in [parentId], row by row in reading order. */
  private fun tileRows(parentId: String?, rtl: Boolean): List<List<Spot>> {
    val tiles = targets.values.filter { it.edges == DropEdges.TILE && it.parentId == parentId && it.target is DropTarget.Folder && it.rect.width > 0f && it.rect.height > 0f }
    val rows = mutableListOf<MutableList<Spot>>()
    for (t in tiles.sortedBy { it.rect.top }) {
      val last = rows.lastOrNull()
      if (last != null && kotlin.math.abs(last[0].rect.top - t.rect.top) < t.rect.height / 2) last.add(t) else rows.add(mutableListOf(t))
    }
    return rows.map { r -> if (rtl) r.sortedByDescending { it.rect.left } else r.sortedBy { it.rect.left } }
  }

  /** Where the carried card's top-left corner was when it was last let go (window coordinates): a
   *  folder landing in the folder on screen glides from there into its place (`landsFrom`). */
  var landedAt = Offset.Zero
    private set

  /** Lets go: dropped on what's under the finger, or put back. */
  fun end() {
    val what = item
    // Let go over nothing (or its own place), it lands where it shows among its folders.
    val target = over ?: shuffle
    landedAt = at + grab
    item = null
    image = null
    over = null
    shuffle = null
    pending = null
    waiter.removeCallbacksAndMessages(null)
    if (what != null && target != null) onDrop(what, target)
  }
}

val LocalLibraryHold = staticCompositionLocalOf<LibraryHold?> { null }

/** The share of a side-menu row at its top and at its bottom, and of a folder tile at either side,
 *  where a carried folder goes beside it rather than into it. */
private const val ROW_EDGE = 0.3f
/** A folder tile's middle, which puts a carried folder inside it: all but this share at either side… */
private const val TILE_MIDDLE_X = 0.22f
/** …and at top and bottom. */
private const val TILE_MIDDLE_Y = 0.18f
/** How long the finger stays by a folder before the folders make way there. */
private const val SHUFFLE_WAIT_MS = 220L

private fun LayoutCoordinates.screenRect(): Rect = Rect(positionOnScreen(), size.toSize())

/** The hold menu's card: where it is, and a gliding highlight under the row the finger is on. */
@Composable
fun Modifier.holdMenu(ring: SlidingSelection): Modifier {
  val hold = LocalLibraryHold.current ?: return this
  DisposableEffect(hold) { onDispose { hold.placeMenu(null); hold.clearSlide() } }
  return this.onGloballyPositioned { hold.placeMenu(it.screenRect()) }
    .slidingHighlight(ring, hold.lit, SolidColor(Tali.colors.accentSoft), 12.dp, popIn = false)
}

/** A choice in a hold menu that a held finger can slide onto, and choose by lifting there. */
fun Modifier.holdRow(ring: SlidingSelection, key: Any, action: () -> Unit): Modifier = composed {
  val hold = LocalLibraryHold.current
  if (hold == null) {
    this
  } else {
    val act by rememberUpdatedState(action)
    DisposableEffect(hold, key) { onDispose { hold.dropRow(key) } }
    this.slidingOption(ring, key).onGloballyPositioned { hold.placeRow(key, it.screenRect()) { act() } }
  }
}

/** A row of a hold menu: Material's menu item that also takes a sliding finger. */
@Composable
fun HoldMenuItem(
  key: Any,
  ring: SlidingSelection,
  text: @Composable () -> Unit,
  onClick: () -> Unit,
  modifier: Modifier = Modifier,
  leadingIcon: (@Composable () -> Unit)? = null,
) {
  DropdownMenuItem(text = text, onClick = onClick, leadingIcon = leadingIcon, modifier = Modifier.holdRow(ring, key, onClick).then(modifier))
}

/**
 * A folder (or All notebooks) that carried cards can be dropped on. With [edges], a folder carried to
 * its edge goes beside it, among the folders in [parentId] ([after]: also past its far edge; a side-menu
 * row with its folders unfolded under it takes only its top, its bottom being where they start), shown
 * by a line ([gap]: a tile's line sits that far outside it, half the space to the next; a row's is
 * inset that much at its ends).
 */
fun Modifier.dropSpot(target: DropTarget, edges: DropEdges = DropEdges.NONE, parentId: String? = null, after: Boolean = true, gap: androidx.compose.ui.unit.Dp = 8.dp): Modifier = composed {
  val hold = LocalLibraryHold.current
  if (hold == null) {
    this
  } else {
    val spot = remember { Any() }
    val now by rememberUpdatedState(target)
    val rtl = androidx.compose.ui.platform.LocalLayoutDirection.current == androidx.compose.ui.unit.LayoutDirection.Rtl
    val gapPx = with(LocalDensity.current) { gap.toPx() }
    DisposableEffect(hold) { onDispose { hold.dropTarget(spot) } }
    this.onGloballyPositioned { hold.placeTarget(spot, now, it.boundsInWindow(), edges, parentId, after, rtl, gapPx) }
  }
}

/**
 * Follows a finger that held this card until its hold menu opened ([menuOpen]): onto the menu it
 * slides from row to row; away from the menu it closes it ([closeMenu]) and carries [item]. Watches in
 * the first pass and takes the finger once the menu is open, so the list doesn't scroll under it.
 */
fun Modifier.holdToCarry(item: HoldItem?, menuOpen: () -> Boolean, closeMenu: () -> Unit): Modifier = composed {
  val hold = LocalLibraryHold.current
  if (hold == null || item == null) {
    this
  } else {
    val layer = rememberGraphicsLayer()
    val scope = rememberCoroutineScope()
    val open by rememberUpdatedState(menuOpen)
    val close by rememberUpdatedState(closeMenu)
    val place = remember { arrayOfNulls<LayoutCoordinates>(1) }
    val carryAfter = with(LocalDensity.current) { 20.dp.toPx() }
    val leave = with(LocalDensity.current) { 40.dp.toPx() }
    this.onGloballyPositioned { place[0] = it }
      .drawWithContent {
        layer.record { this@drawWithContent.drawContent() }
        drawLayer(layer)
      }
      .pointerInput(hold, item) {
        awaitEachGesture {
          val down = awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
          // 0: waiting for the menu, 1: sliding on it, 2: carrying.
          var mode = 0
          var start: Offset? = null
          // Whether the finger may choose from the menu by lifting: only once it has been off the
          // menu since it opened, or has slid well along it. A menu that opens under a still finger
          // must never choose the row there when it lifts (a phone on its side: Duplicate).
          var mayChoose = false
          try {
            while (true) {
              val ev = awaitPointerEvent(PointerEventPass.Initial)
              val change = ev.changes.firstOrNull { it.id == down.id } ?: break
              val c = place[0] ?: break
              if (mode == 0 && !open()) {
                if (!change.pressed) break
                continue
              }
              val screen = c.localToScreen(change.position)
              if (!change.pressed) {
                when (mode) {
                  1 -> hold.release()
                  2 -> hold.end()
                }
                if (mode != 0) change.consume()
                break
              }
              when (mode) {
                0 -> {
                  val gap = hold.gapToMenu(screen)
                  if (gap != null) {
                    val from = start ?: screen.also { start = it }
                    if (gap > 0f) mayChoose = true
                    if (gap <= 0f && !mayChoose && (screen - from).getDistance() > carryAfter) mayChoose = true
                    if (gap <= 0f && mayChoose) {
                      mode = 1
                      hold.slide(screen)
                    } else if ((screen - from).getDistance() > carryAfter && !hold.headingForMenu(from, screen)) {
                      // Moving on, not towards the menu: carry the card (to a folder above, below or
                      // beside it; the menu opens beside the card on a tablet).
                      mode = 2
                      close()
                      hold.start(item, c.localToWindow(change.position), Rect(c.positionInWindow(), c.size.toSize()))
                      scope.launch { if (hold.item == item) hold.image = layer.toImageBitmap() }
                    }
                  }
                }
                1 -> {
                  if ((hold.gapToMenu(screen) ?: 0f) > leave) {
                    // Slid onto the menu and on, well past it (it can sit between the card and a
                    // folder): the card is carried after all.
                    hold.clearSlide()
                    mode = 2
                    close()
                    hold.start(item, c.localToWindow(change.position), Rect(c.positionInWindow(), c.size.toSize()))
                    scope.launch { if (hold.item == item) hold.image = layer.toImageBitmap() }
                  } else {
                    hold.slide(screen)
                  }
                }
                2 -> hold.move(c.localToWindow(change.position))
              }
              change.consume()
            }
          } finally {
            if (mode == 1) hold.clearSlide()
            if (mode == 2 && hold.item == item) hold.end()
          }
        }
      }
  }
}

/** The copy of the carried card under the finger, over everything in the library. */
@Composable
fun CarryLayer() {
  val hold = LocalLibraryHold.current ?: return
  val image = hold.image ?: return
  if (hold.item == null) return
  val c = Tali.colors
  val origin = remember { arrayOf(Offset.Zero) }
  val density = LocalDensity.current
  // Window points count from the left: placed from the top-left whatever the reading direction,
  // or in Hebrew and Arabic the copy moved the mirrored way to the finger (the owner, 8 Dec 2026).
  Box(Modifier.fillMaxSize().onGloballyPositioned { origin[0] = it.positionInWindow() }, contentAlignment = AbsoluteAlignment.TopLeft) {
    Box(
      Modifier.absoluteOffset {
          IntOffset((hold.at.x + hold.grab.x - origin[0].x).roundToInt(), (hold.at.y + hold.grab.y - origin[0].y).roundToInt())
        }
        // Just the card itself, a touch larger, as on the iPad: no card of its own round it (the
        // owner, 10 Dec 2026: a white border lifted with it).
        .graphicsLayer {
          scaleX = 1.04f
          scaleY = 1.04f
          alpha = 0.96f
        }
    ) {
      Image(image, null, Modifier.size(with(density) { image.width.toDp() }, with(density) { image.height.toDp() }))
    }
  }
}

/**
 * A tile that has just been carried into the place on screen glides from where the carried copy was
 * let go ([from], window coordinates) into its slot, above its neighbours, instead of arriving on a
 * puff of mist as if it were new (the owner, 10 Dec 2026: a folder carried from the side menu into the
 * folder shown beside it). The shift is set as the tile is first placed, before it's drawn, so it
 * never shows in its slot first. [onDone] runs once it has landed.
 */
@Composable
fun Modifier.landsFrom(from: Offset?, onDone: () -> Unit): Modifier {
  if (from == null) return this
  val start = remember(from) { mutableStateOf<Offset?>(null) }
  val left = remember(from) { androidx.compose.animation.core.Animatable(1f) }
  val scope = androidx.compose.runtime.rememberCoroutineScope()
  return this
    .zIndex(1f)
    .onGloballyPositioned { c ->
      if (start.value != null) return@onGloballyPositioned
      start.value = from - c.positionInWindow()
      scope.launch {
        left.animateTo(0f, androidx.compose.animation.core.tween(340, easing = androidx.compose.animation.core.CubicBezierEasing(0.23f, 1f, 0.32f, 1f)))
        onDone()
      }
    }
    .graphicsLayer {
      val d = start.value ?: Offset.Zero
      translationX = d.x * left.value
      translationY = d.y * left.value
    }
}

/**
 * A row that changes places glides there from where it was (the side menu's folders making way for a
 * carried one); a plain Column would jump.
 */
@Composable
fun Modifier.glidesWhenMoved(): Modifier {
  val last = remember { arrayOfNulls<Offset>(1) }
  val shift = remember { androidx.compose.animation.core.Animatable(Offset.Zero, Offset.VectorConverter) }
  val scope = rememberCoroutineScope()
  return this.onPlaced { c ->
      val now = c.positionInParent()
      val was = last[0]
      last[0] = now
      if (was != null && was != now) {
        val from = shift.value + (was - now)
        scope.launch {
          shift.snapTo(from)
          shift.animateTo(Offset.Zero, androidx.compose.animation.core.tween(220, easing = androidx.compose.animation.core.CubicBezierEasing(0.23f, 1f, 0.32f, 1f)))
        }
      }
    }
    .graphicsLayer {
      translationX = shift.value.x
      translationY = shift.value.y
    }
}
