package com.tali.notes.ui.library

import com.tali.notes.ui.components.nameRes
import com.tali.notes.ui.components.ButtonRow
import com.tali.notes.tr
import androidx.compose.ui.res.stringResource
import com.tali.notes.R
import androidx.compose.material.icons.outlined.Menu
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.Deselect
import androidx.compose.material.icons.outlined.SelectAll
import androidx.compose.material.icons.outlined.Check
import androidx.compose.ui.draw.drawBehind
import androidx.compose.foundation.layout.statusBars
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInWindow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.layout.layout
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.animation.fadeOut
import androidx.compose.animation.fadeIn
import androidx.compose.animation.togetherWith
import android.app.Application
import android.content.Intent
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.systemBars
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.material.icons.outlined.KeyboardArrowDown
import androidx.compose.material.icons.outlined.CreateNewFolder
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material.icons.outlined.ErrorOutline
import androidx.compose.material.icons.outlined.Downloading
import com.tali.notes.ui.components.cloudSurface
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.outlined.StarBorder
import androidx.compose.animation.core.spring
import androidx.compose.material.icons.automirrored.outlined.DriveFileMove
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material.icons.outlined.Description
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.Folder
import androidx.compose.material.icons.outlined.FolderCopy
import androidx.compose.material.icons.outlined.FolderOpen
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material3.DropdownMenu
import androidx.compose.material.icons.automirrored.outlined.Sort
import androidx.compose.material.icons.outlined.ArrowUpward
import androidx.compose.material.icons.outlined.ArrowDownward
import com.tali.notes.data.LibrarySort
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import com.tali.notes.data.NotesRepository
import com.tali.notes.backup.DriveBackup
import com.tali.notes.talisApp
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material.icons.outlined.CloudDone
import androidx.compose.material.icons.outlined.CloudSync
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.composed
import androidx.compose.foundation.gestures.scrollable
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.compose.viewModel
import com.tali.notes.CrashLog
import com.tali.notes.data.Folder
import com.tali.notes.data.isConflictCopy
import com.tali.notes.data.NotebookMeta
import com.tali.notes.model.PaperStyle
import com.tali.notes.theme.Tali
import com.tali.notes.ui.components.SkyBand
import com.tali.notes.ui.components.PuffBox
import androidx.compose.runtime.rememberCoroutineScope
import kotlinx.coroutines.launch
import com.tali.notes.ui.components.SkyClouds
import com.tali.notes.ui.components.DriftingCloud
import com.tali.notes.ui.components.PaperSwatch
import com.tali.notes.ui.components.Sparkle
import com.tali.notes.ui.components.PrimaryButton
import com.tali.notes.ui.components.QuietButton
import com.tali.notes.ui.components.RulerDivider
import com.tali.notes.ui.components.SectionLabel
import com.tali.notes.ui.components.relativeTime
import com.tali.notes.ui.components.rememberThumbnail
import java.text.SimpleDateFormat
import java.util.Date
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import com.tali.notes.ui.components.SlidingSelection
import com.tali.notes.ui.components.rememberSlidingSelection
import com.tali.notes.ui.components.slidingHighlight
import com.tali.notes.ui.components.slidingOption

private const val WELCOME_RESTORE = "welcome-restore"

/** The walk through the app, shown once to someone new (after the welcome card); Settings replays it. */
private const val TOUR = "tour"

/** The "your notebooks aren't backed up" banner was put away with its ×. */
internal const val BACKUP_NUDGE = "backup-nudge"

@Composable
fun LibraryScreen(onOpen: (String) -> Unit) {
  val app = LocalContext.current.applicationContext as Application
  // Full screen is for notebooks: the library always shows the clock bar and navigation bar.
  val rootView = androidx.compose.ui.platform.LocalView.current
  androidx.compose.runtime.LaunchedEffect(Unit) {
    val window = (rootView.context as? android.app.Activity)?.window ?: return@LaunchedEffect
    androidx.core.view.WindowCompat.getInsetsController(window, rootView).show(androidx.core.view.WindowInsetsCompat.Type.systemBars())
  }
  val vm: LibraryViewModel = viewModel { LibraryViewModel(app) }
  val adding by vm.adding.collectAsState()
  val c = Tali.colors
  val listed by vm.notebooks.collectAsState()
  val all by vm.allNotebooks.collectAsState()
  val trash by vm.trash.collectAsState()
  var trashAction by remember { mutableStateOf<NotebookMeta?>(null) }
  var emptyingTrash by remember { mutableStateOf(false) }
  val liveFolders by vm.folders.collectAsState()
  // Notebooks and folders another device deleted (Drive's catch-up) stay on screen a moment longer, in
  // their old places, and puff away like a delete here.
  var ghosts by remember { mutableStateOf(emptySet<String>()) }
  val seenNotebooks = remember { SeenLists<NotebookMeta>() }
  val seenFolders = remember { SeenLists<Folder>() }
  val selected by vm.selectedFolder.collectAsState()
  val query by vm.query.collectAsState()
  // While another device's changes are merged in, the library holds still; then it all lands at once.
  val merging by com.tali.notes.backup.DriveBackup.merging.collectAsState()
  val notebooks = seenNotebooks.show(listed.notebooks, ghosts, merging, listed.place to listed.query) { it.id }
  val folders = seenFolders.show(liveFolders, ghosts, merging, Unit) { it.id }
  val settings by vm.settings.collectAsState()
  var creating by remember { mutableStateOf(false) }
  var editing by remember { mutableStateOf<NotebookMeta?>(null) }
  var deleting by remember { mutableStateOf<NotebookMeta?>(null) }
  /** A folder being made, and where. */
  var newFolder by remember { mutableStateOf<NewFolderRequest?>(null) }
  var movingFolder by remember { mutableStateOf<Folder?>(null) }
  // Notebooks and folders on their way out (puffing away), and a folder that has just been made.
  var vanishing by remember { mutableStateOf(emptySet<String>()) }
  // Leaving the grid only (moved to another folder): a folder moved stays in the sidebar's tree.
  var leavingGrid by remember { mutableStateOf(emptySet<String>()) }
  // Notebooks and folders moved into a folder, by where they went: they arrive on a puff when it's opened.
  var arrived by remember { mutableStateOf(emptyMap<String, String>()) }
  // A folder carried into the folder on screen, and where it was let go (window coordinates).
  var landing by remember { mutableStateOf<Pair<String, Offset>?>(null) }
  val puffScope = rememberCoroutineScope()
  fun vanish(id: String, gridOnly: Boolean = false, then: () -> Unit) {
    if (gridOnly) leavingGrid = leavingGrid + id else vanishing = vanishing + id
    puffScope.launch {
      kotlinx.coroutines.delay(com.tali.notes.ui.components.PUFF_LEAVE_MS.toLong())
      then()
      // Kept hidden until the change has reached the list (erasing and restoring finish in the
      // background), or it showed again for a frame before going.
      kotlinx.coroutines.delay(1500)
      vanishing = vanishing - id
      leavingGrid = leavingGrid - id
    }
  }
  var knownFolders by remember { mutableStateOf<Set<String>?>(null) }
  var freshFolders by remember { mutableStateOf(emptySet<String>()) }
  LaunchedEffect(folders) {
    val ids = folders.map { it.id }.toSet()
    // One new folder is one she just made (not the list loading in).
    knownFolders?.let { old -> (ids - old).let { new -> if (new.size == 1) freshFolders = new } }
    knownFolders = ids
  }
  // Its mist plays once: later on (folded away and opened again) it's a folder like the others.
  LaunchedEffect(freshFolders) {
    if (freshFolders.isEmpty()) return@LaunchedEffect
    kotlinx.coroutines.delay(1200)
    freshFolders = emptySet()
  }
  // So does what was just added, though its "Added" pill stays longer.
  var shownAdded by remember { mutableStateOf<String?>(null) }
  LaunchedEffect(adding?.added) {
    val id = adding?.added ?: return@LaunchedEffect
    kotlinx.coroutines.delay(1200)
    shownAdded = id
  }
  var editingFolder by remember { mutableStateOf<Folder?>(null) }
  var deletingFolder by remember { mutableStateOf<Folder?>(null) }
  var backups by remember { mutableStateOf(false) }
  var showSettings by remember { mutableStateOf(false) }
  val currentFolder = folders.firstOrNull { it.id == selected }
  val inTrash = selected == LibraryViewModel.TRASH
  val inStarred = selected == LibraryViewModel.STARRED
  // Every top-level folder as tiles, as if one folder held them all.
  val inAllFolders = selected == LibraryViewModel.ALL_FOLDERS
  // Holding a card and moving on: slide through its menu, or carry it to a folder (`LibraryHold.kt`).
  val hold = remember { LibraryHold() }
  // The folders as shown: a folder carried along its own folders takes its new place among them
  // live, and the others make way (the owner, 10 Dec 2026).
  val shownFolders = run {
    val b = hold.shuffle
    val carried = (hold.item as? HoldItem.Folder)?.id
    if (b == null || carried == null) return@run folders
    val f = folders.firstOrNull { it.id == carried } ?: return@run folders
    val rest = folders.filter { it.id != carried }
    val n = rest.indexOfFirst { it.id == b.neighbour }
    if (n < 0) folders else rest.toMutableList().apply { add(n + if (b.after) 1 else 0, f.copy(parentId = b.parentId)) }
  }
  // The folder tiles on screen (in a folder, or All folders), which can be picked like notebooks.
  val tileFolders =
    if (query.isNotBlank()) emptyList()
    else if (inAllFolders) shownFolders.filter { it.parentId == null }
    else if (currentFolder == null) emptyList()
    else shownFolders.filter { it.parentId == currentFolder.id }
  // A folder goes with everything in it, all in one puff.
  fun vanishFolder(f: Folder) {
    val inside = descendants(folders, f.id) + f.id
    // Out of it straight away, so the highlight moves as it goes, not after its mist.
    if (selected in inside) vm.selectedFolder.value = f.parentId
    (inside - f.id).forEach { vanish(it) {} }
    all.filter { it.folderId in inside }.forEach { vanish(it.id) {} }
    vanish(f.id) { vm.deleteFolder(f.id) }
  }
  // Picked folders sit in [picked] beside notebooks, by this mark.
  fun folderPick(id: String) = PICKED_FOLDER + id
  // Moved out of the folder on screen, a notebook puffs away (under All notebooks and Starred it
  // stays); opening the folder it went to, it arrives on a puff of mist there.
  fun moveTo(id: String, folder: String?) {
    if (folder != null) arrived = arrived + (id to folder)
    if (currentFolder != null && folder != currentFolder.id) vanish(id, gridOnly = true) { vm.moveToFolder(id, folder) } else vm.moveToFolder(id, folder)
  }
  fun moveFolderTo(f: Folder, parent: String?, index: Int? = null, from: Offset? = null) {
    if (f.parentId == parent) {
      // Only its place among the folders beside it.
      if (index != null) vm.moveFolder(f.id, parent, index)
      return
    }
    // Carried into the folder on screen (from the side menu): it glides from where it was let go
    // into its place, as it's already in sight. Anywhere else it arrives on a puff when that folder
    // is opened (moved to the top level, in All folders).
    val intoScreen = (currentFolder != null && parent == currentFolder.id) || (inAllFolders && parent == null)
    if (intoScreen && from != null) landing = f.id to from
    else arrived = arrived + (f.id to (parent ?: LibraryViewModel.ALL_FOLDERS))
    // Moved out of the folder on screen (or out of the top level, in All folders), its tile puffs
    // away; it stays in the sidebar's tree.
    val leaves = (currentFolder != null && f.parentId == currentFolder.id && parent != currentFolder.id) || (inAllFolders && f.parentId == null && parent != null)
    if (leaves) vanish(f.id, gridOnly = true) { vm.moveFolder(f.id, parent, index) } else vm.moveFolder(f.id, parent, index)
  }
  // The folders in [parent], in their order.
  fun foldersIn(parent: String?) = folders.filter { f -> (f.parentId?.takeIf { p -> folders.any { it.id == p } }) == parent }
  // Where a folder let go beside another lands among the folders there; null if that's where it is.
  fun besideIndex(f: Folder, to: DropTarget.Beside): Int? {
    val others = foldersIn(to.parentId).filter { it.id != f.id }
    val n = others.indexOfFirst { it.id == to.neighbour }
    if (n < 0) return null
    val at = n + if (to.after) 1 else 0
    if (f.parentId == to.parentId && foldersIn(to.parentId).indexOfFirst { it.id == f.id } == at) return null
    return at
  }
  hold.haptic = androidx.compose.ui.platform.LocalHapticFeedback.current
  hold.accepts = { item, to ->
    when (item) {
      is HoldItem.Notebook -> all.firstOrNull { it.id == item.id }?.let { it.folderId != to.folderId } == true
      is HoldItem.Folder ->
        folders.firstOrNull { it.id == item.id }?.let { f ->
          val into = to.folderId
          val allowed = into != f.id && (into == null || into !in descendants(folders, f.id))
          // Beside a folder of its own list is always fine (they make way live; its own place changes nothing).
          if (to is DropTarget.Beside) allowed && to.neighbour != f.id && (to.parentId == (f.parentId?.takeIf { p -> folders.any { it.id == p } }) || besideIndex(f, to) != null) else allowed && into != f.parentId
        } == true
    }
  }
  hold.onDrop = { item, to ->
    val place = to.folderId?.let { id -> folders.firstOrNull { it.id == id }?.name } ?: app.getString(R.string.all_notebooks)
    when (item) {
      is HoldItem.Notebook -> all.firstOrNull { it.id == item.id }?.let { nb ->
        val from = nb.folderId
        moveTo(nb.id, to.folderId)
        vm.offerUndo(com.tali.notes.later(R.string.n_moved_to_n, nb.title, place)) { vm.moveToFolder(nb.id, from) }
      }
      is HoldItem.Folder -> folders.firstOrNull { it.id == item.id }?.let { f ->
        val from = f.parentId
        val wasAt = foldersIn(from).indexOfFirst { it.id == f.id }
        moveFolderTo(f, to.folderId, (to as? DropTarget.Beside)?.let { besideIndex(f, it) }, from = hold.landedAt)
        // Only moving it along among the same folders needs no undo: it's in plain sight.
        if (from != to.folderId) vm.offerUndo(com.tali.notes.later(R.string.n_moved_to_n, f.name, place)) { vm.moveFolder(f.id, from, wasAt) }
      }
    }
  }
  LaunchedEffect(selected) {
    // Arrivals play once, when their folder is opened.
    val here = selected
    kotlinx.coroutines.delay(1200)
    arrived = arrived.filterValues { it != here }
  }
  // Picking several notebooks at once (to move, duplicate or delete them together).
  var picked by remember { mutableStateOf<Set<String>?>(null) }
  var deletingPicked by remember { mutableStateOf(false) }
  val pickedFolders = picked.orEmpty().filter { it.startsWith(PICKED_FOLDER) }.map { it.removePrefix(PICKED_FOLDER) }
  val pickedNotebooks = picked.orEmpty().filterNot { it.startsWith(PICKED_FOLDER) }
  // Changing folder or opening Recently deleted ends picking (and so does unticking the last one).
  LaunchedEffect(selected) { picked = null }
  // Back goes to the place she was before (a folder, All notebooks, Starred…); the handlers after
  // this one (picking, the drawer) come first.
  val canGoBack by vm.canGoBack.collectAsState()
  androidx.activity.compose.BackHandler(enabled = canGoBack) { vm.back() }
  androidx.activity.compose.BackHandler(enabled = picked != null) { picked = null }
  // Leave Recently deleted once it's empty.
  LaunchedEffect(inTrash, trash.isEmpty()) { if (inTrash && trash.isEmpty()) vm.selectedFolder.value = null }
  val context = LocalContext.current
  // On a phone, the folders slid in from the side.
  var drawer by remember { mutableStateOf(false) }
  // The first-open card (below).
  var welcome by remember { mutableStateOf(false) }
  var crashReport by remember { mutableStateOf(CrashLog.pendingReport(context)) }
  // A PDF that closed the app (PdfGuard): which item it's in (one still in the library first), or the
  // file's name if it was being added; said in the crash banner.
  val unreadablePdf by androidx.compose.runtime.produceState<Pair<com.tali.notes.canvas.PdfGuard.Found, String?>?>(null) {
    val found = com.tali.notes.canvas.PdfGuard.found ?: return@produceState
    value =
      found to
        if (found.adding != null) null
        else
          kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
            val repo = (context.applicationContext as com.tali.notes.TalisApp).repository
            (repo.notebooks.value + repo.trash.value).firstOrNull { n -> repo.readRows(n.id).any { row -> row.kind == com.tali.notes.data.ItemCodec.KIND_IMAGE && (com.tali.notes.data.ItemCodec.decode(row) as? com.tali.notes.model.ImageItem)?.file?.let(com.tali.notes.canvas.SharpPdf::sourceOf)?.first == found.pdf } }?.title
          }
  }

  // One continuous sky across the top of the whole screen; the sidebar and notebooks sit below it.
  // Puffs of deleted notebooks and folders drift over everything here (sidebar, sky) without being cut off.
  com.tali.notes.ui.components.PuffLayerHost(Modifier.fillMaxSize().background(Brush.verticalGradient(0f to c.background, 0.7f to c.background, 1f to c.sidebarEnd))) {
  androidx.compose.runtime.CompositionLocalProvider(LocalLibraryHold provides hold) {
  // The minimal look has no sky clouds, and everything sits higher up in their place.
  val minimal = com.tali.notes.theme.LocalMinimal.current
  // A short screen (a phone on its side): the heading slides up out of the way as the notebooks
  // scroll, and comes back as they scroll back to the top. Fixed, it filled the screen.
  val short = LocalConfiguration.current.screenHeightDp < SHORT_DP
  if (!minimal) {
    SkyBand(height = 360.dp)
    // On a short screen the clouds ride in the heading (below): back here, the heading, which takes
    // drags to scroll the notebooks, took their taps too and they couldn't be burst.
    if (!short) SkyClouds(LocalConfiguration.current.screenWidthDp)
  }
  // On a phone the folders slide in from the side (☰ by the heading) instead of standing beside the notebooks.
  val phone = LocalConfiguration.current.smallestScreenWidthDp < PHONE_DP
  if (!phone) drawer = false
  // The folders folded away in the side menu (kept here: on a phone the menu itself comes and goes).
  // Opening a folder unfolds the way to it, once: its arrow can fold it again while it's open.
  var collapsed by androidx.compose.runtime.saveable.rememberSaveable { mutableStateOf(setOf<String>()) }
  var unfoldedFor by androidx.compose.runtime.saveable.rememberSaveable { mutableStateOf<String?>(null) }
  LaunchedEffect(selected) {
    if (selected != unfoldedFor) collapsed = collapsed - folderPath(folders, selected).map { it.id }.toSet()
    unfoldedFor = selected
  }
  androidx.activity.compose.BackHandler(enabled = drawer) { drawer = false }
  val sidebar: @Composable () -> Unit = {
    Sidebar(
      folders = shownFolders,
      notebooks = all,
      starredCount = all.count { it.id in settings.starredNotebooks },
      trashCount = trash.size,
      selected = selected,
      collapsed = collapsed,
      onFold = { id -> collapsed = if (id in collapsed) collapsed - id else collapsed + id },
      onSelect = { vm.go(it); drawer = false },
      onNewFolder = { newFolder = NewFolderRequest(it) },
      onEditFolder = { editingFolder = it },
      onMoveFolder = { movingFolder = it },
      vanishing = vanishing,
      fresh = freshFolders + folders.map { it.id }.filter { seenFolders.arrived(it) },
      onDeleteFolder = { deletingFolder = it },
      onBackup = { backups = true; drawer = false },
      onSettings = { showSettings = true; drawer = false },
    )
  }
  Row(Modifier.fillMaxSize()) {
    if (!phone) sidebar()
    Box(Modifier.weight(1f).fillMaxHeight()) {
    // The keyboard (search, a name being typed) moves nothing in the library: it covers what's below.
    val header = remember { CollapsingHeader() }
    // Where the heading sits on the screen (px: from its start side, from the top), so the clouds in
    // it are placed as they are on the whole screen.
    var headerAt by remember { mutableStateOf(androidx.compose.ui.geometry.Offset.Zero) }
    // Where the search and + row starts inside the heading (px), for + on a short screen.
    var actionsWindowY by remember { mutableFloatStateOf(0f) }
    val actionsTop = { actionsWindowY - headerAt.y - header.offset }
    val headerScope = rememberCoroutineScope()
    val rtl = LocalLayoutDirection.current == androidx.compose.ui.unit.LayoutDirection.Rtl
    val windowWidth = with(LocalDensity.current) { LocalConfiguration.current.screenWidthDp.dp.toPx() }
    Column(Modifier.fillMaxSize().then(if (short) Modifier.nestedScroll(header) else Modifier).windowInsetsPadding(WindowInsets.systemBars.union(WindowInsets.displayCutout)).padding(start = if (phone) 16.dp else 36.dp, end = if (phone) 16.dp else 36.dp)) {
      Box(
        Modifier
          .then(if (short) Modifier.onGloballyPositioned {
            val at = it.positionInWindow()
            headerAt = androidx.compose.ui.geometry.Offset(if (rtl) windowWidth - at.x - it.size.width else at.x, at.y)
          } else Modifier)
          .collapsing(short, header) { headerAt.y }
      ) {
      if (short && !minimal) {
        // The sky's clouds, placed as they would be on the whole screen, sliding away with the heading.
        val screen = LocalConfiguration.current.screenWidthDp
        Box(Modifier.matchParentSize()) {
          Box(Modifier.wrapContentSize(Alignment.TopStart, unbounded = true).offset { IntOffset(-headerAt.x.toInt(), -headerAt.y.toInt()) }.size(screen.dp, 360.dp)) {
            SkyClouds(screen, clearOfMenu = phone)
          }
        }
      }
      // Only the clouds reach the screen's top; the heading itself is cut under the status bar as it slides away.
      val barBottom = WindowInsets.statusBars.getTop(LocalDensity.current).toFloat()
      Column(
        if (short) Modifier.drawWithContent {
          // On screen: from the heading's top at rest, down to the bar's edge as it slides up (never cutting it at rest).
          val cut = minOf(barBottom, headerAt.y - header.offset)
          clipRect(left = -1e5f, top = cut - headerAt.y - header.offset, right = 1e5f, bottom = 1e5f) { this@drawWithContent.drawContent() }
        } else Modifier
      ) {
      if (phone) {
        // Room for the sky, with the way to the folders at the top.
        Spacer(Modifier.height(if (minimal) 8.dp else if (short) 32.dp else 64.dp))
        Box(
          Modifier.size(44.dp).clip(RoundedCornerShape(14.dp)).background(c.surface.copy(alpha = 0.7f)).clickable(onClickLabel = stringResource(R.string.folders)) { drawer = true },
          contentAlignment = Alignment.Center,
        ) { Icon(Icons.Outlined.Menu, stringResource(R.string.folders), tint = c.ink) }
        Spacer(Modifier.height(12.dp))
      } else Spacer(Modifier.height(if (minimal) 36.dp else 112.dp))
      // Upright there isn't room for the heading and the buttons on one line: the buttons go underneath.
      val stacked = LocalConfiguration.current.screenWidthDp < 1000
      // Picking on a phone, the title makes way.
      val title by animateFloatAsState(if (phone && picked != null) 0.62f else 1f, tween(260, easing = com.tali.notes.ui.components.EaseOutStrong), label = "title")
      val heading: @Composable (Modifier) -> Unit = { mod ->
        Column(mod) {
          if (!inTrash) {
            Greeting()
            Spacer(Modifier.height(2.dp))
          }
          // Inside a folder within a folder: the way back up, one tap per level.
          val path = folderPath(folders, currentFolder?.id).dropLast(1)
          if (path.isNotEmpty()) {
            Breadcrumb(path, onSelect = { vm.go(it) })
            Spacer(Modifier.height(4.dp))
          }
          com.tali.notes.ui.components.FitText(if (inTrash) stringResource(R.string.recently_deleted) else if (inStarred) stringResource(R.string.starred_notebooks) else if (inAllFolders) stringResource(R.string.all_folders) else currentFolder?.name ?: stringResource(R.string.all_notebooks), style = MaterialTheme.typography.displayLarge, color = c.ink, modifier = Modifier.shrunk { title })
          Spacer(Modifier.height(6.dp))
          val today = remember { com.tali.notes.appLocale().let { SimpleDateFormat(android.text.format.DateFormat.getBestDateTimePattern(it, "EEEEdMMMM"), it) }.format(Date()) }
          val count = if (inStarred) all.count { it.id in settings.starredNotebooks } else if (currentFolder == null) all.size else all.count { it.folderId == currentFolder.id }
          val inside = if (currentFolder == null) 0 else folders.count { it.parentId == currentFolder.id }
          val counts = (if (count == 1) stringResource(R.string.t_1_notebook) else stringResource(R.string.n_notebooks, count)) + when (inside) {
            0 -> ""
            1 -> stringResource(R.string.t_1_folder)
            else -> stringResource(R.string.n_folders, inside)
          }
          val mainFolders = folders.count { it.parentId == null }
          PickedLine(if (stacked) picked?.size else null, today) { Text(
            if (inTrash) stringResource(R.string.notebooks_stay_here_for_n_days, NotesRepository.TRASH_DAYS)
            else if (inAllFolders) stringResource(R.string.n_n_2, if (mainFolders == 1) stringResource(R.string.one_folder_count) else stringResource(R.string.n_folders_count, mainFolders), today)
            else stringResource(R.string.n_n_2, counts, today),
            style = MaterialTheme.typography.bodyLarge,
            color = c.inkMuted,
          ) }
        }
      }
      val actions: @Composable (Modifier) -> Unit = { mod ->
        androidx.compose.animation.AnimatedContent(
          targetState = picked != null,
          transitionSpec = { (fadeIn(tween(180, delayMillis = 60)) + androidx.compose.animation.slideInVertically(tween(220, easing = com.tali.notes.ui.components.EaseOutStrong)) { it / 3 }).togetherWith(fadeOut(tween(120))) },
          label = "libraryActions",
        ) { picking ->
          Row(verticalAlignment = Alignment.CenterVertically) {
            if (picking) {
              val chosen = picked.orEmpty()
              PickBar(
                count = chosen.size,
                phone = phone,
                showCount = !stacked,
                allPicked = (notebooks.isNotEmpty() || tileFolders.isNotEmpty()) && notebooks.all { it.id in chosen } && tileFolders.all { folderPick(it.id) in chosen },
                folders = folders,
                canDuplicate = pickedNotebooks.isNotEmpty(),
                onAll = {
                  val everything = notebooks.map { it.id }.toSet() + tileFolders.map { folderPick(it.id) }
                  picked = if (everything.all { it in chosen }) emptySet() else everything
                },
                onMove = { folder ->
                  pickedNotebooks.forEach { moveTo(it, folder) }
                  // A folder can't go into itself or a folder inside it: those stay where they are.
                  pickedFolders.mapNotNull { id -> folders.firstOrNull { it.id == id } }
                    .filter { f -> folder == null || (folder != f.id && folder !in descendants(folders, f.id)) }
                    .forEach { f -> moveFolderTo(f, folder) }
                  picked = null
                },
                onDuplicate = { pickedNotebooks.forEach { vm.duplicate(it) }; picked = null },
                onDelete = { deletingPicked = true },
                onDone = { picked = null },
                sideways = short,
              )
            } else {
              SearchField(query, onChange = { vm.query.value = it }, modifier = mod)
              // Sorting sits with the search: both decide what the list shows.
              if (!inTrash) {
                Spacer(Modifier.width(8.dp))
                SortButton(settings.librarySort, settings.librarySortReversed, vm::sortBy)
              }
              Spacer(Modifier.width(12.dp))
              if (inTrash) QuietButton(stringResource(R.string.empty), color = c.danger) { emptyingTrash = true }
              else {
                if (notebooks.isNotEmpty() || tileFolders.isNotEmpty()) {
                  QuietButton(stringResource(R.string.select)) { picked = emptySet() }
                  Spacer(Modifier.width(8.dp))
                }
                // One +: a notebook, a file, a photo or photos.
                AddButton(
                  onNotebook = { creating = true },
                  onFiles = vm::addFiles,
                  onPhotos = { uris, taken -> vm.addPhotos(uris, taken) },
                  // A phone on its side: the heading slides up until this row is at the top, so the
                  // whole card shows under the +.
                  onOpen = { if (short) headerScope.launch { header.reveal(actionsTop()) } },
                )
              }
            }
          }
        }
      }
      if (stacked) {
        heading(Modifier)
        Spacer(Modifier.height(16.dp))
        Row(
          Modifier.then(if (short) Modifier.onGloballyPositioned { actionsWindowY = it.positionInWindow().y } else Modifier),
          verticalAlignment = Alignment.CenterVertically,
        ) { actions(Modifier.weight(1f)) }
      } else {
        Row(verticalAlignment = Alignment.Bottom) {
          heading(Modifier.weight(1f))
          actions(Modifier.width(240.dp))
        }
      }
      crashReport?.let { report ->
        Spacer(Modifier.height(16.dp))
        CrashBanner(
          note =
            unreadablePdf?.let { (found, title) ->
              when {
                found.adding != null -> stringResource(R.string.pdf_unreadable_adding, found.adding)
                title != null -> stringResource(R.string.pdf_unreadable_in, title)
                else -> stringResource(R.string.pdf_unreadable)
              }
            },
          onSend = {
            // Straight into an email to the developer, report filled in: one tap on Send. (Only email
            // apps are offered; with none, the share sheet as a fallback.)
            val email = Intent(Intent.ACTION_SENDTO, android.net.Uri.parse("mailto:")).apply {
              putExtra(Intent.EXTRA_EMAIL, arrayOf(com.tali.notes.BuildConfig.SUPPORT_EMAIL))
              putExtra(Intent.EXTRA_SUBJECT, tr(R.string.tali_s_notes_crash_report) + " · " + com.tali.notes.BuildConfig.VERSION_NAME)
              putExtra(Intent.EXTRA_TEXT, report)
            }
            runCatching { context.startActivity(email) }.onFailure {
              val send = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_EMAIL, arrayOf(com.tali.notes.BuildConfig.SUPPORT_EMAIL))
                putExtra(Intent.EXTRA_SUBJECT, tr(R.string.tali_s_notes_crash_report))
                putExtra(Intent.EXTRA_TEXT, report)
              }
              context.startActivity(Intent.createChooser(send, tr(R.string.send_crash_report)))
            }
            CrashLog.dismiss(context)
            com.tali.notes.canvas.PdfGuard.forget()
            crashReport = null
          },
          onDismiss = {
            CrashLog.dismiss(context)
            com.tali.notes.canvas.PdfGuard.forget()
            crashReport = null
          },
        )
      }
      // Nothing backed up yet (no Drive backup, no backup file of her own): a nudge to connect Drive.
      val driveStatus by DriveBackup.status(context).collectAsState()
      val autoStatus by com.tali.notes.backup.AutoBackup.status(context).collectAsState()
      val backedUp = driveStatus.enabled || autoStatus.uri != null
      var nudge by remember { mutableStateOf(false) }
      LaunchedEffect(backedUp, all.isNotEmpty(), BACKUP_NUDGE in settings.seenTips) {
        if (DriveBackup.available && !backedUp && all.isNotEmpty() && BACKUP_NUDGE !in settings.seenTips) nudge = true
        // Backed up some way meanwhile (Drive, automatic backup, a backup file): it goes.
        else if (backedUp || BACKUP_NUDGE in settings.seenTips) nudge = false
      }
      androidx.compose.animation.AnimatedVisibility(
        nudge && !inTrash && picked == null,
        enter = fadeIn(tween(220)) + androidx.compose.animation.expandVertically(tween(260, easing = com.tali.notes.ui.components.EaseOutStrong)),
        exit = fadeOut(tween(150)) + androidx.compose.animation.shrinkVertically(tween(200, easing = com.tali.notes.ui.components.EaseOutStrong)),
      ) {
        BackupBanner(
          onClose = {
            nudge = false
            context.talisApp.settings.update { it.copy(seenTips = it.seenTips + BACKUP_NUDGE) }
          },
          onFinished = { nudge = false },
          modifier = Modifier.padding(top = 16.dp),
        )
      }
      Spacer(Modifier.height(18.dp))
      RulerDivider()
      Spacer(Modifier.height(22.dp))
      }
      }

      // Folders inside the open folder show as tiles above its notebooks.
      val subfolders = tileFolders
      when {
        all.isEmpty() && !inTrash && folders.isEmpty() -> ShortScroll(short) { EmptyLibrary(onCreate = { creating = true }) }
        notebooks.isEmpty() && query.isNotBlank() -> ShortScroll(short) { Text(stringResource(R.string.no_notebooks_match_n, query), style = MaterialTheme.typography.bodyLarge, color = c.inkMuted) }
        notebooks.isEmpty() && inStarred -> ShortScroll(short) { EmptyStarred() }
        notebooks.isEmpty() && subfolders.isEmpty() && currentFolder != null && !inAllFolders -> ShortScroll(short) { EmptyFolder(onCreate = { creating = true }, onNewFolder = { newFolder = NewFolderRequest(currentFolder.id) }) }
        notebooks.isEmpty() && subfolders.isEmpty() && !inAllFolders -> ShortScroll(short) { EmptyLibrary(onCreate = { creating = true }) }
        else -> {
          // Each place starts at its top (the grid held on to a notebook there before, with the folder tiles above it out of sight).
          val grid = androidx.compose.runtime.key(selected) { androidx.compose.foundation.lazy.grid.rememberLazyGridState() }
          LazyVerticalGrid(
            state = grid,
            columns = GridCells.Adaptive(if (phone) 150.dp else 210.dp),
            horizontalArrangement = Arrangement.spacedBy(24.dp),
            verticalArrangement = Arrangement.spacedBy(28.dp),
            contentPadding = PaddingValues(bottom = 40.dp),
          ) {
            if ((currentFolder != null || inAllFolders) && !inTrash && query.isBlank()) {
              item(key = "folders-label", span = { GridItemSpan(maxLineSpan) }) { SectionLabel(stringResource(R.string.folders)) }
              items(subfolders, key = { "folder-" + it.id }) { f ->
                PuffBox(leaving = f.id in vanishing || f.id in leavingGrid, appearing = f.id in freshFolders || arrived[f.id] == selected || seenFolders.arrived(f.id), modifier = Modifier.animateItem(fadeInSpec = null, fadeOutSpec = null).landsFrom(landing?.takeIf { it.first == f.id }?.second) { if (landing?.first == f.id) landing = null }) {
                val key = folderPick(f.id)
                FolderTile(
                  f,
                  folders = folders,
                  notebooks = all,
                  picking = picked != null,
                  picked = picked?.contains(key) == true,
                  onPick = { picked = (picked ?: emptySet()).let { if (key in it) it - key else it + key }.takeIf { it.isNotEmpty() } },
                  onOpen = { vm.go(f.id) },
                  onNewFolder = { newFolder = NewFolderRequest(f.id) },
                  onEdit = { editingFolder = f },
                  onMove = { movingFolder = f },
                  onDelete = { deletingFolder = f },
                )
                }
              }
              item(key = "new-folder") { NewFolderTile { newFolder = NewFolderRequest(currentFolder?.id) } }
            }
            if (notebooks.isNotEmpty()) {
              item(key = "notebooks-label", span = { GridItemSpan(maxLineSpan) }) { SectionLabel(
                  when {
                    inTrash -> stringResource(R.string.tap_a_notebook_to_bring_it)
                    currentFolder != null -> stringResource(R.string.notebooks)
                    settings.librarySort == LibrarySort.EDITED && !settings.librarySortReversed -> stringResource(R.string.recent)
                    settings.librarySort == LibrarySort.OPENED && !settings.librarySortReversed -> stringResource(R.string.recently_opened)
                    else -> stringResource(R.string.notebooks)
                  }
                )
              }
            }
            items(notebooks, key = { it.id }) { nb ->
              PuffBox(leaving = nb.id in vanishing || nb.id in leavingGrid, appearing = (nb.id == adding?.added && nb.id != shownAdded) || (currentFolder != null && arrived[nb.id] == currentFolder.id) || seenNotebooks.arrived(nb.id)) {
              val chosen = picked
              NotebookCard(
                nb,
                folders = folders,
                thumbnail = vm.thumbnailFile(nb.id),
                picking = chosen != null,
                picked = chosen?.contains(nb.id) == true,
                onPick = { picked = (picked ?: emptySet()).let { if (nb.id in it) it - nb.id else it + nb.id }.takeIf { it.isNotEmpty() } },
                onOpen = { if (inTrash) trashAction = nb else onOpen(nb.id) },
                onEdit = { editing = nb },
                onDuplicate = { vm.duplicate(nb.id) },
                starred = nb.id in settings.starredNotebooks,
                onStar = { vm.setStarred(nb.id, it) },
                onMove = { moveTo(nb.id, it) },
                onDelete = { deleting = nb },
                inTrash = inTrash,
              )
              }
            }
          }
        }
      }
    }
    // What the + menu is adding: progress, then "Added …" with Open.
    val fromDrive by com.tali.notes.backup.DriveBackup.synced.collectAsState()
    LaunchedEffect(fromDrive) {
      val news = fromDrive ?: return@LaunchedEffect
      com.tali.notes.backup.DriveBackup.synced.value = null
      vm.broughtFromDrive(news)
    }
    // What another device deleted or moved out of this view puffs away where it was.
    LaunchedEffect(seenNotebooks.releases, seenFolders.releases) {
      val gone = seenNotebooks.takeDepartures() + seenFolders.takeDepartures()
      if (gone.isEmpty()) return@LaunchedEffect
      ghosts = ghosts + gone
      gone.forEach { id -> vanish(id) { ghosts = ghosts - id } }
    }
    // Changed on two devices: says so until she has seen it (here, or after a backup in the background).
    val conflicts by vm.conflicts.collectAsState()
    AddingPill(
      if (adding == null && conflicts.isNotEmpty()) LibraryViewModel.Adding(conflictWords(conflicts), busy = false, added = conflicts.singleOrNull()?.id?.takeIf { id -> all.any { it.id == id } }, conflict = true) else null,
      onOpen = { id -> vm.conflictsSeen(); onOpen(id) },
      onDismiss = vm::conflictsSeen,
      modifier = Modifier.align(Alignment.BottomCenter).windowInsetsPadding(WindowInsets.safeDrawing).padding(start = 12.dp, end = 12.dp, bottom = 24.dp),
    )
    // How one she walked away from ended (Backups and the first-open card show it themselves).
    val jobs by com.tali.notes.backup.BackupJobs.state.collectAsState()
    var heard by remember { mutableStateOf(jobs.finished?.id) }
    LaunchedEffect(jobs.finished) {
      val f = jobs.finished ?: return@LaunchedEffect
      if (f.id == heard) return@LaunchedEffect
      heard = f.id
      if (!f.told && !backups && !welcome && com.tali.notes.Incoming.offer.value == null) vm.say(f.note.words, f.note.failed)
    }
    // On a phone the side menu, which shows a running one, is folded away: the pill shows it too.
    val running = jobs.line?.takeIf { phone && adding == null && conflicts.isEmpty() && !backups && !welcome }
    AddingPill(adding ?: running?.let { LibraryViewModel.Adding(it, busy = true) }, onOpen = { id -> vm.dismissAdding(); onOpen(id) }, onDismiss = vm::dismissAdding, onUndo = vm::undoAdding, modifier = Modifier.align(Alignment.BottomCenter).windowInsetsPadding(WindowInsets.safeDrawing).padding(start = 12.dp, end = 12.dp, bottom = 24.dp))
    }
  }
  // The phone's folder drawer: slides in over a soft tint, which closes it when tapped.
  val shade by androidx.compose.animation.core.animateFloatAsState(if (drawer) 1f else 0f, tween(if (drawer) 260 else 180, easing = com.tali.notes.ui.components.EaseOutStrong), label = "drawer")
  if (shade > 0f) {
    Box(Modifier.fillMaxSize().background(c.scrim.copy(alpha = c.scrim.alpha * shade)).clickable(interactionSource = null, indication = null) { drawer = false })
    val rtl = androidx.compose.ui.platform.LocalLayoutDirection.current == androidx.compose.ui.unit.LayoutDirection.Rtl
    Box(
      Modifier.fillMaxHeight()
        .graphicsLayer { translationX = (1f - shade) * size.width * (if (rtl) 1f else -1f) }
        .clip(RoundedCornerShape(topEnd = 24.dp, bottomEnd = 24.dp))
        .background(Brush.verticalGradient(0f to c.background, 1f to c.sidebarEnd))
        .clickable(interactionSource = null, indication = null) {}
    ) { sidebar() }
  }
  // The card being carried to a folder, over everything.
  CarryLayer()
  }
  }

  if (creating) {
    NewNotebookDialog(
      settings = settings,
      folders = folders,
      startFolder = remember { vm.folder() },
      nameFor = vm::freeNotebookName,
      defaultCover = remember { vm.nextCover() },
      onDismiss = { creating = false },
      importImage = vm::importImage,
      onAddPaper = vm::addCustomPaper,
      onRemovePaper = vm::removeCustomPaper,
    ) {
      creating = false
      vm.create(it, onOpen)
    }
  }
  // Files, pictures and photos: which folder they go into, starting on the folder that's open.
  val placing by vm.toPlace.collectAsState()
  placing?.let { what ->
    val n = what.uris.size
    val name = remember(what) { if (what.pictures) null else what.uris.singleOrNull()?.let(vm::nameOf) }
    AddToFolderDialog(
      words =
        when {
          what.pictures -> if (n == 1) stringResource(R.string.where_should_picture_go) else stringResource(R.string.where_should_n_pictures_go, n)
          name != null -> stringResource(R.string.where_should_n_go, name)
          n == 1 -> stringResource(R.string.choose_a_folder)
          else -> stringResource(R.string.where_should_n_files_go, n)
        },
      folders = folders,
      onDismiss = { vm.toPlace.value = null },
      start = remember(what) { vm.folder() },
      // Photos just taken aren't kept anywhere yet: a stray tap doesn't throw them away.
      outside = !what.taken,
    ) { folder ->
      vm.place(what, folder)
    }
  }
  editing?.let { nb ->
    EditNotebookDialog(nb, onDismiss = { editing = null }) { name, cover ->
      if (name != nb.title) vm.rename(nb.id, name)
      if (cover != null && cover != nb.cover) vm.setCover(nb.id, cover)
      editing = null
    }
  }
  if (deletingPicked) {
    val ids = pickedNotebooks
    val gone = pickedFolders.mapNotNull { id -> folders.firstOrNull { it.id == id } }
    ConfirmDialog(
      title =
        when {
          gone.isEmpty() -> if (ids.size == 1) stringResource(R.string.delete_1_notebook) else stringResource(R.string.delete_n_notebooks, ids.size)
          ids.isEmpty() -> if (gone.size == 1) stringResource(R.string.delete_the_n_folder, gone[0].name) else stringResource(R.string.delete_n_folders, gone.size)
          else -> stringResource(R.string.delete_n_items, ids.size + gone.size)
        },
      body =
        if (gone.isEmpty()) stringResource(R.string.they_move_to_recently_deleted_where, NotesRepository.TRASH_DAYS)
        else stringResource(R.string.folder_goes_with_everything_in_it, NotesRepository.TRASH_DAYS),
      confirm = stringResource(R.string.delete),
      destructive = true,
      onDismiss = { deletingPicked = false },
    ) {
      deletingPicked = false
      picked = null
      ids.forEach { id -> vanish(id) { vm.delete(id) } }
      gone.forEach { vanishFolder(it) }
    }
  }
  deleting?.let { nb ->
    ConfirmDialog(
      title = stringResource(R.string.delete_n, nb.title),
      body = stringResource(R.string.it_moves_to_recently_deleted_where, NotesRepository.TRASH_DAYS),
      confirm = stringResource(R.string.delete),
      destructive = true,
      onDismiss = { deleting = null },
    ) {
      deleting = null
      vanish(nb.id) { vm.delete(nb.id) }
    }
  }
  if (backups) BackupDialog(onDismiss = { backups = false })
  // A calm moment, back from a notebook with nothing else open: the rating or Ariel's hello, when it's time.
  var hello by remember { mutableStateOf(false) }
  if (hello) HelloDialog(onClose = { hello = false })
  if (crashReport != null) com.tali.notes.Moments.quiet = true
  val calm by com.tali.notes.Moments.calm.collectAsState()
  val activity = androidx.activity.compose.LocalActivity.current
  LaunchedEffect(calm) {
    if (calm == com.tali.notes.Moments.heard) return@LaunchedEffect
    com.tali.notes.Moments.heard = calm
    kotlinx.coroutines.delay(com.tali.notes.Moments.SETTLE_MS)
    // Any card, menu or the keyboard over the library has the focus; so does another app.
    if (activity?.hasWindowFocus() != true || drawer || picked != null || com.tali.notes.backup.BackupJobs.state.value.busy) return@LaunchedEffect
    when (com.tali.notes.Moments.ask(activity)) {
      com.tali.notes.Moments.Ask.HELLO -> hello = true
      com.tali.notes.Moments.Ask.RATING -> com.tali.notes.Moments.askForRating(activity)
      null -> {}
    }
  }
  // The first time the app opens with nothing in it (new tablet, or installed again): offer to
  // bring notebooks back from a backup. Once only; Backups has it after that.
  val loaded by (app as com.tali.notes.TalisApp).repository.loaded.collectAsState()
  LaunchedEffect(loaded) {
    if (loaded && all.isEmpty() && trash.isEmpty() && WELCOME_RESTORE !in settings.seenTips) {
      welcome = true
      app.settings.update { it.copy(seenTips = it.seenTips + WELCOME_RESTORE) }
    }
  }
  var tour by remember { mutableStateOf(false) }
  if (welcome) WelcomeRestoreCard(onDismiss = {
    welcome = false
    // Someone new: walk them through the app next (once).
    if (TOUR !in settings.seenTips) {
      tour = true
      app.settings.update { it.copy(seenTips = it.seenTips + TOUR) }
    }
  })
  if (tour) TourCard(onDone = { tour = false }, onSettings = {
    tour = false
    showSettings = true
  })
  var features by remember { mutableStateOf(false) }
  if (features) FeaturesCard(onDone = { features = false })
  if (showSettings) SettingsDialog(settings, onTheme = vm::setThemeMode, onColors = vm::setColorTheme, onMinimal = vm::setMinimal, onTour = {
    showSettings = false
    tour = true
  }, onFeatures = {
    showSettings = false
    features = true
  }, onDismiss = { showSettings = false })
  trashAction?.let { nb ->
    DialogCard(onDismiss = { trashAction = null }, width = 480, dim = false) {
      Text("“${nb.title}”", style = MaterialTheme.typography.titleLarge, color = c.ink)
      Spacer(Modifier.height(8.dp))
      val left = NotesRepository.TRASH_DAYS - ((System.currentTimeMillis() - (nb.deleted ?: 0L)) / 86_400_000L).toInt()
      Text(
        relativeTime(nb.deleted ?: 0L).replaceFirstChar { it.lowercase() }.let { whenDeleted ->
          if (left <= 1) stringResource(R.string.deleted_when_for_good_in_one_day, whenDeleted) else stringResource(R.string.deleted_when_for_good_in_days, whenDeleted, left)
        },
        style = MaterialTheme.typography.bodyMedium,
        color = c.inkMuted,
      )
      Spacer(Modifier.height(24.dp))
      ButtonRow(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp, Alignment.End)) {
        QuietButton(stringResource(R.string.delete_forever), color = c.danger) {
          vanish(nb.id) { vm.deleteForever(nb.id) }
          trashAction = null
        }
        PrimaryButton(stringResource(R.string.restore)) {
          vanish(nb.id) {
            vm.restoreFromTrash(nb.id)
            vm.restored(nb.title)
          }
          trashAction = null
        }
      }
    }
  }
  if (emptyingTrash) {
    ConfirmDialog(
      title = stringResource(R.string.empty_recently_deleted),
      body = if (trash.size == 1) stringResource(R.string.t_1_notebook_will_be_deleted_for) else stringResource(R.string.n_notebooks_will_be_deleted_for, trash.size),
      confirm = stringResource(R.string.delete_forever),
      destructive = true,
      onDismiss = { emptyingTrash = false },
    ) {
      val ids = trash.map { it.id }
      emptyingTrash = false
      ids.forEachIndexed { i, id -> vanish(id) { if (i == ids.lastIndex) vm.emptyTrash() } }
    }
  }
  newFolder?.let { request ->
    val parentId = request.parentId
    val parentName = folders.firstOrNull { it.id == parentId }?.name
    NewFolderDialog(
      title = if (parentName != null) stringResource(R.string.new_folder_in_n, parentName) else stringResource(R.string.new_folder),
      placeholder = remember(request) { vm.freeFolderName(parentId) },
      initialColor = remember(request) { vm.nextFolderColor(parentId) },
      onDismiss = { newFolder = null },
    ) { name, color ->
      vm.createFolder(name, parentId, color)
      newFolder = null
    }
  }
  movingFolder?.let { f ->
    MoveFolderDialog(f, folders, onDismiss = { movingFolder = null }) { parent ->
      movingFolder = null
      moveFolderTo(f, parent)
    }
  }
  editingFolder?.let { f ->
    NameColourDialog(
      title = stringResource(R.string.edit_folder),
      look = NameCardLook.FOLDER,
      initialName = f.name,
      placeholder = stringResource(R.string.folder_name),
      initialColor = f.color,
      confirm = stringResource(R.string.save),
      onDismiss = { editingFolder = null },
    ) { name, color ->
      if (name != f.name) vm.renameFolder(f.id, name)
      if (color != null && color != f.color) vm.recolorFolder(f.id, color)
      editingFolder = null
    }
  }

  deletingFolder?.let { f ->
    ConfirmDialog(
      title = stringResource(R.string.delete_the_n_folder, f.name),
      body = stringResource(R.string.folder_goes_with_everything_in_it, NotesRepository.TRASH_DAYS),
      confirm = stringResource(R.string.delete_folder),
      destructive = true,
      onDismiss = { deletingFolder = null },
    ) {
      deletingFolder = null
      vanishFolder(f)
    }
  }
}

@Composable
private fun CrashBanner(note: String?, onSend: () -> Unit, onDismiss: () -> Unit) {
  val c = Tali.colors
  Row(
    Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(Brush.horizontalGradient(listOf(c.accentSoft, c.blueSoft))).border(1.dp, c.lilac, RoundedCornerShape(16.dp)).padding(horizontal = 18.dp, vertical = 12.dp),
    verticalAlignment = Alignment.CenterVertically,
  ) {
    Column(Modifier.weight(1f)) {
      Text(stringResource(R.string.tali_s_notes_closed_unexpectedly_last), style = MaterialTheme.typography.titleSmall, color = c.ink)
      Text(note ?: stringResource(R.string.your_notebooks_are_saved_sending_the), style = MaterialTheme.typography.bodySmall, color = c.inkMuted)
    }
    Text(stringResource(R.string.dismiss), style = MaterialTheme.typography.labelLarge, color = c.inkMuted, modifier = Modifier.clip(RoundedCornerShape(10.dp)).clickable(onClick = onDismiss).padding(10.dp))
    Spacer(Modifier.width(4.dp))
    PrimaryButton(stringResource(R.string.send_report), onClick = onSend)
  }
}

// ---- Sidebar ----

@Composable
private fun Sidebar(
  folders: List<Folder>,
  notebooks: List<NotebookMeta>,
  starredCount: Int,
  trashCount: Int,
  selected: String?,
  collapsed: Set<String>,
  onFold: (String) -> Unit,
  onSelect: (String?) -> Unit,
  onNewFolder: (parentId: String?) -> Unit,
  onEditFolder: (Folder) -> Unit,
  onMoveFolder: (Folder) -> Unit,
  onDeleteFolder: (Folder) -> Unit,
  onBackup: () -> Unit,
  onSettings: () -> Unit,
  vanishing: Set<String> = emptySet(),
  fresh: Set<String> = emptySet(),
) {
  val c = Tali.colors
  // No panel colour of its own: the sidebar shares the page, so there's no seam to see.
  // One highlight glides between All notebooks, the folders and Recently deleted, taking on each folder's colour.
  val nav = rememberSlidingSelection()
  // The open folder, or the folder it's folded away in.
  val lit = remember(folders, selected, collapsed) { folderPath(folders, selected).firstOrNull { it.id in collapsed }?.id ?: selected }
  // A phone on its side: the whole menu scrolls as one (the folders' own list had no height left).
  val short = LocalConfiguration.current.screenHeightDp < SHORT_DP
  Box(Modifier.width(268.dp).fillMaxHeight()) {
  Column(
    Modifier.fillMaxSize()
      .then(if (short) Modifier.verticalScroll(rememberScrollState()) else Modifier)
      .slidingHighlight(nav, lit ?: ALL_NOTEBOOKS, c.washBrush, 14.dp)
      // Not the keyboard's: Settings and Recently deleted stay where they are while she types.
      // (safeDrawing minus the keyboard isn't it: that also takes the navigation bar's gap away while it's up.)
      .windowInsetsPadding(WindowInsets.systemBars.union(WindowInsets.displayCutout))
      .padding(horizontal = 18.dp)
  ) {
    // A phone on its side has little height: the folders and Settings need it more than the sky does.
    Spacer(Modifier.height(if (short) 16.dp else if (com.tali.notes.theme.LocalMinimal.current) 44.dp else 120.dp))
    Wordmark(Modifier.padding(start = 8.dp))
    Spacer(Modifier.height(30.dp))
    NavRow(
      icon = { Icon(com.tali.notes.ui.components.TaliIcons.AllNotebooks, null, tint = if (selected == null) c.blue else c.inkMuted, modifier = Modifier.size(20.dp)) },
      label = stringResource(R.string.all_notebooks),
      count = notebooks.size,
      selected = selected == null,
      nav = nav,
      key = ALL_NOTEBOOKS,
      onClick = { onSelect(null) },
      drop = DropTarget.All,
    )
    Spacer(Modifier.height(4.dp))
    NavRow(
      icon = { Icon(if (selected == LibraryViewModel.STARRED) Icons.Filled.Star else Icons.Outlined.StarBorder, null, tint = if (selected == LibraryViewModel.STARRED) STAR_GOLD else c.inkMuted, modifier = Modifier.size(20.dp)) },
      label = stringResource(R.string.starred_notebooks),
      count = starredCount,
      selected = selected == LibraryViewModel.STARRED,
      nav = nav,
      key = LibraryViewModel.STARRED,
      onClick = { onSelect(LibraryViewModel.STARRED) },
    )
    Spacer(Modifier.height(22.dp))
    // Folders: a row like All notebooks that opens All folders (every top-level folder as tiles),
    // with the + to make one where a count would be (the owner, 2 Dec 2026).
    val allOpen = selected == LibraryViewModel.ALL_FOLDERS
    NavRow(
      icon = { Icon(Icons.Outlined.FolderCopy, null, tint = if (allOpen) c.blue else c.inkMuted, modifier = Modifier.size(19.dp)) },
      label = stringResource(R.string.folders),
      count = null,
      selected = allOpen,
      nav = nav,
      key = LibraryViewModel.ALL_FOLDERS,
      onClick = { onSelect(LibraryViewModel.ALL_FOLDERS) },
      trailing = {
        Box(
          Modifier.size(30.dp).clip(CircleShape).clickable(onClickLabel = stringResource(R.string.new_folder)) { onNewFolder(null) },
          contentAlignment = Alignment.Center,
        ) {
          Icon(Icons.Outlined.Add, stringResource(R.string.new_folder), tint = c.inkMuted, modifier = Modifier.size(18.dp))
        }
      },
    )
    Spacer(Modifier.height(6.dp))
    // A tree: folders inside folders sit indented under them, and fold away with the arrow.
    val tree = remember(folders) { folderTree(folders) }
    val rows = remember(folders, collapsed) { tree.filter { (f, _) -> folderPath(folders, f.parentId).none { it.id in collapsed } } }
    // Opening a folded folder brings what's in it onto the screen; a new folder comes into view too.
    val scroll = rememberScrollState()
    val rowPx = with(LocalDensity.current) { NAV_ROW.toPx() }
    var wasCollapsed by remember { mutableStateOf(collapsed) }
    LaunchedEffect(collapsed, fresh) {
      val opened = wasCollapsed - collapsed
      wasCollapsed = collapsed
      val from = rows.indexOfLast { it.first.id in opened || it.first.id in fresh }
      if (from < 0) return@LaunchedEffect
      val inside = descendants(folders, rows[from].first.id)
      val to = rows.indexOfLast { it.first.id in inside }.coerceAtLeast(from)
      // The new rows are laid out first.
      androidx.compose.runtime.withFrameNanos {}
      androidx.compose.runtime.withFrameNanos {}
      val top = from * rowPx
      val bottom = (to + 1) * rowPx
      val y = if (bottom > scroll.value + scroll.viewportSize) minOf(bottom - scroll.viewportSize, top) else if (top < scroll.value) top else return@LaunchedEffect
      scroll.animateScrollTo(y.toInt(), tween(260, easing = com.tali.notes.ui.components.EaseOutStrong))
    }
    Column(if (short) Modifier else Modifier.weight(1f).verticalScroll(scroll)) {
      if (folders.isEmpty()) {
        Text(
          stringResource(R.string.make_a_folder_for_each_course),
          style = MaterialTheme.typography.bodySmall,
          color = c.inkFaint,
          modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
        )
        Text(
          stringResource(R.string.new_folder),
          style = MaterialTheme.typography.labelLarge,
          color = c.accent,
          modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { onNewFolder(null) }.padding(horizontal = 10.dp, vertical = 6.dp),
        )
      }
      rows.forEach { (f, depth) -> androidx.compose.runtime.key(f.id) {
        val hasChildren = folders.any { it.parentId == f.id }
        val expanded = f.id !in collapsed
        var menu by remember { mutableStateOf(false) }
        PuffBox(leaving = f.id in vanishing, appearing = f.id in fresh, modifier = Modifier.glidesWhenMoved().padding(start = (depth * 16).dp)) {
        val carried = LocalLibraryHold.current?.item == HoldItem.Folder(f.id)
        Box(Modifier.graphicsLayer { alpha = if (carried) 0.35f else 1f }.holdToCarry(HoldItem.Folder(f.id), { menu }, { menu = false })) {
          NavRow(
            drop = DropTarget.Folder(f.id),
            dropEdges = DropEdges.ROW,
            dropParent = f.parentId?.takeIf { p -> folders.any { it.id == p } },
            // Unfolded, the folders inside it start right under it, so its bottom edge puts it inside.
            dropAfter = !(hasChildren && expanded),
            wash = folderWash(Color(f.color)),
            icon = {
              Icon(if (lit == f.id) Icons.Outlined.FolderOpen else Icons.Outlined.Folder, null, tint = Color(f.color), modifier = Modifier.size(20.dp))
            },
            label = f.name,
            count = notebooks.count { it.folderId == f.id || it.folderId in descendants(folders, f.id) },
            selected = lit == f.id,
            nav = nav,
            key = f.id,
            held = menu,
            onClick = { onSelect(f.id) },
            onLongClick = { menu = true },
            trailing = if (!hasChildren) null else {
              {
                Box(
                  Modifier.size(28.dp).clip(CircleShape).clickable(onClickLabel = if (expanded) stringResource(R.string.fold) else stringResource(R.string.unfold)) { onFold(f.id) },
                  contentAlignment = Alignment.Center,
                ) {
                  Icon(if (expanded) Icons.Outlined.KeyboardArrowDown else Icons.AutoMirrored.Outlined.KeyboardArrowRight, null, tint = c.inkFaint, modifier = Modifier.size(18.dp))
                }
              }
            },
          )
          FolderMenu(
            f,
            expanded = menu,
            offset = menuBeside(),
            onDismiss = { menu = false },
            onNewFolder = { onNewFolder(f.id) },
            onEdit = { onEditFolder(f) },
            onMove = { onMoveFolder(f) },
            onDelete = { onDeleteFolder(f) },
          )
        }
        }
      } }
    }
    if (trashCount > 0) {
      NavRow(
        icon = { Icon(com.tali.notes.ui.components.TaliIcons.Trash, null, tint = if (selected == LibraryViewModel.TRASH) c.blue else c.inkMuted, modifier = Modifier.size(20.dp)) },
        label = stringResource(R.string.recently_deleted),
        count = trashCount,
        selected = selected == LibraryViewModel.TRASH,
        nav = nav,
        key = LibraryViewModel.TRASH,
        onClick = { onSelect(LibraryViewModel.TRASH) },
      )
      Spacer(Modifier.height(4.dp))
    }
    // Settings: theme and style.
    Row(
      Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).clickable(onClickLabel = stringResource(R.string.settings), onClick = onSettings).padding(horizontal = 10.dp, vertical = 10.dp),
      verticalAlignment = Alignment.CenterVertically,
    ) {
      Icon(Icons.Outlined.Settings, null, tint = c.inkMuted, modifier = Modifier.size(18.dp))
      Spacer(Modifier.width(10.dp))
      Text(stringResource(R.string.settings), style = MaterialTheme.typography.labelLarge, color = c.inkMuted)
    }
    val context = LocalContext.current
    // A backup or restore she started shows here while it runs, wherever it was started.
    val now = com.tali.notes.backup.BackupJobs.state.collectAsState().value.line
    val drive by DriveBackup.status(context).collectAsState()
    val auto by com.tali.notes.backup.AutoBackup.status(context).collectAsState()
    Row(
      Modifier.padding(bottom = 10.dp).fillMaxWidth().clip(RoundedCornerShape(14.dp)).clickable(onClickLabel = stringResource(R.string.backups), onClick = onBackup).padding(horizontal = 10.dp, vertical = 10.dp),
      verticalAlignment = Alignment.CenterVertically,
    ) {
      val onDrive = DriveBackup.available && drive.enabled
      // Backing up by itself into her own file shows the same way, with when it last saved.
      val onAuto = !onDrive && auto.enabled
      val error = if (onDrive) drive.error else if (onAuto) auto.error else null
      Icon(if (now != null) Icons.Outlined.CloudSync else if (onDrive || onAuto) Icons.Outlined.CloudDone else Icons.Outlined.CheckCircle, null, tint = c.blue, modifier = Modifier.size(16.dp))
      Spacer(Modifier.width(8.dp))
      Column(Modifier.weight(1f)) {
        Text(
          when {
            onDrive -> stringResource(R.string.backed_up_to_google_drive_2)
            onAuto -> stringResource(R.string.backs_up_by_itself)
            else -> stringResource(R.string.saved_on_this_tablet)
          },
          style = MaterialTheme.typography.labelMedium,
          color = c.inkMuted,
        )
        com.tali.notes.ui.components.WorkingText(
          when {
            now != null -> now
            error != null -> error
            onDrive && drive.running -> stringResource(R.string.backing_up)
            onAuto && auto.running -> stringResource(R.string.backing_up)
            onDrive && drive.lastSuccess > 0 -> stringResource(R.string.last_backup_n, relativeTime(drive.lastSuccess))
            onAuto && auto.lastSuccess > 0 -> stringResource(R.string.last_n, backedUpAt(auto.lastSuccess))
            else -> stringResource(R.string.tap_for_backups)
          },
          style = MaterialTheme.typography.bodySmall,
          color = if (now != null) c.blue else if (error != null) c.danger else c.inkFaint,
          maxLines = 2,
        )
      }
      Icon(Icons.AutoMirrored.Outlined.KeyboardArrowRight, stringResource(R.string.backups), tint = c.inkFaint, modifier = Modifier.size(18.dp))
    }
  }
  }
}

/** "Tali's Notes" with a lilac highlighter swipe behind "Notes". */
@Composable
private fun Wordmark(modifier: Modifier = Modifier) {
  val c = Tali.colors
  Box(modifier) {
    Canvas(Modifier.matchParentSize()) {
      val h = size.height * 0.42f
      val top = size.height * 0.52f
      val left = size.width * 0.44f
      val path = Path().apply {
        moveTo(left, top + h * 0.15f)
        lineTo(size.width + 6.dp.toPx(), top)
        lineTo(size.width + 4.dp.toPx(), top + h)
        lineTo(left - 2.dp.toPx(), top + h * 1.05f)
        close()
      }
      drawPath(path, Brush.horizontalGradient(listOf(c.lilac, c.sky), startX = left, endX = size.width))
    }
    Text(stringResource(R.string.tali_s_notes), style = MaterialTheme.typography.headlineMedium, color = c.ink)
  }
}

/** The soft gradient behind a selected folder, in that folder's own colour. */
@Composable
private fun folderWash(color: Color): Brush {
  val c = Tali.colors
  return if (c.isDark) Brush.horizontalGradient(listOf(color.copy(alpha = 0.42f), color.copy(alpha = 0.14f)))
  else Brush.horizontalGradient(listOf(androidx.compose.ui.graphics.lerp(Color.White, color, 0.42f), androidx.compose.ui.graphics.lerp(Color.White, color, 0.14f)))
}

/** Naming a new folder and choosing its colour. */
@Composable
private fun NewFolderDialog(title: String, placeholder: String, initialColor: Int, onDismiss: () -> Unit, onCreate: (String, Int) -> Unit) =
  NameColourDialog(title, NameCardLook.FOLDER, initialName = "", placeholder, initialColor, stringResource(R.string.create), onDismiss) { name, color -> onCreate(name, color ?: initialColor) }

/** What the name-and-colour card shows beside its title. */
internal enum class NameCardLook { FOLDER, NOTEBOOK, DOCUMENT }

/** Editing a notebook (from its hold menu, or its name in the notebook): its name, and its cover colour
 *  unless it's a PDF, picture or scan, which have no cover. */
@Composable
internal fun EditNotebookDialog(nb: NotebookMeta, onDismiss: () -> Unit, onSave: (String, Int?) -> Unit) {
  val document = nb.kind != com.tali.notes.data.DocKind.NOTEBOOK
  NameColourDialog(
    title = if (document) stringResource(R.string.edit) else stringResource(R.string.edit_notebook),
    look = if (document) NameCardLook.DOCUMENT else NameCardLook.NOTEBOOK,
    initialName = nb.title,
    placeholder = stringResource(R.string.notebook_name),
    initialColor = if (document) null else nb.cover,
    confirm = stringResource(R.string.save),
    onDismiss = onDismiss,
  ) { name, cover -> onSave(name, cover) }
}

/**
 * The one card for naming something and choosing its colour: a new folder, and editing a folder or a
 * notebook (the hold menus' *Edit*). The picture beside the title takes the colour as it's chosen.
 * No colours when [initialColor] is null. A blank name keeps [initialName] (or [placeholder] when new).
 */
@Composable
internal fun NameColourDialog(
  title: String,
  look: NameCardLook,
  initialName: String,
  placeholder: String,
  initialColor: Int?,
  confirm: String,
  onDismiss: () -> Unit,
  onConfirm: (String, Int?) -> Unit,
) {
  val c = Tali.colors
  var name by remember { mutableStateOf(androidx.compose.ui.text.input.TextFieldValue(initialName, androidx.compose.ui.text.TextRange(0, initialName.length))) }
  var color by remember { mutableStateOf(initialColor) }
  val shown by animateColorAsState(Color(color ?: 0xFF8E7CC3.toInt()), tween(220), label = "cardColour")
  // On a short screen (a phone on its side) it's tighter, so it fits without scrolling.
  val short = androidx.compose.ui.platform.LocalConfiguration.current.screenHeightDp < SHORT_DP
  DialogCard(onDismiss, width = 480) {
    Row(verticalAlignment = Alignment.CenterVertically) {
      NameCardPicture(look, shown)
      Spacer(Modifier.width(14.dp))
      Text(title, style = MaterialTheme.typography.titleLarge, color = c.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
    Spacer(Modifier.height(if (short) 10.dp else 18.dp))
    TitleField(name, { name = it }, placeholder)
    if (color != null) {
      Spacer(Modifier.height(if (short) 6.dp else 16.dp))
      if (!short) {
        SectionLabel(stringResource(R.string.colour))
        Spacer(Modifier.height(6.dp))
      }
      CoverSwatches(current = color!!) { color = it }
    }
    Spacer(Modifier.height(if (short) 8.dp else 22.dp))
    ButtonRow(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp, Alignment.End)) {
      QuietButton(stringResource(R.string.cancel), onClick = onDismiss)
      PrimaryButton(confirm) { onConfirm(name.text.trim().ifBlank { initialName.ifBlank { placeholder } }, color) }
    }
  }
}

/** The small picture beside the name card's title: a folder, a notebook with its spine, or a page. */
@Composable
private fun NameCardPicture(look: NameCardLook, color: Color) {
  val c = Tali.colors
  Box(Modifier.size(44.dp).clip(RoundedCornerShape(14.dp)).background(if (look == NameCardLook.DOCUMENT) SolidColor(c.accentSoft) else folderWash(color)), contentAlignment = Alignment.Center) {
    when (look) {
      NameCardLook.FOLDER -> Icon(Icons.Outlined.Folder, null, tint = color, modifier = Modifier.size(24.dp))
      NameCardLook.NOTEBOOK ->
        Row(Modifier.size(width = 22.dp, height = 28.dp).shadow(1.dp, RoundedCornerShape(4.dp)).clip(RoundedCornerShape(4.dp)).background(Color.White)) {
          Box(Modifier.fillMaxHeight().width(6.dp).background(color))
        }
      NameCardLook.DOCUMENT -> Icon(Icons.Outlined.Description, null, tint = c.accent, modifier = Modifier.size(24.dp))
    }
  }
}

/** How tall each row in the sidebar is. */
private val NAV_ROW = 44.dp

/** The sidebar's "All notebooks" entry, in the same keyspace as folder ids. */
private const val ALL_NOTEBOOKS = "\u0000all"

@Composable
private fun NavRow(icon: @Composable () -> Unit, label: String, count: Int?, selected: Boolean, nav: SlidingSelection, key: Any, onClick: () -> Unit, onLongClick: (() -> Unit)? = null, trailing: (@Composable () -> Unit)? = null, wash: Brush? = null, drop: DropTarget? = null, dropEdges: DropEdges = DropEdges.NONE, dropParent: String? = null, dropAfter: Boolean = true, held: Boolean = false) {
  val c = Tali.colors
  val ink by animateColorAsState(if (selected) c.ink else c.inkMuted, tween(220), label = "navInk")
  // A card carried over it (a folder, or All notebooks) outlines it.
  val over = drop != null && LocalLibraryHold.current?.over == drop
  // Held, while its menu is open, the outline alone shows which one it is (as on the iPad).
  val edge by animateColorAsState(if (over || held) c.accent else c.accent.copy(alpha = 0f), tween(160), label = "dropEdge")
  val lift by animateFloatAsState(if (over) 1f else 0f, spring(dampingRatio = 0.7f, stiffness = 500f), label = "dropLift")
  Row(
    Modifier.slidingOption(nav, key, wash)
      .then(if (drop != null) Modifier.dropSpot(drop, dropEdges, dropParent, dropAfter) else Modifier)
      .graphicsLayer {
        scaleX = 1f + 0.03f * lift
        scaleY = 1f + 0.03f * lift
      }
      .fillMaxWidth()
      .height(NAV_ROW)
      .clip(RoundedCornerShape(14.dp))
      .background(c.accent.copy(alpha = 0.14f * lift))
      .border(if (held) 3.dp else 2.dp, edge, RoundedCornerShape(14.dp))
      .combinedClickable(interactionSource = null, indication = null, role = Role.Tab, onClick = onClick, onLongClick = onLongClick)
      .padding(start = 12.dp, end = if (trailing != null) 4.dp else 12.dp),
    verticalAlignment = Alignment.CenterVertically,
  ) {
    icon()
    Spacer(Modifier.width(12.dp))
    Text(label, style = MaterialTheme.typography.titleSmall, color = ink, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
    if (count != null) Text(count.toString(), style = MaterialTheme.typography.labelMedium, color = c.inkFaint)
    if (trailing != null) {
      Spacer(Modifier.width(2.dp))
      trailing()
    }
  }
}

@Composable
private fun CoverSwatches(current: Int, onPick: (Int) -> Unit) {
  val c = Tali.colors
  val ring = rememberSlidingSelection()
  val gap = with(androidx.compose.ui.platform.LocalDensity.current) { 8.dp.roundToPx() }
  // Across the whole width: one row if they fit with 8 dp between, else as few rows as they need,
  // shared out evenly (17 = 9 + 8), each spread from edge to edge and lined up in columns. With 9 to
  // a row from the start, the colours stopped halfway across and carried on underneath (the owner,
  // 8 Dec 2026).
  androidx.compose.ui.layout.Layout(
    content = {
      com.tali.notes.data.PICK_COLORS.forEach { col ->
        Box(Modifier.slidingOption(ring, col).size(26.dp).clip(CircleShape).background(Color(col)).clickable(interactionSource = null, indication = null, role = Role.RadioButton) { onPick(col) })
      }
    },
    modifier = Modifier.fillMaxWidth().padding(vertical = 6.dp).slidingHighlight(ring, current, SolidColor(c.ink), corner = 100.dp, ring = 2.dp, above = true),
  ) { measurables, constraints ->
    val items = measurables.map { it.measure(androidx.compose.ui.unit.Constraints()) }
    val n = items.size
    val item = items.firstOrNull()?.width ?: 0
    val itemH = items.firstOrNull()?.height ?: 0
    val width = if (constraints.hasBoundedWidth) constraints.maxWidth else n * item + (n - 1) * gap
    val fit = ((width + gap) / (item + gap).coerceAtLeast(1)).coerceAtLeast(1)
    val rows = if (n == 0) 0 else (n + fit - 1) / fit
    val perRow = if (rows == 0) 1 else (n + rows - 1) / rows
    val step = if (perRow > 1) (width - perRow * item).coerceAtLeast(0).toFloat() / (perRow - 1) + item else 0f
    layout(width, rows * itemH + (rows - 1).coerceAtLeast(0) * gap) {
      items.forEachIndexed { i, p -> p.placeRelative(kotlin.math.round(i % perRow * step).toInt(), i / perRow * (itemH + gap)) }
    }
  }
}

// ---- Main area ----

/**
 * Sort, beside the search box and shaped like it: a menu of the ways to order notebooks. The one in
 * use is ticked, with which way round it goes; tapping it again turns it the other way.
 */
@Composable
private fun SortButton(sort: LibrarySort, reversed: Boolean, onSort: (LibrarySort) -> Unit) {
  val c = Tali.colors
  var open by remember { mutableStateOf(false) }
  Box {
    Box(
      Modifier.size(48.dp).clip(RoundedCornerShape(16.dp)).background(c.surface).border(1.dp, c.line, RoundedCornerShape(16.dp))
        .clickable(onClickLabel = stringResource(R.string.sort_notebooks), role = Role.Button) { open = true },
      contentAlignment = Alignment.Center,
    ) {
      Icon(Icons.AutoMirrored.Outlined.Sort, stringResource(R.string.sort_notebooks), tint = c.inkMuted, modifier = Modifier.size(22.dp))
    }
    DropdownMenu(expanded = open, onDismissRequest = { open = false }, shape = RoundedCornerShape(16.dp), containerColor = c.surface, offset = androidx.compose.ui.unit.DpOffset(0.dp, 6.dp)) {
      Text(stringResource(R.string.sort_by), style = MaterialTheme.typography.labelSmall, color = c.inkFaint, modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 6.dp, bottom = 4.dp))
      LibrarySort.entries.forEach { s ->
        val on = s == sort
        val way =
          when {
            s == LibrarySort.NAME -> if (on && reversed) stringResource(R.string.z_to_a) else stringResource(R.string.a_to_z)
            on && reversed -> stringResource(R.string.oldest_first)
            else -> stringResource(R.string.newest_first)
          }
        DropdownMenuItem(
          text = {
            Column {
              Text(stringResource(s.nameRes), color = if (on) c.accent else c.ink)
              if (on) Text(stringResource(R.string.n_tap_again_to_turn_it, way), style = MaterialTheme.typography.bodySmall, color = c.inkFaint)
            }
          },
          trailingIcon = {
            if (on) Icon(if (reversed) Icons.Outlined.ArrowUpward else Icons.Outlined.ArrowDownward, way, tint = c.accent, modifier = Modifier.size(18.dp))
          },
          // Staying open after a tap shows the list re-sort behind it, and lets her turn it round.
          onClick = { onSort(s) },
        )
      }
    }
  }
}

@Composable
private fun SearchField(value: String, onChange: (String) -> Unit, modifier: Modifier = Modifier) {
  val c = Tali.colors
  Row(
    modifier.heightIn(min = 48.dp).clip(RoundedCornerShape(16.dp)).background(c.surface).border(1.dp, c.line, RoundedCornerShape(16.dp)).padding(horizontal = 14.dp),
    verticalAlignment = Alignment.CenterVertically,
  ) {
    Icon(Icons.Outlined.Search, null, tint = c.inkFaint, modifier = Modifier.size(20.dp))
    Spacer(Modifier.width(10.dp))
    Box(Modifier.weight(1f)) {
      // One line however narrow the field gets (a small phone, large text): it shortens with "â€¦".
      if (value.isEmpty()) Text(stringResource(R.string.search_notebooks), style = MaterialTheme.typography.bodyMedium, color = c.inkFaint, maxLines = 1, overflow = TextOverflow.Ellipsis)

      BasicTextField(
        value,
        onChange,
        singleLine = true,
        textStyle = MaterialTheme.typography.bodyMedium.copy(color = c.ink, textDirection = androidx.compose.ui.text.style.TextDirection.Content),
        cursorBrush = SolidColor(c.accent),
        modifier = Modifier.fillMaxWidth(),
      )
    }
    if (value.isNotEmpty()) {
      Icon(Icons.Outlined.Close, stringResource(R.string.clear_search), tint = c.inkMuted, modifier = Modifier.size(18.dp).clickable { onChange("") })
    }
  }
}

@Composable
private fun NotebookCard(
  nb: NotebookMeta,
  folders: List<Folder>,
  thumbnail: java.io.File,
  picking: Boolean = false,
  picked: Boolean = false,
  onPick: () -> Unit = {},
  onOpen: () -> Unit,
  onEdit: () -> Unit,
  onDuplicate: () -> Unit,
  onMove: (String?) -> Unit,
  onDelete: () -> Unit,
  inTrash: Boolean = false,
  starred: Boolean = false,
  onStar: (Boolean) -> Unit = {},
) {
  val c = Tali.colors
  var menu by remember { mutableStateOf(false) }
  var moving by remember { mutableStateOf(false) }
  val interaction = remember { MutableInteractionSource() }
  val pressed by interaction.collectIsPressedAsState()
  // A picked notebook sits a little lower, as if pressed in, with an accent outline.
  val scale by animateFloatAsState(if (pressed) 0.97f else if (picked) 0.955f else 1f, label = "press")
  val image = rememberThumbnail(thumbnail, nb.thumbVersion)
  val document = nb.kind != com.tali.notes.data.DocKind.NOTEBOOK
  // A PDF, picture or scan is a sheet with a folded corner; a notebook has a spine.
  val shape = if (document) remember { DogEarShape(18.dp, FOLD) } else RoundedCornerShape(18.dp)
  val edge by androidx.compose.animation.animateColorAsState(if (picked || menu) c.accent else c.line, tween(160), label = "pickEdge")
  // Its hold menu's highlight; and a copy of it can be carried to a folder (`LibraryHold.kt`).
  val ring = rememberSlidingSelection()
  val carried = LocalLibraryHold.current?.item == HoldItem.Notebook(nb.id)
  val fade by animateFloatAsState(if (carried) 0.35f else 1f, tween(160), label = "carried")

  Column(
    Modifier.scale(scale)
      .graphicsLayer { alpha = fade }
      .holdToCarry(if (inTrash || picking) null else HoldItem.Notebook(nb.id), { menu }, { menu = false; moving = false })
      .combinedClickable(
      interactionSource = interaction,
      indication = null,
      onClick = if (picking) onPick else onOpen,
      onLongClick = { if (picking) onPick() else if (inTrash) onOpen() else menu = true },
    )
  ) {
    Box(
      Modifier.fillMaxWidth()
        .aspectRatio(1.32f)
        .shadow(12.dp, shape, ambientColor = c.blue.copy(alpha = 0.13f), spotColor = c.accent.copy(alpha = 0.2f))
        .clip(shape)
        .background(c.paper)
        .border(if (menu) 3.dp else if (picked) 2.5.dp else 1.dp, edge, shape)
    ) {
      if (image != null) {
        Image(image, contentDescription = null, contentScale = ContentScale.Crop, alignment = Alignment.TopCenter, modifier = Modifier.fillMaxSize())
      } else {
        PaperSwatch(nb.paper, Modifier.fillMaxSize())
      }
      if (document) {
        // The folded-over corner, and what it is (PDF, picture, scan) in a small badge.
        val fold = c.sunken
        val crease = c.line
        Canvas(Modifier.align(Alignment.TopEnd).size(FOLD)) {
          val rtl = layoutDirection == androidx.compose.ui.unit.LayoutDirection.Rtl
          val w = size.width
          val flap = androidx.compose.ui.graphics.Path().apply {
            if (rtl) { moveTo(w, 0f); lineTo(w, w); lineTo(0f, w) } else { moveTo(0f, 0f); lineTo(0f, w); lineTo(w, w) }
            close()
          }
          drawPath(flap, fold)
          drawPath(flap, crease, style = androidx.compose.ui.graphics.drawscope.Stroke(1.dp.toPx()))
        }
        KindBadge(nb.kind, Modifier.align(Alignment.TopStart).padding(8.dp))
      } else {
        // Notebook spine in the cover colour, with a stitched edge.
        Box(Modifier.fillMaxHeight().width(9.dp).background(Color(nb.cover)))
        Canvas(Modifier.fillMaxHeight().width(9.dp)) {
          var y = 6.dp.toPx()
          while (y < size.height) {
            drawRoundRect(Color.White.copy(alpha = 0.55f), Offset(size.width / 2 - 0.75.dp.toPx(), y), Size(1.5.dp.toPx(), 5.dp.toPx()), CornerRadius(1.dp.toPx()))
            y += 11.dp.toPx()
          }
        }
      }
      // A starred notebook wears a small gold star in its bottom corner; it pops in when starred.
      androidx.compose.animation.AnimatedVisibility(
        starred && !inTrash,
        modifier = Modifier.align(Alignment.BottomEnd).padding(8.dp),
        enter = fadeIn(tween(140)) + androidx.compose.animation.scaleIn(spring(dampingRatio = 0.5f, stiffness = 700f), initialScale = 0.6f),
        exit = fadeOut(tween(110)) + androidx.compose.animation.scaleOut(tween(110), targetScale = 0.85f),
      ) {
        Box(Modifier.size(26.dp).shadow(2.dp, CircleShape).clip(CircleShape).background(c.surface.copy(alpha = 0.92f)), contentAlignment = Alignment.Center) {
          Icon(Icons.Filled.Star, stringResource(R.string.starred), tint = STAR_GOLD, modifier = Modifier.size(16.dp))
        }
      }
      // While picking, a check circle in the corner: filled when picked.
      androidx.compose.animation.AnimatedVisibility(
        picking,
        modifier = Modifier.align(Alignment.TopEnd).padding(10.dp),
        enter = fadeIn(tween(160)) + androidx.compose.animation.scaleIn(tween(200, easing = com.tali.notes.ui.components.EaseOutStrong), initialScale = 0.7f),
        exit = fadeOut(tween(110)) + androidx.compose.animation.scaleOut(tween(110), targetScale = 0.85f),
      ) {
        val fill by androidx.compose.animation.animateColorAsState(if (picked) c.accent else Color.White.copy(alpha = 0.85f), tween(150), label = "pickFill")
        Box(
          Modifier.size(28.dp).shadow(3.dp, CircleShape).clip(CircleShape).background(fill).border(1.5.dp, if (picked) c.accent else c.inkFaint, CircleShape),
          contentAlignment = Alignment.Center,
        ) {
          if (picked) Icon(Icons.Outlined.Check, stringResource(R.string.picked), tint = Color.White, modifier = Modifier.size(18.dp))
        }
      }
      val beside = menuBeside()
      DropdownMenu(expanded = menu, onDismissRequest = { menu = false; moving = false }, offset = beside, shape = RoundedCornerShape(16.dp), containerColor = c.surface, modifier = Modifier.holdMenu(ring)) {
        if (!moving) {
          // Only buttons (the owner, 6 Dec 2026): name and cover colour are one *Edit* card.
          HoldMenuColumns(rows = 6, actions = {
          HoldMenuItem("nb1", ring, text = { Text(stringResource(R.string.select)) }, leadingIcon = { Icon(Icons.Outlined.CheckCircle, null) }, onClick = { menu = false; onPick() })
          HoldMenuItem("nb2", ring, 
            text = { Text(if (starred) stringResource(R.string.remove_star) else stringResource(R.string.star)) },
            leadingIcon = { Icon(if (starred) Icons.Filled.Star else Icons.Outlined.StarBorder, null) },
            onClick = { menu = false; onStar(!starred) },
          )
          HoldMenuItem("nb3", ring, text = { Text(stringResource(R.string.edit)) }, leadingIcon = { Icon(Icons.Outlined.Edit, null) }, onClick = { menu = false; onEdit() })
          }, side = {
          HoldMenuItem("nb4", ring, text = { Text(stringResource(R.string.duplicate)) }, leadingIcon = { Icon(Icons.Outlined.ContentCopy, null) }, onClick = { menu = false; onDuplicate() })
          HoldMenuItem("nb5", ring, 
            text = { Text(stringResource(R.string.move_to_folder)) },
            leadingIcon = { Icon(Icons.AutoMirrored.Outlined.DriveFileMove, null) },
            onClick = { moving = true },
          )
          HorizontalDivider(color = c.line)
          HoldMenuItem("nb6", ring, text = { Text(stringResource(R.string.delete), color = c.danger) }, leadingIcon = { Icon(com.tali.notes.ui.components.TaliIcons.Trash, null, tint = c.danger) }, onClick = { menu = false; onDelete() })
          })
        } else {
          Text(stringResource(R.string.move_to), style = MaterialTheme.typography.labelSmall, color = c.inkFaint, modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp))
          HoldMenuItem("nb7", ring, 
            text = { Text(stringResource(R.string.no_folder)) },
            leadingIcon = { Icon(com.tali.notes.ui.components.TaliIcons.AllNotebooks, null, tint = c.inkMuted) },
            onClick = { onMove(null); menu = false; moving = false },
          )
          folderTree(folders).forEach { (f, depth) ->
            HoldMenuItem("to-" + f.id, ring, 
              text = { Text(if (f.id == nb.folderId) stringResource(R.string.n_here, f.name) else f.name) },
              leadingIcon = { Icon(Icons.Outlined.Folder, null, tint = Color(f.color)) },
              onClick = { onMove(f.id); menu = false; moving = false },
              modifier = Modifier.padding(start = (depth * 18).dp),
            )
          }
          if (folders.isEmpty()) {
            Text(stringResource(R.string.no_folders_yet_add_one_from), style = MaterialTheme.typography.bodySmall, color = c.inkMuted, modifier = Modifier.padding(16.dp))
          }
        }
      }
    }
    Spacer(Modifier.height(10.dp))
    Text(nb.title, style = MaterialTheme.typography.titleMedium, color = c.ink, maxLines = 1, overflow = if (isConflictCopy(nb.title)) TextOverflow.MiddleEllipsis else TextOverflow.Ellipsis, modifier = Modifier.padding(start = 2.dp))
    val edited = (if (inTrash) stringResource(R.string.deleted) else stringResource(R.string.edited)) + relativeTime(if (inTrash) nb.deleted ?: nb.updated else nb.updated).replaceFirstChar { it.lowercase() }
    // A PDF, picture or scan says what it is first: "PDF · Edited 3 h ago".
    Text(if (document) stringResource(R.string.n_n_2, kindLabel(nb.kind), edited) else edited, style = MaterialTheme.typography.bodySmall, color = c.inkFaint, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(start = 2.dp))
  }
}

@Composable
private fun EmptyLibrary(onCreate: () -> Unit) {
  val c = Tali.colors
  Column(Modifier.fillMaxWidth().padding(top = 50.dp), horizontalAlignment = Alignment.CenterHorizontally) {
    Box(Modifier.size(320.dp, 190.dp), contentAlignment = Alignment.Center) {
    DriftingCloud(Modifier.align(Alignment.TopStart).offset(y = 6.dp), width = 96.dp, variant = 1, driftDp = 8f, burstable = true)
    DriftingCloud(Modifier.align(Alignment.BottomEnd).offset(y = (-4).dp), width = 110.dp, variant = 0, driftDp = 10f, periodMs = 12000, burstable = true)
    Sparkle(Modifier.align(Alignment.TopEnd).offset(x = (-30).dp, y = 18.dp), size = 12.dp, color = c.blue.copy(alpha = 0.6f))
    Box(Modifier.size(200.dp, 150.dp).clip(RoundedCornerShape(18.dp)).background(Brush.linearGradient(listOf(c.accentSoft, c.sky)), alpha = if (c.isDark) 0.15f else 1f).padding(14.dp)) {
      // Just the empty engineering page, ready to write on.
      PaperSwatch(PaperStyle.ENGINEERING, Modifier.fillMaxSize())
    }
    }
    Spacer(Modifier.height(20.dp))
    Text(stringResource(R.string.start_your_first_notebook), style = MaterialTheme.typography.headlineMedium, color = c.ink)
    Spacer(Modifier.height(8.dp))
    Text(stringResource(R.string.a4_pages_that_keep_coming_as), style = MaterialTheme.typography.bodyLarge, color = c.inkMuted)
    Spacer(Modifier.height(24.dp))
    PrimaryButton(stringResource(R.string.new_notebook), Icons.Outlined.Add, onClick = onCreate)
  }
}

@Composable
private fun EmptyStarred() {
  val c = Tali.colors
  Column(Modifier.fillMaxWidth().padding(top = 60.dp), horizontalAlignment = Alignment.CenterHorizontally) {
    Box(contentAlignment = Alignment.Center) {
      Icon(Icons.Outlined.StarBorder, null, tint = STAR_GOLD, modifier = Modifier.size(64.dp).offset(y = 18.dp))
      DriftingCloud(Modifier.offset(x = 34.dp, y = (-22).dp), width = 72.dp, variant = 2, driftDp = 6f)
    }
    Spacer(Modifier.height(16.dp))
    Text(stringResource(R.string.no_starred_notebooks_yet), style = MaterialTheme.typography.headlineMedium, color = c.ink)
    Spacer(Modifier.height(8.dp))
    Text(stringResource(R.string.hold_a_notebook_and_choose_star), style = MaterialTheme.typography.bodyLarge, color = c.inkMuted)
  }
}

private val STAR_GOLD = Color(0xFFF5B83D)

@Composable
private fun EmptyFolder(onCreate: () -> Unit, onNewFolder: () -> Unit) {
  val c = Tali.colors
  Column(Modifier.fillMaxWidth().padding(top = 60.dp), horizontalAlignment = Alignment.CenterHorizontally) {
    Box(contentAlignment = Alignment.Center) {
      Icon(Icons.Outlined.FolderOpen, null, tint = c.blue.copy(alpha = 0.6f), modifier = Modifier.size(64.dp).offset(y = 18.dp))
      DriftingCloud(Modifier.offset(x = 34.dp, y = (-22).dp), width = 72.dp, variant = 2, driftDp = 6f)
    }
    Spacer(Modifier.height(16.dp))
    Text(stringResource(R.string.this_folder_is_empty), style = MaterialTheme.typography.headlineMedium, color = c.ink)
    Spacer(Modifier.height(8.dp))
    Text(stringResource(R.string.create_a_notebook_here_or_move), style = MaterialTheme.typography.bodyLarge, color = c.inkMuted)
    Spacer(Modifier.height(24.dp))
    ButtonRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
      QuietButton(stringResource(R.string.folder_inside), onClick = onNewFolder)
      PrimaryButton(stringResource(R.string.new_notebook), Icons.Outlined.Add, onClick = onCreate)
    }
  }
}

// ---- Folders inside folders ----

/** A folder she is naming: made inside [parentId], or at the top level when it's null. */
private class NewFolderRequest(val parentId: String?)

/** "All notebooks › Civil ›" above a folder's name; each part goes back up to that level. */
@Composable
private fun Breadcrumb(path: List<Folder>, onSelect: (String?) -> Unit) {
  val c = Tali.colors
  Row(verticalAlignment = Alignment.CenterVertically) {
    val crumb: @Composable (String, String?) -> Unit = { label, id ->
      Text(
        label,
        style = MaterialTheme.typography.labelLarge,
        color = c.accent,
        maxLines = 1,
        overflow = TextOverflow.Ellipsis,
        modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { onSelect(id) }.padding(horizontal = 4.dp, vertical = 2.dp),
      )
      Icon(Icons.AutoMirrored.Outlined.KeyboardArrowRight, null, tint = c.inkFaint, modifier = Modifier.size(16.dp))
    }
    crumb(stringResource(R.string.all_notebooks), null)
    path.forEach { crumb(it.name, it.id) }
  }
}

@Composable
private fun FolderMenu(
  f: Folder,
  expanded: Boolean,
  onDismiss: () -> Unit,
  onNewFolder: () -> Unit,
  onEdit: () -> Unit,
  onMove: () -> Unit,
  onDelete: () -> Unit,
  /** Starts picking with this folder picked, as a notebook's hold menu does (where folders can be picked). */
  onSelect: (() -> Unit)? = null,
  offset: androidx.compose.ui.unit.DpOffset = androidx.compose.ui.unit.DpOffset(0.dp, 0.dp),
) {
  val c = Tali.colors
  val ring = rememberSlidingSelection()
  DropdownMenu(expanded = expanded, onDismissRequest = onDismiss, offset = offset, shape = RoundedCornerShape(16.dp), containerColor = c.surface, modifier = Modifier.holdMenu(ring)) {
    HoldMenuColumns(rows = if (onSelect != null) 5 else 4, actions = {
    if (onSelect != null) {
      HoldMenuItem("f1", ring, text = { Text(stringResource(R.string.select)) }, leadingIcon = { Icon(Icons.Outlined.CheckCircle, null) }, onClick = {
        onDismiss()
        onSelect()
      })
    }
    HoldMenuItem("f2", ring, text = { Text(stringResource(R.string.new_folder_inside)) }, leadingIcon = { Icon(Icons.Outlined.CreateNewFolder, null) }, onClick = {
      onDismiss()
      onNewFolder()
    })
    HoldMenuItem("f3", ring, text = { Text(stringResource(R.string.edit)) }, leadingIcon = { Icon(Icons.Outlined.Edit, null) }, onClick = {
      onDismiss()
      onEdit()
    })
    }, side = {
    HoldMenuItem("f4", ring, text = { Text(stringResource(R.string.move_to_2)) }, leadingIcon = { Icon(Icons.AutoMirrored.Outlined.DriveFileMove, null) }, onClick = {
      onDismiss()
      onMove()
    })
    HorizontalDivider(color = c.line)
    HoldMenuItem("f5", ring, text = { Text(stringResource(R.string.delete_folder), color = c.danger) }, leadingIcon = { Icon(com.tali.notes.ui.components.TaliIcons.Trash, null, tint = c.danger) }, onClick = {
      onDismiss()
      onDelete()
    })
    })
  }
}

/** A folder inside the open folder: its colour, name and what it holds. Hold for its menu. */
@Composable
private fun FolderTile(
  f: Folder,
  folders: List<Folder>,
  notebooks: List<NotebookMeta>,
  picking: Boolean = false,
  picked: Boolean = false,
  onPick: () -> Unit = {},
  onOpen: () -> Unit,
  onNewFolder: () -> Unit,
  onEdit: () -> Unit,
  onMove: () -> Unit,
  onDelete: () -> Unit,
) {
  val c = Tali.colors
  var menu by remember { mutableStateOf(false) }
  val interaction = remember { MutableInteractionSource() }
  val pressed by interaction.collectIsPressedAsState()
  val scale by animateFloatAsState(if (pressed) 0.97f else 1f, label = "press")
  // Picked, it lights up: an accent outline and a wash, nothing outside its shape. Nothing sits on the tile
  // itself, so its name and what it holds read just as before.
  // A card carried over it lights it up the same way.
  val hold = LocalLibraryHold.current
  val over = hold?.over == DropTarget.Folder(f.id)
  val lit by animateFloatAsState(if (picked || over) 1f else 0f, tween(180), label = "pickLit")
  // Held, with its menu open: the outline alone.
  val line by animateFloatAsState(if (picked || over || menu) 1f else 0f, tween(160), label = "heldLine")
  val fade by animateFloatAsState(if (hold?.item == HoldItem.Folder(f.id)) 0.35f else 1f, tween(160), label = "carried")
  val shape = RoundedCornerShape(18.dp)
  val tint = Color(f.color)
  val count = notebooks.count { it.folderId == f.id }
  val inner = folders.count { it.parentId == f.id }
  Box(Modifier.graphicsLayer { alpha = fade }.holdToCarry(if (picking) null else HoldItem.Folder(f.id), { menu }, { menu = false }).dropSpot(DropTarget.Folder(f.id), DropEdges.TILE, parentId = f.parentId?.takeIf { p -> folders.any { it.id == p } }, gap = 12.dp)) {
    Row(
      Modifier.scale(scale)
        .fillMaxWidth()
        .height(76.dp)
        .shadow(8.dp, shape, ambientColor = c.blue.copy(alpha = 0.13f), spotColor = c.accent.copy(alpha = 0.16f))
        .clip(shape)
        .background(c.surface)
        .background(Brush.horizontalGradient(listOf(tint.copy(alpha = 0.22f), tint.copy(alpha = 0.06f))))
        .background(c.accent.copy(alpha = 0.14f * lit))
        .border((1f + 2f * line).dp, androidx.compose.ui.graphics.lerp(c.line, c.accent, line), shape)
        .semantics { if (picking) this.selected = picked }
        .combinedClickable(interactionSource = interaction, indication = null, onClick = { if (picking) onPick() else onOpen() }, onLongClick = { if (picking) onPick() else menu = true })
        .padding(horizontal = 16.dp),
      verticalAlignment = Alignment.CenterVertically,
    ) {
      Icon(Icons.Outlined.Folder, null, tint = tint, modifier = Modifier.size(30.dp))
      Spacer(Modifier.width(12.dp))
      Column(Modifier.weight(1f)) {
        Text(f.name, style = MaterialTheme.typography.titleMedium, color = c.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text(
          listOfNotNull(
              if (count == 1) stringResource(R.string.t_1_notebook) else stringResource(R.string.n_notebooks, count),
              when (inner) {
                0 -> null
                1 -> stringResource(R.string.t_1_folder_2)
                else -> stringResource(R.string.n_folders_2, inner)
              },
            )
            .joinToString(" · "),
          style = MaterialTheme.typography.bodySmall,
          color = c.inkFaint,
        )
      }
    }
    FolderMenu(f, menu, { menu = false }, onNewFolder, onEdit, onMove, onDelete, onSelect = onPick, offset = menuBeside())
  }
}

@Composable
private fun NewFolderTile(onClick: () -> Unit) {
  val c = Tali.colors
  val shape = RoundedCornerShape(18.dp)
  Row(
    Modifier.fillMaxWidth()
      .height(76.dp)
      .clip(shape)
      .drawBehind {
        drawRoundRect(
          c.inkFaint.copy(alpha = 0.6f),
          cornerRadius = CornerRadius(18.dp.toPx()),
          style = Stroke(width = 1.5.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(8.dp.toPx(), 6.dp.toPx()))),
        )
      }
      .clickable(onClickLabel = stringResource(R.string.new_folder), onClick = onClick)
      .padding(horizontal = 16.dp),
    verticalAlignment = Alignment.CenterVertically,
  ) {
    Icon(Icons.Outlined.CreateNewFolder, null, tint = c.inkMuted, modifier = Modifier.size(26.dp))
    Spacer(Modifier.width(12.dp))
    Text(stringResource(R.string.new_folder), style = MaterialTheme.typography.titleSmall, color = c.inkMuted)
  }
}

/** Where a folder goes: the top level or any folder that isn't inside it. */
@Composable
private fun MoveFolderDialog(f: Folder, folders: List<Folder>, onDismiss: () -> Unit, onMove: (String?) -> Unit) {
  val c = Tali.colors
  val blocked = remember(f, folders) { descendants(folders, f.id) + f.id }
  DialogCard(onDismiss, width = 460) {
    Text(stringResource(R.string.move_n, f.name), style = MaterialTheme.typography.titleLarge, color = c.ink)
    Spacer(Modifier.height(12.dp))
    Column((if (LocalWholeCard.current) Modifier else Modifier.weight(1f, fill = false)).heightIn(max = 420.dp).verticalScroll(rememberScrollState())) {
      MoveTarget(stringResource(R.string.top_level), com.tali.notes.ui.components.TaliIcons.AllNotebooks, c.inkMuted, depth = 0, current = f.parentId == null) { onMove(null) }
      folderTree(folders).filter { it.first.id !in blocked }.forEach { (target, depth) ->
        MoveTarget(target.name, Icons.Outlined.Folder, Color(target.color), depth = depth + 1, current = target.id == f.parentId) { onMove(target.id) }
      }
    }
    Spacer(Modifier.height(16.dp))
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) { QuietButton(stringResource(R.string.cancel), onClick = onDismiss) }
  }
}

@Composable
private fun MoveTarget(label: String, icon: ImageVector, tint: Color, depth: Int, current: Boolean, onClick: () -> Unit) {
  val c = Tali.colors
  Row(
    Modifier.fillMaxWidth()
      .padding(start = (depth * 18).dp)
      .height(44.dp)
      .clip(RoundedCornerShape(12.dp))
      .clickable(enabled = !current, onClick = onClick)
      .padding(horizontal = 12.dp),
    verticalAlignment = Alignment.CenterVertically,
  ) {
    Icon(icon, null, tint = tint, modifier = Modifier.size(20.dp))
    Spacer(Modifier.width(12.dp))
    Text(label, style = MaterialTheme.typography.titleSmall, color = if (current) c.inkFaint else c.ink, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
    if (current) Text(stringResource(R.string.here_now), style = MaterialTheme.typography.labelMedium, color = c.inkFaint)
  }
}

/** Drawn at [scale] of its size from its top corner, taking up only that much height. */
private fun Modifier.shrunk(scale: () -> Float): Modifier =
  this.layout { measurable, constraints ->
    val p = measurable.measure(constraints)
    val s = scale()
    layout(p.width, (p.height * s).toInt()) {
      p.placeRelativeWithLayer(0, 0) {
        scaleX = s
        scaleY = s
        transformOrigin = androidx.compose.ui.graphics.TransformOrigin(if (layoutDirection == androidx.compose.ui.unit.LayoutDirection.Rtl) 1f else 0f, 0f)
      }
    }
  }

/** "3 selected", as big as the Select all button's words. */
@Composable
private fun PickedCount(count: Int, steady: Boolean = false) {
  val style = MaterialTheme.typography.labelLarge
  Box {
    // [steady]: as wide as two digits need, so the buttons beside it don't move as the count changes.
    if (steady) Text(stringResource(R.string.n_selected, 88), style = style, maxLines = 1, modifier = Modifier.graphicsLayer { alpha = 0f }.clearAndSetSemantics {})
    Text(if (count == 1) stringResource(R.string.t_1_selected) else stringResource(R.string.n_selected, count), style = style, color = Tali.colors.ink, maxLines = 1)
  }
}

/** The line under the title: [counts], or while picking (where it sits right above the buttons) how many are picked, and the date. */
@Composable
private fun PickedLine(picked: Int?, today: String, counts: @Composable () -> Unit) {
  val c = Tali.colors
  // What's fading out keeps its last number.
  var last by remember { mutableIntStateOf(0) }
  if (picked != null) last = picked
  androidx.compose.animation.AnimatedContent(
    targetState = picked != null,
    transitionSpec = { fadeIn(tween(200, delayMillis = 60)).togetherWith(fadeOut(tween(120))) },
    contentAlignment = Alignment.CenterStart,
    label = "pickedLine",
  ) { picking ->
    if (picking) Row(verticalAlignment = Alignment.CenterVertically) {
      PickedCount(last)
      Text("  ·  $today", style = MaterialTheme.typography.bodyLarge, color = c.inkMuted, maxLines = 1, overflow = TextOverflow.Ellipsis)
    } else counts()
  }
}

/**
 * In place of the search and + while picking, always on one line: Select all, then Move to folder,
 * Duplicate and Delete, and Done. How many are picked is here too when there's room ([showCount]);
 * otherwise it's by the date, just above.
 */
@Composable
private fun PickBar(
  count: Int,
  phone: Boolean,
  showCount: Boolean,
  allPicked: Boolean,
  folders: List<Folder>,
  canDuplicate: Boolean = true,
  onAll: () -> Unit,
  onMove: (String?) -> Unit,
  onDuplicate: () -> Unit,
  onDelete: () -> Unit,
  onDone: () -> Unit,
  /** A phone on its side: the buttons sit together at the end instead of spreading over the width. */
  sideways: Boolean = false,
) {
  val c = Tali.colors
  var moving by remember { mutableStateOf(false) }
  val spread = phone && !sideways
  val all = stringResource(R.string.select_all)
  val none = stringResource(R.string.select_none)
  val done = stringResource(R.string.done)
  val measurer = androidx.compose.ui.text.rememberTextMeasurer()
  val label = MaterialTheme.typography.labelLarge
  val density = androidx.compose.ui.platform.LocalDensity.current
  // On a phone everything is a little tighter; where the words still don't fit (some languages), Select all is an icon.
  val side = if (phone) 12.dp else 18.dp
  val gap = if (phone) 8.dp else 10.dp
  val tool = if (phone) 40.dp else com.tali.notes.ui.components.LocalToolButtonSize.current
  val words = remember(all, none, done, label, density) {
    fun w(s: String) = measurer.measure(s, label, maxLines = 1, softWrap = false).size.width
    with(density) { (maxOf(w(all), w(none)) + w(done)).toDp() }
  }
  var room by remember { mutableStateOf(androidx.compose.ui.unit.Dp.Infinity) }
  val short = phone && room < words + side * 2 + 32.dp + tool * 3 + 8.dp + gap * 2
  Row(
    Modifier.layout { m, k ->
      if (k.hasBoundedWidth) room = k.maxWidth.toDp()
      val p = m.measure(k)
      layout(p.width, p.height) { p.placeRelative(0, 0) }
    }.then(if (phone) Modifier.fillMaxWidth() else Modifier),
    verticalAlignment = Alignment.CenterVertically,
  ) {
    if (showCount) {
      PickedCount(count, steady = true)
      Spacer(Modifier.width(12.dp))
    }
    if (phone && sideways) Spacer(Modifier.weight(1f))
    if (short) Box(Modifier.clip(RoundedCornerShape(15.dp)).background(c.accentSoft)) {
      com.tali.notes.ui.components.ToolButton(if (allPicked) Icons.Outlined.Deselect else Icons.Outlined.SelectAll, if (allPicked) none else all, size = 46.dp, onClick = onAll)
    }
    else QuietButton(if (allPicked) none else all, side = side, orElse = if (allPicked) all else none, onClick = onAll)
    if (spread) Spacer(Modifier.weight(1f)) else Spacer(Modifier.width(gap))
    // The actions together in one frosted pill, so they read as a group on the sky.
    Row(
      Modifier.clip(RoundedCornerShape(16.dp)).background(c.surface.copy(alpha = 0.72f)).padding(horizontal = 4.dp),
      verticalAlignment = Alignment.CenterVertically,
    ) {
    Box {
      com.tali.notes.ui.components.ToolButton(Icons.AutoMirrored.Outlined.DriveFileMove, stringResource(R.string.move_to_folder), enabled = count > 0, size = tool) { moving = true }
      DropdownMenu(expanded = moving, onDismissRequest = { moving = false }, shape = RoundedCornerShape(16.dp), containerColor = c.surface) {
        Text(stringResource(R.string.move_to), style = MaterialTheme.typography.labelSmall, color = c.inkFaint, modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp))
        DropdownMenuItem(text = { Text(stringResource(R.string.no_folder)) }, leadingIcon = { Icon(com.tali.notes.ui.components.TaliIcons.AllNotebooks, null, tint = c.inkMuted) }, onClick = { moving = false; onMove(null) })
        folderTree(folders).forEach { (f, depth) ->
          DropdownMenuItem(
            text = { Text(f.name) },
            leadingIcon = { Icon(Icons.Outlined.Folder, null, tint = Color(f.color)) },
            onClick = { moving = false; onMove(f.id) },
            modifier = Modifier.padding(start = (depth * 18).dp),
          )
        }
      }
    }
    com.tali.notes.ui.components.ToolButton(Icons.Outlined.ContentCopy, stringResource(R.string.duplicate), enabled = count > 0 && canDuplicate, size = tool, onClick = onDuplicate)
    com.tali.notes.ui.components.ToolButton(com.tali.notes.ui.components.TaliIcons.Trash, stringResource(R.string.delete), enabled = count > 0, size = tool, onClick = onDelete)
    }
    if (spread) Spacer(Modifier.weight(1f)) else Spacer(Modifier.width(gap))
    PrimaryButton(done, side = if (phone) 16.dp else 20.dp, onClick = onDone)
  }
}

/** Which part of the day [hour] (0-23) is, as a greeting. */
internal fun greetingFor(hour: Int): String =
  when (hour) {
    in 5..11 -> tr(R.string.good_morning)
    in 12..16 -> tr(R.string.good_afternoon)
    in 17..20 -> tr(R.string.good_evening)
    else -> tr(R.string.good_night)
  }

/** "Good morning" by the tablet's clock, above the heading; it changes on its own as the day goes on. */
@Composable
private fun Greeting() {
  val c = Tali.colors
  var hour by remember { mutableIntStateOf(java.util.Calendar.getInstance().get(java.util.Calendar.HOUR_OF_DAY)) }
  LaunchedEffect(Unit) {
    while (true) {
      kotlinx.coroutines.delay(30_000)
      hour = java.util.Calendar.getInstance().get(java.util.Calendar.HOUR_OF_DAY)
    }
  }
  androidx.compose.animation.AnimatedContent(
    targetState = greetingFor(hour),
    transitionSpec = { fadeIn(tween(260)).togetherWith(fadeOut(tween(180))) },
    label = "greeting",
  ) { text ->
    Text(text, style = MaterialTheme.typography.titleMedium, color = c.accent)
  }
}

/** How far a PDF's, picture's or scan's corner is folded over on its library card. */
private val FOLD = 24.dp

/**
 * A card's outline with rounded corners, except the top one at the end (right, or left in Hebrew and
 * Arabic), which is cut off where the corner is folded over.
 */
private class DogEarShape(private val radius: androidx.compose.ui.unit.Dp, private val fold: androidx.compose.ui.unit.Dp) : androidx.compose.ui.graphics.Shape {
  override fun createOutline(size: Size, layoutDirection: androidx.compose.ui.unit.LayoutDirection, density: androidx.compose.ui.unit.Density): androidx.compose.ui.graphics.Outline {
    val r = with(density) { radius.toPx() }
    val f = with(density) { fold.toPx() }
    val w = size.width
    val h = size.height
    val path = androidx.compose.ui.graphics.Path().apply {
      moveTo(r, 0f)
      lineTo(w - f, 0f)
      lineTo(w, f)
      lineTo(w, h - r)
      quadraticTo(w, h, w - r, h)
      lineTo(r, h)
      quadraticTo(0f, h, 0f, h - r)
      lineTo(0f, r)
      quadraticTo(0f, 0f, r, 0f)
      close()
    }
    if (layoutDirection == androidx.compose.ui.unit.LayoutDirection.Rtl) {
      path.transform(androidx.compose.ui.graphics.Matrix().apply { scale(-1f, 1f); translate(-w, 0f) })
    }
    return androidx.compose.ui.graphics.Outline.Generic(path)
  }
}

/** "PDF", "Picture" or "Scan" with its icon, in its own colour on a frosted chip. */
@Composable
private fun KindBadge(kind: com.tali.notes.data.DocKind, modifier: Modifier = Modifier) {
  val c = Tali.colors
  val tint = kindTint(kind)
  Row(
    modifier.clip(RoundedCornerShape(10.dp)).background(c.surface.copy(alpha = 0.92f)).border(1.dp, tint.copy(alpha = 0.25f), RoundedCornerShape(10.dp)).padding(start = 6.dp, end = 8.dp, top = 3.dp, bottom = 3.dp),
    verticalAlignment = Alignment.CenterVertically,
  ) {
    Icon(kindIcon(kind), null, tint = tint, modifier = Modifier.size(14.dp))
    Spacer(Modifier.width(4.dp))
    Text(kindLabel(kind), style = MaterialTheme.typography.labelMedium, color = tint)
  }
}

/**
 * What the + menu is adding, floating at the bottom of the library: "Adding “Lecture 3”, page 4 of
 * 20…" with hopping dots, then "Added “Lecture 3”" with Open (or what went wrong). It rises in and
 * fades away by itself.
 */
@Composable
private fun AddingPill(adding: LibraryViewModel.Adding?, onOpen: (String) -> Unit, onDismiss: () -> Unit, onUndo: () -> Unit = {}, modifier: Modifier = Modifier) {
  val c = Tali.colors
  var last by remember { mutableStateOf(adding) }
  if (adding != null) last = adding
  androidx.compose.animation.AnimatedVisibility(
    adding != null,
    modifier = modifier,
    enter = fadeIn(tween(160)) + androidx.compose.animation.slideInVertically(tween(260, easing = com.tali.notes.ui.components.EaseOutStrong)) { it / 2 },
    exit = fadeOut(tween(160)),
  ) {
    val a = last ?: return@AnimatedVisibility
    if (a.undo != null) {
      // Something moved: the whole pill undoes it.
      Row(
        Modifier.widthIn(max = 560.dp)
          .cloudSurface(20.dp)
          .clip(RoundedCornerShape(20.dp))
          .clickable(onClickLabel = stringResource(R.string.tap_to_undo), onClick = onUndo)
          .padding(horizontal = 18.dp, vertical = 8.dp)
          .heightIn(min = 40.dp),
        verticalAlignment = Alignment.CenterVertically,
      ) {
        Icon(Icons.AutoMirrored.Outlined.DriveFileMove, null, tint = c.accent, modifier = Modifier.size(20.dp))
        Spacer(Modifier.width(10.dp))
        Column(Modifier.weight(1f, fill = false)) {
          com.tali.notes.ui.components.WorkingText(a.words, style = MaterialTheme.typography.labelLarge, color = c.ink, maxLines = 2)
          Text(stringResource(R.string.tap_to_undo), style = MaterialTheme.typography.labelMedium, color = c.inkFaint)
        }
      }
      return@AnimatedVisibility
    }
    Row(
      Modifier.widthIn(max = 560.dp).cloudSurface(20.dp).padding(start = 18.dp, end = 8.dp, top = 8.dp, bottom = 8.dp).heightIn(min = 40.dp),
      verticalAlignment = Alignment.CenterVertically,
    ) {
      Icon(
        if (a.failed) Icons.Outlined.ErrorOutline else if (a.conflict) Icons.Outlined.ContentCopy else if (a.busy) Icons.Outlined.Downloading else Icons.Outlined.CheckCircle,
        null,
        tint = if (a.failed) c.danger else c.accent,
        modifier = Modifier.size(20.dp),
      )
      Spacer(Modifier.width(10.dp))
      com.tali.notes.ui.components.WorkingText(a.words, style = MaterialTheme.typography.labelLarge, color = if (a.failed) c.danger else c.ink, maxLines = if (a.conflict) 7 else 2, modifier = Modifier.weight(1f, fill = false))
      Spacer(Modifier.width(8.dp))
      val id = a.added
      if (id != null) {
        QuietButton(stringResource(R.string.open)) { onOpen(id) }
      }
      if (id == null && !a.busy || a.conflict) {
        Box(Modifier.size(36.dp).clip(CircleShape).clickable(onClickLabel = stringResource(R.string.close), onClick = onDismiss), contentAlignment = Alignment.Center) {
          Icon(Icons.Outlined.Close, stringResource(R.string.close), tint = c.inkMuted, modifier = Modifier.size(18.dp))
        }
      } else if (id == null) {
        Spacer(Modifier.width(8.dp))
      }
    }
  }
}

/** Marks a folder's id among the picked notebooks' ids. */
private const val PICKED_FOLDER = "folder:"

/** Narrower than this (a phone): the folders become a drawer. */
internal const val PHONE_DP = 600

/**
 * Where a hold menu opens on a tablet: beside what was held (its top lined up with it), not over the
 * folders above or below it, so moving the held finger towards a folder carries the card there (it
 * slid onto the menu and chose a row instead, the owner, 6 Dec 2026). On a phone, as before. Call it
 * in the Box the menu is anchored to: an invisible sizer measures that Box.
 */
@Composable
internal fun androidx.compose.foundation.layout.BoxScope.menuBeside(): androidx.compose.ui.unit.DpOffset {
  // Beside the card (right, or left where the right has no room: the menu's own placement flips it),
  // so it never opens under the held finger. A phone held upright keeps it below or above the card:
  // beside, it wouldn't fit. (A phone on its side opened it over the card, under the finger.)
  val config = androidx.compose.ui.platform.LocalConfiguration.current
  val upright = config.smallestScreenWidthDp < PHONE_DP && config.screenHeightDp > config.screenWidthDp
  var size by remember { mutableStateOf(androidx.compose.ui.unit.IntSize.Zero) }
  Box(Modifier.matchParentSize().onSizeChanged { size = it })
  if (upright || size == androidx.compose.ui.unit.IntSize.Zero) return androidx.compose.ui.unit.DpOffset(0.dp, 0.dp)
  return with(LocalDensity.current) { androidx.compose.ui.unit.DpOffset(size.width.toDp() + 8.dp, -size.height.toDp()) }
}

/** A hold menu's rows ([rows] of them) in one column, or, when they wouldn't all fit the screen's
 *  height (a phone on its side), [actions] and [side] in two columns side by side, so the whole menu
 *  shows (it was cut off and scrolled). A menu is only buttons, so both columns read alike. */
@Composable
internal fun HoldMenuColumns(rows: Int, actions: @Composable () -> Unit, side: @Composable () -> Unit) {
  val height = androidx.compose.ui.platform.LocalConfiguration.current.screenHeightDp
  // A row is 48 dp; the menu keeps 48 dp from the screen's edges and the system bars take some more.
  if (rows * 48 + 24 <= height - 80) {
    Column { actions(); side() }
    return
  }
  Row(Modifier.height(androidx.compose.foundation.layout.IntrinsicSize.Min)) {
    Column(Modifier.width(220.dp)) { actions() }
    Box(Modifier.fillMaxHeight().padding(vertical = 8.dp).width(1.dp).background(Tali.colors.line))
    Column(Modifier.width(220.dp)) { side() }
  }
}

/** Under this height (dp, a phone on its side) the library's heading slides away as the notebooks scroll. */
internal const val SHORT_DP = 500

/** On a short screen, [content] scrolls (and, scrolling, slides the heading away first). */
@Composable
private fun ShortScroll(on: Boolean, content: @Composable () -> Unit) {
  if (on) Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState())) { content() } else content()
}

/**
 * The library's heading on a short screen: the notebooks' scrolling moves it up out of sight first
 * (and brings it back once they're at their top again), as a collapsing bar does.
 */
internal class CollapsingHeader : androidx.compose.ui.input.nestedscroll.NestedScrollConnection {
  var height by mutableIntStateOf(0)
  var offset by mutableFloatStateOf(0f)

  /** Slides the heading up until what starts [top] px down it is at the top (never down again). */
  suspend fun reveal(top: Float) {
    val to = (-top).coerceIn(-height.toFloat(), 0f)
    if (to >= offset) return
    androidx.compose.animation.core.animate(offset, to, animationSpec = androidx.compose.animation.core.tween(300, easing = com.tali.notes.ui.components.EaseOutStrong)) { v, _ -> offset = v }
  }

  override fun onPreScroll(available: Offset, source: androidx.compose.ui.input.nestedscroll.NestedScrollSource): Offset {
    if (available.y >= 0f) return Offset.Zero
    val to = (offset + available.y).coerceIn(-height.toFloat(), 0f)
    val used = to - offset
    offset = to
    return Offset(0f, used)
  }

  override fun onPostScroll(consumed: Offset, available: Offset, source: androidx.compose.ui.input.nestedscroll.NestedScrollSource): Offset {
    if (available.y <= 0f) return Offset.Zero
    val to = (offset + available.y).coerceIn(-height.toFloat(), 0f)
    val used = to - offset
    offset = to
    return Offset(0f, used)
  }
}

/** Lays the heading out [CollapsingHeader.offset] higher, taking only the room still showing; a drag on it moves it too. */
private fun Modifier.collapsing(on: Boolean, header: CollapsingHeader, skyTop: () -> Float): Modifier =
  if (!on) this else composed {
    val drag = androidx.compose.foundation.gestures.rememberScrollableState { d ->
      val to = (header.offset + d).coerceIn(-header.height.toFloat(), 0f)
      val used = to - header.offset
      header.offset = to
      used
    }
    this.scrollable(drag, androidx.compose.foundation.gestures.Orientation.Vertical)
      // Cut along the top only, so the clouds inside it reach the screen's sides. The cut starts at
      // the screen's top and comes down to the bars' edge as the heading slides away.
      .drawWithContent {
        val top = minOf(0f, -skyTop() - header.offset)
        clipRect(left = -1e5f, top = top, right = 1e5f, bottom = 1e5f) { this@drawWithContent.drawContent() }
      }
      .layout { measurable, constraints ->
        val p = measurable.measure(constraints.copy(maxHeight = androidx.compose.ui.unit.Constraints.Infinity))
        header.height = p.height
        val off = header.offset.coerceIn(-p.height.toFloat(), 0f).toInt()
        layout(p.width, p.height + off) { p.place(0, off) }
      }
  }

/**
 * The last few lists the library showed, so something that has just left (another device deleted it)
 * can be shown a moment longer in its old place while it puffs away.
 */
internal class SeenLists<T> {
  private val recent = ArrayDeque<List<T>>()
  private var held: List<T>? = null
  /** What the lists in [recent] and [held] are of. */
  private var shownKey: Any? = null
  private var pending: Set<String> = emptySet()
  private var arrivals: Set<String> = emptySet()
  private var arrivedAt = 0L
  /** Counts the syncs that changed this view, for the screen to puff away what left. */
  var releases = 0
    private set

  /**
   * What to show. While another device's changes are being merged ([hold]) the list stays as it was,
   * so nothing vanishes before the library knows why. When the merge is done, what left this view
   * (deleted or moved away elsewhere) stays in place until [takeDepartures] hands it to the screen's
   * mist, and what came in (added, moved here, brought back) [arrived], all in the same frame.
   *
   * [key] is what [live] is a list of (a folder, a search), never what she has just tapped: that can
   * be a frame ahead of the list. Taken for the new folder's, the old folder's list was held under
   * its heading for as long as the merge went on (Tali, 27 Dec 2026).
   */
  fun show(live: List<T>, ghosts: Set<String>, hold: Boolean, key: Any?, id: (T) -> String): List<T> {
    // She went elsewhere: what the last place showed has nothing to do with this one.
    if (key != shownKey) {
      shownKey = key
      recent.clear()
      held = null
      pending = emptySet()
    }
    if (hold && held == null) held = recent.lastOrNull() ?: live
    held?.let { before ->
      if (hold) return withGhosts(before, ghosts, id, record = false)
      val was = before.map(id).toSet()
      val now = live.map(id).toSet()
      arrivals = now - was
      arrivedAt = System.currentTimeMillis()
      pending = was - now
      if (pending.isNotEmpty()) releases++
      held = null
    }
    return withGhosts(live, ghosts + pending, id)
  }

  /** Came into this view with the last sync: it arrives on mist (only just now, not when scrolled back to). */
  fun arrived(id: String) = id in arrivals && System.currentTimeMillis() - arrivedAt < 1500

  /** What the last sync took out of this view, for the screen to keep as ghosts while they puff away. */
  fun takeDepartures(): Set<String> = pending.also { pending = emptySet() }

  fun withGhosts(live: List<T>, ghosts: Set<String>, id: (T) -> String, record: Boolean = true): List<T> {
    if (record && recent.lastOrNull() !== live) {
      recent.addLast(live)
      while (recent.size > 4) recent.removeFirst()
    }
    if (ghosts.isEmpty()) return live
    val here = live.map(id).toSet()
    val missing = ghosts - here
    if (missing.isEmpty()) return live
    val old = recent.lastOrNull { l -> l.any { id(it) in missing } } ?: return live
    val out = live.toMutableList()
    // Each goes back right after what was before it, so nothing changes places while it puffs away.
    old.forEachIndexed { i, item ->
      if (id(item) !in missing) return@forEachIndexed
      val after = (i - 1 downTo 0).firstNotNullOfOrNull { j -> out.indexOfFirst { id(it) == id(old[j]) }.takeIf { it >= 0 } }
      out.add(if (after == null) 0 else after + 1, item)
    }
    return out
  }
}
