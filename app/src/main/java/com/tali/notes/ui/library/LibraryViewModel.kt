package com.tali.notes.ui.library

import com.tali.notes.tr
import com.tali.notes.R
import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.tali.notes.data.COVER_COLORS
import com.tali.notes.data.Folder
import com.tali.notes.data.NotebookMeta
import com.tali.notes.talisApp
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

class LibraryViewModel(app: Application) : AndroidViewModel(app) {
  private val repo = app.talisApp.repository
  val settings = app.talisApp.settings.settings

  val query = MutableStateFlow("")

  /** null shows every notebook; otherwise the id of the open folder, [STARRED] or [TRASH]. */
  val selectedFolder = MutableStateFlow<String?>(null)

  /**
   * The places she opened before this one (folders, All notebooks, Starred, Recently deleted…), for
   * the system's Back (the owner, 6 Dec 2026): Back goes to where she was, like a browser. Places she
   * was sent out of (a folder deleted, Recently deleted emptied) are set straight, not remembered.
   */
  private val visited = ArrayDeque<String?>()
  val canGoBack = MutableStateFlow(false)

  /** Opens [place] (null = All notebooks), remembering where she was. */
  fun go(place: String?) {
    val now = selectedFolder.value
    if (place == now) return
    visited.addLast(now)
    while (visited.size > MAX_VISITED) visited.removeFirst()
    canGoBack.value = true
    selectedFolder.value = place
  }

  /** Back to the last place she was that's still there: true if there was one. */
  fun back(): Boolean {
    while (visited.isNotEmpty()) {
      val place = visited.removeLast()
      if (place != selectedFolder.value && placeExists(place)) {
        selectedFolder.value = place
        canGoBack.value = visited.isNotEmpty()
        return true
      }
    }
    canGoBack.value = false
    return false
  }

  private fun placeExists(place: String?): Boolean =
    when (place) {
      null, STARRED, ALL_FOLDERS -> true
      TRASH -> trash.value.isNotEmpty()
      else -> folders.value.any { it.id == place }
    }

  val folders: StateFlow<List<Folder>> = repo.folders

  val allNotebooks: StateFlow<List<NotebookMeta>> = repo.notebooks

  val trash: StateFlow<List<NotebookMeta>> = repo.trash

  /**
   * The notebooks of [place] (as [selectedFolder]) that match [query]. A list says what it's of: it can
   * reach the screen a frame after the folder she tapped does, and must not be taken for that folder's.
   */
  data class Listed(val place: String?, val query: String, val notebooks: List<NotebookMeta>)

  val notebooks: StateFlow<Listed> =
    combine(repo.notebooks, repo.trash, query, selectedFolder, settings) { list, trash, q, folder, s ->
        // Recently deleted stays in the order things were deleted; the rest follow her sort.
        val source =
          when (folder) {
            TRASH -> trash
            ALL_FOLDERS -> emptyList()
            STARRED -> sortNotebooks(list.filter { it.id in s.starredNotebooks }, s.librarySort, s.librarySortReversed, s.recentNotebooks)
            else -> sortNotebooks(list.filter { folder == null || it.folderId == folder }, s.librarySort, s.librarySortReversed, s.recentNotebooks)
          }
        Listed(folder, q, source.filter { q.isBlank() || it.title.contains(q.trim(), ignoreCase = true) })
      }
      .stateIn(viewModelScope, SharingStarted.Eagerly, Listed(null, "", emptyList()))

  fun thumbnailFile(id: String) = repo.thumbnailFile(id)

  /** Sorts the library by [sort]; choosing the sort already in use turns it the other way round. */
  fun sortBy(sort: com.tali.notes.data.LibrarySort) =
    getApplication<Application>().talisApp.settings.update { s ->
      if (s.librarySort == sort) s.copy(librarySortReversed = !s.librarySortReversed) else s.copy(librarySort = sort, librarySortReversed = false)
    }

  /**
   * What a new notebook is called when she leaves the name empty: "New notebook", or the next free
   * "New notebook 2" among the notebooks in the folder it goes into. (Her own names may repeat.)
   */
  fun freeNotebookName(folder: String? = folder()): String {
    return nextFreeName(com.tali.notes.english(R.string.new_notebook), repo.notebooks.value.filter { it.folderId == folder }.map { it.title })
  }

  /** The same for a new folder, among the folders beside it. */
  fun freeFolderName(parentId: String?): String = nextFreeName(com.tali.notes.english(R.string.new_folder), folders.value.filter { it.parentId == parentId }.map { it.name })

  fun create(n: NewNotebook, onCreated: (String) -> Unit) {
    viewModelScope.launch {
      val meta =
        repo.create(
          n.title.ifBlank { freeNotebookName(n.folderId) },
          n.paper,
          n.folderId,
          pages = if (n.paged) 1 else null,
          customPaper = n.customPaper,
          dark = n.dark,
          cover = n.cover,
          landscape = n.landscape,
        )
      // Made while looking at Starred: it's starred, so it shows there.
      if (selectedFolder.value == STARRED) setStarred(meta.id, true)
      // The next notebook starts the same way.
      getApplication<Application>().talisApp.settings.update { it.copy(defaultPaper = n.paper, defaultCustomPaper = n.customPaper, defaultPaged = n.paged, defaultLandscape = if (n.paged) n.landscape else it.defaultLandscape) }
      onCreated(meta.id)
    }
  }

  /** The cover the next notebook gets unless she picks another. */
  fun nextCover(): Int = COVER_COLORS[allNotebooks.value.size % COVER_COLORS.size]

  fun setThemeMode(mode: com.tali.notes.data.ThemeMode) = getApplication<Application>().talisApp.settings.update { it.copy(themeMode = mode) }

  fun setColorTheme(theme: com.tali.notes.theme.ColorTheme) = getApplication<Application>().talisApp.settings.update { it.copy(colorTheme = theme) }

  fun setMinimal(on: Boolean) = getApplication<Application>().talisApp.settings.update { it.copy(minimal = on) }

  fun addCustomPaper(paper: com.tali.notes.model.CustomPaper) = getApplication<Application>().talisApp.settings.update { it.copy(customPapers = it.customPapers + paper) }

  fun removeCustomPaper(paper: com.tali.notes.model.CustomPaper) =
    getApplication<Application>().talisApp.settings.update { s -> s.copy(customPapers = s.customPapers.filterNot { it.id == paper.id }, defaultCustomPaper = s.defaultCustomPaper?.takeIf { it != paper.id }) }

  suspend fun importImage(uri: android.net.Uri): String? = repo.importImage(uri)

  fun rename(id: String, title: String) = repo.rename(id, title.ifBlank { com.tali.notes.english(R.string.untitled) })

  fun setCover(id: String, color: Int) = repo.setCover(id, color)

  fun setStarred(id: String, on: Boolean) =
    getApplication<Application>().talisApp.settings.update { s -> s.copy(starredNotebooks = if (on) s.starredNotebooks + id else s.starredNotebooks - id) }

  fun delete(id: String) = repo.delete(id)

  fun restoreFromTrash(id: String) = repo.restoreFromTrash(id)

  /** "“Lecture 3” restored", for a moment at the bottom of the library. */
  fun restored(title: String) {
    adding.value = Adding(com.tali.notes.later(R.string.n_restored, title), busy = false)
    finishSoon()
  }

  fun deleteForever(id: String) = repo.deleteForever(id)

  fun emptyTrash() {
    selectedFolder.value = null
    repo.emptyTrash()
  }

  companion object {
    /** The "folder" id that shows Recently deleted. */
    private const val MAX_VISITED = 40
    const val TRASH = "trash"

    /** The "folder" id that shows the starred notebooks. */
    const val STARRED = "starred"

    /** The "folder" id that shows every top-level folder as tiles, like a folder holding them all. */
    const val ALL_FOLDERS = "all-folders"
  }

  /** What the + menu is adding, shown in a pill at the bottom of the library: words (`later`), and whether it went wrong. */
  data class Adding(val words: String, val busy: Boolean, val failed: Boolean = false, val added: String? = null, val undo: (() -> Unit)? = null, val conflict: Boolean = false)

  /** Versions kept because a notebook was changed on two devices, until she has seen the message. */
  val conflicts = repo.conflicts

  fun conflictsSeen() = repo.conflictsSeen()

  val adding = MutableStateFlow<Adding?>(null)
  private var addingJob: kotlinx.coroutines.Job? = null

  /**
   * Files picked with + › File: each PDF becomes a PDF of its own, pictures picked together one
   * Picture item. They're made one after another, with progress in [adding].
   */
  fun addFiles(uris: List<android.net.Uri>) {
    // No folders: nothing to choose.
    if (folders.value.isEmpty()) addFiles(uris, null) else toPlace.value = ToPlace(uris)
  }

  /** What's picked or photographed and waits for her to choose its folder. [pictures]: from Photo or the camera; [taken]: just taken, so it's nowhere else yet. */
  data class ToPlace(val uris: List<android.net.Uri>, val pictures: Boolean = false, val taken: Boolean = false)

  val toPlace = MutableStateFlow<ToPlace?>(null)

  /** The folder is chosen: adds what was waiting. */
  fun place(what: ToPlace, folder: String?) {
    toPlace.value = null
    if (what.pictures) addPhotos(what.uris, folder) else addFiles(what.uris, folder)
  }

  /** A picked file's name without its ending, for the card that asks where it goes. */
  fun nameOf(uri: android.net.Uri): String? = com.tali.notes.Incoming.nameOf(getApplication<Application>(), uri)?.substringBeforeLast('.')?.takeIf { it.isNotBlank() }

  fun addFiles(uris: List<android.net.Uri>, folder: String?) {
    val app = getApplication<Application>().talisApp
    val pdfs = uris.filter { com.tali.notes.Incoming.kindOf(app, it) == com.tali.notes.Incoming.Kind.PDF }
    val pictures = uris.filter { com.tali.notes.Incoming.kindOf(app, it) == com.tali.notes.Incoming.Kind.IMAGE }
    val decks = uris.filter { com.tali.notes.Incoming.kindOf(app, it) == com.tali.notes.Incoming.Kind.SLIDES }
    if (pdfs.isEmpty() && pictures.isEmpty() && decks.isEmpty()) {
      adding.value = Adding(com.tali.notes.later(R.string.only_pdfs_and_pictures_can_be_added), busy = false, failed = true)
      finishSoon()
      return
    }
    run {
      var last: NotebookMeta? = null
      for (uri in pdfs) {
        val name = com.tali.notes.Incoming.nameOf(app, uri)?.substringBeforeLast('.') ?: "PDF"
        adding.value = Adding(com.tali.notes.later(R.string.adding_n, name), busy = true)
        last =
          try {
            com.tali.notes.Imports.pdf(app, uri, folder) { done, total -> adding.value = Adding(com.tali.notes.later(R.string.adding_n_page_n_of_n, name, done, total), busy = true) }
          } catch (e: com.tali.notes.data.NotesRepository.PdfImportException) {
            adding.value = Adding(e.message.orEmpty(), busy = false, failed = true)
            if (pdfs.size == 1 && pictures.isEmpty()) return@run null
            continue
          }
      }
      for (uri in decks) {
        val name = com.tali.notes.Incoming.nameOf(app, uri)?.substringBeforeLast('.') ?: com.tali.notes.english(R.string.slides)
        adding.value = Adding(com.tali.notes.later(R.string.adding_n, name), busy = true)
        last =
          try {
            com.tali.notes.Imports.slides(app, uri, folder) { done, total -> adding.value = Adding(com.tali.notes.later(R.string.adding_n_slide_n_of_n, name, done, total), busy = true) }
          } catch (e: com.tali.notes.data.NotesRepository.PdfImportException) {
            adding.value = Adding(e.message.orEmpty(), busy = false, failed = true)
            if (decks.size == 1 && pdfs.isEmpty() && pictures.isEmpty()) return@run null
            continue
          }
      }
      if (pictures.isNotEmpty()) {
        adding.value = Adding(com.tali.notes.later(R.string.adding_pictures), busy = true)
        last = com.tali.notes.Imports.pictures(app, pictures, folder) ?: last
      }
      last
    }
  }

  /** Pictures from + › Photo or the camera ([taken]), once she has said which folder. */
  fun addPhotos(uris: List<android.net.Uri>, taken: Boolean) {
    if (uris.isEmpty()) return
    if (folders.value.isEmpty()) addPhotos(uris, null) else toPlace.value = ToPlace(uris, pictures = true, taken = taken)
  }

  /** One Picture item, a picture on each page. */
  private fun addPhotos(uris: List<android.net.Uri>, folder: String?) {
    val app = getApplication<Application>().talisApp
    if (uris.isEmpty()) return
    run {
      adding.value = Adding(com.tali.notes.later(R.string.adding_pictures), busy = true)
      com.tali.notes.Imports.pictures(app, uris, folder)
    }
  }

  /** A message with "Tap to undo" (a card carried to a folder), gone after a few seconds; never over a job's progress. */
  fun offerUndo(words: String, undo: () -> Unit) {
    if (adding.value?.busy == true) return
    val shown = Adding(words, busy = false, undo = undo)
    adding.value = shown
    viewModelScope.launch {
      kotlinx.coroutines.delay(5000)
      if (adding.value === shown) adding.value = null
    }
  }

  /** The pill's "Tap to undo" was tapped: undoes it, once. */
  fun undoAdding() {
    val undo = adding.value?.undo ?: return
    adding.value = null
    undo()
  }

  fun dismissAdding() {
    adding.value = null
  }

  /** The folder open in the library (none in All notebooks, Starred and the like): where a new notebook starts out. */
  fun folder(): String? = selectedFolder.value?.takeIf { it != TRASH && it != STARRED && it != ALL_FOLDERS }

  /** Runs one adding job at a time; [block] returns what was made (for "Added …" and Open), or null. */
  private fun run(block: suspend () -> NotebookMeta?) {
    if (addingJob?.isActive == true) return
    addingJob =
      viewModelScope.launch {
        val made =
          try {
            block()
          } catch (t: Throwable) {
            if (t is kotlinx.coroutines.CancellationException) throw t
            com.tali.notes.CrashLog.recovered(getApplication(), t)
            adding.value = Adding(com.tali.notes.later(R.string.that_didn_t_work_try_again), busy = false, failed = true)
            null
          }
        if (made != null) adding.value = Adding(com.tali.notes.later(R.string.added_n, made.title), busy = false, added = made.id)
        else if (adding.value?.busy == true) adding.value = Adding(com.tali.notes.later(R.string.that_didn_t_work_try_again), busy = false, failed = true)
        finishSoon()
      }
  }

  /**
   * Drive's catch-up brought in what another device changed: say so for a moment ("Up to date with
   * Google Drive: 2 updated, 1 deleted"). Folders and notebooks deleted count together.
   */
  fun broughtFromDrive(news: com.tali.notes.data.NotesRepository.MergeResult) {
    val deleted = news.trashed.size + news.goneFolders.size
    val parts = listOfNotNull(
      news.updated.takeIf { it > 0 }?.let { com.tali.notes.tr(R.string.sync_n_updated, it) },
      deleted.takeIf { it > 0 }?.let { com.tali.notes.tr(R.string.sync_n_deleted, it) },
      news.restored.size.takeIf { it > 0 }?.let { com.tali.notes.tr(R.string.sync_n_brought_back, it) },
      (news.foldersChanged - news.goneFolders).size.takeIf { it > 0 }?.let { com.tali.notes.tr(R.string.sync_n_folders_changed, it) },
    )
    if (parts.isEmpty()) return
    adding.value = Adding(com.tali.notes.later(R.string.up_to_date_with_drive_s, parts.joinToString(", ")), busy = false)
    finishSoon()
  }

  /** Says how something she walked away from ended, for a moment. */
  fun say(words: String, failed: Boolean) {
    if (adding.value?.busy == true) return
    adding.value = Adding(words, busy = false, failed = failed)
    finishSoon()
  }

  private fun finishSoon() {
    val shown = adding.value
    viewModelScope.launch {
      kotlinx.coroutines.delay(if (shown?.added != null) 9000 else if (shown?.busy == false && !shown.failed) 3500 else 6000)
      if (adding.value == shown) adding.value = null
    }
  }

  fun duplicate(id: String) {
    viewModelScope.launch { repo.duplicate(id) }
  }

  fun moveToFolder(id: String, folderId: String?) = repo.moveToFolder(id, folderId)

  /**
   * Makes a folder inside [parentId] (or at the top level). A top-level folder opens straight away;
   * one made inside a folder appears among that folder's folders, so she can make several.
   */
  fun createFolder(name: String, parentId: String? = null, chosen: Int? = null) {
    viewModelScope.launch {
      val color = chosen ?: parentId?.let { p -> folders.value.firstOrNull { it.id == p }?.color } ?: COVER_COLORS[folders.value.size % COVER_COLORS.size]
      val folder = repo.createFolder(name.ifBlank { freeFolderName(parentId) }, color, parentId)
      if (parentId == null) go(folder.id)
    }
  }

  /** The colour a new folder in [parentId] starts with: its parent's, or the next cover colour. */
  fun nextFolderColor(parentId: String?): Int = parentId?.let { p -> folders.value.firstOrNull { it.id == p }?.color } ?: COVER_COLORS[folders.value.size % COVER_COLORS.size]

  /** Moves a folder into [parentId] (at [index] among the folders there, else after them); a folder
   *  can't go inside itself or one of its own folders. */
  fun moveFolder(id: String, parentId: String?, index: Int? = null) {
    if (parentId != null && (parentId == id || parentId in descendants(folders.value, id))) return
    repo.moveFolder(id, parentId, index)
  }

  fun renameFolder(id: String, name: String) = repo.renameFolder(id, name.ifBlank { tr(R.string.folder) })

  fun recolorFolder(id: String, color: Int) = repo.recolorFolder(id, color)

  fun deleteFolder(id: String) {
    if (selectedFolder.value == id || selectedFolder.value in descendants(folders.value, id)) selectedFolder.value = folders.value.firstOrNull { it.id == id }?.parentId
    repo.deleteFolder(id)
  }
}

/** Folders in tree order (each followed by its own folders), with how deep each one sits. */
fun folderTree(folders: List<Folder>): List<Pair<Folder, Int>> {
  val children = folders.groupBy { f -> f.parentId?.takeIf { p -> folders.any { it.id == p } } }
  val out = ArrayList<Pair<Folder, Int>>(folders.size)
  val seen = HashSet<String>()
  fun walk(parent: String?, depth: Int) {
    children[parent].orEmpty().forEach { f ->
      if (seen.add(f.id)) {
        out += f to depth
        walk(f.id, depth + 1)
      }
    }
  }
  walk(null, 0)
  return out
}

/** Ids of every folder inside [id], at any depth. */
fun descendants(folders: List<Folder>, id: String): Set<String> {
  val out = LinkedHashSet<String>()
  var frontier = listOf(id)
  while (frontier.isNotEmpty()) {
    frontier = folders.filter { it.parentId in frontier && out.add(it.id) }.map { it.id }
  }
  return out
}

/** The folders from the top level down to [id], [id] included. */
fun folderPath(folders: List<Folder>, id: String?): List<Folder> {
  val out = ArrayList<Folder>()
  var cur = folders.firstOrNull { it.id == id }
  while (cur != null && out.none { it.id == cur.id }) {
    out.add(0, cur)
    cur = folders.firstOrNull { it.id == cur.parentId }
  }
  return out
}

/** [base] if no name in [taken] is it (ignoring case and spaces at the ends), else "[base] 2", "[base] 3"… */
internal fun nextFreeName(base: String, taken: Collection<String>): String = com.tali.notes.data.numberedName(base, taken)

/** Notebooks in [sort] order: newest first (A to Z for names), or the other way round when [reversed]. */
internal fun sortNotebooks(list: List<NotebookMeta>, sort: com.tali.notes.data.LibrarySort, reversed: Boolean, opened: List<String>): List<NotebookMeta> {
  val base =
    when (sort) {
      com.tali.notes.data.LibrarySort.EDITED -> list.sortedByDescending { it.updated }
      com.tali.notes.data.LibrarySort.CREATED -> list.sortedByDescending { it.created }
      // Ones she hasn't opened since this was kept come after, newest edited first.
      com.tali.notes.data.LibrarySort.OPENED -> {
        val rank = opened.withIndex().associate { it.value to it.index }
        list.sortedWith(compareBy<NotebookMeta> { rank[it.id] ?: Int.MAX_VALUE }.thenByDescending { it.updated })
      }
      com.tali.notes.data.LibrarySort.NAME -> list.sortedWith { a, b -> naturalCompare(a.title, b.title) }
    }
  return if (reversed) base.reversed() else base
}

/** Compares names the way people read them: ignoring case, and "Notebook 2" before "Notebook 10". */
internal fun naturalCompare(a: String, b: String): Int {
  val chunk = Regex("\\d+|\\D+")
  val x = chunk.findAll(a.trim().lowercase()).map { it.value }.toList()
  val y = chunk.findAll(b.trim().lowercase()).map { it.value }.toList()
  for (i in 0 until minOf(x.size, y.size)) {
    val p = x[i]
    val q = y[i]
    val c =
      if (p[0].isDigit() && q[0].isDigit()) p.trimStart('0').length.compareTo(q.trimStart('0').length).takeIf { it != 0 } ?: p.trimStart('0').compareTo(q.trimStart('0'))
      else p.compareTo(q)
    if (c != 0) return c
  }
  return x.size.compareTo(y.size)
}
