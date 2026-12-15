package com.tali.notes.data

import android.database.sqlite.SQLiteDatabase
import androidx.test.core.app.ApplicationProvider
import com.tali.notes.model.PaperStyle
import java.io.File
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/**
 * A notebook changed on two devices that share a backup keeps both versions: the newer under its
 * name, the other as "Name (conflict)". One device simply being behind is never a conflict.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = android.app.Application::class)
class ConflictTest {
  private val context = ApplicationProvider.getApplicationContext<android.content.Context>()

  private suspend fun write(repo: NotesRepository, notebook: String, text: String) {
    Thread.sleep(3)
    repo.applyChange(notebook, com.tali.notes.canvas.Change(emptyList(), listOf(com.tali.notes.model.TextItem(id = "item-$text", z = 1, text = text, origin = com.tali.notes.geometry.Pt(0f, 0f), width = 100f, fontSize = 20f, color = -16777216))))
    repo.refresh()
  }

  private fun words(repo: NotesRepository, notebook: String) = repo.readRows(notebook).map { it.payload.decodeToString().substringAfter("\"text\":\"").substringBefore('"') }.toSet()

  /** This device's database as it would be sent: its versions written in, and known here as sent. */
  private suspend fun sent(repo: NotesRepository, id: String, name: String): File {
    val f = File(context.cacheDir, name)
    repo.snapshotDatabase(f)
    SQLiteDatabase.openDatabase(f.path, null, SQLiteDatabase.OPEN_READWRITE).use { db ->
      val at = version(db, id)
      val hash = contentHash(db, "main", id)
      addHistory(db, "main", id, mapOf(at to hash))
      repo.shared(id, at, hash)
    }
    return f
  }

  private fun version(db: SQLiteDatabase, id: String) = db.rawQuery("SELECT updated FROM notebooks WHERE id = ?", arrayOf(id)).use { it.moveToFirst(); it.getLong(0) }

  /** Another device's copy: [from] as it got it, then changed there, [ms] after what it got, and sent on. */
  private fun elsewhere(from: File, id: String, name: String, ms: Long = 60_000, text: String? = null, change: (SQLiteDatabase) -> Unit = {}): File {
    val f = File(context.cacheDir, name)
    from.copyTo(f, overwrite = true)
    SQLiteDatabase.openDatabase(f.path, null, SQLiteDatabase.OPEN_READWRITE).use { db ->
      if (text != null) db.execSQL("INSERT INTO items SELECT 'there-$text', notebook_id, z + 1, kind, pen, color, size, CAST(replace(CAST(payload AS TEXT), 'first', '$text') AS BLOB), l, t, r, b FROM items WHERE id = 'item-first'")
      change(db)
      val at = version(db, id) + ms
      db.execSQL("UPDATE notebooks SET updated = ? WHERE id = ?", arrayOf<Any>(at, id))
      addHistory(db, "main", id, mapOf(at to contentHash(db, "main", id)))
    }
    return f
  }

  private class Start(val repo: NotesRepository, val id: String, val base: File)

  private suspend fun start(): Start {
    val repo = NotesRepository(context)
    val n = repo.create("Statics", PaperStyle.GRID)
    write(repo, n.id, "first")
    return Start(repo, n.id, sent(repo, n.id, "base.db"))
  }

  @Test
  fun changedOnBothKeepsBoth() = runBlocking {
    val s = start()
    write(s.repo, s.id, "here")
    val r = s.repo.mergeFrom(elsewhere(s.base, s.id, "there.db", text = "there"))
    assertEquals(listOf("Statics"), r.conflicts.map { it.title })
    assertEquals("the newer one keeps the name", setOf("first", "there"), words(s.repo, s.id))
    val copy = s.repo.notebooks.value.first { it.id != s.id }
    assertEquals("Statics (conflict)", copy.title)
    assertEquals(setOf("first", "here"), words(s.repo, copy.id))
    assertEquals("she is told", 1, s.repo.conflicts.value.size)
    assertEquals("also if the app closes first", 1, NotesRepository(context).conflicts.value.size)
    assertTrue("what both hold goes back to the backup", s.id in r.resend)
  }

  @Test
  fun theOlderVersionFromTheBackupIsKeptToo() = runBlocking {
    val s = start()
    val there = elsewhere(s.base, s.id, "there.db", ms = 1, text = "there")
    write(s.repo, s.id, "here")
    val r = s.repo.mergeFrom(there)
    assertEquals(1, r.conflicts.size)
    assertTrue(r.conflicts[0].fromBackup)
    assertEquals(setOf("first", "here"), words(s.repo, s.id))
    assertEquals(setOf("first", "there"), words(s.repo, r.conflicts[0].id))
  }

  @Test
  fun theSameConflictIsMetOnlyOnce() = runBlocking {
    val s = start()
    write(s.repo, s.id, "here")
    val there = elsewhere(s.base, s.id, "there.db", text = "there")
    s.repo.mergeFrom(there)
    val again = s.repo.mergeFrom(there)
    assertEquals(emptyList<KeptCopy>(), again.copies)
    assertEquals(2, s.repo.notebooks.value.size)
    // The other device takes what comes back as simply newer: no second copy there.
    val back = sent(s.repo, s.id, "back.db")
    SQLiteDatabase.openDatabase(back.path, null, SQLiteDatabase.OPEN_READONLY).use { b ->
      SQLiteDatabase.openDatabase(there.path, null, SQLiteDatabase.OPEN_READONLY).use { t ->
        val theirs = version(t, s.id)
        assertEquals(Verdict.SAME, compareVersions(theirs, version(b, s.id), readHistory(t, "main", s.id), readHistory(b, "main", s.id)))
      }
    }
  }

  @Test
  fun oneDeviceBeingBehindIsNoConflict() = runBlocking {
    val s = start()
    val r = s.repo.mergeFrom(elsewhere(s.base, s.id, "there.db", text = "there"))
    assertEquals(emptyList<KeptCopy>(), r.copies)
    assertEquals(1, r.updated)
    assertEquals(setOf("first", "there"), words(s.repo, s.id))
    write(s.repo, s.id, "here")
    val older = s.repo.mergeFrom(s.base)
    assertEquals(emptyList<KeptCopy>(), older.copies)
    assertTrue("here" in words(s.repo, s.id))
  }

  @Test
  fun aDeviceWithASlowClockStillCounts() = runBlocking {
    val s = start()
    // It had our version and wrote on, but its clock says an hour earlier.
    val r = s.repo.mergeFrom(elsewhere(s.base, s.id, "there.db", ms = -3_600_000, text = "there"))
    assertEquals(emptyList<KeptCopy>(), r.copies)
    assertEquals(setOf("first", "there"), words(s.repo, s.id))
  }

  @Test
  fun renamedThereAndWrittenHereIsNoConflict() = runBlocking {
    val s = start()
    write(s.repo, s.id, "here")
    val r = s.repo.mergeFrom(elsewhere(s.base, s.id, "there.db") { it.execSQL("UPDATE notebooks SET title = 'Statics 2'") })
    assertEquals(emptyList<KeptCopy>(), r.copies)
    val n = s.repo.notebooks.value.single()
    assertEquals("Statics 2", n.title)
    assertEquals(setOf("first", "here"), words(s.repo, n.id))
    assertTrue(s.id in r.resend)
  }

  @Test
  fun writingThereSurvivesADeleteHere() = runBlocking {
    val s = start()
    val there = elsewhere(s.base, s.id, "there.db", ms = 1, text = "there")
    Thread.sleep(5)
    s.repo.delete(s.id)
    val r = s.repo.mergeFrom(there)
    assertEquals(emptyList<KeptCopy>(), r.copies)
    assertEquals(setOf(s.id), r.restored)
    assertNotNull(s.repo.notebooks.value.firstOrNull { it.id == s.id })
    assertEquals(setOf("first", "there"), words(s.repo, s.id))
  }

  @Test
  fun aDeleteThereStillDeletesHere() = runBlocking {
    val s = start()
    val r = s.repo.mergeFrom(elsewhere(s.base, s.id, "there.db") { it.execSQL("UPDATE notebooks SET deleted = 5") })
    assertEquals(setOf(s.id), r.trashed)
    assertNull(s.repo.notebooks.value.firstOrNull())
  }

  @Test
  fun anOlderAppsCopyIsComparedByItsTime() = runBlocking {
    val s = start()
    // No history in it, newer, and nothing unsent here: it comes in as before.
    val plain = elsewhere(s.base, s.id, "old-app.db", text = "there") { it.execSQL("DELETE FROM history") }
    SQLiteDatabase.openDatabase(plain.path, null, SQLiteDatabase.OPEN_READWRITE).use { it.execSQL("DELETE FROM history") }
    val quiet = s.repo.mergeFrom(plain)
    assertEquals(emptyList<KeptCopy>(), quiet.copies)
    // With writing here that was never sent, both stay.
    write(s.repo, s.id, "here")
    SQLiteDatabase.openDatabase(plain.path, null, SQLiteDatabase.OPEN_READWRITE).use {
      it.execSQL("UPDATE notebooks SET updated = updated + 60000000")
      it.execSQL("UPDATE items SET payload = CAST(replace(CAST(payload AS TEXT), 'there', 'again') AS BLOB)")
    }
    val r = s.repo.mergeFrom(plain)
    assertEquals(1, r.conflicts.size)
  }

  @Test
  fun anOldBackupFileIsLeftAlone() = runBlocking {
    val repo = NotesRepository(context)
    val n = repo.create("Statics", PaperStyle.GRID)
    write(repo, n.id, "first")
    val old = File(context.cacheDir, "old.db")
    repo.snapshotDatabase(old)
    write(repo, n.id, "here")
    val r = repo.mergeFrom(old)
    assertEquals(emptyList<KeptCopy>(), r.copies)
    assertEquals(setOf("first", "here"), words(repo, n.id))
  }

  /** The iPad and iPhone app works these out too (its `ConflictTests` has the same values): the two share backups. */
  @Test
  fun theSameValuesAsOnIPad() {
    assertEquals("652738f4-a76c-3832-b617-a50a4c0d2b3b", conflictId("nb", 42))
    SQLiteDatabase.create(null).use { db ->
      db.execSQL("CREATE TABLE items(id TEXT, notebook_id TEXT, z INTEGER, kind INTEGER, pen TEXT, color INTEGER, size REAL, payload BLOB)")
      db.execSQL("INSERT INTO items VALUES('b', 'nb', -2, 4, NULL, 7, 0, ?)", arrayOf<Any>("{}".toByteArray()))
      db.execSQL("INSERT INTO items VALUES('a', 'nb', 1, 0, 'BALLPOINT', -16777216, 2.5, ?)", arrayOf<Any>(byteArrayOf(1, 2, 3)))
      assertEquals("e6826f2ee647a864d942272212c7ff75", contentHash(db, "main", "nb"))
    }
  }

  @Test
  fun namesInTheAppsLanguage() {
    assertEquals("Statics (conflict)", conflictName("Statics", emptyList()))
    assertEquals("Statics (conflict 2)", conflictName("Statics", listOf("statics (conflict)")))
    assertEquals("a conflict of a conflict, in any language", "Statics (conflict 2)", conflictName("Statics (התנגשות)", listOf("Statics (conflict)")))
  }

  @Test
  @Config(sdk = [35], application = android.app.Application::class, qualifiers = "iw")
  fun inHebrew() = assertEquals("סטטיקה (התנגשות)", conflictName("סטטיקה", emptyList()))
}
