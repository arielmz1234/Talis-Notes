package com.tali.notes.ui.library

import com.tali.notes.later
import androidx.compose.ui.res.stringResource
import com.tali.notes.R
import android.app.Activity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.IntentSenderRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.CloudDone
import androidx.compose.material.icons.outlined.CloudUpload
import androidx.compose.material.icons.outlined.FolderZip
import androidx.compose.material.icons.outlined.TabletAndroid
import androidx.compose.material.icons.outlined.PhoneAndroid
import androidx.compose.material.icons.outlined.KeyboardArrowDown
import androidx.compose.foundation.clickable
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.material.icons.outlined.CloudSync
import com.tali.notes.backup.AutoBackup
import com.tali.notes.talisApp
import com.tali.notes.backup.BackupArchive
import com.tali.notes.backup.DriveBackup
import com.tali.notes.backup.BackupJobs
import com.tali.notes.backup.BackupJobs.Place
import com.tali.notes.theme.Tali
import com.tali.notes.ui.library.CardBody
import com.tali.notes.ui.components.PrimaryButton
import com.tali.notes.ui.components.ButtonRow
import com.tali.notes.ui.components.QuietButton
import com.tali.notes.ui.components.ToggleRow
import com.tali.notes.ui.components.WorkingText
import com.tali.notes.ui.components.relativeTime

/**
 * Where her notes are kept safe: always on the tablet, in a backup file she can save anywhere, and
 * (once it's set up) automatically in her Google Drive.
 */
@Composable
fun BackupDialog(onDismiss: () -> Unit) {
  val c = Tali.colors
  val context = LocalContext.current
  // Kept by the app, not here: what's running still shows after leaving Backups and coming back.
  val jobs by BackupJobs.state.collectAsState()
  androidx.compose.runtime.DisposableEffect(Unit) { onDispose { BackupJobs.seen() } }

  val saveFile =
    rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument(BackupArchive.MIME)) { uri ->
      if (uri != null) BackupJobs.run(context, Place.FILE, later(R.string.saving_backup)) {
        context.contentResolver.openOutputStream(uri)?.use { BackupArchive.write(context, it) } ?: error(later(R.string.couldn_t_open_the_file))
        // A backup of her own: the library's "not backed up" banner goes for good.
        context.talisApp.settings.update { it.copy(seenTips = it.seenTips + BACKUP_NUDGE) }
        later(R.string.backup_saved)
      }
    }
  val openFiles =
    rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris ->
      if (uris.isNotEmpty()) BackupJobs.restore(context, Place.FILE, uris)
    }
  val openFolder =
    rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { tree ->
      if (tree != null) BackupJobs.restore(context, Place.FILE, listOf(tree))
    }

  DialogCard(onDismiss, width = 560) {
    Text(stringResource(R.string.backups), style = MaterialTheme.typography.titleLarge, color = c.ink)
    Spacer(Modifier.height(16.dp))
    CardBody {
    val phone = androidx.compose.ui.platform.LocalConfiguration.current.smallestScreenWidthDp < PHONE_DP
    BackupCard(if (phone) Icons.Outlined.PhoneAndroid else Icons.Outlined.TabletAndroid, stringResource(R.string.on_this_tablet), stringResource(R.string.every_stroke_is_saved_the_moment))
    // With Google Drive set up, it's the main automatic backup; saving into a file she picked stays
    // as the way for OneDrive, Dropbox or the tablet.
    if (DriveBackup.available) {
      Spacer(Modifier.height(10.dp))
      Box(Modifier.shownWhile(jobs.place == Place.DRIVE)) { DriveCard(jobs) }
    }
    Spacer(Modifier.height(10.dp))
    Box(Modifier.shownWhile(jobs.place == Place.AUTO)) { AutoCard(jobs, compact = DriveBackup.available) }
    Spacer(Modifier.height(10.dp))
    Box(Modifier.shownWhile(jobs.place == Place.FILE)) {
    BackupCard(
      Icons.Outlined.FolderZip,
      stringResource(R.string.backup_file),
      how = listOf(stringResource(R.string.everything_in_one_file_notebooks_pictures), stringResource(R.string.restoring_never_deletes_anything_notebooks_from)),
    ) {
      // What saving or restoring a file is doing (how restoring works is in the card's fold).
      jobs.words(Place.FILE)?.let { note ->
        WorkingText(note, style = MaterialTheme.typography.bodySmall, color = if (jobs.failed(Place.FILE)) c.danger else c.blue)
        Spacer(Modifier.height(10.dp))
      }
      @OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
      androidx.compose.foundation.layout.FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        // The one to set up is the automatic backup above; this is the extra copy.
        // Saving and restoring wear their own colours so they're not mistaken for each other.
        QuietButton(stringResource(R.string.save_backup_file), color = c.blue) { saveFile.launch(BackupArchive.fileName()) }
        QuietButton(stringResource(R.string.restore_files), color = restoreColor()) { openFiles.launch(arrayOf(BackupArchive.MIME, "application/x-zip-compressed", "application/octet-stream")) }
        QuietButton(stringResource(R.string.restore_folder), color = restoreColor()) { openFolder.launch(null) }
      }
    }
    }
    }
    Spacer(Modifier.height(18.dp))
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) { QuietButton(stringResource(R.string.done), onClick = onDismiss) }
  }
}

/**
 * One way of backing up. A short [body] shows as it is; a longer explanation goes in [how], folded
 * under *How it works* with a small arrow, so the card stays short.
 */
@Composable
private fun BackupCard(icon: ImageVector, title: String, body: String? = null, how: List<String> = emptyList(), actions: (@Composable () -> Unit)? = null) {
  val c = Tali.colors
  Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(c.surface.copy(alpha = 0.7f)).border(1.dp, c.line, RoundedCornerShape(18.dp)).padding(16.dp)) {
    Icon(icon, null, tint = c.blue, modifier = Modifier.size(22.dp))
    Spacer(Modifier.width(14.dp))
    Column(Modifier.weight(1f)) {
      Text(title, style = MaterialTheme.typography.titleSmall, color = c.ink)
      if (body != null) {
        Spacer(Modifier.height(2.dp))
        Text(body, style = MaterialTheme.typography.bodySmall, color = c.inkMuted)
      }
      if (how.isNotEmpty()) HowItWorks(how)
      if (actions != null) {
        Spacer(Modifier.height(12.dp))
        actions()
      }
    }
  }
}

/** Scrolls this card into view while its backup or restore is [running], also when Backups is opened again meanwhile. */
@Composable
private fun Modifier.shownWhile(running: Boolean): Modifier {
  val view = remember { androidx.compose.foundation.relocation.BringIntoViewRequester() }
  androidx.compose.runtime.LaunchedEffect(running) {
    if (!running) return@LaunchedEffect
    // Once it has been laid out with its line.
    androidx.compose.runtime.withFrameNanos {}
    view.bringIntoView()
  }
  return bringIntoViewRequester(view)
}

/** *How it works* and a small arrow; a tap unfolds [texts] under it (and the arrow turns over). */
@Composable
private fun HowItWorks(texts: List<String>) {
  val c = Tali.colors
  var open by androidx.compose.runtime.saveable.rememberSaveable { mutableStateOf(false) }
  val turn by androidx.compose.animation.core.animateFloatAsState(
    if (open) 180f else 0f,
    androidx.compose.animation.core.tween(220, easing = androidx.compose.animation.core.CubicBezierEasing(0.23f, 1f, 0.32f, 1f)),
    label = "how",
  )
  Row(
    Modifier.padding(top = 2.dp).clip(RoundedCornerShape(8.dp))
      .clickable { open = !open }
      .padding(vertical = 4.dp),
    verticalAlignment = Alignment.CenterVertically,
  ) {
    Text(stringResource(R.string.how_it_works), style = MaterialTheme.typography.bodySmall, color = c.accent)
    Spacer(Modifier.width(2.dp))
    Icon(Icons.Outlined.KeyboardArrowDown, null, tint = c.accent, modifier = Modifier.size(18.dp).graphicsLayer { rotationZ = turn })
  }
  androidx.compose.animation.AnimatedVisibility(
    open,
    enter = androidx.compose.animation.expandVertically(androidx.compose.animation.core.tween(240, easing = androidx.compose.animation.core.CubicBezierEasing(0.23f, 1f, 0.32f, 1f))) +
      androidx.compose.animation.fadeIn(androidx.compose.animation.core.tween(200, delayMillis = 40)),
    exit = androidx.compose.animation.shrinkVertically(androidx.compose.animation.core.tween(180)) + androidx.compose.animation.fadeOut(androidx.compose.animation.core.tween(120)),
  ) {
    Column(Modifier.padding(top = 2.dp, bottom = 4.dp)) {
      texts.forEachIndexed { i, t ->
        if (i > 0) Spacer(Modifier.height(6.dp))
        Text(t, style = MaterialTheme.typography.bodySmall, color = c.inkMuted)
      }
    }
  }
}

/** "Today, 14:20", "Yesterday, 09:05" or "12 Oct, 18:40": when the last automatic backup was saved. */
fun backedUpAt(millis: Long, now: Long = System.currentTimeMillis()): String {
  val time = java.text.SimpleDateFormat("HH:mm", java.util.Locale.UK).format(java.util.Date(millis))
  val day = java.util.Calendar.getInstance().apply { timeInMillis = millis }
  val today = java.util.Calendar.getInstance().apply { timeInMillis = now }
  fun same(a: java.util.Calendar, b: java.util.Calendar) = a.get(java.util.Calendar.YEAR) == b.get(java.util.Calendar.YEAR) && a.get(java.util.Calendar.DAY_OF_YEAR) == b.get(java.util.Calendar.DAY_OF_YEAR)
  val yesterday = (today.clone() as java.util.Calendar).apply { add(java.util.Calendar.DAY_OF_YEAR, -1) }
  val date =
    when {
      same(day, today) -> com.tali.notes.tr(R.string.backed_up_today)
      same(day, yesterday) -> com.tali.notes.tr(R.string.backed_up_yesterday)
      else -> java.text.SimpleDateFormat("d MMM", com.tali.notes.appLocale()).format(java.util.Date(millis))
    }
  return com.tali.notes.tr(R.string.n_n, date, time)
}

/** The backup that saves itself into one file she picked once (her Drive, OneDrive, the tablet…). */
@Composable
private fun AutoCard(jobs: BackupJobs.State, compact: Boolean = false) {
  val c = Tali.colors
  val context = LocalContext.current
  val note = jobs.words(Place.AUTO)
  val status by AutoBackup.status(context).collectAsState()
  val pick =
    rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument(BackupArchive.MIME)) { uri ->
      if (uri != null) BackupJobs.run(context, Place.AUTO, later(R.string.saving_backup)) { AutoBackup.choose(context, uri) }
    }
  if (compact && !status.enabled && note == null) {
    // Google Drive already backs up by itself: this is just the other way, kept to one line.
    Row(
      Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(c.surface.copy(alpha = 0.7f)).border(1.dp, c.line, RoundedCornerShape(18.dp)).padding(horizontal = 16.dp, vertical = 12.dp),
      verticalAlignment = Alignment.CenterVertically,
    ) {
      Icon(Icons.Outlined.CloudSync, null, tint = c.blue, modifier = Modifier.size(22.dp))
      Spacer(Modifier.width(14.dp))
      Column(Modifier.weight(1f)) {
        Text(stringResource(R.string.or_back_up_by_itself_into), style = MaterialTheme.typography.titleSmall, color = c.ink)
        Text(stringResource(R.string.for_onedrive_dropbox_or_the_tablet), style = MaterialTheme.typography.bodySmall, color = c.inkMuted)
      }
      Spacer(Modifier.width(10.dp))
      QuietButton(stringResource(R.string.choose)) { pick.launch(AutoBackup.FILE_NAME) }
    }
    return
  }
  BackupCard(
    if (status.enabled) Icons.Outlined.CloudDone else Icons.Outlined.CloudSync,
    stringResource(R.string.back_up_by_itself),
    if (status.enabled) {
      val file = status.fileName ?: AutoBackup.FILE_NAME
      // The place is kept as "this tablet" or the storage app's own name (Google Drive, OneDrive…).
      when (val place = status.place) {
        null -> stringResource(R.string.auto_backup_into_file_somewhere, file)
        "this tablet" -> stringResource(R.string.auto_backup_into_file_on_tablet, file)
        else -> stringResource(R.string.auto_backup_into_file_in_place, file, place)
      }
    }
    else stringResource(R.string.choose_a_place_once_and_the),
  ) {
    if (status.enabled) {
      WorkingText(
        when {
          note != null -> note
          status.running -> stringResource(R.string.backing_up_now)
          status.error != null -> status.error!!
          status.lastSuccess > 0 -> stringResource(R.string.last_backed_up_n, backedUpAt(status.lastSuccess))
          else -> stringResource(R.string.no_backup_yet)
        },
        style = MaterialTheme.typography.bodySmall,
        color = if (jobs.failed(Place.AUTO)) c.danger else if (note != null) c.blue else if (status.error != null) c.danger else c.inkFaint,
      )
      Spacer(Modifier.height(10.dp))
      ButtonRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        QuietButton(stringResource(R.string.back_up_now), color = c.blue) { BackupJobs.run(context, Place.AUTO, later(R.string.backing_up)) { if (AutoBackup.backupNow(context)) later(R.string.backed_up) else AutoBackup.status(context).value.error ?: later(R.string.couldn_t_save_the_backup) } }
        QuietButton(stringResource(R.string.change_place)) { pick.launch(AutoBackup.FILE_NAME) }
        QuietButton(stringResource(R.string.turn_off)) { AutoBackup.turnOff(context) }
      }
    } else {
      if (note != null) {
        WorkingText(note, style = MaterialTheme.typography.bodySmall, color = if (jobs.failed(Place.AUTO)) c.danger else c.blue)
        Spacer(Modifier.height(10.dp))
      }
      PrimaryButton(stringResource(R.string.choose_where_to_save)) { pick.launch(AutoBackup.FILE_NAME) }
    }
  }
}

/**
 * Runs something that needs Google Drive: gets a token (showing Google's account and consent screen
 * the first time), then the work, all under [label], so "Restoring from Drive…" hops from the
 * moment she taps.
 */
@Composable
internal fun rememberDriveAuth(): (String, suspend (String) -> String?) -> Unit {
  val context = LocalContext.current
  fun onRun(label: String, block: suspend () -> String?) = BackupJobs.run(context, Place.DRIVE, label, block)
  // What to do once Google hands back a token after the consent screen.
  var afterConsent by remember { mutableStateOf<((String) -> Unit)?>(null) }
  val consent =
    rememberLauncherForActivityResult(ActivityResultContracts.StartIntentSenderForResult()) { result ->
      val auth = if (result.resultCode == Activity.RESULT_OK) DriveBackup.authFromConsent(context, result.data) else null
      val next = afterConsent
      afterConsent = null
      if (auth is DriveBackup.Auth.Token && next != null) next(auth.value)
    }
  return { label, then ->
    onRun(label) {
      when (val auth = DriveBackup.authorize(context)) {
        is DriveBackup.Auth.Token -> then(auth.value)
        is DriveBackup.Auth.NeedsConsent -> {
          afterConsent = { token -> onRun(label) { then(token) } }
          consent.launch(IntentSenderRequest.Builder(auth.intent).build())
          null
        }
      }
    }
  }
}

/** Restoring wears teal everywhere in Backups, saving blue, so the two are never mistaken for each other. */
@Composable
private fun restoreColor() = if (Tali.colors.isDark) Color(0xFF6FD3B5) else Color(0xFF1C8466)

@Composable
private fun DriveCard(jobs: BackupJobs.State) {
  val c = Tali.colors
  val context = LocalContext.current
  val status by DriveBackup.status(context).collectAsState()
  val withToken = rememberDriveAuth()
  val note = jobs.words(Place.DRIVE)

  BackupCard(if (status.enabled) Icons.Outlined.CloudDone else Icons.Outlined.CloudUpload, stringResource(R.string.google_drive), how = listOf(stringResource(R.string.backs_up_by_itself_a_couple))) {
    ToggleRow(stringResource(R.string.back_up_automatically), status.enabled, { on ->
      if (on) withToken(later(R.string.backing_up_to_drive)) { token ->
        DriveBackup.enable(context)
        DriveBackup.backupNow(context, token)
        later(R.string.backed_up_to_google_drive)
      } else DriveBackup.disable(context)
    })
    if (status.enabled) {
      val settings by context.talisApp.settings.settings.collectAsState()
      ToggleRow(stringResource(R.string.also_keep_a_pdf_of_each), settings.drivePdf, { on ->
        context.talisApp.settings.update { it.copy(drivePdf = on) }
        DriveBackup.markDirty(context)
        DriveBackup.backupSoon(context, delaySeconds = 0)
      }, detail = stringResource(R.string.opens_on_any_computer_or_phone))
    }
    WorkingText(
      when {
        note != null -> note
        status.running -> stringResource(R.string.backing_up_now)
        status.error != null -> status.error!!
        status.lastSuccess > 0 -> stringResource(R.string.last_backup_n, relativeTime(status.lastSuccess))
        else -> stringResource(R.string.no_backup_yet)
      },
      style = MaterialTheme.typography.bodySmall,
      color = if (jobs.failed(Place.DRIVE)) c.danger else if (note != null) c.blue else if (status.error != null) c.danger else c.inkFaint,
    )
    Spacer(Modifier.height(10.dp))
    ButtonRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
      if (status.enabled) {
        QuietButton(stringResource(R.string.back_up_now), color = c.blue) {
          withToken(later(R.string.backing_up_to_drive)) { token ->
            DriveBackup.backupNow(context, token)
            later(R.string.backed_up_to_google_drive)
          }
        }
      }
      QuietButton(stringResource(R.string.restore_from_drive), color = restoreColor()) {
        withToken(later(R.string.restoring_from_drive)) {
          // It backs up there from now on, turned on first: whatever goes wrong in the restore
          // still comes in with the catch-up.
          DriveBackup.enable(context)
          BackupJobs.restore(context, Place.DRIVE)
          null
        }
      }
    }
  }
}
