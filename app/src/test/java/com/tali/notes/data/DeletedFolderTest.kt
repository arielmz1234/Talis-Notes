package com.tali.notes.data

import androidx.test.core.app.ApplicationProvider
import java.io.File
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/**
 * A folder deleted here stays deleted when a backup that still has it is merged in (Tali, 9 Dec 2026:
 * folders deleted on her tablet kept coming back from Drive, where her phone and older notebook files
 * still had them).
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = android.app.Application::class)
class DeletedFolderTest {
  @Test
  fun aDeletedFolderIsNotBroughtBackByAMerge() = runBlocking {
    val context = ApplicationProvider.getApplicationContext<android.content.Context>()
    val repo = NotesRepository(context)
    val statics = repo.createFolder("Statics", 0, null)
    val inside = repo.createFolder("Week 1", 0, statics.id)
    val kept = repo.createFolder("Dynamics", 0, null)
    // What Drive or her phone still has: everything as it was before the delete.
    val before = File(context.cacheDir, "before.db")
    repo.snapshotDatabase(before)

    repo.deleteFolder(statics.id)
    // The delete runs on the writer thread; this waits for it.
    repo.snapshotDatabase(File(context.cacheDir, "after.db"))
    assertFalse(repo.folders.value.any { it.id == statics.id || it.id == inside.id })

    repo.mergeFrom(before)
    val ids = repo.folders.value.map { it.id }
    assertFalse("the deleted folder came back", statics.id in ids)
    assertFalse("the folder inside it came back", inside.id in ids)
    assertTrue(kept.id in ids)
    assertEquals(1, ids.count { it == kept.id })
  }
}
