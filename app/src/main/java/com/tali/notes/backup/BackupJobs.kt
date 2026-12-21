package com.tali.notes.backup

import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.tali.notes.CrashLog
import com.tali.notes.R
import com.tali.notes.data.NotesRepository
import com.tali.notes.later
import java.io.File
import java.io.IOException
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * The backup or restore she started, wherever she is in the app (the iPad app's `BackupJobs`). It
 * belongs to the app, not to the card it was started from: closing the card, or opening a notebook,
 * leaves it running, Backups shows it whenever it's opened, and so do the line at the bottom of the
 * side menu and (on a phone, whose side menu is folded away) the pill at the bottom of the library.
 *
 * A restore runs as background work ([RestoreWorker]): it carries on when the app is closed, waits
 * for a network when it needs one, and picks up where it left off if Android stops it.
 */
object BackupJobs {
  /** Which card in Backups it belongs to. */
  enum class Place { DRIVE, AUTO, FILE }

  /** How the last one in a card ended ([words] made with `later`). */
  data class Note(val words: String, val failed: Boolean = false)

  /** One that ended. [told]: the library says it some other way. */
  data class Finished(val id: Int, val place: Place, val note: Note, val told: Boolean)

  data class State(
    val place: Place? = null,
    val working: String = "",
    val done: Int = 0,
    val total: Int = 0,
    val notes: Map<Place, Note> = emptyMap(),
    val finished: Finished? = null,
  ) {
    val busy: Boolean
      get() = place != null

    /** What's running now, in words ("Restoring 3 of 12…"). */
    val line: String?
      get() = if (place == null) null else if (total > 1) later(R.string.restoring_n_of_n, minOf(done + 1, total), total) else working

    /** What [p]'s card says: what's running there, or how the last one ended. */
    fun words(p: Place): String? = if (place == p) line else notes[p]?.words

    fun failed(p: Place) = place != p && notes[p]?.failed == true
  }

  private val flow = MutableStateFlow(State())
  val state: StateFlow<State> = flow.asStateFlow()
  private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
  /** Which job the state belongs to: one that has handed over to a restore says nothing when it ends. */
  private var turn = 0

  /**
   * Starts [block] (one at a time; false when another is running). It returns what to say, or null
   * for nothing.
   */
  fun run(context: Context, place: Place, working: String, block: suspend () -> String?): Boolean {
    if (flow.value.busy) return false
    val mine = begin(place, working)
    scope.launch {
      val note =
        try {
          block()?.let { Note(it) }
        } catch (e: BackupArchive.InvalidBackup) {
          Note(e.message.orEmpty(), failed = true)
        } catch (e: CancellationException) {
          throw e
        } catch (t: Throwable) {
          CrashLog.recovered(context, t)
          Note(later(R.string.something_went_wrong_n, t.message ?: t.javaClass.simpleName), failed = true)
        }
      if (turn == mine) end(place, note)
    }
    return true
  }

  private fun begin(place: Place, working: String): Int {
    flow.value = flow.value.let { it.copy(place = place, working = working, done = 0, total = 0, notes = it.notes - place) }
    return ++turn
  }

  private fun end(place: Place, note: Note?, told: Boolean = false) {
    turn++
    flow.value =
      flow.value.let { s ->
        if (note == null) s.copy(place = null) else s.copy(place = null, notes = s.notes + (place to note), finished = Finished((s.finished?.id ?: 0) + 1, place, note, told))
      }
  }

  /** Backups was closed: how the last ones ended has been read, and the cards go back to their usual lines. */
  fun seen() {
    flow.value = flow.value.copy(notes = emptyMap())
  }

  /** A restore got this far. */
  internal fun progress(done: Int, total: Int) {
    flow.value = flow.value.copy(done = done, total = total)
  }

  // ---- Restores ----

  private const val WORK = "restore"
  private const val READ = Intent.FLAG_GRANT_READ_URI_PERMISSION
  private const val WRITE = Intent.FLAG_GRANT_WRITE_URI_PERMISSION

  /** What's being restored, kept until it's done: from Drive, or from [uris] ([Place.AUTO]: the file it then keeps backing up into). */
  internal class Pending(val place: Place, val uris: List<Uri>) {
    val working: String
      get() = later(if (place == Place.DRIVE) R.string.restoring_from_drive else R.string.restoring)
  }

  private fun prefs(context: Context) = context.applicationContext.getSharedPreferences("backup_jobs", Context.MODE_PRIVATE)

  internal fun pending(context: Context): Pending? {
    val p = prefs(context)
    val place = p.getString("place", null)?.let { n -> Place.entries.firstOrNull { it.name == n } } ?: return null
    return Pending(place, p.getString("uris", null).orEmpty().split('\n').filter { it.isNotEmpty() }.map(Uri::parse))
  }

  /**
   * Restores in the background, from Drive (its backup turned on first by the caller) or from backup
   * files. May be called from inside a [run] in the same card (a Google sign-in, a file being copied),
   * which it takes over from.
   */
  fun restore(context: Context, place: Place, uris: List<Uri> = emptyList()) {
    val app = context.applicationContext
    if (flow.value.busy && flow.value.place != place) return
    // Kept past this screen: the work may finish after the app is closed.
    for (u in uris) if (u.scheme == "content") {
      runCatching { app.contentResolver.takePersistableUriPermission(u, READ or WRITE) }
        .onFailure { runCatching { app.contentResolver.takePersistableUriPermission(u, READ) } }
    }
    if (place == Place.DRIVE && pending(app) == null) DriveBackup.freshRestore(app)
    prefs(app).edit().putString("place", place.name).putString("uris", uris.joinToString("\n")).commit()
    val p = pending(app) ?: return
    begin(place, p.working)
    enqueue(app, p)
  }

  /** The app is open again: a restore that was cut short, or is waiting to try again, carries on now. */
  fun resume(context: Context) {
    if (flow.value.busy) return
    val p = pending(context) ?: return
    begin(p.place, p.working)
    enqueue(context.applicationContext, p)
  }

  private fun enqueue(app: Context, p: Pending) {
    val work = OneTimeWorkRequestBuilder<RestoreWorker>().setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 30, TimeUnit.SECONDS)
    if (p.place == Place.DRIVE) work.setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
    WorkManager.getInstance(app).enqueueUniqueWork(WORK, ExistingWorkPolicy.REPLACE, work.build())
  }

  private fun forget(context: Context, p: Pending) {
    prefs(context).edit().clear().commit()
    // The file it backs up into keeps its permission; the others were only read.
    val kept = AutoBackup.status(context).value.uri
    for (u in p.uris) {
      if (u.scheme == "file") u.path?.let { File(it).delete() }
      else if (u != kept) {
        runCatching { context.contentResolver.releasePersistableUriPermission(u, READ or WRITE) }
        runCatching { context.contentResolver.releasePersistableUriPermission(u, READ) }
      }
    }
  }

  /** A backup opened with the app from another one, which lends it only while its screen is up: copied, then restored. */
  fun restoreOpened(context: Context, uri: Uri) {
    val app = context.applicationContext
    run(app, Place.FILE, later(R.string.restoring)) {
      val copy = File(app.filesDir, "opened-backup.zip")
      withContext(Dispatchers.IO) {
        val input = app.contentResolver.openInputStream(uri) ?: throw BackupArchive.InvalidBackup(later(R.string.couldn_t_open_the_file))
        input.use { i -> copy.outputStream().use { i.copyTo(it) } }
      }
      restore(app, Place.FILE, listOf(Uri.fromFile(copy)))
      null
    }
  }

  class RestoreWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
      val app = applicationContext
      val p = pending(app) ?: return Result.success()
      // Started again by Android with the app closed: it shows when the app is next opened.
      withContext(Dispatchers.Main) { if (flow.value.place != p.place) begin(p.place, p.working) }
      return try {
        val (words, told) = if (p.place == Place.DRIVE) fromDrive(app) else fromFiles(app, p) to false
        forget(app, p)
        withContext(Dispatchers.Main) { end(p.place, Note(words), told) }
        Result.success()
      } catch (e: CancellationException) {
        // Android stopped it for now (no network, or its time was up): it starts again by itself.
        throw e
      } catch (e: DriveBackup.Offline) {
        // No network, or Drive didn't answer: tried again by itself, what came in already isn't fetched again.
        withContext(Dispatchers.Main) { end(p.place, Note(later(R.string.couldn_t_reach_google_drive_will), failed = true)) }
        Result.retry()
      } catch (t: Throwable) {
        forget(app, p)
        if (t !is BackupArchive.InvalidBackup) CrashLog.recovered(app, t)
        val words = if (t is BackupArchive.InvalidBackup) t.message.orEmpty() else later(R.string.something_went_wrong_n, t.message ?: t.javaClass.simpleName)
        withContext(Dispatchers.Main) { end(p.place, Note(words, failed = true)) }
        Result.success()
      } finally {
        // What was waiting for the restore goes up now.
        if (pending(app) == null) DriveBackup.backupSoon(app)
      }
    }

    /** What came in, and whether the library already says so itself (as for the automatic catch-up). */
    private suspend fun fromDrive(app: Context): Pair<String, Boolean> {
      val auth = try { DriveBackup.authorize(app) } catch (e: CancellationException) { throw e } catch (t: Throwable) { throw DriveBackup.Offline(t) }
      val token = (auth as? DriveBackup.Auth.Token)?.value ?: throw BackupArchive.InvalidBackup(later(R.string.google_needs_you_to_sign_in))
      val r = DriveBackup.restore(app, token)
      val told = r.added + r.updated + r.trashed.size + r.restored.size + r.goneFolders.size + r.foldersChanged.size > 0
      return describeRestore(r) to told
    }

    private suspend fun fromFiles(app: Context, p: Pending): String {
      if (p.place != Place.AUTO) return describeRestore(RestoreFiles.restore(app, p.uris))
      // The file is kept up to date from now on, turned on before anything is read from it: cut
      // short, the rest comes in later. (Nothing is written there while this is waiting.)
      val before = AutoBackup.status(app).value.enabled
      val kept = before && AutoBackup.status(app).value.uri == p.uris.firstOrNull() || p.uris.firstOrNull()?.let { AutoBackup.adopt(app, it) } == true
      val r =
        try {
          RestoreFiles.restore(app, p.uris)
        } catch (e: BackupArchive.InvalidBackup) {
          if (kept && !before) AutoBackup.turnOff(app)
          throw e
        }
      if (kept) {
        AutoBackup.markDirty(app)
        AutoBackup.backupSoon(app)
      }
      return describeRestore(r) + if (kept) later(R.string.it_ll_keep_backing_up_into) else later(R.string.backup_file_read_only)
    }
  }
}

/** What a restore brought, in her words. */
internal fun describeRestore(r: NotesRepository.MergeResult): String {
  val parts = buildList {
    if (r.added > 0) add(if (r.added == 1) later(R.string.t_1_notebook_added) else later(R.string.n_notebooks_added, r.added))
    if (r.updated > 0) add(if (r.updated == 1) later(R.string.t_1_notebook_updated) else later(R.string.n_notebooks_updated, r.updated))
    // What another device deleted, brought back or changed in the folders: a restore that only did
    // that used to say everything was already here.
    val deleted = r.trashed.size + r.goneFolders.size
    if (deleted > 0) add(later(R.string.sync_n_deleted, deleted))
    if (r.restored.isNotEmpty()) add(later(R.string.sync_n_brought_back, r.restored.size))
    (r.foldersChanged - r.goneFolders).size.takeIf { it > 0 }?.let { add(later(R.string.sync_n_folders_changed, it)) }
  }
  return (if (parts.isEmpty()) later(R.string.everything_in_the_backup_was_already) else parts.joinToString(", ") + ".") +
    com.tali.notes.ui.library.conflictWords(r.conflicts).let { if (it.isEmpty()) "" else " $it" }
}
