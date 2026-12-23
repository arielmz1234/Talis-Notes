package com.tali.notes.ui.notebook

import org.junit.Assert.assertEquals
import org.junit.Test

/** The page strip follows the notebook only as far as it has to. */
class StripFollowTest {
  @Test fun aPageWellInViewStaysPut() = assertEquals(0f, stripFollow(200f, 100f, 0f, 600f), 0f)

  @Test fun theNextPageBelowComesInWithSomeOfItsNeighbour() = assertEquals(90f, stripFollow(550f, 100f, 0f, 600f), 0.01f)

  @Test fun thePageAboveToo() = assertEquals(-60f, stripFollow(-20f, 100f, 0f, 600f), 0.01f)

  @Test fun aPageAsTallAsTheStripIsJustShown() = assertEquals(-30f, stripFollow(-30f, 600f, 0f, 600f), 0.01f)
}
