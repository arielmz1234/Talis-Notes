package com.tali.notes.data

import androidx.test.core.app.ApplicationProvider
import java.io.File
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Folders can be put in any place among the folders beside them, and moved into another folder. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = android.app.Application::class)
class FolderOrderTest {
  @Test
  fun foldersMoveAlongAndAcross() = runBlocking {
    val context = ApplicationProvider.getApplicationContext<android.content.Context>()
    val repo = NotesRepository(context)
    val a = repo.createFolder("A", 0)
    val b = repo.createFolder("B", 0)
    val c = repo.createFolder("C", 0)
    fun top() = repo.folders.value.filter { it.parentId == null }.map { it.name }
    // Waits for the writer thread.
    suspend fun settle() = repo.snapshotDatabase(File(context.cacheDir, "s.db"))

    repo.moveFolder(c.id, null, 0)
    settle()
    assertEquals(listOf("C", "A", "B"), top())

    repo.moveFolder(c.id, null, 2)
    settle()
    assertEquals(listOf("A", "B", "C"), top())

    // Into B, between nothing: it's B's only folder; then back out, first at the top.
    repo.moveFolder(a.id, b.id)
    settle()
    assertEquals(listOf("B", "C"), top())
    assertEquals(listOf("A"), repo.folders.value.filter { it.parentId == b.id }.map { it.name })
    repo.moveFolder(a.id, null, 0)
    settle()
    assertEquals(listOf("A", "B", "C"), top())
  }
}
