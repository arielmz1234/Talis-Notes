package com.tali.notes.data

import android.database.sqlite.SQLiteDatabase
import com.tali.notes.AppLanguage
import com.tali.notes.R
import com.tali.notes.inLanguage
import com.tali.notes.tr
import java.security.MessageDigest
import java.util.UUID

/**
 * Two devices sharing a backup can both change the same notebook before seeing each other's change.
 * Nothing is thrown away then: the newer version keeps the name, and the other is kept beside it as
 * "Name (conflict)".
 *
 * To tell a real conflict from one device simply being behind, each notebook carries the versions it
 * grew out of (the `history` table, in the database and in every backup made from it; a version is
 * the notebook's last-edit time). A copy whose history holds the other's version already includes
 * it. The iPad and iPhone app follows the same rules and writes the same table.
 */
internal enum class Verdict { SAME, TAKE, KEEP, CONFLICT }

/** Versions a notebook grew out of, each with what its writing boiled down to ([contentHash]; null when only the time is known). */
internal typealias History = Map<Long, String?>

/** How many versions are remembered for each notebook. */
internal const val HISTORY_KEPT = 120

/** What to do with a backup's copy ([there], with [theirs]) of a notebook that's here as [here], with [mine]. */
internal fun compareVersions(here: Long, there: Long, mine: History, theirs: History): Verdict {
  if (here == there) return Verdict.SAME
  // One already includes the other (whatever the devices' clocks say).
  if (here in theirs) return Verdict.TAKE
  if (there in mine) return Verdict.KEEP
  // Nothing known yet (from before histories were kept): the later edit wins, as it always did.
  if (mine.isEmpty()) return if (there > here) Verdict.TAKE else Verdict.KEEP
  if (there > here) {
    val shared = here in mine
    // Nothing unsent here, and the other copy can't say what it grew out of, or goes back further than it remembers.
    if (shared && (mine[here] == null || theirs.none { it.value != null } || theirs.size >= HISTORY_KEPT && theirs.keys.min() > here)) return Verdict.TAKE
    return Verdict.CONFLICT
  }
  // An edit made elsewhere since the first version known here, that this copy never saw; or just an old backup.
  return if (there > mine.keys.min()) Verdict.CONFLICT else Verdict.KEEP
}

/** A version kept as a notebook of its own. [quiet]: it went to Recently deleted, as it was there on its own device. */
data class KeptCopy(val id: String, val of: String, val title: String, val fromBackup: Boolean, val quiet: Boolean)

/** The same id on every device that meets the same conflict, so one copy is made, not one each. */
internal fun conflictId(notebook: String, version: Long): String = UUID.nameUUIDFromBytes("conflict:$notebook:$version".encodeToByteArray()).toString()

internal fun copiedItemId(copy: String, item: String): String = UUID.nameUUIDFromBytes("$copy:$item".encodeToByteArray()).toString()

/** A name ending in "(conflict)" or "(conflict 2)", in any of the app's languages. */
private val conflictMark by lazy { bracketMark(R.string.n_conflict) }

/** A name ending in the bracketed word of [id] ("%1$s (conflict)"), numbered or not, in any of the app's languages. */
internal fun bracketMark(id: Int): Regex {
  val words = AppLanguage.available.map { inLanguage(it, id).substringAfter('(').substringBefore(')') }
  return Regex("""^(.*\S)\s*\((?:${words.joinToString("|") { Regex.escape(it) }})(?: \d+)?\)$""")
}

/** Whether [name] is that of a copy kept from a conflict (its mark is never cut off the name). */
internal fun isConflictCopy(name: String): Boolean = name.endsWith(")") && conflictMark.containsMatchIn(name)

/** "Statics (conflict)" in the app's language, or "(conflict 2)"… when that's [taken]. A conflict of a conflict counts on from the first name. */
internal fun conflictName(name: String, taken: Collection<String>): String {
  val used = taken.map { it.trim().lowercase() }.toSet()
  val stem = conflictMark.find(name.trim())?.groupValues?.get(1) ?: name.trim()
  var title = tr(R.string.n_conflict, stem)
  var n = 2
  while (title.lowercase() in used) title = tr(R.string.n_conflict_n, stem, n++)
  return title
}

/** The table every copy of the database carries its notebooks' versions in (older versions of the app pass over it). */
internal const val HISTORY_TABLE = "history(notebook_id TEXT NOT NULL, version INTEGER NOT NULL, hash TEXT, PRIMARY KEY(notebook_id, version))"

internal fun readHistory(db: SQLiteDatabase, schema: String, notebook: String): History =
  db.rawQuery("SELECT version, hash FROM $schema.history WHERE notebook_id = ?", arrayOf(notebook)).use { c ->
    buildMap { while (c.moveToNext()) put(c.getLong(0), if (c.isNull(1)) null else c.getString(1)) }
  }

/** Adds versions to [notebook]'s history, keeping a hash already known and only the newest [HISTORY_KEPT]. */
internal fun addHistory(db: SQLiteDatabase, schema: String, notebook: String, versions: History) {
  for ((v, hash) in versions) {
    db.execSQL("INSERT OR IGNORE INTO $schema.history (notebook_id, version) VALUES (?, ?)", arrayOf<Any>(notebook, v))
    if (hash != null) db.execSQL("UPDATE $schema.history SET hash = ? WHERE notebook_id = ? AND version = ?", arrayOf<Any>(hash, notebook, v))
  }
  db.execSQL(
    "DELETE FROM $schema.history WHERE notebook_id = ? AND version NOT IN (SELECT version FROM $schema.history WHERE notebook_id = ? ORDER BY version DESC LIMIT $HISTORY_KEPT)",
    arrayOf<Any>(notebook, notebook),
  )
}

/**
 * What's on a notebook's pages, boiled down (not its name, folder, cover or paper): two versions with
 * the same one hold the same writing. The iPad app works it out byte for byte the same.
 */
internal fun contentHash(db: SQLiteDatabase, schema: String, notebook: String): String {
  val sha = MessageDigest.getInstance("SHA-256")
  db.rawQuery("SELECT id, z, kind, pen, color, size, payload FROM $schema.items WHERE notebook_id = ? ORDER BY id", arrayOf(notebook)).use { c ->
    while (c.moveToNext()) {
      val pen = if (c.isNull(3)) "" else c.getString(3)
      sha.update("${c.getString(0)}|${c.getLong(1)}|${c.getInt(2)}|$pen|${c.getInt(4)}|${c.getFloat(5).toRawBits()}|".encodeToByteArray())
      sha.update(c.getBlob(6))
      sha.update(10)
    }
  }
  return sha.digest().take(16).joinToString("") { "%02x".format(java.util.Locale.ROOT, it) }
}
