package com.tali.notes.data

import android.database.sqlite.SQLiteDatabase
import androidx.test.core.app.ApplicationProvider
import com.tali.notes.model.PaperStyle
import java.io.File
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/**
 * Deletes follow across devices (the owner, 10 Dec 2026): a notebook put in Recently deleted on one
 * device goes there on the others, bringing it back brings it back everywhere, and a folder deleted on
 * one is deleted on the others, unless the other device changed it since.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = android.app.Application::class)
class DeleteSyncTest {
  private val context = ApplicationProvider.getApplicationContext<android.content.Context>()

  private suspend fun settle(repo: NotesRepository) = repo.snapshotDatabase(File(context.cacheDir, "settle.db"))

  /** This device's database as another device would send it, changed by [change]. */
  private suspend fun other(repo: NotesRepository, name: String, change: (SQLiteDatabase) -> Unit): File {
    val f = File(context.cacheDir, name)
    repo.snapshotDatabase(f)
    SQLiteDatabase.openDatabase(f.path, null, SQLiteDatabase.OPEN_READWRITE).use(change)
    return f
  }

  @Test
  fun aNotebookDeletedElsewhereGoesToRecentlyDeletedHere() = runBlocking {
    val repo = NotesRepository(context)
    val n = repo.create("Statics", PaperStyle.GRID)
    val later = System.currentTimeMillis() + 60_000
    val there = other(repo, "deleted.db") { it.execSQL("UPDATE notebooks SET deleted = ?, updated = ? WHERE id = ?", arrayOf<Any>(later, later, n.id)) }
    val r = repo.mergeFrom(there)
    assertEquals("reported, so the library puffs it away", setOf(n.id), r.trashed)
    assertNull(repo.notebooks.value.firstOrNull { it.id == n.id })
    assertNotNull("in Recently deleted", repo.trash.value.firstOrNull { it.id == n.id })
  }

  @Test
  fun broughtBackElsewhereComesBackHere() = runBlocking {
    val repo = NotesRepository(context)
    val n = repo.create("Statics", PaperStyle.GRID)
    repo.delete(n.id)
    settle(repo)
    val later = System.currentTimeMillis() + 60_000
    val there = other(repo, "back.db") { it.execSQL("UPDATE notebooks SET deleted = NULL, updated = ? WHERE id = ?", arrayOf<Any>(later, n.id)) }
    val r = repo.mergeFrom(there)
    assertEquals(setOf(n.id), r.restored)
    assertNotNull(repo.notebooks.value.firstOrNull { it.id == n.id })
  }

  @Test
  fun aNotebookChangedHereAfterTheDeleteStays() = runBlocking {
    val repo = NotesRepository(context)
    val n = repo.create("Statics", PaperStyle.GRID)
    val earlier = System.currentTimeMillis() - 60_000
    val there = other(repo, "old-delete.db") { it.execSQL("UPDATE notebooks SET deleted = ?, updated = ? WHERE id = ?", arrayOf<Any>(earlier, earlier, n.id)) }
    repo.mergeFrom(there)
    assertNotNull("the newer copy here wins", repo.notebooks.value.firstOrNull { it.id == n.id })
  }

  @Test
  fun deletingHereMovesItsTimeOn() = runBlocking {
    val repo = NotesRepository(context)
    val n = repo.create("Statics", PaperStyle.GRID)
    Thread.sleep(5)
    repo.delete(n.id)
    settle(repo)
    val gone = repo.trash.value.first { it.id == n.id }
    assert(gone.updated > n.updated) { "a delete counts as a change" }
  }

  @Test
  fun movingToAFolderMovesItsTimeOn() = runBlocking {
    val repo = NotesRepository(context)
    val f = repo.createFolder("Math", 0, null)
    val n = repo.create("Statics", PaperStyle.GRID)
    Thread.sleep(5)
    repo.moveToFolder(n.id, f.id)
    settle(repo)
    val moved = repo.notebooks.value.first { it.id == n.id }
    assertEquals(f.id, moved.folderId)
    assert(moved.updated > n.updated) { "a move counts as a change, so other devices move it too" }
  }

  @Test
  fun aFolderDeletedElsewhereGoesHereUnlessChangedSince() = runBlocking {
    val repo = NotesRepository(context)
    val a = repo.createFolder("Statics", 0, null)
    val b = repo.createFolder("Dynamics", 0, null)
    val db = other(repo, "folders.db") {}
    val later = System.currentTimeMillis() + 60_000
    // Statics deleted there after anything here; Dynamics "deleted" there before its last change here.
    val r = repo.mergeFrom(db, goneElsewhere = mapOf(a.id to later, b.id to 1L))
    assertEquals(setOf(a.id), r.goneFolders)
    assertEquals(listOf("Dynamics"), repo.folders.value.map { it.name })
    // And it stays deleted: an older copy that still has it doesn't bring it back.
    repo.mergeFrom(db)
    assertEquals(listOf("Dynamics"), repo.folders.value.map { it.name })
  }
}
