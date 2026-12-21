package com.tali.notes.ui.components

import com.tali.notes.tr
import androidx.compose.ui.res.stringResource
import com.tali.notes.R
import androidx.compose.ui.layout.onSizeChanged
import android.net.Uri
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.layout.offset
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.animation.shrinkVertically
import androidx.compose.animation.fadeOut
import androidx.compose.animation.expandVertically
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.EnterExitState
import androidx.compose.animation.AnimatedVisibility
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.Image
import androidx.compose.material.icons.outlined.KeyboardArrowDown
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.tali.notes.model.CustomPaper
import com.tali.notes.model.PaperStyle
import com.tali.notes.talisApp
import com.tali.notes.theme.Tali
import com.tali.notes.ui.library.CardBody
import androidx.compose.runtime.LaunchedEffect
import com.tali.notes.ui.library.DialogCard
import com.tali.notes.ui.library.TitleField
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.ui.graphics.SolidColor
import kotlin.math.abs
import kotlin.math.roundToInt

/** The paper picker's More unfolding the rest (an entry), and folding them away (quicker, as exits are). */
private const val PAPERS_OPEN_MS = 260
private const val PAPERS_CLOSE_MS = 180

/**
 * Paper choices: the built-in styles, then her own backgrounds, then a tile to make a new one.
 * Holding one of her own, or tapping it while it's in use, opens its card (everything about it, and
 * Delete at the bottom).
 */
@OptIn(ExperimentalLayoutApi::class, ExperimentalFoundationApi::class)
@Composable
fun PaperPicker(
  style: PaperStyle,
  customId: String?,
  customs: List<CustomPaper>,
  onStyle: (PaperStyle) -> Unit,
  onCustom: (CustomPaper) -> Unit,
  onAdd: () -> Unit,
  onRemove: (CustomPaper) -> Unit,
  modifier: Modifier = Modifier,
  tileWidth: Dp = 62.dp,
  perRow: Int = 4,
  lineWeight: Float? = null,
  onLineWeight: ((Float) -> Unit)? = null,
  /** Tapping the paper already in use opens its edit card (its line thickness, and more for hers). */
  onEditCurrent: (() -> Unit)? = null,
  /** Show the papers as dark pages (dark paper, or the dark theme). */
  dark: Boolean = Tali.colors.isDark,
  /** Her colours for the built-in papers. */
  looks: Map<String, com.tali.notes.model.PaperLook> = emptyMap(),
  /** Whether holding one of hers opens its card, where it can be changed or deleted. */
  removable: Boolean = true,
  /** Start with every paper showing (and the tile to make one), not just the first row. */
  startOpen: Boolean = false,
) {
  val c = Tali.colors
  var removing by remember { mutableStateOf<CustomPaper?>(null) }
  var editing by remember { mutableStateOf<CustomPaper?>(null) }
  var expanded by remember { mutableStateOf(startOpen) }
  val glide = rememberSlidingSelection()
  // As many tiles as fit across (up to perRow); folded, that's papers plus More on one line. The
  // width is read once laid out, not with BoxWithConstraints: this picker also sits in a dropdown
  // menu, which asks its content for its natural width, and BoxWithConstraints can't answer that
  // (it crashed opening the paper menu).
  var widthPx by remember { androidx.compose.runtime.mutableIntStateOf(0) }
  val density = androidx.compose.ui.platform.LocalDensity.current
  val fit =
    if (widthPx == 0) maxOf(2, perRow)
    else with(density) { ((widthPx.toDp() + 4.dp) / (tileWidth + 4.dp)).toInt() }.coerceIn(2, maxOf(2, perRow))
  Box(modifier.onSizeChanged { widthPx = it.width }) {
  // Folded: the papers she's most likely to want first, as many as fit beside More. A paper in use
  // that isn't among them takes the first place, so it shows; More always stays More. The row only
  // changes while folded, so a paper picked from the open list doesn't jump up under her finger.
  var shownCurrent by remember { mutableStateOf(customId ?: style.name) }
  if (!expanded) shownCurrent = customId ?: style.name
  val usual = (FOLDED + PaperStyle.entries.map { it.name }.filterNot { it in FOLDED } + customs.map { it.id }).take(if (startOpen) fit else fit - 1)
  val folded = if (shownCurrent in usual || (PaperStyle.entries.none { it.name == shownCurrent } && customs.none { it.id == shownCurrent })) usual else (listOf(shownCurrent) + usual).take(usual.size)
  // The highlight is drawn by the whole column, so it glides between the two rows too.
  Column(Modifier.slidingHighlight(glide, customId ?: style, SolidColor(c.accentSoft), 10.dp)) {
    val tile: @Composable (Any, String, Boolean, () -> Unit, (() -> Unit)?, @Composable (Modifier) -> Unit) -> Unit = { key, label, on, click, longClick, swatch ->
      val edge by animateColorAsState(if (on) c.accent else Color.Transparent, tween(220), label = "swatchEdge")
      val ink by animateColorAsState(if (on) c.accent else c.inkMuted, tween(220), label = "paperLabel")
      Column(
        Modifier.slidingOption(glide, key)
          .width(tileWidth)
          .clip(RoundedCornerShape(10.dp))
          .combinedClickable(interactionSource = null, indication = null, role = Role.RadioButton, onClickLabel = label, onClick = click, onLongClick = longClick)
          .padding(vertical = 6.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
      ) {
        Box {
          swatch(Modifier.width(tileWidth * 0.62f).aspectRatio(1.22f).border(1.5.dp, edge, RoundedCornerShape(8.dp)))
          // The paper in use wears a small pencil: tapping it again edits it.
          if (on && onEditCurrent != null && key != "more" && key != "own") {
            Box(Modifier.align(Alignment.TopEnd).offset(x = 5.dp, y = (-5).dp).size(16.dp).clip(CircleShape).background(c.accent), contentAlignment = Alignment.Center) {
              Icon(Icons.Outlined.Edit, null, tint = Color.White, modifier = Modifier.size(10.dp))
            }
          }
        }
        Spacer(Modifier.height(4.dp))
        Text(label, style = MaterialTheme.typography.labelSmall.copy(fontSize = 10.sp, letterSpacing = 0.sp), color = ink, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(horizontal = 2.dp))
      }
    }
    // Every choice in order: the built-in papers, then hers.
    val all: List<Pair<String, @Composable () -> Unit>> =
      PaperStyle.entries.map { s ->
        val on = customId == null && s == style
        s.name to @Composable { tile(s, stringResource(s.nameRes), on, { if (on && onEditCurrent != null) onEditCurrent() else onStyle(s) }, null) { m -> PaperSwatch(s, m, dark, looks[s.name], com.tali.notes.canvas.PaperRenderer.weightOf(s, null)) } }
      } +
        customs.map { cp ->
          val on = cp.id == customId
          cp.id to @Composable { tile(cp.id, cp.name, on, { if (on && onEditCurrent != null) { if (removable) editing = cp else onEditCurrent() } else onCustom(cp) }, if (removable) ({ editing = cp }) else null) { m -> CustomPaperSwatch(cp, m, dark) } }
        }
    // The first row never moves: as many papers as fit (Blank, Lines and Grid first), then More.
    // Opening unfolds the rest underneath, so nothing she's looking at jumps.
    FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp), maxItemsInEachRow = fit) {
      folded.forEach { name -> all.firstOrNull { it.first == name }?.second?.invoke() }
      val turn = animateFloatAsState(if (expanded) 180f else 0f, tween(PAPERS_OPEN_MS, easing = EaseOutStrong), label = "moreArrow")
      // Opened from the start, every paper and the tile to make one stay in view: no More or Fewer.
      if (!startOpen) tile("more", if (expanded) stringResource(R.string.fewer) else stringResource(R.string.more), false, { expanded = !expanded }, null) { m ->
        Box(m.clip(RoundedCornerShape(8.dp)).background(c.sunken), contentAlignment = Alignment.Center) {
          Icon(
            Icons.Outlined.KeyboardArrowDown,
            null,
            tint = c.inkMuted,
            // Turned in the draw phase, so the arrow doesn't recompose the picker every frame.
            modifier = Modifier.size(20.dp).graphicsLayer { rotationZ = turn.value },
          )
        }
      }
    }
    // The rest, then Your own. The height eases open with a strong ease-out while the tiles drift
    // down into place and fade in, row after row; folding is quicker, and they fade before the
    // height closes over them.
    AnimatedVisibility(
      expanded,
      enter = expandVertically(tween(PAPERS_OPEN_MS, easing = EaseOutStrong), expandFrom = Alignment.Top),
      exit = shrinkVertically(tween(PAPERS_CLOSE_MS, easing = EaseOutStrong), shrinkTowards = Alignment.Top) + fadeOut(tween(PAPERS_CLOSE_MS / 2)),
    ) {
      val rest = all.filterNot { it.first in folded }
      FlowRow(
        Modifier.padding(top = 4.dp),
        horizontalArrangement = Arrangement.spacedBy(4.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp),
        maxItemsInEachRow = fit,
      ) {
        val items = rest.map { it.second } + @Composable {
          tile("own", stringResource(R.string.your_own), false, onAdd, null) { m ->
            Box(m.clip(RoundedCornerShape(8.dp)).border(1.dp, c.line, RoundedCornerShape(8.dp)), contentAlignment = Alignment.Center) {
              Icon(Icons.Outlined.Add, null, tint = c.accent, modifier = Modifier.size(18.dp))
            }
          }
        }
        items.forEachIndexed { i, item ->
          val row = i / fit
          val shown = transition.animateFloat({ tween(PAPERS_OPEN_MS - 40, delayMillis = minOf(row, 3) * 40, easing = EaseOutStrong) }, label = "paperIn") { if (it == EnterExitState.Visible) 1f else 0f }
          Box(Modifier.graphicsLayer { alpha = shown.value; translationY = (1f - shown.value) * -8.dp.toPx() }) { item() }
        }
      }
    }
  if (lineWeight != null && onLineWeight != null) LineWeightRow(lineWeight, onLineWeight)
  }
  }
  editing?.let { cp ->
    val app = LocalContext.current.talisApp
    NewPaperDialog(
      onDismiss = { editing = null },
      importImage = { app.repository.importImage(it) },
      editing = cp,
      // The next card goes on top of this one: Cancel there comes back here.
      onDelete = { removing = cp },
    ) { changed ->
      app.settings.update { s -> s.copy(customPapers = s.customPapers.map { if (it.id == changed.id) changed else it }) }
      editing = null
    }
  }
  removing?.let { cp ->
    val app = LocalContext.current.talisApp
    val repo = app.repository
    val users = remember(cp.id) { repo.usingCustomPaper(cp.id) }
    // Notebooks are on it: they need another paper, chosen here, before it goes.
    if (users > 0) {
      ReplacePaperDialog(cp, users, dark, looks, onDismiss = { removing = null }) { replacement ->
        editing = null
        repo.replaceCustomPaper(cp.id, replacement, customs, app.settings.settings.value.inkBetweenPages)
        onRemove(cp)
        removing = null
      }
      return@let
    }
    // No notebook uses it: Delete on its card was the question, so it just goes.
    LaunchedEffect(cp.id) {
      onRemove(cp)
      editing = null
      removing = null
    }
  }
}

/**
 * Removing one of her papers that [users] notebooks are on: it comes off all of them, so this card
 * says so and has her choose the paper they get instead, from every other paper, with the tile to
 * make a new one right there. [onConfirm] gets the choice as stored for a notebook (a built-in
 * style's name, or [CustomPaper.PREFIX] and another of hers).
 */
@Composable
private fun ReplacePaperDialog(
  paper: CustomPaper,
  users: Int,
  dark: Boolean,
  looks: Map<String, com.tali.notes.model.PaperLook>,
  onDismiss: () -> Unit,
  onConfirm: (String) -> Unit,
) {
  val c = Tali.colors
  val app = LocalContext.current.talisApp
  val settings by app.settings.settings.collectAsState()
  var style by remember { mutableStateOf(PaperStyle.BLANK) }
  var custom by remember { mutableStateOf<String?>(null) }
  var making by remember { mutableStateOf(false) }
  DialogCard(onDismiss, width = 600, dim = false) {
    Text(stringResource(R.string.remove_n, paper.name), style = MaterialTheme.typography.titleLarge, color = c.ink)
    Spacer(Modifier.height(10.dp))
    Text(if (users == 1) stringResource(R.string.paper_used_by_one) else stringResource(R.string.paper_used_by_n, users), style = MaterialTheme.typography.bodyMedium, color = c.inkMuted)
    Spacer(Modifier.height(14.dp))
    CardBody {
      PaperPicker(
        style = style,
        customId = custom,
        customs = settings.customPapers.filterNot { it.id == paper.id },
        onStyle = {
          style = it
          custom = null
        },
        onCustom = { custom = it.id },
        onAdd = { making = true },
        onRemove = {},
        tileWidth = 74.dp,
        perRow = 7,
        dark = dark,
        looks = looks,
        removable = false,
        startOpen = true,
      )
    }
    Spacer(Modifier.height(22.dp))
    com.tali.notes.ui.components.ButtonRow(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp, Alignment.End)) {
      QuietButton(stringResource(R.string.cancel), onClick = onDismiss)
      QuietButton(stringResource(R.string.remove_and_change), color = c.danger) { onConfirm(custom?.let { CustomPaper.PREFIX + it } ?: style.name) }
    }
  }
  if (making) {
    NewPaperDialog(onDismiss = { making = false }, importImage = { app.repository.importImage(it) }) { made ->
      app.settings.update { it.copy(customPapers = it.customPapers + made) }
      custom = made.id
      making = false
    }
  }
}

/** A small picture of one of her backgrounds. */
@Composable
fun CustomPaperSwatch(cp: CustomPaper, modifier: Modifier = Modifier, dark: Boolean = false) {
  val image = cp.image
  if (image != null) {
    val bmp = rememberPaperImage(image, 240)
    // On dark paper the picture is dimmed, as the page shows it.
    Box(modifier.clip(RoundedCornerShape(8.dp)).background(if (dark) Color(com.tali.notes.canvas.PaperRenderer.DARK_PAPER) else Color.White)) {
      if (bmp != null) Image(bmp, null, contentScale = ContentScale.Crop, alpha = cp.opacity.coerceIn(0.15f, 1f) * (if (dark) 0.4f else 1f), modifier = Modifier.fillMaxSize())
    }
    return
  }
  PatternSwatch(cp, modifier, dark)
}

/** Her designed pattern, drawn as if the swatch showed a strip about 60 mm wide. */
@Composable
private fun PatternSwatch(cp: CustomPaper, modifier: Modifier, dark: Boolean = false) {
  Canvas(modifier) {
    // On dark paper: the dark page, her line colour lightened (as the page draws it).
    drawRoundRect(if (dark) Color(com.tali.notes.canvas.PaperRenderer.DARK_PAPER) else Color(cp.paperColor), cornerRadius = CornerRadius(8.dp.toPx()))
    val step = size.width * cp.spacingMm / 60f
    val line = Color(cp.faded(if (dark) (com.tali.notes.ink.Brushes.onDarkPaper(cp.lineColor) and 0x00FFFFFF) or 0x70000000 else cp.lineColor))
    // Her line thickness, toned down for the small picture (Normal draws as before).
    val weight = (cp.lineWeight ?: com.tali.notes.canvas.PaperRenderer.lineWeight).coerceIn(0.3f, 5f)
    val w = 0.5f + 0.5f * weight
    if (step >= 2f) {
      when (cp.pattern) {
        PaperStyle.BLANK -> Unit
        PaperStyle.DOTS -> {
          var y = step
          while (y < size.height) {
            var x = step
            while (x < size.width) {
              drawCircle(line, maxOf(1f, step / 9f) * (0.6f + 0.4f * weight.coerceAtMost(3f)), Offset(x, y))
              x += step
            }
            y += step
          }
        }
        else -> {
          var y = step
          while (y < size.height) {
            drawLine(line, Offset(0f, y), Offset(size.width, y), density * w)
            y += step
          }
          if (cp.pattern != PaperStyle.LINES) {
            var x = step
            while (x < size.width) {
              drawLine(line, Offset(x, 0f), Offset(x, size.height), density * w)
              x += step
            }
          }
        }
      }
    }
    if (cp.margin) drawLine(Color(cp.faded(0xFFF0A0B4.toInt())), Offset(size.width * 0.2f, 0f), Offset(size.width * 0.2f, size.height), 1.2f * density * w)
    drawRoundRect(Color(0x22000000), cornerRadius = CornerRadius(8.dp.toPx()), style = Stroke(density * 0.6f))
  }
}

/** A picture background, scaled down to [maxPx] wide for previews, loaded off the main thread. */
@Composable
fun rememberPaperImage(file: String, maxPx: Int): ImageBitmap? {
  val store = LocalContext.current.talisApp.repository.images
  val state =
    produceState<ImageBitmap?>(null, file, maxPx) {
      value =
        withContext(Dispatchers.IO) {
          runCatching {
              val full = store.loadNow(file) ?: return@runCatching null
              val w = minOf(maxPx, full.width)
              android.graphics.Bitmap.createScaledBitmap(full, w, (full.height.toLong() * w / full.width).toInt().coerceAtLeast(1), true).asImageBitmap()
            }
            .getOrNull()
        }
    }
  return state.value
}

/**
 * How heavy the paper's lines, grid and dots are, as four named choices. (A bare slider here read
 * as a stray white line under the papers.)
 */
@Composable
internal fun LineWeightRow(value: Float, onChange: (Float) -> Unit) {
  val c = Tali.colors
  val choices = listOf(0.6f, 1f, 2f, 3.5f, 5f)
  val names = listOf(stringResource(R.string.thin), stringResource(R.string.normal), stringResource(R.string.bold), stringResource(R.string.bolder), stringResource(R.string.heavy))
  Column(Modifier.padding(top = 10.dp)) {
    Text(stringResource(R.string.line_thickness), style = MaterialTheme.typography.labelMedium, color = c.inkMuted)
    Spacer(Modifier.height(6.dp))
    Segmented(choices, choices.minBy { abs(it - value) }, { names[choices.indexOf(it)] }, onChange, Modifier.fillMaxWidth())
  }
}

/** Width of the labels beside the paper card's controls. */
private val LABEL_W = 84.dp

/** The five line thicknesses as one gliding choice, with no label of its own. */
@Composable
internal fun LineWeightChoice(value: Float, modifier: Modifier = Modifier, onChange: (Float) -> Unit) {
  val choices = listOf(0.6f, 1f, 2f, 3.5f, 5f)
  val names = listOf(stringResource(R.string.thin), stringResource(R.string.normal), stringResource(R.string.bold), stringResource(R.string.bolder), stringResource(R.string.heavy))
  Segmented(choices, choices.minBy { abs(it - value) }, { names[choices.indexOf(it)] }, onChange, modifier)
}

/** How strongly the lines or picture show over the page, as a percentage slider. */
@Composable
private fun OpacityRow(value: Float, onChange: (Float) -> Unit) {
  val c = Tali.colors
  Row(verticalAlignment = Alignment.CenterVertically) {
    SectionLabel(stringResource(R.string.opacity), Modifier.width(LABEL_W))
    Slider(
      value = value,
      // Whole 5% steps, never so faint that the lines disappear.
      onValueChange = { onChange(((it * 20).roundToInt() / 20f).coerceIn(0.15f, 1f)) },
      valueRange = 0.15f..1f,
      colors = SliderDefaults.colors(thumbColor = c.accent, activeTrackColor = c.accent, inactiveTrackColor = c.sunken),
      modifier = Modifier.weight(1f),
    )
    Text(stringResource(R.string.n, (value * 100).roundToInt()), style = MaterialTheme.typography.labelMedium, color = c.inkMuted, modifier = Modifier.width(52.dp).padding(start = 8.dp))
  }
}

/** Papers shown before More. */
private val FOLDED = listOf(PaperStyle.BLANK.name, PaperStyle.LINES.name, PaperStyle.GRID.name)

private val LINE_COLORS = listOf(0xFFDADADA, 0xFFB9D2F6, 0xFFD2C3EE, 0xFFBFE3CF, 0xFFF4C6D4, 0xFF8E95A2).map { it.toInt() }
private val PAPER_COLORS = listOf(0xFFFFFFFF, 0xFFFFF8E8, 0xFFF4EEFF, 0xFFEEF5FF, 0xFFEFF8F2, 0xFFF6F1EA).map { it.toInt() }

/**
 * Making her own paper: design a pattern (lines, grid or dots at her spacing and colours, with an
 * optional margin line), or use a picture such as a planner page or worksheet. A live preview
 * shows an A4 page.
 */
@Composable
fun NewPaperDialog(
  onDismiss: () -> Unit,
  importImage: suspend (Uri) -> String?,
  editing: CustomPaper? = null,
  /** Editing one of hers from the paper choices: a Delete button among the card's buttons. */
  onDelete: (() -> Unit)? = null,
  onSave: (CustomPaper) -> Unit,
) {
  val c = Tali.colors
  val scope = rememberCoroutineScope()
  var picture by remember { mutableStateOf(editing?.image != null) }
  var draft by remember { mutableStateOf(editing ?: CustomPaper(id = UUID.randomUUID().toString().take(8), name = "")) }
  var name by remember { mutableStateOf(TextFieldValue(editing?.name ?: "")) }
  var loading by remember { mutableStateOf(false) }
  var failed by remember { mutableStateOf(false) }
  val picker =
    rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
      if (uri != null) {
        loading = true
        failed = false
        scope.launch {
          val file = importImage(uri)
          loading = false
          if (file == null) failed = true else draft = draft.copy(image = file)
        }
      }
    }
  val shown = if (picture) draft else draft.copy(image = null)
  val canSave = !picture || draft.image != null
  fun save() {
    if (!canSave) return
    val fallback = if (picture) tr(R.string.my_picture) else tr(R.string.my_n, tr(draft.pattern.nameRes).lowercase())
    onSave(shown.copy(name = name.text.trim().ifBlank { fallback }))
  }
  // Laid out to fit a landscape tablet without scrolling (on Tali's tablet the buttons were cut
  // off): the name sits beside the title and the labels beside their controls. The middle still
  // scrolls on a screen too short for it, so Save is never out of reach.
  DialogCard(onDismiss, width = 680) {
    Row(verticalAlignment = Alignment.CenterVertically) {
      Text(if (editing != null) stringResource(R.string.edit_paper) else stringResource(R.string.your_own_paper), style = MaterialTheme.typography.titleLarge, color = c.ink)
      Spacer(Modifier.width(20.dp))
      Box(Modifier.weight(1f)) { TitleField(name, { name = it }, if (picture) stringResource(R.string.name_e_g_weekly_planner) else stringResource(R.string.name_e_g_wide_lines), autoFocus = false) }
    }
    Spacer(Modifier.height(14.dp))
    Segmented(listOf(false, true), picture, { if (it) tr(R.string.from_a_picture) else tr(R.string.design_a_pattern) }, { picture = it }, Modifier.fillMaxWidth())
    Spacer(Modifier.height(14.dp))
    CardBody {
    Row {
      // An A4 page in miniature.
      Box(Modifier.width(140.dp).aspectRatio(1322f / 1871f).clip(RoundedCornerShape(10.dp)).border(1.dp, c.line, RoundedCornerShape(10.dp))) {
        if (picture && draft.image == null) {
          Box(Modifier.fillMaxSize().background(c.sunken), contentAlignment = Alignment.Center) {
            Icon(Icons.Outlined.Image, null, tint = c.inkFaint, modifier = Modifier.size(36.dp))
          }
        } else {
          CustomPaperSwatch(shown, Modifier.fillMaxSize())
        }
      }
      Spacer(Modifier.width(22.dp))
      Column(Modifier.weight(1f)) {
        if (picture) {
          Text(
            stringResource(R.string.the_picture_fills_each_a4_page),
            style = MaterialTheme.typography.bodyMedium,
            color = c.inkMuted,
          )
          Spacer(Modifier.height(16.dp))
          QuietButton(if (loading) stringResource(R.string.opening) else if (draft.image == null) stringResource(R.string.choose_a_picture) else stringResource(R.string.choose_another_picture)) {
            picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
          }
          if (failed) {
            Spacer(Modifier.height(8.dp))
            Text(stringResource(R.string.that_picture_couldn_t_be_opened), style = MaterialTheme.typography.bodySmall, color = c.danger)
          }
          if (draft.image != null) {
            Spacer(Modifier.height(14.dp))
            OpacityRow(draft.opacity) { draft = draft.copy(opacity = it) }
            Text(stringResource(R.string.fainter_pictures_keep_your_writing_easy), style = MaterialTheme.typography.bodySmall, color = c.inkFaint)
          }
        } else {
          Row(verticalAlignment = Alignment.CenterVertically) {
            SectionLabel(stringResource(R.string.pattern), Modifier.width(LABEL_W))
            Segmented(listOf(PaperStyle.LINES, PaperStyle.GRID, PaperStyle.DOTS, PaperStyle.BLANK), draft.pattern, { tr(it.nameRes) }, { draft = draft.copy(pattern = it) }, Modifier.weight(1f))
          }
          if (draft.pattern != PaperStyle.BLANK) {
            Spacer(Modifier.height(4.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
              SectionLabel(stringResource(R.string.spacing), Modifier.width(LABEL_W))
              Slider(
                value = draft.spacingMm,
                onValueChange = { draft = draft.copy(spacingMm = (it * 2).toInt() / 2f) },
                valueRange = 3f..14f,
                colors = SliderDefaults.colors(thumbColor = c.accent, activeTrackColor = c.accent, inactiveTrackColor = c.sunken),
                modifier = Modifier.weight(1f),
              )
              Text(stringResource(R.string.n_mm, draft.spacingMm.let { if (it % 1f == 0f) it.toInt().toString() else it.toString() }), style = MaterialTheme.typography.labelMedium, color = c.inkMuted, modifier = Modifier.width(52.dp).padding(start = 8.dp))
            }
            OpacityRow(draft.opacity) { draft = draft.copy(opacity = it) }
            Row(verticalAlignment = Alignment.CenterVertically) {
              SectionLabel(stringResource(R.string.thickness), Modifier.width(LABEL_W))
              LineWeightChoice(draft.lineWeight ?: com.tali.notes.canvas.PaperRenderer.lineWeight, Modifier.weight(1f)) { draft = draft.copy(lineWeight = it) }
            }
            Spacer(Modifier.height(4.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
              SectionLabel(stringResource(R.string.lines), Modifier.width(LABEL_W))
              val lineRing = rememberSlidingSelection()
              Row(Modifier.colorRing(lineRing, Color(draft.lineColor))) {
                LINE_COLORS.forEach { col -> ColorDot(Color(col), selected = col == draft.lineColor, size = 26.dp, selection = lineRing) { draft = draft.copy(lineColor = col) } }
              }
            }
          }
          Row(verticalAlignment = Alignment.CenterVertically) {
            SectionLabel(stringResource(R.string.paper), Modifier.width(LABEL_W))
            val paperRing = rememberSlidingSelection()
            Row(Modifier.colorRing(paperRing, Color(draft.paperColor))) {
              PAPER_COLORS.forEach { col -> ColorDot(Color(col), selected = col == draft.paperColor, size = 26.dp, selection = paperRing) { draft = draft.copy(paperColor = col) } }
            }
          }
          ToggleRow(stringResource(R.string.margin_line), draft.margin, { draft = draft.copy(margin = it) }, detail = stringResource(R.string.a_red_line_down_the_left))
        }
      }
    }
    }
    Spacer(Modifier.height(16.dp))
    ButtonRow(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp, Alignment.End)) {
      Text(if (editing != null) stringResource(R.string.changes_show_in_every_notebook_that) else stringResource(R.string.saved_with_your_papers_for_every), style = MaterialTheme.typography.bodySmall, color = c.inkFaint, modifier = Modifier.weight(1f))
      if (onDelete != null) QuietButton(stringResource(R.string.delete), color = c.danger, onClick = onDelete)
      QuietButton(stringResource(R.string.cancel), onClick = onDismiss)
      if (canSave) PrimaryButton(if (editing != null) stringResource(R.string.save_changes) else stringResource(R.string.save_paper)) { save() }
      else PrimaryButton(stringResource(R.string.choose_a_picture)) { picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }
    }
  }
}

/**
 * A built-in paper's edit card: how it looks, and its line thickness, line colour and paper
 * colour. Changes show at once, on the page behind and in every notebook using this paper. Reset
 * puts it back as it came.
 */
@Composable
fun BuiltInPaperDialog(
  style: PaperStyle,
  weight: Float,
  onWeight: (Float) -> Unit,
  look: com.tali.notes.model.PaperLook?,
  onLook: (com.tali.notes.model.PaperLook) -> Unit,
  onDismiss: () -> Unit,
) {
  val c = Tali.colors
  val current = look ?: com.tali.notes.model.PaperLook()
  DialogCard(onDismiss, width = 520) {
    Text(stringResource(style.nameRes), style = MaterialTheme.typography.titleLarge, color = c.ink)
    Spacer(Modifier.height(4.dp))
    Text(stringResource(R.string.changes_show_in_every_notebook_on), style = MaterialTheme.typography.bodyMedium, color = c.inkMuted)
    Spacer(Modifier.height(16.dp))
    Row(verticalAlignment = Alignment.Top) {
      Box(Modifier.width(110.dp).aspectRatio(1322f / 1871f).clip(RoundedCornerShape(10.dp)).border(1.dp, c.line, RoundedCornerShape(10.dp))) {
        PaperSwatch(style, Modifier.fillMaxSize(), look = look, weight = weight)
      }
      Spacer(Modifier.width(20.dp))
      Column(Modifier.weight(1f)) {
        if (style != PaperStyle.BLANK) {
          Row(verticalAlignment = Alignment.CenterVertically) {
            SectionLabel(stringResource(R.string.lines), Modifier.width(64.dp))
            val lineRing = rememberSlidingSelection()
            val line = current.line ?: LINE_COLORS.first()
            Row(Modifier.colorRing(lineRing, Color(line))) {
              LINE_COLORS.forEach { col -> ColorDot(Color(col), selected = col == line, size = 26.dp, selection = lineRing) { onLook(current.copy(line = col)) } }
            }
          }
          Spacer(Modifier.height(8.dp))
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
          SectionLabel(stringResource(R.string.paper), Modifier.width(64.dp))
          val paperRing = rememberSlidingSelection()
          val paper = current.paper ?: PAPER_COLORS.first()
          Row(Modifier.colorRing(paperRing, Color(paper))) {
            PAPER_COLORS.forEach { col -> ColorDot(Color(col), selected = col == paper, size = 26.dp, selection = paperRing) { onLook(current.copy(paper = col)) } }
          }
        }
        if (style != PaperStyle.BLANK) LineWeightRow(weight, onWeight)
      }
    }
    Spacer(Modifier.height(20.dp))
    ButtonRow(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp, Alignment.End)) {
      if (look != null) QuietButton(stringResource(R.string.reset)) { onLook(com.tali.notes.model.PaperLook()) }
      PrimaryButton(stringResource(R.string.done), onClick = onDismiss)
    }
  }
}
