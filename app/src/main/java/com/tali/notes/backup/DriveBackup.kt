package com.tali.notes.backup

import com.tali.notes.later
import com.tali.notes.R
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.google.android.gms.auth.api.identity.AuthorizationRequest
import com.google.android.gms.auth.api.identity.AuthorizationResult
import com.google.android.gms.auth.api.identity.Identity
import com.google.android.gms.common.api.Scope
import com.google.android.gms.tasks.Task
import com.tali.notes.BuildConfig
import com.tali.notes.CrashLog
import com.tali.notes.data.NotebookMeta
import com.tali.notes.data.NotesRepository
import com.tali.notes.export.Exporter
import com.tali.notes.export.PdfLayout
import com.tali.notes.export.PdfQuality
import com.tali.notes.talisApp
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/**
 * Automatic backup to her own Google Drive, as one file ("Tali's Notes backup.zip" in a
 * "Tali's Notes" folder) that is replaced in place each time; Drive keeps earlier versions of it.
 *
 * Uses the drive.file scope: the app can only see files it created itself, never the rest of her
 * Drive. Backups run in the background a second after she closes a notebook, a few seconds after a
 * change in the library, half a minute after she stops writing in a notebook left open, at once when
 * she leaves the app, and once a day, only when something changed. While the app is on screen it
 * looks every half minute for what another device sent.
 *
 * Switched off until [BuildConfig.DRIVE_BACKUP] is true, because Google sign-in needs a one-time
 * OAuth client for this app's package and signing key (see BACKUP_SETUP.md).
 */
object DriveBackup {
  val available: Boolean
    get() = BuildConfig.DRIVE_BACKUP

  private const val SCOPE = "https://www.googleapis.com/auth/drive.file"
  private const val FOLDER_NAME = "Tali's Notes"
  private const val FILE_NAME = "Tali's Notes backup.zip"
  private const val API = "https://www.googleapis.com/drive/v3"
  private const val UPLOAD = "https://www.googleapis.com/upload/drive/v3"
  private const val SOON = "drive-backup-soon"
  private const val DAILY = "drive-backup-daily"
  private val json = Json { ignoreUnknownKeys = true }

  // ---- State shown in the app ----

  data class Status(val enabled: Boolean, val lastSuccess: Long, val error: String?, val running: Boolean = false)

  private var state: MutableStateFlow<Status>? = null

  fun status(context: Context): StateFlow<Status> = flow(context).asStateFlow()

  private fun flow(context: Context): MutableStateFlow<Status> =
    state ?: synchronized(this) { state ?: MutableStateFlow(read(context)).also { state = it } }

  private fun prefs(context: Context) = context.applicationContext.getSharedPreferences("drive_backup", Context.MODE_PRIVATE)

  private fun read(context: Context): Status {
    val p = prefs(context)
    return Status(p.getBoolean("enabled", false), p.getLong("last_success", 0L), p.getString("error", null))
  }

  private fun save(context: Context, transform: (Status) -> Status) {
    val f = flow(context)
    val next = transform(f.value)
    f.value = next
    prefs(context).edit().putBoolean("enabled", next.enabled).putLong("last_success", next.lastSuccess).putString("error", next.error).apply()
  }

  /** Marks that something changed since the last backup. Called for every saved edit, so it only writes when the flag flips. */
  fun markDirty(context: Context) {
    val p = prefs(context)
    if (!p.getBoolean("dirty", false)) p.edit().putBoolean("dirty", true).apply()
  }

  private fun isDirty(context: Context) = prefs(context).getBoolean("dirty", true)

  // ---- Turning it on and off ----

  sealed interface Auth {
    data class Token(val value: String) : Auth

    /** First time (or after she removed access): show Google's consent screen. */
    data class NeedsConsent(val intent: PendingIntent) : Auth
  }

  private fun request() = AuthorizationRequest.builder().setRequestedScopes(listOf(Scope(SCOPE))).build()

  suspend fun authorize(context: Context): Auth {
    val result = Identity.getAuthorizationClient(context).authorize(request()).await()
    return result.toAuth()
  }

  /** Reads the result of the consent screen. */
  fun authFromConsent(context: Context, data: Intent?): Auth? =
    runCatching { Identity.getAuthorizationClient(context).getAuthorizationResultFromIntent(data).toAuth() }.getOrNull()

  private fun AuthorizationResult.toAuth(): Auth {
    val pending = pendingIntent
    return if (hasResolution() && pending != null) Auth.NeedsConsent(pending) else Auth.Token(accessToken ?: throw IOException(later(R.string.google_didn_t_return_a_token)))
  }

  fun enable(context: Context) {
    save(context) { it.copy(enabled = true, error = null) }
    val work = WorkManager.getInstance(context)
    work.enqueueUniquePeriodicWork(
      DAILY,
      ExistingPeriodicWorkPolicy.KEEP,
      PeriodicWorkRequestBuilder<BackupWorker>(1, TimeUnit.DAYS).setConstraints(constraints(batteryNotLow = true)).build(),
    )
  }

  fun disable(context: Context) {
    save(context) { it.copy(enabled = false, error = null) }
    val work = WorkManager.getInstance(context)
    work.cancelUniqueWork(DAILY)
    work.cancelUniqueWork(SOON)
  }

  /**
   * Backs up a moment later (a burst of changes becomes one upload, and what was just saved has
   * reached the database). Called when something is added, a notebook is closed, or the app is left,
   * so another device sees it straight away; never on every stroke. Runs in the background
   * (WorkManager, waiting for a network), so it never slows the app.
   */
  fun backupSoon(context: Context, delaySeconds: Long = QUICK_S) {
    if (!available || !flow(context).value.enabled) return
    // Queued after a backup that's already running, never replacing it: replacing cancelled it
    // partway, so on a big account (Tali's) a backup could keep being stopped by the next change
    // and show "Job was cancelled" in red.
    WorkManager.getInstance(context)
      .enqueueUniqueWork(
        SOON,
        ExistingWorkPolicy.APPEND_OR_REPLACE,
        OneTimeWorkRequestBuilder<BackupWorker>()
          .setInitialDelay(delaySeconds, TimeUnit.SECONDS)
          .setConstraints(constraints(batteryNotLow = false))
          .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 1, TimeUnit.MINUTES)
          .build(),
      )
  }

  /** Whether backups have been failing long enough to tell her (a day without one, or never one). */
  internal fun stale(lastSuccess: Long, now: Long = System.currentTimeMillis()) = now - lastSuccess > STALE_MS

  private const val STALE_MS = 24 * 60 * 60 * 1000L

  private fun constraints(batteryNotLow: Boolean) = Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).setRequiresBatteryNotLow(batteryNotLow).build()

  // ---- The backup itself ----

  class BackupWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
      val ctx = applicationContext
      if (!available || !flow(ctx).value.enabled) return Result.success()
      // A restore first: it asks for a backup itself once it's done. (Or she's being asked whether to restore.)
      if (deciding || BackupJobs.pending(ctx) != null) return Result.success()
      if (!isDirty(ctx)) {
        // Nothing waiting means the last backup went through: an old error no longer holds.
        if (flow(ctx).value.error != null) save(ctx) { it.copy(error = null, running = false) }
        return Result.success()
      }
      return try {
        when (val auth = authorize(ctx)) {
          is Auth.NeedsConsent -> {
            save(ctx) { it.copy(error = later(R.string.google_needs_you_to_sign_in)) }
            Result.success()
          }
          is Auth.Token -> {
            backupNow(ctx, auth.value)
            Result.success()
          }
        }
      } catch (e: kotlinx.coroutines.CancellationException) {
        // A newer backup replaced this one (every change asks for one): not a failure, and it runs next.
        save(ctx) { it.copy(running = false) }
        throw e
      } catch (e: IOException) {
        // No network for a moment is normal and it tries again by itself: only say so once backups
        // have been failing for a while, so a passing blip never shows as a red error.
        save(ctx) { s -> s.copy(error = if (stale(s.lastSuccess)) later(R.string.couldn_t_reach_google_drive_will) else s.error, running = false) }
        Result.retry()
      } catch (e: DriveFull) {
        // Not a crash: it says so in Backups, and the next backup tries again.
        save(ctx) { it.copy(error = later(R.string.google_drive_is_full), running = false) }
        Result.success()
      } catch (t: Throwable) {
        CrashLog.recovered(ctx, t)
        save(ctx) { it.copy(error = later(R.string.backup_failed_n, t.message ?: t.javaClass.simpleName), running = false) }
        Result.success()
      }
    }
  }

  // ---- One file per notebook ----
  //
  // The "Tali's Notes" folder holds one backup file per notebook ("Statics.zip"), one for her
  // settings and folders, and, when she wants, a PDF beside each notebook. Each file carries hidden
  // app properties naming what it is, so a renamed notebook renames its file instead of adding one.
  // Only notebooks that changed since this tablet last sent them are uploaded again.

  private const val KIND = "tali"
  private const val NOTEBOOK = "notebook"
  private const val PDF = "pdf"
  private const val SETTINGS = "settings"
  private const val NOTEBOOK_ID = "notebookId"
  private const val SETTINGS_NAME = "Tali's Notes settings.zip"
  /** On each file: the notebook's last edit (or when the settings were written), and the device that sent it. */
  private const val UPDATED = "updated"
  private const val DEVICE = "device"

  /** This install's own id, so a device never pulls back what it sent itself. */
  internal fun deviceId(context: Context): String {
    val p = prefs(context)
    return p.getString("device", null) ?: java.util.UUID.randomUUID().toString().also { p.edit().putString("device", it).apply() }
  }

  /** What this tablet last sent for a notebook. */
  @kotlinx.serialization.Serializable private data class Sent(val sig: String, val pdf: Boolean = false)

  private val sentSerializer = kotlinx.serialization.builtins.MapSerializer(String.serializer(), Sent.serializer())

  private fun sent(context: Context): MutableMap<String, Sent> =
    prefs(context).getString("sent", null)?.let { runCatching { json.decodeFromString(sentSerializer, it) }.getOrNull() }?.toMutableMap() ?: mutableMapOf()

  private fun saveSent(context: Context, sent: Map<String, Sent>) = prefs(context).edit().putString("sent", json.encodeToString(sentSerializer, sent)).apply()

  /** What changes a notebook's backup: an edit, a rename, a move to another folder, a new cover or paper. */
  private fun signature(nb: NotebookMeta) = listOf(nb.updated, nb.title, nb.folderId, nb.cover, nb.paper, nb.customPaper, nb.pages, nb.dark, nb.landscape, nb.deleted).joinToString("|")

  /** A file in the backup folder, and what it holds (null kind: not one of ours, like the old single backup). */
  private class Remote(val id: String, val name: String, val kind: String?, val notebook: String?, val updated: Long? = null, val device: String? = null)

  /**
   * Backing up, catching up and restoring take turns: each reads what's on Drive, then changes it or
   * what's here. Two at once could send a notebook over a version that had only just been read.
   */
  private val turn = kotlinx.coroutines.sync.Mutex()

  /**
   * The first time histories are kept: what this device last sent is the version its notebooks on
   * Drive grew out of (see [com.tali.notes.data.compareVersions]).
   */
  private suspend fun seedHistory(context: Context) {
    val p = prefs(context)
    if (p.getBoolean("history", false)) return
    for ((id, s) in sent(context)) s.sig.substringBefore('|').toLongOrNull()?.let { context.talisApp.repository.shared(id, it, null) }
    p.edit().putBoolean("history", true).apply()
  }

  private fun fileName(title: String) = title.ifBlank { "Untitled" }.replace('/', '-').replace('\\', '-')

  /** Backs up every notebook that changed, her settings and folders, and the PDFs if she wants them. */
  suspend fun backupNow(context: Context, token: String) = turn.withLock { sendAll(context, token) }

  private suspend fun sendAll(context: Context, token: String) =
    withContext(Dispatchers.IO) {
      save(context) { it.copy(running = true) }
      val app = context.talisApp
      val repo = app.repository
      val snapshot = File.createTempFile("drive-snapshot-", ".db", context.cacheDir)
      val tmp = File.createTempFile("drive-upload-", ".tmp", context.cacheDir)
      try {
        // Cleared first: an edit made during the upload marks it again.
        prefs(context).edit().putBoolean("dirty", false).apply()
        seedHistory(context)
        val folder = findOrCreateFolder(token)
        val remote = listFolder(token, folder)
        // A version another device sent that isn't in ours comes in first (changed on both: both are
        // kept), so sending never covers it up.
        var news = NotesRepository.MergeResult(0, 0, 0, emptySet())
        val waiting = mutableSetOf<String>()
        // Her settings and folders from another device too: a new device's empty ones never replace them.
        bringSettings(context, token, remote)?.let { news = news.copy(goneFolders = it.goneFolders, foldersChanged = it.foldersChanged) }
        val mineNow = (repo.notebooks.value + repo.trash.value).map { it.id }.toSet()
        for (r in remote) if (r.kind == NOTEBOOK && r.notebook in mineNow) bringIn(context, token, r, waiting)?.let { news += it }
        finishBringing(news)
        repo.snapshotDatabase(snapshot)
        val sent = sent(context)
        val pdfOn = app.settings.settings.value.drivePdf
        val me = deviceId(context)
        // Her settings and folders, only when what another device takes from them changed (or the
        // file isn't there): sending them every time made every other device merge them again.
        val settingsFile = remote.firstOrNull { it.kind == SETTINGS }
        val settingsSig = settingsSignature(app.settings.settings.value, repo.folders.value)
        if (settingsFile == null || settingsSig != prefs(context).getString("settings_sig", null)) {
          tmp.outputStream().use { BackupArchive.writeSettings(context, snapshot, it) }
          val settingsAt = System.currentTimeMillis()
          upload(token, tmp, settingsFile?.id, folder, SETTINGS_NAME, BackupArchive.MIME, mapOf(KIND to SETTINGS, UPDATED to settingsAt.toString(), DEVICE to me))
          prefs(context).edit().putLong("settings_seen", settingsAt).putString("settings_sig", settingsSig).apply()
        }
        // Notebooks in Recently deleted too, so other devices move them there (and back).
        val live = repo.notebooks.value + repo.trash.value
        for (nb in live) {
          val sig = signature(nb)
          val before = sent[nb.id]
          val changed = before?.sig != sig
          val zip = remote.firstOrNull { it.kind == NOTEBOOK && it.notebook == nb.id }
          // Open on screen while Drive has another device's change: both are dealt with once she closes it.
          if (nb.id in waiting) continue
          val pdf = remote.firstOrNull { it.kind == PDF && it.notebook == nb.id }
          val name = fileName(nb.title)
          if (changed || zip == null || zip.updated != null && zip.updated != nb.updated) {
            val version = tmp.outputStream().use { BackupArchive.writeNotebook(context, snapshot, nb.id, it) }
            // Another device may have sent its own since the list was read: leave that for the next round.
            val now = zip?.let { current(token, it.id) }
            if (now != null && now.updated != zip.updated && now.updated != nb.updated) {
              waiting += nb.id
              continue
            }
            upload(token, tmp, zip?.id, folder, "$name.zip", BackupArchive.MIME, mapOf(KIND to NOTEBOOK, NOTEBOOK_ID to nb.id, UPDATED to nb.updated.toString(), DEVICE to me))
            version?.let { repo.shared(nb.id, it.version, it.hash) }
          }
          var pdfSent = false
          if (pdfOn) {
            pdfSent = before?.pdf == true && !changed && pdf != null
            if (!pdfSent && makePdf(context, nb, tmp)) {
              upload(token, tmp, pdf?.id, folder, "$name.pdf", "application/pdf", mapOf(KIND to PDF, NOTEBOOK_ID to nb.id))
              pdfSent = true
            }
          } else if (pdf != null) {
            trash(token, pdf.id)
          }
          sent[nb.id] = Sent(sig, pdfSent)
          // Kept after each notebook, so an interrupted backup carries on where it stopped.
          saveSent(context, sent)
        }
        if (waiting.isNotEmpty()) {
          markDirty(context)
          if (waiting.any { it != openNotebook }) backupSoon(context, delaySeconds = 60)
        }
        // A notebook this tablet sent and has since erased for good (not just put in Recently deleted):
        // its files go to Drive's trash, where they can still be found for 30 days. Only ones this
        // tablet sent: a new or cleared tablet has sent nothing, so it never removes anything.
        val here = live.map { it.id }.toSet()
        for (id in sent.keys - here) {
          remote.filter { it.notebook == id }.forEach { trash(token, it.id) }
          sent.remove(id)
        }
        saveSent(context, sent)
        // The old single backup file is replaced by these (it stays in Drive's trash for 30 days).
        remote.filter { it.kind == null && it.name == FILE_NAME }.forEach { trash(token, it.id) }
        prefs(context).edit().remove("file_id").apply()
        save(context) { it.copy(lastSuccess = System.currentTimeMillis(), error = null, running = false) }
      } catch (t: Throwable) {
        merging.value = false
        markDirty(context)
        save(context) { it.copy(running = false) }
        throw t
      } finally {
        snapshot.delete()
        tmp.delete()
      }
    }

  /**
   * What another device takes from the settings file, boiled down: her folders and what a restore
   * merges (`BackupArchive.mergeSettings`: saved colours, own shapes and papers). Keep the two in step.
   */
  private fun settingsSignature(s: com.tali.notes.data.AppSettings, folders: List<com.tali.notes.data.Folder>): String {
    val j = com.tali.notes.data.ItemCodec.json
    val text = listOf(
      s.savedColors.toString(),
      s.highlighterColors.toString(),
      j.encodeToString(kotlinx.serialization.builtins.ListSerializer(com.tali.notes.model.CustomShape.serializer()), s.customShapes),
      j.encodeToString(kotlinx.serialization.builtins.ListSerializer(com.tali.notes.model.CustomPaper.serializer()), s.customPapers),
      folders.joinToString(";") { "${it.id}|${it.name}|${it.color}|${it.parentId}|${it.position}" },
    ).joinToString(";")
    return java.security.MessageDigest.getInstance("SHA-256").digest(text.toByteArray()).joinToString("") { "%02x".format(it) }
  }

  /** A PDF of the notebook (A4 pages, pictures at print quality), written to [out]. */
  private suspend fun makePdf(context: Context, nb: NotebookMeta, out: File): Boolean {
    val app = context.talisApp
    val s = app.settings.settings.value
    val items = runCatching { app.repository.loadItems(nb.id) }.getOrNull()?.filterNot { it is com.tali.notes.model.AudioItem } ?: return false
    return runCatching {
        Exporter.pdf(
          items,
          nb.paper,
          PdfLayout.A4_PAGES,
          out,
          app.repository.images,
          fixedPages = s.pageGuides,
          pageCount = nb.pages,
          dark = nb.dark,
          custom = nb.customPaper?.let { id -> s.customPapers.firstOrNull { it.id == id } },
          quality = PdfQuality.BALANCED,
          landscape = nb.landscape,
          inkBetweenPages = s.inkBetweenPages,
          pageAspect = nb.pageAspect,
        )
      }
      .onFailure { CrashLog.recovered(context, it) }
      .isSuccess && out.length() > 0
  }

  /**
   * Brings the Drive backup back (a new tablet, or after reinstalling): her settings and folders
   * first, then every notebook, each merged in. Older single-file backups still restore. Cut short
   * (the app stopped, no network: [Offline]), the next go carries on after what came in already.
   */
  suspend fun restore(context: Context, token: String): NotesRepository.MergeResult = turn.withLock { restoreAll(context, token) }

  /** A restore from the start, not one carrying on. */
  internal fun freshRestore(context: Context) = prefs(context).edit().remove("restored").apply()

  private suspend fun restoreAll(context: Context, token: String): NotesRepository.MergeResult =
    withContext(Dispatchers.IO) {
      seedHistory(context)
      val p = prefs(context)
      val remote = online { findFolder(token)?.let { listFolder(token, it) } }.orEmpty()
      val settings = remote.filter { it.kind == SETTINGS }
      class Part(val id: String, val key: String, val notebook: String? = null)
      val parts =
        (settings + remote.filter { it.kind == NOTEBOOK }).map { Part(it.id, "${it.id}|${it.updated}", it.notebook) }
          .ifEmpty { listOfNotNull(online { findBackup(token) }).map { Part(it, it) } }
      if (parts.isEmpty()) throw BackupArchive.InvalidBackup(later(R.string.there_s_no_backup_in_this))
      val done = p.getStringSet("restored", null).orEmpty().toMutableSet()
      var total = NotesRepository.MergeResult(0, 0, 0, emptySet())
      var failed: Throwable? = null
      var restored = done.size
      val tmp = File.createTempFile("drive-restore-", ".zip", context.cacheDir)
      try {
        parts.forEachIndexed { i, part ->
          if (part.key in done) return@forEachIndexed
          BackupJobs.progress(i, parts.size)
          // Fetched whole first: what goes wrong here is the network, and after it the file itself.
          try {
            online { download(token, part.id) { input -> tmp.outputStream().use { input.copyTo(it) } } }
          } catch (e: NotFound) {
            return@forEachIndexed
          }
          // Open on screen: never replaced underneath her. The catch-up brings it once it's closed.
          if (part.notebook != null && part.notebook == openNotebook) return@forEachIndexed
          // One file that can't be read doesn't stop the others coming in.
          try {
            total += tmp.inputStream().use { BackupArchive.restore(context, it) }
            restored++
          } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
          } catch (t: Throwable) {
            if (t !is BackupArchive.InvalidBackup) CrashLog.recovered(context, t)
            failed = t
          }
          done += part.key
          p.edit().putStringSet("restored", done.toSet()).apply()
        }
      } finally {
        tmp.delete()
      }
      p.edit().remove("restored").apply()
      settings.firstOrNull()?.updated?.let { p.edit().putLong("settings_seen", it).apply() }
      failed?.let { if (restored == 0) throw it }
      // The library says what came in and puffs away what left, as for the automatic catch-up.
      report(total.copy(updated = total.added + total.updated))
      total
    }

  /** Runs [block], telling trouble reaching Drive ([Offline]) from anything else. */
  private inline fun <T> online(block: () -> T): T =
    try {
      block()
    } catch (e: NotFound) {
      throw e
    } catch (e: IOException) {
      throw Offline(e)
    }

  private val timers = kotlinx.coroutines.CoroutineScope(kotlinx.coroutines.SupervisorJob() + Dispatchers.Main)
  private var idle: kotlinx.coroutines.Job? = null
  private var watcher: kotlinx.coroutines.Job? = null

  /**
   * Something was saved. In the library (made, deleted, moved, renamed, a folder) it goes up a few
   * seconds later; in a notebook left open, once she has stopped writing for half a minute (closing
   * it or leaving the app sends it sooner).
   */
  fun changed(context: Context) {
    val app = context.applicationContext
    if (!available || !flow(app).value.enabled) return
    timers.launch {
      idle?.cancel()
      if (openNotebook == null) backupSoon(app)
      else idle = timers.launch {
        kotlinx.coroutines.delay(WRITING_MS)
        backupSoon(app, delaySeconds = 0)
      }
    }
  }

  /** While the app is on screen, looks every 10 seconds for what another device sent. */
  fun watching(context: Context, on: Boolean) {
    val app = context.applicationContext
    watcher?.cancel()
    watcher = null
    if (!on) return
    syncSoon(app)
    watcher = timers.launch {
      while (true) {
        kotlinx.coroutines.delay(LOOK_MS)
        syncSoon(app)
      }
    }
  }

  /** The notebook open on screen right now: never replaced from Drive underneath her. */
  @Volatile var openNotebook: String? = null

  /** The first-open card is asking whether to restore: nothing goes up or comes down until she says. */
  @Volatile var deciding = false

  private val syncing = java.util.concurrent.atomic.AtomicBoolean(false)

  /**
   * Catches up with Drive when the app opens or comes back (another device may have backed up since):
   * notebooks that are newer there, or new to this device, are brought in (merged: a newer notebook
   * replaces the older one here), and settings and folders another device changed. Quiet: no consent
   * screen, nothing shown if Drive can't be reached. Only with Drive backup on.
   */
  fun syncSoon(context: Context) {
    val app = context.applicationContext
    if (!available || !flow(app).value.enabled) return
    if (deciding || BackupJobs.pending(app) != null) return
    val last = prefs(app).getLong("synced_at", 0L)
    if (System.currentTimeMillis() - last < SYNC_GAP_MS) return
    if (!syncing.compareAndSet(false, true)) return
    kotlinx.coroutines.CoroutineScope(Dispatchers.IO).launch {
      try {
        val auth = runCatching { authorize(app) }.getOrNull() as? Auth.Token ?: return@launch
        // A backup or restore is running: it looks at what's on Drive itself.
        if (!turn.tryLock()) return@launch
        val news = try { syncNow(app, auth.value) } finally { turn.unlock() }
        prefs(app).edit().putLong("synced_at", System.currentTimeMillis()).apply()
        report(news)
      } catch (t: Throwable) {
        if (t !is IOException) CrashLog.recovered(app, t)
      } finally {
        merging.value = false
        syncing.set(false)
      }
    }
  }

  /**
   * What the last catch-up changed (shown once by the library, then cleared): notebooks brought in or
   * updated ([NotesRepository.MergeResult.updated] counts both here), and what another device deleted
   * or brought back, which the library puffs away.
   */
  val synced = MutableStateFlow<NotesRepository.MergeResult?>(null)

  /**
   * True while another device's changes are being merged in: the library holds what it shows, so a
   * deleted notebook doesn't vanish before the library knows to puff it away. Set for each merge
   * ([mergeIn]), cleared after [synced] (so the message, the mist and the list change land together).
   */
  val merging = MutableStateFlow(false)

  private var lapse: kotlinx.coroutines.Job? = null

  /**
   * Downloads file [id], then merges it in with the library held. Only the merge holds it, never the
   * download: a slow one kept the library from showing anything new for minutes, her own changes
   * included (Tali, 27 Dec 2026). The hold stays for the next file, so quick ones land together, and
   * lapses by itself after [HOLD_MS] if that one is slow to come. Null when [wanted] says no once the
   * file is here (its notebook was opened meanwhile).
   */
  private suspend fun mergeIn(context: Context, token: String, id: String, wanted: () -> Boolean = { true }): NotesRepository.MergeResult? {
    val file = File.createTempFile("drive-in-", ".zip", context.cacheDir)
    try {
      download(token, id) { input -> file.outputStream().use { input.copyTo(it) } }
      if (!wanted()) return null
      lapse?.cancel()
      merging.value = true
      try {
        return file.inputStream().use { BackupArchive.restore(context, it) }
      } finally {
        lapse = timers.launch {
          kotlinx.coroutines.delay(HOLD_MS)
          merging.value = false
        }
      }
    } finally {
      file.delete()
    }
  }

  private fun report(news: NotesRepository.MergeResult) {
    if (news.updated + news.trashed.size + news.restored.size + news.goneFolders.size + news.foldersChanged.size > 0) synced.value = news
  }

  /**
   * Merges notebook file [r] in if it holds a version that isn't in this device's (null when it
   * doesn't, or it couldn't be read). One open on screen isn't touched underneath her: it goes into
   * [waiting]. What's here now is marked as sent only when Drive holds just that.
   */
  private suspend fun bringIn(context: Context, token: String, r: Remote, waiting: MutableSet<String>): NotesRepository.MergeResult? {
    val repo = context.talisApp.repository
    val id = r.notebook ?: return null
    val at = r.updated ?: return null
    if (r.device == deviceId(context)) return null
    val here = (repo.notebooks.value + repo.trash.value).firstOrNull { it.id == id }
    if (here != null && (here.updated == at || repo.includes(id, at))) return null
    // An older one already looked at and left as it was.
    val looked = prefs(context).getString("looked_$id", null)
    if (here != null && looked == "$at") return null
    if (id == openNotebook) {
      waiting += id
      return null
    }
    val result =
      try {
        mergeIn(context, token, r.id, wanted = { id != openNotebook }) ?: run {
          waiting += id
          return null
        }
      } catch (e: kotlinx.coroutines.CancellationException) {
        throw e
      } catch (e: Throwable) {
        // One notebook's file failing doesn't stop the others, and it isn't covered up either, unless
        // it's broken (not a backup at all): then there's nothing in it to keep.
        if (e is BackupArchive.InvalidBackup && e !is BackupArchive.NewerBackup) {
          if (here != null) prefs(context).edit().putString("looked_$id", "$at").apply()
          return null
        }
        if (e !is IOException && e !is BackupArchive.InvalidBackup) CrashLog.recovered(context, e)
        waiting += id
        return null
      }
    prefs(context).edit().putString("looked_$id", "$at").apply()
    val sent = sent(context)
    if (id in result.changed && id !in result.resend) {
      // It now matches Drive: nothing to send back for it.
      (repo.notebooks.value + repo.trash.value).firstOrNull { it.id == id }?.let { nb -> sent[id] = Sent(signature(nb), sent[id]?.pdf == true) }
    } else if (id in result.resend) {
      // Both devices' changes are in it now: send it, and the version kept beside it.
      sent[id]?.let { sent[id] = Sent("", false) }
      markDirty(context)
    }
    saveSent(context, sent)
    return result.copy(updated = result.added + result.updated, added = 0, goneFolders = emptySet())
  }

  /** Settings and folders another device sent since this one last saw them (null: none). */
  private suspend fun bringSettings(context: Context, token: String, remote: List<Remote>): NotesRepository.MergeResult? {
    val s = remote.firstOrNull { it.kind == SETTINGS } ?: return null
    val at = s.updated ?: return null
    if (s.device == null || s.device == deviceId(context) || at <= prefs(context).getLong("settings_seen", 0L)) return null
    val r =
      try {
        mergeIn(context, token, s.id) ?: return null
      } catch (e: BackupArchive.NewerBackup) {
        throw e
      } catch (e: BackupArchive.InvalidBackup) {
        return null
      }
    prefs(context).edit().putLong("settings_seen", at).apply()
    return r
  }

  /** Says in the library what a merge from elsewhere changed. */
  internal fun tell(r: NotesRepository.MergeResult) = report(r.copy(updated = r.added + r.updated, added = 0))

  /** The library shows what was brought in. */
  private fun finishBringing(news: NotesRepository.MergeResult) {
    report(news)
    merging.value = false
  }

  private suspend fun syncNow(context: Context, token: String): NotesRepository.MergeResult =
    withContext(Dispatchers.IO) {
      val folder = findFolder(token) ?: return@withContext NotesRepository.MergeResult(0, 0, 0, emptySet())
      val remote = listFolder(token, folder)
      val repo = context.talisApp.repository
      var news = NotesRepository.MergeResult(0, 0, 0, emptySet())
      // Settings and folders another device sent since this one last saw them.
      bringSettings(context, token, remote)?.let { news = news.copy(goneFolders = it.goneFolders, foldersChanged = it.foldersChanged) }
      seedHistory(context)
      // What's written on an open page changes a notebook's time without the lists hearing of it.
      repo.refresh()
      val local = (repo.notebooks.value + repo.trash.value).map { it.id }.toSet()
      val sent = sent(context).keys
      val waiting = mutableSetOf<String>()
      for (r in remote.filter { it.kind == NOTEBOOK && it.notebook != null }) {
        // Sent from here and erased since: its Drive file goes on the next backup, don't bring it back.
        if (r.notebook !in local && r.notebook in sent) continue
        bringIn(context, token, r, waiting)?.let { news += it }
      }
      if (news.resend.isNotEmpty()) backupSoon(context)
      news
    }

  /** What Drive holds for one file right now; null when it's gone. */
  private fun current(token: String, id: String): Remote? {
    val conn = open("$API/files/$id?fields=${query("id,name,trashed,appProperties")}", token)
    try {
      check(conn)
    } catch (e: NotFound) {
      return null
    }
    return remote(readJson(conn))
  }

  private inline fun <T> download(token: String, id: String, read: (java.io.InputStream) -> T): T {
    val conn = open("$API/files/$id?alt=media", token)
    check(conn)
    return conn.inputStream.use(read)
  }

  // How long things wait (the owner, 7 Dec 2026, the same as the iPad app's `CloudBackup.Wait`):
  // changes should reach the other device as soon as she's done.
  /** The least time between two looks for what another device sent. */
  private const val SYNC_GAP_MS = 10_000L
  /** After a change in the library (new, deleted, moved, renamed, a folder): a burst becomes one upload. */
  private const val QUICK_S = 3L
  /** After closing a notebook, or leaving the app. */
  const val CLOSED_S = 1L
  /** How long the library waits, held, for the next of another device's files after one was merged in. */
  private const val HOLD_MS = 2_000L
  /** While writing in a notebook that stays open: once she has stopped for this long. */
  private const val WRITING_MS = 30_000L
  /** While the app is on screen: how often it looks for what another device sent. */
  private const val LOOK_MS = 10_000L

  /** Drive couldn't be reached during a restore: it carries on later. */
  class Offline(cause: Throwable) : IOException(cause)

  private class NotFound : IOException("Not found")
  /** Her Google Drive has no room left (403 "storageQuotaExceeded"). */
  private class DriveFull : IllegalStateException(later(R.string.google_drive_is_full))

  private fun open(url: String, token: String, method: String = "GET"): HttpURLConnection =
    (URL(url).openConnection() as HttpURLConnection).apply {
      requestMethod = method
      connectTimeout = 20_000
      readTimeout = 60_000
      setRequestProperty("Authorization", "Bearer $token")
    }

  private fun check(conn: HttpURLConnection) {
    val code = conn.responseCode
    if (code == 404) throw NotFound()
    // Her Drive is full: say so, not "refused access".
    if (code == 403 && runCatching { conn.errorStream?.use { it.readBytes().decodeToString() } }.getOrNull()?.contains("storageQuotaExceeded") == true) {
      throw DriveFull()
    }
    if (code == 401 || code == 403) throw IllegalStateException(later(R.string.google_drive_refused_access_n, code))
    if (code !in 200..299) throw IOException(later(R.string.google_drive_error_n, code))
  }

  private fun readJson(conn: HttpURLConnection): JsonObject = json.parseToJsonElement(conn.inputStream.use { it.readBytes().decodeToString() }).jsonObject

  private fun query(q: String) = URLEncoder.encode(q, "UTF-8")

  private fun escape(name: String) = name.replace("\\", "\\\\").replace("'", "\\'")

  private fun findFolder(token: String): String? {
    val q = "mimeType='application/vnd.google-apps.folder' and name='${escape(FOLDER_NAME)}' and trashed=false"
    val list = open("$API/files?q=${query(q)}&spaces=drive&fields=files(id)", token).also(::check).let(::readJson)
    return list["files"]?.jsonArray?.firstOrNull()?.jsonObject?.get("id")?.jsonPrimitive?.content
  }

  private fun findOrCreateFolder(token: String): String {
    findFolder(token)?.let { return it }
    val conn = open("$API/files?fields=id", token, "POST")
    conn.doOutput = true
    conn.setRequestProperty("Content-Type", "application/json; charset=UTF-8")
    val meta = JsonObject(mapOf("name" to JsonPrimitive(FOLDER_NAME), "mimeType" to JsonPrimitive("application/vnd.google-apps.folder")))
    conn.outputStream.use { it.write(meta.toString().encodeToByteArray()) }
    check(conn)
    return readJson(conn)["id"]!!.jsonPrimitive.content
  }

  private fun remote(o: JsonObject): Remote {
    val props = o["appProperties"]?.jsonObject
    return Remote(
      o["id"]!!.jsonPrimitive.content,
      o["name"]?.jsonPrimitive?.content.orEmpty(),
      props?.get(KIND)?.jsonPrimitive?.content,
      props?.get(NOTEBOOK_ID)?.jsonPrimitive?.content,
      props?.get(UPDATED)?.jsonPrimitive?.content?.toLongOrNull(),
      props?.get(DEVICE)?.jsonPrimitive?.content,
    )
  }

  /** Every file in the backup folder (the app only ever sees its own files). */
  private fun listFolder(token: String, folder: String): List<Remote> {
    val out = mutableListOf<Remote>()
    var page: String? = null
    do {
      val q = "'$folder' in parents and trashed=false"
      val url = "$API/files?q=${query(q)}&spaces=drive&pageSize=1000&fields=${query("nextPageToken,files(id,name,appProperties)")}" + (page?.let { "&pageToken=${query(it)}" } ?: "")
      val res = open(url, token).also(::check).let(::readJson)
      res["files"]?.jsonArray?.forEach { f ->
        out += remote(f.jsonObject)
      }
      page = res["nextPageToken"]?.jsonPrimitive?.content
    } while (page != null)
    return out
  }

  private fun findBackup(token: String): String? {
    val q = "name='${escape(FILE_NAME)}' and trashed=false"
    val list = open("$API/files?q=${query(q)}&spaces=drive&orderBy=modifiedTime%20desc&fields=files(id)", token).also(::check).let(::readJson)
    return list["files"]?.jsonArray?.firstOrNull()?.jsonObject?.get("id")?.jsonPrimitive?.content
  }

  /** Moves a file to Drive's trash (it can be brought back there for 30 days). */
  private fun trash(token: String, id: String) {
    val conn = open("$API/files/$id?fields=id", token, "POST")
    conn.setRequestProperty("X-HTTP-Method-Override", "PATCH")
    conn.doOutput = true
    conn.setRequestProperty("Content-Type", "application/json; charset=UTF-8")
    conn.outputStream.use { it.write(JsonObject(mapOf("trashed" to JsonPrimitive(true))).toString().encodeToByteArray()) }
    runCatching { check(conn) }.onFailure { if (it !is NotFound) throw it }
  }

  /**
   * Resumable upload, which works for any size: start a session, then send the bytes. Replaces
   * [existingId] (renaming it to [name]) or makes a new file in [folderId]. Returns the file id.
   */
  private fun upload(token: String, file: File, existingId: String?, folderId: String, name: String, mime: String, props: Map<String, String>): String =
    try {
      uploadOnce(token, file, existingId, folderId, name, mime, props)
    } catch (e: NotFound) {
      // The file went in the meantime: make it again.
      if (existingId == null) throw e
      uploadOnce(token, file, null, folderId, name, mime, props)
    }

  private fun uploadOnce(token: String, file: File, existingId: String?, folderId: String, name: String, mime: String, props: Map<String, String>): String {
    val start =
      if (existingId == null) open("$UPLOAD/files?uploadType=resumable&fields=id", token, "POST")
      else open("$UPLOAD/files/$existingId?uploadType=resumable&fields=id", token, "POST").apply { setRequestProperty("X-HTTP-Method-Override", "PATCH") }
    start.doOutput = true
    start.setRequestProperty("Content-Type", "application/json; charset=UTF-8")
    start.setRequestProperty("X-Upload-Content-Type", mime)
    start.setRequestProperty("X-Upload-Content-Length", file.length().toString())
    val fields = mutableMapOf<String, kotlinx.serialization.json.JsonElement>("name" to JsonPrimitive(name), "appProperties" to JsonObject(props.mapValues { JsonPrimitive(it.value) }))
    if (existingId == null) fields["parents"] = JsonArray(listOf(JsonPrimitive(folderId)))
    start.outputStream.use { it.write(JsonObject(fields).toString().encodeToByteArray()) }
    check(start)
    val session = start.getHeaderField("Location") ?: throw IOException(later(R.string.google_drive_didn_t_start_the))
    val put = (URL(session).openConnection() as HttpURLConnection).apply {
      requestMethod = "PUT"
      doOutput = true
      connectTimeout = 20_000
      readTimeout = 120_000
      setFixedLengthStreamingMode(file.length())
      setRequestProperty("Content-Type", mime)
    }
    file.inputStream().use { input -> put.outputStream.use { input.copyTo(it) } }
    check(put)
    return readJson(put)["id"]!!.jsonPrimitive.content
  }

  private suspend fun <T> Task<T>.await(): T =
    suspendCancellableCoroutine { cont ->
      addOnSuccessListener { cont.resume(it) }
      addOnFailureListener { cont.resumeWithException(it) }
      addOnCanceledListener { cont.cancel() }
    }
}
