package com.tali.notes

import kotlinx.serialization.Serializable

/**
 * When to ask for a rating and when to show Ariel's hello (the same rules as the iPad app's `AskTimes`).
 *
 * Both wait for real use, counted in different days the app was used: the rating from the 5th day,
 * at least a week after the first, once she has written in notebooks a few times, and again no sooner
 * than 120 days later; the hello once ever, from the 10th day, at least 15 days after the first.
 * The two are never within a week of each other. Days are numbers (days since 1970, local time).
 */
@Serializable
data class AskTimes(
  val firstDay: Long? = null,
  val lastDay: Long? = null,
  /** How many different days the app was used. */
  val days: Int = 0,
  /** How many times a notebook was closed after a real while in it. */
  val notebooks: Int = 0,
  val ratedDay: Long? = null,
  val helloDay: Long? = null,
) {
  fun used(day: Long): AskTimes = if (day == lastDay) this else copy(firstDay = firstDay ?: day, lastDay = day, days = days + 1)

  fun wantsRating(day: Long): Boolean {
    val first = firstDay ?: return false
    if (days < RATING_DAYS || day - first < RATING_AFTER || notebooks < RATING_NOTEBOOKS) return false
    if (ratedDay != null && day - ratedDay < RATING_AGAIN) return false
    return helloDay == null || day - helloDay >= APART
  }

  fun wantsHello(day: Long): Boolean {
    val first = firstDay ?: return false
    if (helloDay != null || days < HELLO_DAYS || day - first < HELLO_AFTER) return false
    return ratedDay == null || day - ratedDay >= APART
  }

  companion object {
    const val RATING_DAYS = 5
    const val RATING_AFTER = 7
    const val RATING_NOTEBOOKS = 5
    const val RATING_AGAIN = 120
    const val HELLO_DAYS = 10
    const val HELLO_AFTER = 15
    const val APART = 7
  }
}
