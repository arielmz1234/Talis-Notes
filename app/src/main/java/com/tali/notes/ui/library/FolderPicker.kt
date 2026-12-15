package com.tali.notes.ui.library

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.MutableTransitionState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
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
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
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
 * it right in their card.
 */
@Composable
internal fun FolderList(folders: List<Folder>, chosen: String?, modifier: Modifier = Modifier, onChoose: (String?) -> Unit) {
  val c = Tali.colors
  val rows = remember(folders) { listOf<Pair<Folder?, Int>>(null to 0) + folderTree(folders) }
  val at = rows.indexOfFirst { it.first?.id == chosen }.coerceAtLeast(0)
  val glide = rememberSlidingSelection()
  val scroll = rememberScrollState()
  val rowPx = with(LocalDensity.current) { ROW.dp.toPx() }
  // It opens with the chosen folder in sight.
  LaunchedEffect(Unit) { if (at > 3) scroll.scrollTo(((at - 2) * rowPx).toInt()) }
  Column(
    modifier.verticalScroll(scroll)
      .slidingHighlight(glide, chosen ?: NO_FOLDER, SolidColor(lerp(c.accentSoft, c.accent, if (c.isDark) 0.2f else 0.08f)), 13.dp)
  ) {
    rows.forEachIndexed { i, (folder, depth) ->
      // Rows drift up into place one after another; the far ones come together.
      val shown = remember { Animatable(0f) }
      LaunchedEffect(Unit) {
        delay(30L + minOf(i, 7) * 28L)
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
      }
    }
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
      FolderList(folders, chosen, Modifier.heightIn(max = minOf(room, (ROW * 7 + ROW / 2).dp))) {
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

/** After picking files with + › File: which folder they go into. */
@Composable
internal fun AddToFolderDialog(words: String, folders: List<Folder>, onDismiss: () -> Unit, onAdd: (String?) -> Unit) {
  val c = Tali.colors
  var folder by remember { mutableStateOf<String?>(null) }
  DialogCard(onDismiss, width = 460) {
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
    FolderList(folders, chosen, Modifier.heightIn(max = (ROW * (if (whole) 3 else 6) + ROW / 2).dp), onChoose)
  }
}
