package com.tali.notes

import android.app.Activity
import android.content.Context
import android.os.SystemClock
import com.google.android.play.core.review.ReviewManagerFactory
import java.time.LocalDate
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json

/**
 * Counts the days the app is used and picks the calm moment to ask something (see [AskTimes] for how
 * long that takes): back in the library after a real while in a notebook, a beat later. Never as the
 * app opens, and not on a run that began by saying the app had closed unexpectedly.
 */
object Moments {
  const val SETTLE_MS = 1500L
  /** How long in a notebook counts as having used it. */
  private const val REAL_WHILE_MS = 60_000L

  enum class Ask { RATING, HELLO }

  /** Goes up when she's back in the library after a real while in a notebook. */
  val calm = MutableStateFlow(0)
  /** The last [calm] that was looked at: each is looked at once, also if the library is drawn anew. */
  var heard = 0
  /** Not on this run (the last one ended badly). */
  var quiet = false
  private var inNotebook = false
  private var since = 0L

  private fun prefs(context: Context) = context.applicationContext.getSharedPreferences("moments", Context.MODE_PRIVATE)

  private fun times(context: Context): AskTimes = prefs(context).getString("times", null)?.let { runCatching { Json.decodeFromString<AskTimes>(it) }.getOrNull() } ?: AskTimes()

  private fun keep(context: Context, t: AskTimes) = prefs(context).edit().putString("times", Json.encodeToString(t)).apply()

  private fun today() = LocalDate.now().toEpochDay()

  /** The app is on screen. */
  fun used(context: Context) {
    val t = times(context)
    val now = t.used(today())
    if (now != t) keep(context, now)
  }

  fun opened() {
    if (!inNotebook) since = SystemClock.elapsedRealtime()
    inNotebook = true
  }

  fun closed(context: Context) {
    if (!inNotebook) return
    inNotebook = false
    if (SystemClock.elapsedRealtime() - since < REAL_WHILE_MS) return
    val t = times(context)
    keep(context, t.copy(notebooks = t.notebooks + 1))
    calm.value++
  }

  /** What to ask now, if anything; counted as asked. */
  fun ask(context: Context): Ask? {
    if (quiet || inNotebook) return null
    val t = times(context)
    val today = today()
    return when {
      t.wantsHello(today) -> Ask.HELLO.also { keep(context, t.copy(helloDay = today)) }
      t.wantsRating(today) -> Ask.RATING.also { keep(context, t.copy(ratedDay = today)) }
      else -> null
    }
  }

  /**
   * Google Play's own rating card. Play decides whether it really shows (it keeps its own limits, and
   * only for a copy installed from Play) and doesn't say, so nothing is shown when it doesn't.
   */
  fun askForRating(activity: Activity) {
    val manager = ReviewManagerFactory.create(activity)
    manager.requestReviewFlow().addOnCompleteListener { info ->
      if (info.isSuccessful && !activity.isFinishing) manager.launchReviewFlow(activity, info.result)
    }
  }
}
