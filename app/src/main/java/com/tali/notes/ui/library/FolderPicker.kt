package com.tali.notes.ui.library

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.MutableTransitionState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Folder
import androidx.compose.material.icons.outlined.KeyboardArrowDown
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Popup
import androidx.compose.ui.window.PopupPositionProvider
import androidx.compose.ui.window.PopupProperties
import com.tali.notes.R
import com.tali.notes.data.Folder
import com.tali.notes.theme.Tali
import com.tali.notes.ui.components.ButtonRow
import com.tali.notes.ui.components.EaseOutStrong
import com.tali.notes.ui.components.PrimaryButton
import com.tali.notes.ui.components.QuietButton
import com.tali.notes.ui.components.TaliIcons
import com.tali.notes.ui.components.cloudSurface
import com.tali.notes.ui.components.rememberSlidingSelection
import com.tali.notes.ui.components.slidingHighlight
import com.tali.notes.ui.components.slidingOption
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Stands for *No folder* among the folders' ids. */
private const val NO_FOLDER = "\u0000none"
private val ROW = 44

/**
 * Choosing a folder, the one way it's done in the app: *No folder* first, then her folders in their
 * own order, each folder's folders set in under it, with one highlight that glides to the choice.
 * The new-notebook card drops it down from a button ([FolderButton]); adding and saving a file show
 * it right in their card. A folder with folders in it has an arrow that folds them away, as in the
 * side menu; folding away the chosen one chooses the folder it's in ([onFoldedTo]), so what's lit is
 * always where it goes.
 */
@Composable
internal fun FolderList(folders: List<Folder>, chosen: String?, modifier: Modifier = Modifier, onFoldedTo: ((String?) -> Unit)? = null, onChoose: (String?) -> Unit) {
  val c = Tali.colors
  var folded by rememberSaveable { mutableStateOf(setOf<String>()) }
  val rows = remember(folders) { listOf<Pair<Folder?, Int>>(null to 0) + folderTree(folders) }
  val at = rows.indexOfFirst { it.first?.id == chosen }.coerceAtLeast(0)
  val glide = rememberSlidingSelection()
  val rowPx = with(LocalDensity.current) { ROW.dp.toPx() }
  // It opens with the chosen folder in sight, two rows down, from its very first frame.
  val first = remember { (at - 2).coerceAtLeast(0) }
  val scroll = rememberScrollState((first * rowPx).toInt())
  // The highlight comes in with its own row, never before it on an empty card.
  var lit by remember { mutableStateOf(false) }
  LaunchedEffect(Unit) {
    delay(arrival(at - first))
    lit = true
  }
  Column(
    modifier.verticalScroll(scroll)
      .slidingHighlight(glide, if (lit) chosen ?: NO_FOLDER else null, SolidColor(lerp(c.accentSoft, c.accent, if (c.isDark) 0.2f else 0.08f)), 13.dp)
  ) {
    rows.forEachIndexed { i, (folder, depth) -> key(folder?.id) {
      val inSight = folder == null || folderPath(folders, folder.parentId).none { it.id in folded }
      AnimatedVisibility(
        inSight,
        enter = fadeIn(tween(200, easing = EaseOutStrong)) + expandVertically(tween(240, easing = EaseOutStrong), expandFrom = Alignment.Top),
        exit = fadeOut(tween(110)) + shrinkVertically(tween(180, easing = EaseOutStrong), shrinkTowards = Alignment.Top),
      ) {
      // Rows drift up into place one after another, from the first one in sight; the far ones come together.
      val shown = remember { Animatable(0f) }
      LaunchedEffect(Unit) {
        delay(arrival(i - first))
        shown.animateTo(1f, tween(240, easing = EaseOutStrong))
      }
      Row(
        Modifier.padding(start = (depth * 18).dp)
          .slidingOption(glide, folder?.id ?: NO_FOLDER)
          .fillMaxWidth()
          .height(ROW.dp)
          .graphicsLayer {
            alpha = shown.value
            translationY = (1f - shown.value) * 8.dp.toPx()
          }
          .clip(RoundedCornerShape(13.dp))
          .clickable(interactionSource = null, indication = null, role = Role.RadioButton) { onChoose(folder?.id) }
          .semantics { selected = folder?.id == chosen }
          .padding(horizontal = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
      ) {
        FolderMark(folder)
        Spacer(Modifier.width(12.dp))
        Text(folder?.name ?: stringResource(R.string.no_folder), style = MaterialTheme.typography.titleSmall, color = c.ink, maxLines = 1, overflow = TextOverflow.Ellipsis,
          // Beside its icon whatever language the name is in.
          textAlign = if (LocalLayoutDirection.current == LayoutDirection.Ltr) TextAlign.Left else TextAlign.Right, modifier = Modifier.weight(1f))
        if (folder != null && folders.any { it.parentId == folder.id }) {
          val open = folder.id !in folded
          FoldArrow(open) {
            folded = if (open) folded + folder.id else folded - folder.id
            if (open && chosen != null && chosen in descendants(folders, folder.id)) (onFoldedTo ?: onChoose)(folder.id)
          }
        }
      }
      }
    } }
  }
}

/** When the [n]th row in sight starts to come in, in ms. */
private fun arrival(n: Int) = n.coerceIn(0, 7) * 22L

/** Folds or unfolds the folders inside one: pointing down while they show, at its name's far side when folded. */
@Composable
private fun FoldArrow(open: Boolean, onFold: () -> Unit) {
  val ltr = LocalLayoutDirection.current == LayoutDirection.Ltr
  val turn by animateFloatAsState(if (open) 0f else if (ltr) -90f else 90f, tween(200, easing = EaseOutStrong), label = "fold")
  Box(
    Modifier.size(width = 40.dp, height = ROW.dp).clickable(interactionSource = null, indication = null, role = Role.Button, onClick = onFold),
    contentAlignment = Alignment.Center,
  ) {
    Icon(Icons.Outlined.KeyboardArrowDown, stringResource(if (open) R.string.fold else R.string.unfold), tint = Tali.colors.inkMuted, modifier = Modifier.size(20.dp).graphicsLayer { rotationZ = turn })
  }
}

@Composable
private fun FolderMark(folder: Folder?) {
  Icon(if (folder != null) Icons.Outlined.Folder else TaliIcons.AllNotebooks, null, tint = folder?.let { Color(it.color) } ?: Tali.colors.inkMuted, modifier = Modifier.size(20.dp))
}

/** A button naming the chosen folder; it drops the [FolderList] down under it. */
@Composable
internal fun FolderButton(folders: List<Folder>, chosen: String?, modifier: Modifier = Modifier, onChoose: (String?) -> Unit) {
  val c = Tali.colors
  var open by remember { mutableStateOf(false) }
  val scope = rememberCoroutineScope()
  val current = folders.firstOrNull { it.id == chosen }
  val turn by animateFloatAsState(if (open) 180f else 0f, tween(220, easing = EaseOutStrong), label = "folderArrow")
  Box(modifier) {
    Row(
      Modifier.height(40.dp).clip(RoundedCornerShape(13.dp)).background(if (c.isDark) c.accentSoft else lerp(c.accentSoft, c.accent, 0.06f))
        .clickable(interactionSource = null, indication = null, role = Role.DropdownList, onClickLabel = stringResource(R.string.choose_a_folder)) { open = !open }
        .padding(start = 12.dp, end = 8.dp),
      verticalAlignment = Alignment.CenterVertically,
    ) {
      FolderMark(current)
      Spacer(Modifier.width(8.dp))
      Text(current?.name ?: stringResource(R.string.no_folder), style = MaterialTheme.typography.titleSmall, color = c.ink, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false).widthIn(max = 180.dp))
      Spacer(Modifier.width(2.dp))
      Icon(Icons.Outlined.KeyboardArrowDown, null, tint = c.inkMuted, modifier = Modifier.size(20.dp).graphicsLayer { rotationZ = turn })
    }
    FolderDrop(open, onDismiss = { open = false }) { room ->
      FolderList(folders, chosen, Modifier.heightIn(max = minOf(room, (ROW * 7 + ROW / 2).dp)), onFoldedTo = onChoose) {
        onChoose(it)
        // A moment to see the highlight reach it.
        scope.launch {
          delay(170)
          open = false
        }
      }
    }
  }
}

/** The card that drops from the button, kept whole on screen: under it, or over it when there's more room there. */
@Composable
private fun FolderDrop(open: Boolean, onDismiss: () -> Unit, content: @Composable (androidx.compose.ui.unit.Dp) -> Unit) {
  val visible = remember { MutableTransitionState(false) }
  visible.targetState = open
  if (!visible.currentState && !visible.targetState) return
  val gap = with(LocalDensity.current) { 6.dp.roundToPx() }
  val ltr = LocalLayoutDirection.current == LayoutDirection.Ltr
  val place =
    remember(gap, ltr) {
      object : PopupPositionProvider {
        override fun calculatePosition(anchorBounds: IntRect, windowSize: IntSize, layoutDirection: LayoutDirection, popupContentSize: IntSize): IntOffset {
          // Lined up with the button's outer edge (its right in English, its left in Hebrew).
          val x = (if (ltr) anchorBounds.right - popupContentSize.width else anchorBounds.left).coerceIn(gap, maxOf(gap, windowSize.width - popupContentSize.width - gap))
          val under = anchorBounds.bottom + gap
          val over = anchorBounds.top - gap - popupContentSize.height
          val y = if (under + popupContentSize.height <= windowSize.height - gap) under else if (over >= gap) over else maxOf(gap, windowSize.height - popupContentSize.height - gap)
          return IntOffset(x, y)
        }
      }
    }
  val origin = TransformOrigin(if (ltr) 1f else 0f, 0f)
  Popup(popupPositionProvider = place, onDismissRequest = onDismiss, properties = PopupProperties(focusable = true)) {
    AnimatedVisibility(
      visibleState = visible,
      enter = fadeIn(tween(140)) + scaleIn(tween(220, easing = EaseOutStrong), initialScale = 0.92f, transformOrigin = origin),
      exit = fadeOut(tween(110)) + scaleOut(tween(130), targetScale = 0.96f, transformOrigin = origin),
    ) {
      Box(Modifier.padding(6.dp).width(280.dp).cloudSurface(20.dp).padding(7.dp)) { content((LocalConfiguration.current.screenHeightDp * 0.6f).dp) }
    }
  }
}

/** Anything added to the library (files, pictures, photos just taken, files from other apps): which folder it goes into. [outside]: a tap beside the card closes it too. */
@Composable
internal fun AddToFolderDialog(words: String, folders: List<Folder>, onDismiss: () -> Unit, start: String? = null, outside: Boolean = true, onAdd: (String?) -> Unit) {
  val c = Tali.colors
  var folder by remember { mutableStateOf(start) }
  DialogCard(if (outside) onDismiss else ({}), width = 460) {
    Text(words, style = MaterialTheme.typography.titleLarge, color = c.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
    Spacer(Modifier.height(14.dp))
    FolderBox(folders, folder) { folder = it }
    Spacer(Modifier.height(18.dp))
    ButtonRow(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.End)) {
      QuietButton(stringResource(R.string.cancel), onClick = onDismiss)
      PrimaryButton(stringResource(R.string.add_here)) { onAdd(folder) }
    }
  }
}

/** The list inside a card, scrolling when there are many folders (it gives way first, so the card's buttons always show). */
@Composable
internal fun androidx.compose.foundation.layout.ColumnScope.FolderBox(folders: List<Folder>, chosen: String?, onChoose: (String?) -> Unit) {
  // A phone on its side scrolls the whole card: a shorter list there.
  val whole = LocalWholeCard.current
  Box((if (whole) Modifier else Modifier.weight(1f, fill = false)).clip(RoundedCornerShape(17.dp)).background(Tali.colors.sunken.copy(alpha = 0.55f)).padding(5.dp)) {
    FolderList(folders, chosen, Modifier.heightIn(max = (ROW * (if (whole) 3 else 6) + ROW / 2).dp), onChoose = onChoose)
  }
}
