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
import androidx.compose.ui.layout.positionInWindow
import androidx.compose.ui.layout.positionOnScreen
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.IntOffset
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
}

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
  private val targets = HashMap<Any, Pair<DropTarget, Rect>>()
  /** Whether [HoldItem] may go to [DropTarget] (not into itself, not where it already is). */
  var accepts: (HoldItem, DropTarget) -> Boolean = { _, _ -> true }
  var onDrop: (HoldItem, DropTarget) -> Unit = { _, _ -> }

  fun placeTarget(spot: Any, target: DropTarget, rect: Rect) {
    targets[spot] = target to rect
  }

  fun dropTarget(spot: Any) {
    targets.remove(spot)
  }

  fun start(what: HoldItem, finger: Offset, card: Rect) {
    grab = card.topLeft - finger
    at = finger
    over = null
    image = null
    item = what
    haptic?.performHapticFeedback(HapticFeedbackType.LongPress)
  }

  fun move(finger: Offset) {
    at = finger
    val what = item ?: return
    // Visible targets only: a list clips a row scrolled away to nothing.
    val now = targets.values.firstOrNull { (t, r) -> r.width > 0f && r.height > 0f && r.contains(finger) && accepts(what, t) }?.first
    if (now != over) {
      over = now
      if (now != null) haptic?.performHapticFeedback(HapticFeedbackType.TextHandleMove)
    }
  }

  /** Lets go: dropped on what's under the finger, or put back. */
  fun end() {
    val what = item
    val target = over
    item = null
    image = null
    over = null
    if (what != null && target != null) onDrop(what, target)
  }
}

val LocalLibraryHold = staticCompositionLocalOf<LibraryHold?> { null }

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

/** A folder (or All notebooks) that carried cards can be dropped on. */
fun Modifier.dropSpot(target: DropTarget): Modifier = composed {
  val hold = LocalLibraryHold.current
  if (hold == null) {
    this
  } else {
    val spot = remember { Any() }
    val now by rememberUpdatedState(target)
    DisposableEffect(hold) { onDispose { hold.dropTarget(spot) } }
    this.onGloballyPositioned { hold.placeTarget(spot, now, it.boundsInWindow()) }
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
  val pad = with(density) { 8.dp.toPx() }
  // Window points count from the left: placed from the top-left whatever the reading direction,
  // or in Hebrew and Arabic the copy moved the mirrored way to the finger (the owner, 8 Dec 2026).
  Box(Modifier.fillMaxSize().onGloballyPositioned { origin[0] = it.positionInWindow() }, contentAlignment = AbsoluteAlignment.TopLeft) {
    Box(
      Modifier.absoluteOffset {
          IntOffset((hold.at.x + hold.grab.x - origin[0].x - pad).roundToInt(), (hold.at.y + hold.grab.y - origin[0].y - pad).roundToInt())
        }
        .graphicsLayer {
          scaleX = 1.03f
          scaleY = 1.03f
        }
        .shadow(14.dp, RoundedCornerShape(20.dp), ambientColor = c.blue.copy(alpha = 0.2f), spotColor = c.accent.copy(alpha = 0.3f))
        .background(c.surface.copy(alpha = 0.94f), RoundedCornerShape(20.dp))
        .padding(8.dp)
    ) {
      Image(image, null, Modifier.size(with(density) { image.width.toDp() }, with(density) { image.height.toDp() }))
    }
  }
}
