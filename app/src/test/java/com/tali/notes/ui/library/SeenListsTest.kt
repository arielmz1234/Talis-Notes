package com.tali.notes.ui.library

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** What the library shows while another device's changes are merged in, and just after. */
class SeenListsTest {
  private val a = listOf("a1", "a2", "a3")
  private val b = listOf("b1", "b2")
  private val seen = SeenLists<String>()

  private fun show(key: String, live: List<String>, hold: Boolean, ghosts: Set<String> = emptySet()) = seen.show(live, ghosts, hold, key) { it }

  /** Tali, 27 Dec 2026: the folder's heading changed and the notebooks stayed the last folder's. */
  @Test fun anotherFolderShowsItsOwnNotebooksWhileHeld() {
    show("A", a, hold = false)
    assertEquals(a, show("A", a, hold = true))
    // The screen draws again before the tapped folder's list has come: still A's, as A's.
    assertEquals(a, show("A", a, hold = true))
    repeat(3) { assertEquals(b, show("B", b, hold = true)) }
    repeat(3) { assertEquals(a, show("A", a, hold = true)) }
    assertEquals(a, show("A", a, hold = false))
    assertEquals(emptySet<String>(), seen.takeDepartures())
  }

  @Test fun theOpenFolderHoldsStillAndThenItAllLandsAtOnce() {
    show("A", a, hold = false)
    val after = listOf("a1", "a3", "a4")
    show("A", a, hold = true)
    assertEquals(a, show("A", after, hold = true))
    // a2 stays in its place to puff away, a4 has arrived.
    assertEquals(listOf("a1", "a2", "a3", "a4"), show("A", after, hold = false))
    assertEquals(setOf("a2"), seen.takeDepartures())
    assertTrue(seen.arrived("a4"))
    assertFalse(seen.arrived("a1"))
    assertEquals(listOf("a1", "a2", "a3", "a4"), show("A", after, hold = false, ghosts = setOf("a2")))
    assertEquals(after, show("A", after, hold = false))
  }

  @Test fun whatIsPuffingAwayStaysInItsOwnFolder() {
    show("A", a, hold = false)
    show("A", a, hold = true)
    show("A", listOf("a1", "a3"), hold = false)
    val ghosts = seen.takeDepartures()
    assertEquals(b, show("B", b, hold = false, ghosts = ghosts))
  }
}
