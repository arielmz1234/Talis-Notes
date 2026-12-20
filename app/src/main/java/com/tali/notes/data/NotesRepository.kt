package com.tali.notes.data

import com.tali.notes.tr
import com.tali.notes.R
import android.content.ContentValues
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import androidx.exifinterface.media.ExifInterface
import com.tali.notes.canvas.Change
import com.tali.notes.model.CanvasItem
import com.tali.notes.model.CustomPaper
import com.tali.notes.model.PaperStyle
import java.io.File
import java.util.UUID
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable

/** Where the camera was looking: world point at the screen's top-left, and zoom (1 = 100%). */
@Serializable data class Viewport(val x: Float = 0f, val y: Float = 0f, val zoom: Float = 1f)

data class NotebookMeta(
  val id: String,
  val title: String,
  val created: Long,
  val updated: Long,
  val cover: Int,
  val paper: PaperStyle,
  val viewport: Viewport?,
  /** Bumped whenever the preview image is regenerated, so the library reloads it. */
  val thumbVersion: Long,
  val folderId: String?,
  /** When she deleted it; deleted notebooks wait in Recently deleted for [TRASH_DAYS] days. */
  val deleted: Long? = null,
  /** How many A4 pages it has, or null for an endless canvas. */
  val pages: Int? = null,
  /** Dark paper: a black page with the ink colours flipped to light ones. */
  val dark: Boolean = false,
  /** Its A4 pages lie on their side (chosen when it was made). */
  val landscape: Boolean = false,
  /** One of her own paper backgrounds ([CustomPaper.id]), used instead of [paper] when set. */
  val customPaper: String? = null,
  /**
   * A PDF opened from another app that she's looking at but hasn't saved: not in the library,
   * Quick open or backups until she taps Save.
   */
  val draft: Boolean = false,
  /** A notebook she started, or a PDF, picture or scan she added (shown as one in the library). */
  val kind: DocKind = DocKind.NOTEBOOK,
  /** Its pages' shape (width over height) when they aren't A4: a PDF or picture added on its own. */
  val pageAspect: Float? = null,
)

/**
 * What an item in the library is. Underneath they're all the same (pages she can write on); the
 * library shows each as what it is, so a PDF reads as a PDF, not as a notebook.
 */
enum class DocKind {
  NOTEBOOK,
  PDF,
  PICTURE,
  SCAN,

  /** A PowerPoint presentation (.pptx), each slide a page. */
  SLIDES;

  /** As stored in `notebooks.kind` (NULL for a notebook, so every older one is one). */
  val stored: String?
    get() = if (this == NOTEBOOK) null else name.lowercase()

  companion object {
    fun of(stored: String?): DocKind = entries.firstOrNull { it.stored == stored } ?: NOTEBOOK
  }
}

/** A folder; [parentId] is the folder it sits in, or null at the top level. */
data class Folder(val id: String, val name: String, val color: Int, val position: Int, val parentId: String? = null)

/**
 * Every colour offered for covers and folders: the soft theme ones first, then bold ones that
 * stand out on a shelf (red, orange, yellow, green, teal, navy, brown, grey, black).
 */
val PICK_COLORS: List<Int> by lazy {
  COVER_COLORS + listOf(0xFFE53935, 0xFFFB8C00, 0xFFFDD835, 0xFF43A047, 0xFF00897B, 0xFF00ACC1, 0xFF1E3A8A, 0xFF795548, 0xFF757575, 0xFF212121).map { it.toInt() }
}

/** Cover colours that sit with the lilac and sky theme: lavender, sky, orchid, blue, rose, mint, plum. */
val COVER_COLORS =
  listOf(0xFF9B7BE0, 0xFF7FB5F0, 0xFFC78FD9, 0xFF4F7BE8, 0xFFE59BB8, 0xFF7DC4B2, 0xFF5E4B8B).map { it.toInt() }

@OptIn(ExperimentalCoroutinesApi::class)
class NotesRepository(private val context: Context) {
  private val db = NotesDb(context)

  /**
   * Folders deleted on this device, never brought back by a merge (Drive's catch-up, a restore):
   * every notebook file and settings file on Drive carries the folders as they were, and another
   * device (her phone) still has them, so a deleted folder kept coming back (Tali, 9 Dec 2026).
   */
  private val goneFolders = context.getSharedPreferences("deleted_folders", Context.MODE_PRIVATE)

  private fun deletedFolderIds(): Set<String> = goneFolders.all.keys

  /** Folders deleted on this device, and when (written into the settings backup for other devices). */
  fun goneFolders(): Map<String, Long> = goneFolders.all.mapValues { (it.value as? Long) ?: 0L }

  /** Every database write goes through one thread so edits land in order. */
  private val writer = Dispatchers.IO.limitedParallelism(1)
  private val scope = CoroutineScope(SupervisorJob() + writer)

  private val _notebooks = MutableStateFlow<List<NotebookMeta>>(emptyList())
  val notebooks: StateFlow<List<NotebookMeta>> = _notebooks.asStateFlow()

  private val _drafts = MutableStateFlow<List<NotebookMeta>>(emptyList())

  /** PDFs opened from another app that she hasn't saved yet (see [NotebookMeta.draft]). */
  val drafts: StateFlow<List<NotebookMeta>> = _drafts.asStateFlow()

  private val _trash = MutableStateFlow<List<NotebookMeta>>(emptyList())

  /** Recently deleted notebooks, newest first. */
  val trash: StateFlow<List<NotebookMeta>> = _trash.asStateFlow()

  private val _folders = MutableStateFlow<List<Folder>>(emptyList())
  val folders: StateFlow<List<Folder>> = _folders.asStateFlow()

  /** Increments on every saved edit; the backup worker watches it. */
  private val _revision = MutableStateFlow(0L)
  val revision: StateFlow<Long> = _revision.asStateFlow()

  val imagesDir = File(context.filesDir, "images").apply { mkdirs() }
  val thumbsDir = File(context.filesDir, "thumbs").apply { mkdirs() }

  /** Voice memo recordings (one .m4a each). */
  val audioDir = File(context.filesDir, "audio").apply { mkdirs() }

  /** Pictures and PDF pages, loaded as they come into view. */
  val images = ImageStore(imagesDir)
  val databaseFile: File
    get() = context.getDatabasePath("notes.db")

  /** True once the notebooks have been read from storage the first time (until then the lists are just empty). */
  val loaded = MutableStateFlow(false)

  init {
    scope.launch {
      sweepDrafts()
      separateNames()
      reload()
      loaded.value = true
      purgeTrash()
    }
  }

  /** Reads the lists again (an edit on a page changes its notebook's time without refreshing them). */
  suspend fun refresh() = withContext(writer) { reload() }

  private fun reload() {
    val list = mutableListOf<NotebookMeta>()
    db.readableDatabase.rawQuery("SELECT id,title,created,updated,cover,paper,viewport,thumb,folder_id,deleted,pages,dark,landscape,draft,kind,page_aspect FROM notebooks ORDER BY updated DESC", null).use { c ->
      while (c.moveToNext()) {
        list +=
          NotebookMeta(
            id = c.getString(0),
            title = c.getString(1),
            created = c.getLong(2),
            updated = c.getLong(3),
            cover = c.getInt(4),
            paper = c.getString(5).let { p -> if (p.startsWith(CustomPaper.PREFIX)) PaperStyle.BLANK else runCatching { PaperStyle.valueOf(p) }.getOrDefault(PaperStyle.DOTS) },
            viewport = c.getString(6)?.let { runCatching { ItemCodec.json.decodeFromString(Viewport.serializer(), it) }.getOrNull() },
            thumbVersion = c.getLong(7),
            folderId = if (c.isNull(8)) null else c.getString(8),
            deleted = if (c.isNull(9)) null else c.getLong(9),
            pages = if (c.isNull(10)) null else c.getInt(10),
            dark = c.getInt(11) != 0,
            landscape = c.getInt(12) != 0,
            customPaper = c.getString(5).takeIf { it.startsWith(CustomPaper.PREFIX) }?.removePrefix(CustomPaper.PREFIX),
            draft = c.getInt(13) != 0,
            kind = DocKind.of(c.getString(14)),
            pageAspect = if (c.isNull(15)) null else c.getFloat(15),
          )
      }
    }
    val folders = mutableListOf<Folder>()
    db.readableDatabase.rawQuery("SELECT id,name,color,position,parent_id FROM folders ORDER BY position, created", null).use { c ->
      while (c.moveToNext()) folders += Folder(c.getString(0), c.getString(1), c.getInt(2), c.getInt(3), if (c.isNull(4)) null else c.getString(4))
    }
    _folders.value = folders
    _notebooks.value = list.filter { it.deleted == null && !it.draft }
    _drafts.value = list.filter { it.deleted == null && it.draft }
    _trash.value = list.filter { it.deleted != null }.sortedByDescending { it.deleted }
  }

  /** New notebooks start as one A4 page; scrolling past the last page adds another. */
  suspend fun create(
    title: String,
    paper: PaperStyle,
    folderId: String? = null,
    pages: Int? = 1,
    customPaper: String? = null,
    dark: Boolean = false,
    cover: Int? = null,
    landscape: Boolean = false,
    draft: Boolean = false,
    kind: DocKind = DocKind.NOTEBOOK,
    pageAspect: Float? = null,
  ): NotebookMeta =
    withContext(writer) {
      val now = System.currentTimeMillis()
      val id = UUID.randomUUID().toString()
      val cover = cover ?: COVER_COLORS[(_notebooks.value.size) % COVER_COLORS.size]
      // No two notebooks in one place share a name (a PDF only being looked at gets one when saved).
      val title = if (draft) title else freeTitle(title, folderId, except = null)
      db.writableDatabase.insertOrThrow(
        "notebooks",
        null,
        ContentValues().apply {
          put("id", id)
          put("title", title)
          put("created", now)
          put("updated", now)
          put("cover", cover)
          put("paper", customPaper?.let { CustomPaper.PREFIX + it } ?: paper.name)
          put("folder_id", folderId)
          put("pages", pages)
          put("dark", if (dark) 1 else 0)
          put("landscape", if (landscape) 1 else 0)
          put("draft", if (draft) 1 else 0)
          put("kind", kind.stored)
          put("page_aspect", pageAspect)
        },
      )
      reload()
      (_notebooks.value + _drafts.value).first { it.id == id }
    }

  fun rename(id: String, title: String) = renamed(id, title, draft = null)

  /** A PDF she was only looking at becomes one of her notebooks, called [title]. */
  fun saveDraft(id: String, title: String) = renamed(id, title, draft = false)

  /** Gives a notebook [title], numbered if another notebook in the same place has it. */
  private fun renamed(id: String, title: String, draft: Boolean?) {
    scope.launch {
      val name = freeTitle(title, folderOf(id), except = id)
      db.writableDatabase.update(
        "notebooks",
        ContentValues().apply {
          put("title", name)
          if (draft != null) put("draft", if (draft) 1 else 0)
          put("updated", System.currentTimeMillis())
        },
        "id=?",
        arrayOf(id),
      )
      reload()
      _revision.value++
    }
  }

  private fun folderOf(id: String): String? =
    db.readableDatabase.rawQuery("SELECT folder_id FROM notebooks WHERE id=?", arrayOf(id)).use { c -> if (c.moveToFirst() && !c.isNull(0)) c.getString(0) else null }

  /**
   * [title], or the next free "[title] (1)", "(2)"… among the notebooks in [folderId] (null: the
   * ones in no folder, under All notebooks), leaving out [except] (the one being named). Notebooks
   * in Recently deleted and PDFs only being looked at don't count. Case doesn't matter.
   */
  private fun freeTitle(title: String, folderId: String?, except: String?): String {
    val taken =
      db.readableDatabase.rawQuery("SELECT title FROM notebooks WHERE deleted IS NULL AND draft = 0 AND IFNULL(folder_id, '') = ? AND id != ?", arrayOf(folderId ?: "", except ?: "")).use { c ->
        buildList { while (c.moveToNext()) add(c.getString(0)) }
      }
    return numberedName(title, taken)
  }

  /** A duplicate's name: "Lecture 3 (copy)", then "(copy 2)"… among the notebooks in [folderId]. */
  private fun copyTitle(title: String, folderId: String?): String {
    val taken =
      db.readableDatabase.rawQuery("SELECT title FROM notebooks WHERE deleted IS NULL AND draft = 0 AND IFNULL(folder_id, '') = ?", arrayOf(folderId ?: "")).use { c ->
        buildList { while (c.moveToNext()) add(c.getString(0)) }
      }
    return copyName(title, taken)
  }

  /** The same for a folder among the folders beside it, in [parentId]. */
  private fun freeFolderName(name: String, parentId: String?, except: String?): String {
    val taken =
      db.readableDatabase.rawQuery("SELECT name FROM folders WHERE IFNULL(parent_id, '') = ? AND id != ?", arrayOf(parentId ?: "", except ?: "")).use { c ->
        buildList { while (c.moveToNext()) add(c.getString(0)) }
      }
    return numberedName(name, taken)
  }

  /**
   * Numbers any notebooks (and folders) that share a name with an older one in the same place.
   * Run at start-up (for libraries from before names were kept apart), after a restore and after a
   * folder is deleted (its contents move up). The older one keeps the plain name.
   */
  private fun separateNames() {
    val w = db.writableDatabase
    val notebooks = w.rawQuery("SELECT id, title, IFNULL(folder_id, '') FROM notebooks WHERE deleted IS NULL AND draft = 0 ORDER BY created, id", null).use { c ->
      buildList { while (c.moveToNext()) add(Triple(c.getString(0), c.getString(1), c.getString(2))) }
    }
    for ((_, group) in notebooks.groupBy { it.third }) {
      val seen = mutableListOf<String>()
      for ((id, title, _) in group) {
        val name = numberedName(title, seen)
        if (name != title) w.update("notebooks", ContentValues().apply { put("title", name) }, "id=?", arrayOf(id))
        seen += name
      }
    }
    val folders = w.rawQuery("SELECT id, name, IFNULL(parent_id, '') FROM folders ORDER BY created, id", null).use { c ->
      buildList { while (c.moveToNext()) add(Triple(c.getString(0), c.getString(1), c.getString(2))) }
    }
    for ((_, group) in folders.groupBy { it.third }) {
      val seen = mutableListOf<String>()
      for ((id, name0, _) in group) {
        val name = numberedName(name0, seen)
        if (name != name0) w.update("folders", ContentValues().apply { put("name", name) }, "id=?", arrayOf(id))
        seen += name
      }
    }
  }

  /**
   * A draft left behind (the app was closed while she was looking at a PDF) waits a day in case
   * the app reopens on it, then is erased with its pages. Nothing of hers is lost: a draft can only
   * be looked at, not written on, until it's saved.
   */
  private fun sweepDrafts() {
    val cutoff = System.currentTimeMillis() - 24L * 3600_000L
    val old = db.readableDatabase.rawQuery("SELECT id FROM notebooks WHERE draft = 1 AND created < ?", arrayOf(cutoff.toString())).use { c -> buildList { while (c.moveToNext()) add(c.getString(0)) } }
    old.forEach { erase(it) }
  }

  /** Moves a notebook into [folderId]; if one there has its name, it's numbered. */
  fun moveToFolder(id: String, folderId: String?) {
    scope.launch {
      val title = db.readableDatabase.rawQuery("SELECT title FROM notebooks WHERE id=?", arrayOf(id)).use { c -> if (c.moveToFirst()) c.getString(0) else null } ?: return@launch
      db.writableDatabase.update(
        "notebooks",
        ContentValues().apply {
          put("folder_id", folderId)
          put("title", freeTitle(title, folderId, except = id))
          // A move counts as a change, so other devices move it too (a newer copy wins in a merge).
          put("updated", System.currentTimeMillis())
        },
        "id=?",
        arrayOf(id),
      )
      reload()
      _revision.value++
    }
  }

  suspend fun createFolder(name: String, color: Int, parentId: String? = null): Folder =
    withContext(writer) {
      val id = UUID.randomUUID().toString()
      db.writableDatabase.insertOrThrow(
        "folders",
        null,
        ContentValues().apply {
          put("id", id)
          put("name", freeFolderName(name, parentId, except = null))
          put("color", color)
          put("created", System.currentTimeMillis())
          put("position", _folders.value.size)
          put("parent_id", parentId)
          put("updated", System.currentTimeMillis())
        },
      )
      reload()
      _folders.value.first { it.id == id }
    }

  fun renameFolder(id: String, name: String) {
    scope.launch {
      val parent = db.readableDatabase.rawQuery("SELECT parent_id FROM folders WHERE id=?", arrayOf(id)).use { c -> if (c.moveToFirst() && !c.isNull(0)) c.getString(0) else null }
      db.writableDatabase.update(
        "folders",
        ContentValues().apply {
          put("name", freeFolderName(name, parent, except = id))
          put("updated", System.currentTimeMillis())
        },
        "id=?",
        arrayOf(id),
      )
      reload()
    }
  }

  fun recolorFolder(id: String, color: Int) = updateFolder(id) { put("color", color) }

  /**
   * Moves a folder into another folder, or to the top level with null: to place [index] among the
   * folders there (the others renumbered in their order), or, moved in from elsewhere, after them.
   */
  fun moveFolder(id: String, parentId: String?, index: Int? = null) {
    scope.launch {
      val w = db.writableDatabase
      val (name, from) = w.rawQuery("SELECT name, parent_id FROM folders WHERE id=?", arrayOf(id)).use { c -> if (c.moveToFirst()) c.getString(0) to (if (c.isNull(1)) null else c.getString(1)) else null } ?: return@launch
      val others = w.rawQuery("SELECT id FROM folders WHERE IFNULL(parent_id, '') = ? AND id != ? ORDER BY position, created", arrayOf(parentId ?: "", id)).use { c -> buildList { while (c.moveToNext()) add(c.getString(0)) } }
      val at = index ?: if (from != parentId) others.size else null
      // The folders renumbered here carry the time too: the order moves to other devices as a whole.
      val now = System.currentTimeMillis()
      w.beginTransaction()
      try {
        w.update(
          "folders",
          ContentValues().apply {
            put("parent_id", parentId)
            put("name", freeFolderName(name, parentId, except = id))
            put("updated", now)
          },
          "id=?",
          arrayOf(id),
        )
        if (at != null) {
          others.toMutableList().apply { add(at.coerceIn(0, size), id) }.forEachIndexed { i, f ->
            w.update(
              "folders",
              ContentValues().apply {
                put("position", i)
                put("updated", now)
              },
              "id=?",
              arrayOf(f),
            )
          }
        }
        w.setTransactionSuccessful()
      } finally {
        w.endTransaction()
      }
      reload()
    }
  }

  /**
   * Deletes a folder and everything in it, the folders inside it too. The notebooks go to Recently
   * deleted (brought back, they're in no folder).
   */
  fun deleteFolder(id: String) {
    scope.launch {
      val w = db.writableDatabase
      w.beginTransaction()
      try {
        // The folder, then the folders inside it, level by level.
        val gone = LinkedHashSet(listOf(id))
        var level = listOf(id)
        while (level.isNotEmpty()) {
          level = level.flatMap { p -> w.rawQuery("SELECT id FROM folders WHERE parent_id=?", arrayOf(p)).use { c -> buildList { while (c.moveToNext()) add(c.getString(0)) } } }.filter { gone.add(it) }
        }
        val now = System.currentTimeMillis()
        for (f in gone) {
          // Already in Recently deleted, a notebook keeps its own date there.
          // Its time moves on too, so other devices take the delete (a newer copy wins in a merge).
          w.execSQL("UPDATE notebooks SET updated = CASE WHEN deleted IS NULL THEN ? ELSE updated END, deleted = COALESCE(deleted, ?), folder_id = NULL WHERE folder_id = ?", arrayOf<Any>(now, now, f))
          w.delete("folders", "id=?", arrayOf(f))
        }
        w.setTransactionSuccessful()
        goneFolders.edit().apply { for (f in gone) putLong(f, now) }.apply()
      } finally {
        w.endTransaction()
      }
      reload()
      _revision.value++
    }
  }

  private fun updateFolder(id: String, fill: ContentValues.() -> Unit) {
    scope.launch {
      db.writableDatabase.update(
        "folders",
        ContentValues().apply {
          fill()
          put("updated", System.currentTimeMillis())
        },
        "id=?",
        arrayOf(id),
      )
      reload()
      _revision.value++
    }
  }

  fun setCover(id: String, color: Int) = update(id) { put("cover", color) }

  fun setPaper(id: String, paper: PaperStyle) = update(id) { put("paper", paper.name) }

  /** Gives a notebook one of her own paper backgrounds. */
  fun setCustomPaper(id: String, paperId: String) = update(id) { put("paper", CustomPaper.PREFIX + paperId) }

  /**
   * Every notebook on paper [oldPaperId] (one of hers, about to be removed; Recently deleted too)
   * gets [paper] instead: a built-in style's name, or [CustomPaper.PREFIX] + another of hers. Their
   * time moves on, so other devices take the new paper too.
   */
  fun replaceCustomPaper(oldPaperId: String, paper: String, customs: List<CustomPaper> = emptyList(), between: Boolean = false) {
    scope.launch {
      val values = ContentValues().apply {
        put("paper", paper)
        put("updated", System.currentTimeMillis())
      }
      db.writableDatabase.update("notebooks", values, "paper=?", arrayOf(CustomPaper.PREFIX + oldPaperId))
      reload()
      _revision.value++
      // Their library previews still show the removed paper: draw them again on the new one.
      val newId = paper.removePrefix(CustomPaper.PREFIX).takeIf { paper.startsWith(CustomPaper.PREFIX) }
      val moved = (notebooks.value + trash.value).filter { if (newId != null) it.customPaper == newId else it.customPaper == null && it.paper.name == paper }
      val custom = newId?.let { id -> customs.firstOrNull { it.id == id } }
      moved.forEach { m -> runCatching { redrawPreview(m, custom, between) } }
    }
  }

  /** Draws [m]'s library preview again from what's stored (a paged notebook: the top of page 1; endless: its writing). */
  private fun redrawPreview(m: NotebookMeta, custom: CustomPaper?, between: Boolean) {
    val items = readRows(m.id).mapNotNull(ItemCodec::decode)
    val bmp =
      if (m.pages != null) {
        val layout = com.tali.notes.canvas.Pages.of(m.landscape, m.pageAspect)
        val page = layout.rect(0)
        val region = com.tali.notes.export.Exporter.previewRegion(page)
        val onPage = items.filter { it.bounds.intersects(page) }
        onPage.forEach { if (it is com.tali.notes.model.ImageItem && it.bounds.intersects(region)) images.loadNow(it.file) }
        com.tali.notes.export.Exporter.thumbnail(onPage, region, m.paper, 640, images, m.dark, originY = page.top, custom = custom, page = page, clip = { layout.clipFor(it, m.pages, between) })
      } else {
        // Endless: frame the writing (the canvas reframes it on what was last seen once it's opened).
        val all = items.map { it.bounds }.reduceOrNull(com.tali.notes.geometry.Rect::union)?.outset(48f)
          ?: com.tali.notes.geometry.Rect(0f, 0f, 800f, 600f)
        val w = maxOf(all.width, all.height * 1.32f, 560f)
        val h = w / 1.32f
        val c = all.center
        val region = com.tali.notes.geometry.Rect(c.x - w / 2, c.y - h / 2, c.x + w / 2, c.y + h / 2)
        items.forEach { if (it is com.tali.notes.model.ImageItem && it.bounds.intersects(region)) images.loadNow(it.file) }
        com.tali.notes.export.Exporter.thumbnail(items, region, m.paper, 640, images, m.dark, custom = custom)
      }
    saveThumbnail(m.id, bmp)
  }

  /** How many notebooks (Recently deleted too) are on her paper [paperId]. */
  fun usingCustomPaper(paperId: String): Int = (notebooks.value + trash.value).count { it.customPaper == paperId }

  /** A number of A4 pages, or null for an endless canvas. */
  fun setPages(id: String, pages: Int?) = update(id, touch = false) { if (pages == null) putNull("pages") else put("pages", pages) }

  fun setDark(id: String, dark: Boolean) = update(id) { put("dark", if (dark) 1 else 0) }

  fun saveViewport(id: String, viewport: Viewport) =
    update(id, touch = false) { put("viewport", ItemCodec.json.encodeToString(Viewport.serializer(), viewport)) }

  private fun update(id: String, touch: Boolean = true, fill: ContentValues.() -> Unit) {
    scope.launch {
      val values = ContentValues().apply(fill)
      if (touch) values.put("updated", System.currentTimeMillis())
      db.writableDatabase.update("notebooks", values, "id=?", arrayOf(id))
      reload()
      _revision.value++
    }
  }

  /**
   * Moves a notebook to Recently deleted. Nothing is erased until it has been there [TRASH_DAYS] days.
   * Its time moves on, so other devices move it there too (a newer copy wins in a merge).
   */
  fun delete(id: String) = update(id) { put("deleted", System.currentTimeMillis()) }

  /** Brings a notebook back from Recently deleted; numbered if one in its place now has its name. */
  fun restoreFromTrash(id: String) {
    scope.launch {
      val title = db.readableDatabase.rawQuery("SELECT title FROM notebooks WHERE id=?", arrayOf(id)).use { c -> if (c.moveToFirst()) c.getString(0) else null } ?: return@launch
      db.writableDatabase.update(
        "notebooks",
        ContentValues().apply {
          putNull("deleted")
          put("title", freeTitle(title, folderOf(id), except = id))
          // Other devices bring it back too.
          put("updated", System.currentTimeMillis())
        },
        "id=?",
        arrayOf(id),
      )
      reload()
      _revision.value++
    }
  }

  /** Erases a notebook for good, with its pictures (unless another notebook uses them) and preview. */
  fun deleteForever(id: String) {
    scope.launch { erase(id) }
  }

  fun emptyTrash() {
    scope.launch { _trash.value.forEach { erase(it.id) } }
  }

  private fun purgeTrash() {
    val cutoff = System.currentTimeMillis() - TRASH_DAYS * 24L * 3600_000L
    _trash.value.filter { (it.deleted ?: Long.MAX_VALUE) < cutoff }.forEach { erase(it.id) }
  }

  private fun erase(id: String) {
    val files = imageFilesOf(id)
    val recordings = filesOf(id, ItemCodec.KIND_AUDIO)
    db.writableDatabase.delete("notebooks", "id=?", arrayOf(id))
    db.writableDatabase.delete("history", "notebook_id=?", arrayOf(id))
    files.forEach { if (!isImageUsedElsewhere(it)) File(imagesDir, it).delete() }
    // A kept PDF goes once no page picture made from it is left.
    // A kept PDF or presentation goes once no page picture made from it is left.
    files.mapNotNull { com.tali.notes.canvas.SharpPdf.sourceOf(it)?.first }.distinct().forEach { pdfId ->
      if (imagesDir.list()?.none { it.startsWith("pdf-$pdfId-p") } == true) {
        com.tali.notes.canvas.SharpPdf.pdfFileFor(imagesDir, pdfId).delete()
        com.tali.notes.canvas.SharpPdf.slidesFileFor(imagesDir, pdfId).delete()
      }
    }
    recordings.forEach { if (!isUsedElsewhere(it, ItemCodec.KIND_AUDIO)) File(audioDir, it).delete() }
    File(thumbsDir, "$id.png").delete()
    reload()
    _revision.value++
  }

  suspend fun duplicate(id: String): String =
    withContext(writer) {
      val src = _notebooks.value.first { it.id == id }
      val newId = UUID.randomUUID().toString()
      val now = System.currentTimeMillis()
      val w = db.writableDatabase
      w.beginTransaction()
      try {
        w.execSQL(
          "INSERT INTO notebooks(id,title,created,updated,cover,paper,viewport,thumb,folder_id,pages,dark,landscape,kind,page_aspect) SELECT ?,?,?,?,cover,paper,viewport,0,folder_id,pages,dark,landscape,kind,page_aspect FROM notebooks WHERE id=?",
          arrayOf<Any>(newId, copyTitle(src.title, src.folderId), now, now, id),
        )
        copyRows(readRows(id), newId).forEach { w.insertOrThrow("items", null, it.toValues(newId)) }
        w.setTransactionSuccessful()
      } finally {
        w.endTransaction()
      }
      File(thumbsDir, "$id.png").takeIf { it.exists() }?.copyTo(File(thumbsDir, "$newId.png"), overwrite = true)
      reload()
      _revision.value++
      newId
    }

  suspend fun loadItems(notebookId: String): List<CanvasItem> =
    withContext(Dispatchers.IO) { readRows(notebookId).mapNotNull(ItemCodec::decode) }

  fun readRows(notebookId: String): List<ItemRow> = readRows(notebookId, "main")

  private fun readRows(notebookId: String, schema: String): List<ItemRow> {
    val rows = mutableListOf<ItemRow>()
    db.readableDatabase.rawQuery("SELECT id,z,kind,pen,color,size,payload,l,t,r,b FROM $schema.items WHERE notebook_id=? ORDER BY z", arrayOf(notebookId)).use { c ->
      while (c.moveToNext()) {
        rows +=
          ItemRow(
            c.getString(0),
            c.getLong(1),
            c.getInt(2),
            if (c.isNull(3)) null else c.getString(3),
            c.getInt(4),
            c.getFloat(5),
            c.getBlob(6),
            c.getFloat(7),
            c.getFloat(8),
            c.getFloat(9),
            c.getFloat(10),
          )
      }
    }
    return rows
  }

  /** Saves an edit. Encoding happens on the caller's thread (fast); the write is queued in order. */
  fun applyChange(notebookId: String, change: Change) {
    val removed = change.removed.map { it.id }
    val added = change.added.map(ItemCodec::encode)
    scope.launch {
      val w = db.writableDatabase
      w.beginTransaction()
      try {
        removed.forEach { w.delete("items", "id=?", arrayOf(it)) }
        added.forEach { w.insertWithOnConflict("items", null, it.toValues(notebookId), SQLiteConflict.REPLACE) }
        w.update("notebooks", ContentValues().apply { put("updated", System.currentTimeMillis()) }, "id=?", arrayOf(notebookId))
        w.setTransactionSuccessful()
      } finally {
        w.endTransaction()
      }
      _revision.value++
    }
  }

  fun saveThumbnail(notebookId: String, bitmap: Bitmap) {
    scope.launch {
      File(thumbsDir, "$notebookId.png").outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
      db.writableDatabase.update("notebooks", ContentValues().apply { put("thumb", System.nanoTime()) }, "id=?", arrayOf(notebookId))
      reload()
    }
  }

  fun thumbnailFile(notebookId: String) = File(thumbsDir, "$notebookId.png")

  /** Copies a picked image into app storage, downscaled and upright. Returns the stored file name. */
  suspend fun importImage(uri: Uri): String? =
    withContext(Dispatchers.IO) {
      runCatching {
          val resolver = context.contentResolver
          val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
          resolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
          var sample = 1
          while (maxOf(bounds.outWidth, bounds.outHeight) / (sample * 2) >= MAX_IMAGE_SIDE) sample *= 2
          val decoded = resolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = sample }) } ?: return@runCatching null
          val rotation = resolver.openInputStream(uri)?.use { ExifInterface(it).rotationDegrees } ?: 0
          val upright = if (rotation != 0) Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, Matrix().apply { postRotate(rotation.toFloat()) }, true) else decoded
          val name = UUID.randomUUID().toString() + ".jpg"
          File(imagesDir, name).outputStream().use { upright.compress(Bitmap.CompressFormat.JPEG, 90, it) }
          name
        }
        .getOrNull()
    }


  /** One page of an imported PDF: its picture file and its size in PDF points. */
  data class ImportedPage(val file: String, val widthPt: Float, val heightPt: Float)

  class PdfImportException(message: String) : Exception(message)

  /**
   * Renders every page of a PDF (lecture slides, a problem sheet) into a picture she can write on.
   * Pages are drawn as JPEGs (quick to open and scroll), and the PDF itself is kept beside them so the
   * canvas can draw any part sharp when zoomed in ([com.tali.notes.canvas.SharpPdf]).
   */
  suspend fun importPdf(uri: Uri, onProgress: (done: Int, total: Int) -> Unit): List<ImportedPage> =
    withContext(Dispatchers.IO) {
      val pfd = context.contentResolver.openFileDescriptor(uri, "r") ?: throw PdfImportException(tr(R.string.couldn_t_open_that_file))
      // The original, kept for sharp zooming; the pictures' names say which PDF and page they are.
      val pdfId = UUID.randomUUID().toString()
      // A PDF that crashes Android's PDF reader is named on the next start, and its files removed (PdfGuard).
      val fileName = runCatching { com.tali.notes.Incoming.nameOf(context, uri) }.getOrNull() ?: "PDF"
      com.tali.notes.canvas.PdfGuard.reading(pdfId, adding = fileName) {
        pfd.use { fd ->
          val renderer =
            try {
              PdfRenderer(fd)
            } catch (e: SecurityException) {
              throw PdfImportException(tr(R.string.this_pdf_is_password_protected_remove))
            } catch (e: java.io.IOException) {
              throw PdfImportException(tr(R.string.that_file_isn_t_a_pdf))
            }
          val kept =
            runCatching {
                context.contentResolver.openInputStream(uri)?.use { input -> com.tali.notes.canvas.SharpPdf.pdfFileFor(imagesDir, pdfId).outputStream().use { input.copyTo(it) } }
                true
              }
              .getOrDefault(false)
          renderer.use { r ->
            val count = r.pageCount.coerceAtMost(MAX_PDF_PAGES)
            List(count) { i ->
              r.openPage(i).use { page ->
                // About 190 dpi for an A4 page; long sides are capped so each page stays light in memory.
                val scale = minOf(PDF_RENDER_WIDTH / page.width.toFloat(), PDF_RENDER_MAX_SIDE / maxOf(page.width, page.height).toFloat())
                val w = (page.width * scale).toInt().coerceAtLeast(1)
                val h = (page.height * scale).toInt().coerceAtLeast(1)
                val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                bmp.eraseColor(android.graphics.Color.WHITE)
                page.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                val name = if (kept) com.tali.notes.canvas.SharpPdf.pageFileName(pdfId, i) else UUID.randomUUID().toString() + ".jpg"
                File(imagesDir, name).outputStream().use { bmp.compress(Bitmap.CompressFormat.JPEG, 88, it) }
                bmp.recycle()
                onProgress(i + 1, count)
                ImportedPage(name, page.width.toFloat(), page.height.toFloat())
              }
            }
          }
        }
      }
    }

  /**
   * A PowerPoint presentation's slides as pictures (made by the app's own slide renderer, see
   * `pptx/`), the presentation kept beside them as `pdf-<id>.pptx` so slides are drawn again sharp
   * when zoomed (like a kept PDF; the pictures are named the same way).
   */
  suspend fun importSlides(uri: Uri, onProgress: (done: Int, total: Int) -> Unit): List<ImportedPage> =
    withContext(Dispatchers.IO) {
      val id = UUID.randomUUID().toString()
      val kept = com.tali.notes.canvas.SharpPdf.slidesFileFor(imagesDir, id)
      try {
        val input = context.contentResolver.openInputStream(uri) ?: throw PdfImportException(tr(R.string.couldn_t_open_that_file))
        input.use { i -> kept.outputStream().use { i.copyTo(it) } }
      } catch (e: PdfImportException) {
        kept.delete()
        throw e
      } catch (e: Exception) {
        kept.delete()
        throw PdfImportException(tr(R.string.couldn_t_open_that_file))
      }
      // An old PowerPoint file (.ppt) or a password-protected one is not a zip at all.
      val head = kept.inputStream().use { s -> ByteArray(4).also { s.read(it) } }
      if (head[0] == 0xD0.toByte() && head[1] == 0xCF.toByte()) {
        kept.delete()
        throw PdfImportException(tr(R.string.old_or_locked_presentation))
      }
      val doc =
        try {
          com.tali.notes.pptx.PptxDocument(kept)
        } catch (e: Exception) {
          kept.delete()
          throw PdfImportException(tr(R.string.that_file_isn_t_a_presentation))
        }
      doc.use { d ->
        val deck = d.deck
        if (deck.slides.isEmpty()) {
          kept.delete()
          throw PdfImportException(tr(R.string.that_presentation_has_no_slides))
        }
        val count = deck.slides.size.coerceAtMost(MAX_PDF_PAGES)
        val scale = minOf(PDF_RENDER_WIDTH / deck.width, PDF_RENDER_MAX_SIDE / maxOf(deck.width, deck.height))
        val w = (deck.width * scale).toInt().coerceAtLeast(1)
        val h = (deck.height * scale).toInt().coerceAtLeast(1)
        val painter = com.tali.notes.pptx.SlidePainter(deck, scale)
        List(count) { i ->
          val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
          bmp.eraseColor(android.graphics.Color.WHITE)
          val c = android.graphics.Canvas(bmp)
          c.scale(scale, scale)
          painter.draw(c, deck.slides[i])
          val name = com.tali.notes.canvas.SharpPdf.pageFileName(id, i)
          File(imagesDir, name).outputStream().use { bmp.compress(Bitmap.CompressFormat.JPEG, 90, it) }
          bmp.recycle()
          onProgress(i + 1, count)
          ImportedPage(name, deck.width, deck.height)
        }
      }
    }

  private fun imageFilesOf(notebookId: String): List<String> = filesOf(notebookId, ItemCodec.KIND_IMAGE)

  /** The files (pictures or recordings, by [kind]) that a notebook's items point to. */
  fun filesOf(notebookId: String, kind: Int): List<String> =
    readRows(notebookId).filter { it.kind == kind }.mapNotNull { row ->
      runCatching { ItemCodec.json.parseToJsonElement(row.payload.decodeToString()).let { (it as kotlinx.serialization.json.JsonObject)["file"].toString().trim('"') } }.getOrNull()
    }

  private fun isImageUsedElsewhere(file: String): Boolean = isUsedElsewhere(file, ItemCodec.KIND_IMAGE)

  private fun isUsedElsewhere(file: String, kind: Int): Boolean =
    db.readableDatabase.rawQuery("SELECT 1 FROM items WHERE kind=? AND payload LIKE ? LIMIT 1", arrayOf(kind.toString(), "%$file%")).use { it.moveToFirst() }

  /**
   * Copies the database to [target] as one consistent file. Runs on the writer thread, so no edit
   * can land halfway through; the write-ahead log is folded in first so the copy is complete.
   */
  suspend fun snapshotDatabase(target: File) =
    withContext(writer) {
      db.writableDatabase.rawQuery("PRAGMA wal_checkpoint(TRUNCATE)", null).use { it.moveToFirst() }
      databaseFile.copyTo(target, overwrite = true)
      // The lists say the same as the copy: an edit on the page alone doesn't refresh them.
      reload()
    }

  /**
   * After taking other devices' folder places: a folder whose parent isn't here goes to the top, and
   * folders that ended up inside each other (one device moved A into B, another B into A) are
   * untangled, the first found going to the top.
   */
  private fun untangleFolders(w: android.database.sqlite.SQLiteDatabase) {
    val parent = w.rawQuery("SELECT id, parent_id FROM main.folders", null).use { c ->
      buildMap { while (c.moveToNext()) put(c.getString(0), if (c.isNull(1)) null else c.getString(1)) }
    }.toMutableMap()
    for (id in parent.keys.toList()) {
      val p = parent[id] ?: continue
      if (p !in parent) {
        parent[id] = null
        w.execSQL("UPDATE main.folders SET parent_id = NULL WHERE id = ?", arrayOf(id))
        continue
      }
      val seen = hashSetOf(id)
      var at: String? = p
      while (at != null) {
        if (!seen.add(at)) {
          parent[id] = null
          w.execSQL("UPDATE main.folders SET parent_id = NULL WHERE id = ?", arrayOf(id))
          break
        }
        at = parent[at]
      }
    }
  }

  /**
   * What a restore did, for the message she sees.
   * [trashed]: notebooks the backup moved into Recently deleted here; [restored]: ones it brought back;
   * [goneFolders]: folders here it deleted (another device deleted them). The library puffs them away.
   */
  data class MergeResult(
    val added: Int, val updated: Int, val kept: Int, val changed: Set<String>,
    val trashed: Set<String> = emptySet(), val restored: Set<String> = emptySet(), val goneFolders: Set<String> = emptySet(),
    /** Folders new here or changed (renamed, recoloured, moved, reordered) from the backup. */
    val foldersChanged: Set<String> = emptySet(),
    /** Versions kept beside a notebook that was changed on two devices (see [compareVersions]). */
    val copies: List<KeptCopy> = emptyList(),
    /** Notebooks that now hold more than the backup's copy does, so they should be backed up again. */
    val resend: Set<String> = emptySet(),
  ) {
    val conflicts: List<KeptCopy> get() = copies.filterNot { it.quiet }

    operator fun plus(o: MergeResult) = MergeResult(
      added + o.added, updated + o.updated, kept + o.kept, changed + o.changed, trashed + o.trashed, restored + o.restored, goneFolders + o.goneFolders,
      foldersChanged + o.foldersChanged, copies + o.copies, resend + o.resend,
    )
  }

  /**
   * Brings notebooks and folders from a backup database into this one. Nothing on the tablet is
   * lost: a notebook only in the backup is added, one in both takes the copy that includes the
   * other, and one changed on two devices keeps both versions (the newer under its name, the other
   * as "Name (conflict)"). Everything else stays as it is.
   */
  suspend fun mergeFrom(backup: File, goneElsewhere: Map<String, Long> = emptyMap()): MergeResult =
    withContext(writer) {
      val w = db.writableDatabase
      // ATTACH can't run inside a transaction, and needs a plain path.
      w.execSQL("ATTACH DATABASE ? AS bk", arrayOf(backup.path))
      try {
        var added = 0
        var updated = 0
        var kept = 0
        val incoming = mutableSetOf<String>()
        val copies = mutableListOf<KeptCopy>()
        val resend = mutableSetOf<String>()
        val nowTrashed = mutableSetOf<String>()
        val nowRestored = mutableSetOf<String>()
        val foldersGone = mutableSetOf<String>()
        val foldersChanged = mutableSetOf<String>()
        w.beginTransaction()
        try {
          // Backups made before pages, dark paper and nested folders existed lack those columns.
          val bkNotebook = columns(w, "notebooks")
          val pagesCol = if ("pages" in bkNotebook) "pages" else "NULL"
          val darkCol = if ("dark" in bkNotebook) "dark" else "0"
          val landscapeCol = if ("landscape" in bkNotebook) "landscape" else "0"
          val kindCol = if ("kind" in bkNotebook) "kind" else "NULL"
          val aspectCol = if ("page_aspect" in bkNotebook) "page_aspect" else "NULL"
          val bkFolders = columns(w, "folders")
          val parentCol = if ("parent_id" in bkFolders) "parent_id" else "NULL"
          val updatedCol = if ("updated" in bkFolders) "updated" else "0"
          w.rawQuery("SELECT id FROM bk.folders WHERE id NOT IN (SELECT id FROM main.folders)", null).use { c -> while (c.moveToNext()) foldersChanged += c.getString(0) }
          w.execSQL("INSERT OR IGNORE INTO folders (id,name,color,created,position,parent_id,updated) SELECT id,name,color,created,position,$parentCol,$updatedCol FROM bk.folders")
          // A folder both have takes the other device's name, colour, place and order when it
          // changed them more recently (backups from before 1.0.89 have no times and never win).
          if ("updated" in bkFolders) {
            fun from(col: String) = "(SELECT b.$col FROM bk.folders b WHERE b.id = main.folders.id)"
            w.rawQuery(
              "SELECT b.id FROM bk.folders b JOIN main.folders m ON m.id = b.id WHERE b.updated > m.updated AND " +
                "(b.name IS NOT m.name OR b.color IS NOT m.color OR b.position IS NOT m.position OR b.$parentCol IS NOT m.parent_id)", null,
            ).use { c -> while (c.moveToNext()) foldersChanged += c.getString(0) }
            w.execSQL(
              "UPDATE main.folders SET name = ${from("name")}, color = ${from("color")}, position = ${from("position")}, parent_id = ${from(parentCol)}, updated = ${from("updated")} " +
                "WHERE id IN (SELECT b.id FROM bk.folders b JOIN main.folders m ON m.id = b.id WHERE b.updated > m.updated)"
            )
            untangleFolders(w)
          }
          // A PDF that was only being looked at (never saved) isn't brought back.
          val notDraft = if ("draft" in bkNotebook) " AND b.draft = 0" else ""
          // Notebooks in Recently deleted come too: deleted on another device, it goes there here;
          // brought back there (a newer copy), it comes back here.
          val theirs = w.rawQuery("SELECT b.id, b.updated, b.deleted IS NOT NULL FROM bk.notebooks b WHERE 1$notDraft", null).use { c ->
            buildList { while (c.moveToNext()) add(Triple(c.getString(0), c.getLong(1), c.getInt(2) == 1)) }
          }
          fun takeBackup(id: String) {
            w.execSQL("DELETE FROM main.items WHERE notebook_id = ?", arrayOf(id))
            w.execSQL("DELETE FROM main.notebooks WHERE id = ?", arrayOf(id))
            w.execSQL(
              "INSERT INTO main.notebooks (id,title,created,updated,cover,paper,viewport,thumb,folder_id,deleted,pages,dark,landscape,kind,page_aspect) SELECT id,title,created,updated,cover,paper,viewport,thumb+1,folder_id,deleted,$pagesCol,$darkCol,$landscapeCol,$kindCol,$aspectCol FROM bk.notebooks WHERE id = ?",
              arrayOf(id),
            )
            w.execSQL("INSERT OR REPLACE INTO main.items SELECT * FROM bk.items WHERE notebook_id = ?", arrayOf(id))
            incoming += id
          }
          /** Keeps one side's version of a notebook as a notebook of its own. */
          fun keepCopy(id: String, fromBackup: Boolean, version: Long, quiet: Boolean) {
            val copy = conflictId(id, version)
            // Kept already (here, or it came from the device that kept it).
            if (w.rawQuery("SELECT 1 FROM main.notebooks WHERE id = ?", arrayOf(copy)).use { it.moveToFirst() }) return
            val from = if (fromBackup) "bk" else "main"
            val (title, folder) = w.rawQuery("SELECT title, folder_id FROM $from.notebooks WHERE id = ?", arrayOf(id)).use { c -> c.moveToFirst(); c.getString(0) to (if (c.isNull(1)) null else c.getString(1)) }
            val taken = w.rawQuery("SELECT title FROM main.notebooks WHERE deleted IS NULL AND draft = 0 AND IFNULL(folder_id, '') = ?", arrayOf(folder ?: "")).use { c -> buildList { while (c.moveToNext()) add(c.getString(0)) } }
            val more = if (fromBackup) "$pagesCol,$darkCol,$landscapeCol,$kindCol,$aspectCol" else "pages,dark,landscape,kind,page_aspect"
            w.execSQL(
              "INSERT INTO main.notebooks (id,title,created,updated,cover,paper,viewport,thumb,folder_id,deleted,pages,dark,landscape,kind,page_aspect) SELECT ?,?,created,?,cover,paper,viewport,1,folder_id,deleted,$more FROM $from.notebooks WHERE id = ?",
              arrayOf<Any>(copy, conflictName(title, taken), version, id),
            )
            copyRows(readRows(id, from), copy).forEach { w.insertOrThrow("items", null, it.toValues(copy)) }
            if (!fromBackup) File(thumbsDir, "$id.png").takeIf { it.exists() }?.let { runCatching { it.copyTo(File(thumbsDir, "$copy.png"), overwrite = true) } }
            copies += KeptCopy(copy, id, title, fromBackup, quiet)
          }
          for ((id, there, trashed) in theirs) {
            val mine = w.rawQuery("SELECT updated, deleted IS NOT NULL FROM main.notebooks WHERE id = ?", arrayOf(id)).use { c -> if (c.moveToFirst()) c.getLong(0) to (c.getInt(1) == 1) else null }
            val known = readHistory(w, "bk", id)
            if (mine == null) {
              takeBackup(id)
              addHistory(w, "main", id, known + (there to (known[there] ?: contentHash(w, "bk", id))))
              if (!trashed) added++
              continue
            }
            val (here, trashedHere) = mine
            val before = readHistory(w, "main", id)
            /** The backup's copy is in Recently deleted, or back from it: what the library says about it. */
            fun tell(nowDeleted: Boolean) {
              if (nowDeleted && !trashedHere) nowTrashed += id else if (!nowDeleted && trashedHere) nowRestored += id else if (!nowDeleted) updated++
            }
            when (compareVersions(here, there, before, known)) {
              Verdict.SAME -> {
                addHistory(w, "main", id, known)
                if (!trashed) kept++
              }
              Verdict.KEEP -> if (!trashed) kept++
              Verdict.TAKE -> {
                takeBackup(id)
                addHistory(w, "main", id, known + (here to before[here]) + (there to (known[there] ?: contentHash(w, "main", id))))
                tell(trashed)
              }
              Verdict.CONFLICT -> {
                val ours = contentHash(w, "main", id)
                val other = contentHash(w, "bk", id)
                // What was on the pages when the two last agreed.
                val common = before.keys.intersect(known.keys).maxOrNull()?.let { before[it] ?: known[it] }
                val theirsNewer = there > here
                // The content that stays under the name: the only side that changed it, else the newer
                // (one still in use before one in Recently deleted).
                val takeTheirs =
                  when {
                    ours == other -> theirsNewer
                    ours == common -> true
                    other == common -> false
                    trashed != trashedHere -> trashedHere
                    else -> theirsNewer
                  }
                if (ours != other && ours != common && other != common && !(trashed && trashedHere)) {
                  val loserGone = if (takeTheirs) trashedHere else trashed
                  keepCopy(id, fromBackup = !takeTheirs, version = if (takeTheirs) here else there, quiet = loserGone)
                }
                // The name, folder, cover and paper are the newer side's; deleting loses to new writing.
                val look = w.rawQuery("SELECT title, folder_id, cover, paper, ${if (theirsNewer) darkCol else "dark"} FROM ${if (theirsNewer) "bk" else "main"}.notebooks WHERE id = ?", arrayOf(id)).use { c ->
                  c.moveToFirst()
                  ContentValues().apply {
                    put("title", c.getString(0))
                    put("folder_id", if (c.isNull(1)) null else c.getString(1))
                    put("cover", c.getInt(2))
                    put("paper", c.getString(3))
                    put("dark", c.getInt(4))
                  }
                }
                if (takeTheirs) takeBackup(id)
                val sameSide = takeTheirs == theirsNewer
                val gone = when {
                  ours == other -> if (theirsNewer) trashed else trashedHere
                  else -> trashed && trashedHere
                }
                if (!sameSide) w.update("notebooks", look.apply { put("updated", maxOf(here, there) + 1); if (!gone) putNull("deleted") }, "id=?", arrayOf(id))
                else if (!gone) w.update("notebooks", ContentValues().apply { putNull("deleted") }, "id=?", arrayOf(id))
                addHistory(w, "main", id, before + known + (here to ours) + (there to other))
                resend += id
                if (takeTheirs || !sameSide) tell(gone) else if (!gone) kept++
              }
            }
          }
          // Folders deleted on the device that made the backup go here too, unless changed here since.
          val takeGone = goneElsewhere.filter { (id, at) ->
            w.rawQuery("SELECT updated FROM main.folders WHERE id = ?", arrayOf(id)).use { c ->
              if (c.moveToFirst() && c.getLong(0) <= at) foldersGone += id
              !c.moveToFirst() || c.getLong(0) <= at
            }
          }
          if (takeGone.isNotEmpty()) {
            goneFolders.edit().apply { for ((id, at) in takeGone) putLong(id, maxOf(at, goneFolders.getLong(id, 0L))) }.commit()
          }
          // Folders deleted here stay deleted: what was inside them from the backup lands outside.
          for (chunk in deletedFolderIds().chunked(400)) {
            val marks = chunk.joinToString(",") { "?" }
            val ids = chunk.toTypedArray<Any>()
            w.execSQL("DELETE FROM main.folders WHERE id IN ($marks)", ids)
            w.execSQL("UPDATE main.folders SET parent_id = NULL WHERE parent_id IN ($marks)", ids)
            w.execSQL("UPDATE main.notebooks SET folder_id = NULL WHERE folder_id IN ($marks)", ids)
          }
          w.setTransactionSuccessful()
        } finally {
          w.endTransaction()
        }
        // A notebook from the backup may share a name with a different one already here.
        separateNames()
        reload()
        _revision.value++
        val result = MergeResult(added, updated, kept, incoming, nowTrashed, nowRestored, foldersGone, foldersChanged - deletedFolderIds().toSet(), copies, resend)
        if (result.conflicts.isNotEmpty()) {
          _conflicts.value = _conflicts.value + result.conflicts
          saveConflicts()
        }
        result
      } finally {
        w.execSQL("DETACH DATABASE bk")
      }
    }

  private val conflictPrefs = context.getSharedPreferences("backup_conflicts", Context.MODE_PRIVATE)
  private val _conflicts = MutableStateFlow(readConflicts())

  /** Conflicts she hasn't been told about yet (kept if the app closes first: backups also run in the background). */
  val conflicts: StateFlow<List<KeptCopy>> = _conflicts.asStateFlow()

  fun conflictsSeen() {
    _conflicts.value = emptyList()
    saveConflicts()
  }

  private fun readConflicts(): List<KeptCopy> =
    conflictPrefs.getString("new", null).orEmpty().lines().mapNotNull { line -> line.split('\t', limit = 2).takeIf { it.size == 2 }?.let { (id, title) -> KeptCopy(id, "", title, fromBackup = false, quiet = false) } }

  private fun saveConflicts() = conflictPrefs.edit().putString("new", _conflicts.value.joinToString("\n") { "${it.id}\t${it.title.replace('\n', ' ')}" }).apply()

  /** Whether notebook [id] here already includes [version] (or is it). */
  suspend fun includes(id: String, version: Long): Boolean =
    withContext(writer) { db.readableDatabase.rawQuery("SELECT 1 FROM history WHERE notebook_id = ? AND version = ?", arrayOf(id, version.toString())).use { it.moveToFirst() } }

  /** [version] of notebook [id], holding [hash], has gone into a backup that other devices read. */
  suspend fun shared(id: String, version: Long, hash: String?) = withContext(writer) { addHistory(db.writableDatabase, "main", id, mapOf(version to hash)) }

  /** Copies of [rows] for the notebook [copy], with ids of their own; a fill still knows the outline copied with it. */
  private fun copyRows(rows: List<ItemRow>, copy: String): List<ItemRow> {
    val ids = rows.associate { it.id to copiedItemId(copy, it.id) }
    return rows.map { r ->
      var payload = r.payload
      if (r.kind == ItemCodec.KIND_IMAGE) {
        val text = payload.decodeToString()
        if ("\"walls\"" in text) payload = Regex("\"([0-9a-fA-F-]{36})\"").replace(text) { m -> "\"${ids[m.groupValues[1]] ?: m.groupValues[1]}\"" }.encodeToByteArray()
      }
      ItemRow(ids.getValue(r.id), r.z, r.kind, r.pen, r.color, r.size, payload, r.l, r.t, r.r, r.b)
    }
  }

  private fun columns(w: android.database.sqlite.SQLiteDatabase, table: String): Set<String> =
    w.rawQuery("PRAGMA bk.table_info($table)", null).use { c -> buildSet { while (c.moveToNext()) add(c.getString(1)) } }

  companion object {
    const val MAX_IMAGE_SIDE = 2048
    const val TRASH_DAYS = 30
    private const val PDF_RENDER_WIDTH = 1600f
    private const val PDF_RENDER_MAX_SIDE = 2400f
    private const val MAX_PDF_PAGES = 300
  }
}

private object SQLiteConflict {
  const val REPLACE = android.database.sqlite.SQLiteDatabase.CONFLICT_REPLACE
}

/** A name ending in "(copy)" or "(copy 2)", in any of the app's languages. */
private val copyMark by lazy { bracketMark(R.string.n_copy) }

/**
 * A duplicate's name in the app's language: "Lecture 3 (copy)", or "(copy 2)", "(copy 3)"… when
 * that's taken. A copy of a copy counts on from the original's name.
 */
fun copyName(name: String, taken: Collection<String>): String {
  val used = taken.map { it.trim().lowercase() }.toSet()
  val base = name.trim().ifEmpty { com.tali.notes.english(R.string.untitled) }
  val stem = copyMark.find(base)?.groupValues?.get(1) ?: base
  var title = tr(R.string.n_copy, stem)
  var n = 2
  while (title.lowercase() in used) title = tr(R.string.n_copy_n, stem, n++)
  return title
}

/**
 * [name], or "[name] (1)", "(2)"… whichever is first free among [taken] (ignoring case and spaces
 * at the ends). A name that already ends in a number in brackets counts on from its stem.
 */
fun numberedName(name: String, taken: Collection<String>): String {
  val used = taken.map { it.trim().lowercase() }.toSet()
  val base = name.trim().ifEmpty { com.tali.notes.english(R.string.untitled) }
  if (base.lowercase() !in used) return base
  val stem = Regex("""^(.*\S)\s*\(\d+\)$""").find(base)?.groupValues?.get(1) ?: base
  var n = 1
  while ("${stem.lowercase()} ($n)" in used) n++
  return "$stem ($n)"
}
