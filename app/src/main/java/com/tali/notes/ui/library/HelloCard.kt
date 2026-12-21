package com.tali.notes.ui.library

import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.WavingHand
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.tali.notes.BuildConfig
import com.tali.notes.R
import com.tali.notes.theme.Tali
import com.tali.notes.tr
import com.tali.notes.ui.components.ButtonRow
import com.tali.notes.ui.components.PrimaryButton
import com.tali.notes.ui.components.QuietButton

/**
 * A hello from Ariel, once, after some weeks of use: what would she like, what doesn't work, or just
 * hi, straight into an email.
 */
@Composable
fun HelloDialog(onClose: () -> Unit) {
  val c = Tali.colors
  val context = LocalContext.current
  DialogCard(onClose, width = 480) {
    Row(verticalAlignment = Alignment.CenterVertically) {
      Box(Modifier.size(48.dp).background(c.accentBrush, CircleShape), contentAlignment = Alignment.Center) {
        Icon(Icons.Outlined.WavingHand, null, tint = c.onAccent, modifier = Modifier.size(24.dp))
      }
      Spacer(Modifier.width(14.dp))
      Text(stringResource(R.string.hello_title), style = MaterialTheme.typography.titleLarge, color = c.ink)
    }
    Spacer(Modifier.height(14.dp))
    Text(stringResource(R.string.hello_body), style = MaterialTheme.typography.bodyMedium, color = c.inkMuted)
    Spacer(Modifier.height(24.dp))
    ButtonRow(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.End)) {
      QuietButton(stringResource(R.string.hello_later), onClick = onClose)
      PrimaryButton(stringResource(R.string.hello_contact)) {
        onClose()
        writeToAriel(context, tr(R.string.hello_subject))
      }
    }
  }
}

/** An email to the developer, ready to write (the share sheet when there's no email app). */
private fun writeToAriel(context: Context, subject: String) {
  val email = Intent(Intent.ACTION_SENDTO, Uri.parse("mailto:")).apply {
    putExtra(Intent.EXTRA_EMAIL, arrayOf(BuildConfig.SUPPORT_EMAIL))
    putExtra(Intent.EXTRA_SUBJECT, subject)
  }
  runCatching { context.startActivity(email) }.onFailure {
    val send = Intent(Intent.ACTION_SEND).apply {
      type = "text/plain"
      putExtra(Intent.EXTRA_EMAIL, arrayOf(BuildConfig.SUPPORT_EMAIL))
      putExtra(Intent.EXTRA_SUBJECT, subject)
    }
    runCatching { context.startActivity(Intent.createChooser(send, null)) }
  }
}
