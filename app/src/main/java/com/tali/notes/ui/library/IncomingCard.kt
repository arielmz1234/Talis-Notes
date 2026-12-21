package com.tali.notes.ui.library

import com.tali.notes.later
import androidx.compose.ui.res.stringResource
import com.tali.notes.R
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.CloudSync
import androidx.compose.material.icons.outlined.CloudUpload
import com.tali.notes.backup.AutoBackup
import com.tali.notes.backup.DriveBackup
import com.tali.notes.backup.BackupJobs
import com.tali.notes.backup.BackupJobs.Place
import androidx.compose.runtime.collectAsState
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.tali.notes.Incoming
import com.tali.notes.backup.BackupArchive
import com.tali.notes.theme.Tali
import com.tali.notes.ui.components.PrimaryButton
import com.tali.notes.ui.components.ButtonRow
import com.tali.notes.ui.components.QuietButton

/** A backup file came from another app: restore it (merged into her notebooks)? */
@Composable
fun IncomingCard(files: Incoming.Files, onDismiss: () -> Unit) = RestoreCard(files, onDismiss)

/** "Backup conflict found. “Statics” was changed on two devices, so both versions were kept." (Nothing for none.) */
internal fun conflictWords(kept: List<com.tali.notes.data.KeptCopy>): String =
  when (kept.size) {
    0 -> ""
    1 -> later(R.string.conflict_found_in_n, kept[0].title)
    else -> later(R.string.conflicts_found_n, kept.size)
  }

/** Which card the first-open welcome is showing. */
private enum class WelcomeStep { WHERE, DRIVE, FILE }

/**
 * The first time the app opens with nothing in it (a new device, or the app installed again). First
 * it asks where to back up: Google Drive or a backup file kept up to date by itself (or no backup
 * for now). Drive is turned on there and then, before a second card asks whether she used the app
 * before: if so, everything comes back from that same backup (she can close the card meanwhile, see
 * [BackupJobs]); otherwise she starts fresh. (A file is turned on by picking it, on the second card.)
 */
@Composable
fun WelcomeRestoreCard(onDismiss: () -> Unit) {
  val c = Tali.colors
  val context = LocalContext.current
  var step by remember { mutableStateOf(WelcomeStep.WHERE) }
  val jobs by BackupJobs.state.collectAsState()
  val auto by AutoBackup.status(context).collectAsState()
  // A restored file that can't be written to: she still has to choose where to keep backing up.
  var needsPlace by remember { mutableStateOf(false) }

  val drive = rememberDriveAuth()
  // Starting fresh with a file: where the new backup file goes (backed up into straight away).
  val create =
    androidx.activity.compose.rememberLauncherForActivityResult(androidx.activity.result.contract.ActivityResultContracts.CreateDocument(BackupArchive.MIME)) { uri ->
      if (uri != null) BackupJobs.run(context, Place.AUTO, later(R.string.saving_backup)) { AutoBackup.choose(context, uri) }
    }
  // Restoring from a file: her old backup file, which the app then keeps backing up into.
  val open =
    androidx.activity.compose.rememberLauncherForActivityResult(androidx.activity.result.contract.ActivityResultContracts.OpenDocument()) { uri ->
      if (uri != null) BackupJobs.restore(context, Place.AUTO, listOf(uri))
    }

  // However the card goes (a restore started, starting fresh, a tap outside), the backup gets to work.
  androidx.compose.runtime.DisposableEffect(Unit) {
    onDispose {
      if (DriveBackup.deciding) {
        DriveBackup.deciding = false
        DriveBackup.syncSoon(context)
        DriveBackup.backupSoon(context)
      }
    }
  }
  // Once the backup is set up (and anything restored), the card simply goes: the library shows the rest.
  val before = remember { jobs.finished?.id }
  androidx.compose.runtime.LaunchedEffect(jobs.finished) {
    val f = jobs.finished ?: return@LaunchedEffect
    if (f.id == before || f.note.failed || step == WelcomeStep.WHERE) return@LaunchedEffect
    if (step == WelcomeStep.DRIVE && f.place == Place.DRIVE) onDismiss()
    if (step == WelcomeStep.FILE && f.place == Place.AUTO) if (AutoBackup.status(context).value.enabled) onDismiss() else needsPlace = true
  }
  val phone = androidx.compose.ui.platform.LocalConfiguration.current.screenWidthDp < PHONE_DP
  // Each step is a card of its own: picking a way to back up closes this one and opens the next.
  androidx.compose.runtime.key(step) {
    when (step) {
      WelcomeStep.WHERE ->
        DialogCard({ onDismiss() }, width = 640) {
          Text(stringResource(R.string.where_should_notes_be_backed_up), style = MaterialTheme.typography.titleLarge, color = c.ink)
          Spacer(Modifier.height(10.dp))
          val turningOn = jobs.words(Place.DRIVE)
          com.tali.notes.ui.components.WorkingText(turningOn ?: stringResource(R.string.welcome_backup_body), style = MaterialTheme.typography.bodyMedium, color = if (turningOn != null) c.blue else c.inkMuted)
          Spacer(Modifier.height(18.dp))
          val tiles: @Composable (Modifier) -> Unit = { tile ->
            if (DriveBackup.available) {
              RestoreChoice(tile, Icons.Outlined.CloudUpload, stringResource(R.string.google_drive), stringResource(R.string.welcome_drive_body), recommended = true) {
                drive(later(R.string.turning_on_backup)) {
                  // Nothing goes up or comes down until she has said whether to restore.
                  DriveBackup.deciding = true
                  DriveBackup.enable(context)
                  step = WelcomeStep.DRIVE
                  null
                }
              }
            }
            RestoreChoice(tile, Icons.Outlined.CloudSync, stringResource(R.string.a_backup_file), stringResource(R.string.welcome_file_body)) { if (!jobs.busy) step = WelcomeStep.FILE }
          }
          val fade = Modifier.fillMaxWidth().graphicsLayer { alpha = if (jobs.busy) 0.5f else 1f }
          if (phone) Column(fade, verticalArrangement = Arrangement.spacedBy(10.dp)) { tiles(Modifier.fillMaxWidth()) }
          else Row(fade.height(androidx.compose.foundation.layout.IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(10.dp)) { tiles(Modifier.weight(1f).fillMaxHeight()) }
          Spacer(Modifier.height(18.dp))
          Text(stringResource(R.string.you_can_back_up_later), style = MaterialTheme.typography.bodySmall, color = c.inkFaint)
          Spacer(Modifier.height(14.dp))
          ButtonRow(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
            QuietButton(stringResource(R.string.no_backup_for_now), onClick = onDismiss)
          }
        }
      WelcomeStep.DRIVE, WelcomeStep.FILE -> {
        val viaDrive = step == WelcomeStep.DRIVE
        val place = if (viaDrive) Place.DRIVE else Place.AUTO
        val busy = jobs.place == place
        val said = jobs.words(place)
        DialogCard({ onDismiss() }, width = 520) {
          Text(stringResource(R.string.used_the_app_before), style = MaterialTheme.typography.titleLarge, color = c.ink)
          Spacer(Modifier.height(10.dp))
          com.tali.notes.ui.components.WorkingText(
            said ?: stringResource(if (viaDrive) R.string.welcome_restore_drive_body else R.string.welcome_restore_file_body),
            style = MaterialTheme.typography.bodyMedium,
            color = if (jobs.failed(place)) c.danger else if (said != null) c.blue else c.inkMuted,
          )
          if (busy) {
            Spacer(Modifier.height(8.dp))
            Text(stringResource(R.string.restore_carries_on), style = MaterialTheme.typography.bodySmall, color = c.inkMuted)
          }
          Spacer(Modifier.height(20.dp))
          ButtonRow(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.End)) {
            when {
              busy -> QuietButton(stringResource(R.string.close), onClick = onDismiss)
              needsPlace && !auto.enabled -> PrimaryButton(stringResource(R.string.choose_a_place)) { create.launch(AutoBackup.FILE_NAME) }
              viaDrive -> {
                QuietButton(stringResource(R.string.start_fresh), onClick = onDismiss)
                PrimaryButton(stringResource(R.string.restore_from_drive)) {
                  DriveBackup.deciding = false
                  BackupJobs.restore(context, Place.DRIVE)
                }
              }
              else -> {
                QuietButton(stringResource(R.string.start_fresh)) { create.launch(AutoBackup.FILE_NAME) }
                PrimaryButton(stringResource(R.string.pick_backup_file)) { open.launch(arrayOf(BackupArchive.MIME, "application/x-zip-compressed", "application/octet-stream")) }
              }
            }
          }
        }
      }
    }
  }
}

/**
 * One way to restore: a tile with an icon, a name and a line about it. Pressed, a tile washes lilac
 * and sinks in a little. The [recommended] one (Google Drive, which keeps backing up afterwards)
 * wears an accent outline and a small *Recommended* tag, but isn't picked for her.
 */
@Composable
private fun RestoreChoice(modifier: Modifier, icon: androidx.compose.ui.graphics.vector.ImageVector, title: String, body: String, recommended: Boolean = false, onClick: () -> Unit) {
  val c = Tali.colors
  val tint = Color(if (c.isDark) 0xFF6FD3B5 else 0xFF1C8466)
  val press = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
  val pressed by press.collectIsPressedAsState()
  val wash by androidx.compose.animation.animateColorAsState(if (pressed) c.accentSoft else c.surface.copy(alpha = 0.7f), tween(if (pressed) 90 else 220), label = "wash")
  val sink by androidx.compose.animation.core.animateFloatAsState(if (pressed) 0.97f else 1f, tween(if (pressed) 90 else 220), label = "sink")
  Column(
    modifier.graphicsLayer { scaleX = sink; scaleY = sink }.clip(RoundedCornerShape(18.dp)).background(wash)
      .border(if (recommended) 1.5.dp else 1.dp, if (recommended) c.accent else c.line, RoundedCornerShape(18.dp)).clickable(interactionSource = press, indication = null, onClick = onClick).padding(14.dp),
  ) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
      Icon(icon, null, tint = tint, modifier = Modifier.size(24.dp))
      if (recommended) {
        Spacer(Modifier.weight(1f))
        Text(
          stringResource(R.string.recommended),
          style = MaterialTheme.typography.labelSmall,
          color = c.onAccent,
          modifier = Modifier.clip(RoundedCornerShape(50)).background(c.accentBrush).padding(horizontal = 8.dp, vertical = 3.dp),
        )
      }
    }
    Spacer(Modifier.height(8.dp))
    Text(title, style = MaterialTheme.typography.titleSmall, color = c.ink)
    Spacer(Modifier.height(2.dp))
    Text(body, style = MaterialTheme.typography.bodySmall, color = c.inkMuted)
  }
}

/** Her backup file was opened with the app: restore it (merging, never deleting)? She can close it while it runs. */
@Composable
private fun RestoreCard(files: Incoming.Files, onDismiss: () -> Unit) {
  val c = Tali.colors
  val context = LocalContext.current
  val jobs by BackupJobs.state.collectAsState()
  var started by remember { mutableStateOf(false) }
  val busy = started && jobs.place == Place.FILE
  val done = started && !busy
  DialogCard({ onDismiss() }, width = 480) {
    Text(if (done && !jobs.failed(Place.FILE)) stringResource(R.string.backup_restored) else stringResource(R.string.restore_this_backup), style = MaterialTheme.typography.titleLarge, color = c.ink)
    Spacer(Modifier.height(4.dp))
    Text(files.name ?: stringResource(R.string.backup_file), style = MaterialTheme.typography.bodySmall, color = c.inkFaint, maxLines = 1, overflow = TextOverflow.Ellipsis)
    Spacer(Modifier.height(14.dp))
    com.tali.notes.ui.components.WorkingText(
      (if (started) jobs.words(Place.FILE) else null) ?: stringResource(R.string.nothing_on_this_tablet_is_deleted),
      style = MaterialTheme.typography.bodyMedium,
      color = if (done && jobs.failed(Place.FILE)) c.danger else if (started) c.blue else c.inkMuted,
    )
    if (busy) {
      Spacer(Modifier.height(8.dp))
      Text(stringResource(R.string.restore_carries_on), style = MaterialTheme.typography.bodySmall, color = c.inkMuted)
    }
    Spacer(Modifier.height(20.dp))
    ButtonRow(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.End)) {
      when {
        busy -> QuietButton(stringResource(R.string.close), onClick = onDismiss)
        done -> PrimaryButton(stringResource(R.string.done), onClick = onDismiss)
        else -> {
          QuietButton(stringResource(R.string.cancel), onClick = onDismiss)
          PrimaryButton(stringResource(R.string.restore)) {
            if (jobs.busy) return@PrimaryButton
            BackupJobs.restoreOpened(context, files.uris.first())
            started = true
          }
        }
      }
    }
  }
}
