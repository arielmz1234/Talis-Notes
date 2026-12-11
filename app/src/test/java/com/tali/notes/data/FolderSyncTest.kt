package com.tali.notes.data

import android.database.sqlite.SQLiteDatabase
import androidx.test.core.app.ApplicationProvider
import java.io.File
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/**
 * Folders follow the newest change across devices (the owner, 10 Dec 2026): a merge takes another
 * device's name, colour, place and order for a folder only when that device changed it more recently;
 * an older copy (an older backup, an older notebook file on Drive) changes nothing.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = android.app.Application::class)
class FolderSyncTest {
  private val context = ApplicationProvider.getApplicationContext<android.content.Context>()

  /** Waits for the repository's writer thread (moves and renames run there). */
  private suspend fun settle(repo: NotesRepository) = repo.snapshotDatabase(File(context.cacheDir, "settle.db"))

  private fun order(repo: NotesRepository, parent: String? = null) =
    repo.folders.value.filter { it.parentId == parent }.sortedBy { it.position }.map { it.name }

  @Test
  fun anOlderCopyChangesNothing() = runBlocking {
    val repo = NotesRepository(context)
    val a = repo.createFolder("Statics", 0, null)
    repo.createFolder("Dynamics", 0, null)
    val c = repo.createFolder("Fluids", 0, null)
    val old = File(context.cacheDir, "old.db")
    repo.snapshotDatabase(old)
    Thread.sleep(5)
    repo.moveFolder(c.id, null, 0)
    repo.renameFolder(a.id, "Statics 2")
    settle(repo)
    assertEquals(listOf("Fluids", "Statics 2", "Dynamics"), order(repo))

    repo.mergeFrom(old)
    assertEquals("an older copy keeps this device's order and names", listOf("Fluids", "Statics 2", "Dynamics"), order(repo))
  }

  @Test
  fun aNewerCopyBringsItsOrderNameAndColour() = runBlocking {
    val repo = NotesRepository(context)
    val a = repo.createFolder("Statics", 0, null)
    val b = repo.createFolder("Dynamics", 0, null)
    val c = repo.createFolder("Fluids", 0, null)
    // The other device: same folders, reordered, renamed and recoloured later than here.
    val other = File(context.cacheDir, "other.db")
    repo.snapshotDatabase(other)
    val later = System.currentTimeMillis() + 60_000
    SQLiteDatabase.openDatabase(other.path, null, SQLiteDatabase.OPEN_READWRITE).use { db ->
      db.execSQL("UPDATE folders SET position = 0, updated = ? WHERE id = ?", arrayOf<Any>(later, c.id))
      db.execSQL("UPDATE folders SET position = 1, updated = ? WHERE id = ?", arrayOf<Any>(later, b.id))
      db.execSQL("UPDATE folders SET position = 2, name = 'Statics I', color = 7, updated = ? WHERE id = ?", arrayOf<Any>(later, a.id))
    }

    val r = repo.mergeFrom(other)
    assert(a.id in r.foldersChanged && c.id in r.foldersChanged) { "reported, so the library says folders changed" }
    assertEquals(listOf("Fluids", "Dynamics", "Statics I"), order(repo))
    assertEquals(7, repo.folders.value.first { it.id == a.id }.color)
  }

  @Test
  fun foldersMovedIntoEachOtherOnTwoDevicesAreUntangled() = runBlocking {
    val repo = NotesRepository(context)
    val a = repo.createFolder("Statics", 0, null)
    val b = repo.createFolder("Dynamics", 0, null)
    // Here: Statics into Dynamics. There, later: Dynamics into Statics.
    repo.moveFolder(a.id, b.id)
    settle(repo)
    val other = File(context.cacheDir, "tangle.db")
    repo.snapshotDatabase(other)
    val later = System.currentTimeMillis() + 60_000
    SQLiteDatabase.openDatabase(other.path, null, SQLiteDatabase.OPEN_READWRITE).use { db ->
      db.execSQL("UPDATE folders SET parent_id = NULL, updated = ? WHERE id = ?", arrayOf<Any>(later - 1, a.id))
      db.execSQL("UPDATE folders SET parent_id = ?, updated = ? WHERE id = ?", arrayOf<Any>(a.id, later, b.id))
    }
    // Only Dynamics's change is newer there, so here both end up inside each other: untangled.
    SQLiteDatabase.openDatabase(other.path, null, SQLiteDatabase.OPEN_READWRITE).use { db ->
      db.execSQL("UPDATE folders SET updated = 0 WHERE id = ?", arrayOf<Any>(a.id))
    }

    repo.mergeFrom(other)
    val parents = repo.folders.value.associate { it.id to it.parentId }
    // Walking up from either never comes back round.
    for (start in listOf(a.id, b.id)) {
      val seen = hashSetOf(start)
      var at = parents[start]
      while (at != null) {
        assert(seen.add(at)) { "folders inside each other" }
        at = parents[at]
      }
    }
    assertEquals("one of them is at the top", true, listOf(a.id, b.id).any { parents[it] == null })
  }
}
