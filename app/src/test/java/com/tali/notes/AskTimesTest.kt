package com.tali.notes

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** The same cases as the iPad app's AskTimesTests. */
class AskTimesTest {
  /** Used on every one of [days], with a notebook closed each day. */
  private fun used(days: Iterable<Long>) = days.fold(AskTimes()) { t, d -> t.used(d).used(d).let { it.copy(notebooks = it.notebooks + 1) } }

  @Test
  fun ratingWaitsForRealUse() {
    assertFalse(AskTimes().wantsRating(100))
    assertFalse(used(100L..104L).wantsRating(104))
    assertTrue(used(100L..104L).wantsRating(107))
    assertFalse(used(listOf(100L, 110, 120, 130)).wantsRating(130))
    assertTrue(used(listOf(100L, 110, 120, 130, 140)).wantsRating(140))
  }

  @Test
  fun ratingComesBackMonthsLater() {
    val t = used(100L..107L).copy(ratedDay = 107)
    assertFalse(t.wantsRating(200))
    assertTrue(t.wantsRating(227))
  }

  @Test
  fun helloComesOnceLateAndApartFromTheRating() {
    val t = used(100L..121L)
    assertTrue(t.wantsHello(121))
    // Long ago but only 9 days of use, or used every day but only 14 days in.
    assertFalse(used(100L..108L).wantsHello(200))
    assertFalse(used(100L..114L).wantsHello(114))
    assertTrue(used(100L..115L).wantsHello(115))
    assertFalse(t.copy(ratedDay = 118).wantsHello(121))
    assertTrue(t.copy(ratedDay = 118).wantsHello(125))
    val greeted = t.copy(helloDay = 125)
    assertFalse(greeted.wantsHello(400))
    assertFalse(greeted.wantsRating(130))
    assertTrue(greeted.wantsRating(132))
  }
}
