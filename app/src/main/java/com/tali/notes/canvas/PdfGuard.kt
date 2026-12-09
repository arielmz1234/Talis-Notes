package com.tali.notes.canvas

import android.content.Context
import java.io.File
import java.util.UUID

/**
 * Keeps a broken PDF from closing the app again and again (the iPad app's `PdfGuard`, 9 Dec 2026:
 * a PDF that crashed iOS's own PDF reader, Apple Notes too, closed the app at every backup). Android's
 * `PdfRenderer` reads PDFs inside the app, so a PDF that crashes it closes the app, and nothing can
 * catch that. So:
 * - before a PDF's pages are read ([reading]: the sharp part when zoomed in, Best export, adding a
 *   PDF), a note naming the PDF is left in `filesDir/pdf-reading/`, taken away once the reading is done;
 * - if the app ended inside native code with a note still there, the next start marks that PDF
 *   unreadable ([collectLastRun], from `CrashLog.install`), before anything reads a PDF again;
 * - an unreadable PDF is never read again: its pages show and export from the pictures made when it
 *   was added ([PdfSource.render] gives null), and the library says which item it was ([found]).
 * A PDF that crashed while being added leaves nothing behind (its files are removed).
 */
object PdfGuard {
  private const val PREFS = "pdf_guard"
  private const val BAD = "bad"
  private const val FOUND_PDF = "found_pdf"
  private const val FOUND_ADDING = "found_adding"

  private var dir: File? = null
  private var imagesDir: File? = null
  private var prefs: android.content.SharedPreferences? = null
  @Volatile private var bad: Set<String> = emptySet()

  fun install(context: Context) {
    dir = File(context.filesDir, "pdf-reading")
    imagesDir = File(context.filesDir, "images")
    prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).also { bad = it.getStringSet(BAD, emptySet()).orEmpty().toSet() }
  }

  /** Whether this PDF (its id, as in `pdf-<id>.pdf`) once crashed the app. */
  fun isBad(pdf: String): Boolean = pdf in bad

  /** Runs [block], which reads PDF [pdf]'s pages, with a note left while it runs. [adding]: the file's name, when it's being added. */
  fun <T> reading(pdf: String, adding: String? = null, block: () -> T): T {
    val d = dir ?: return block()
    val note = File(d, "$pdf.${UUID.randomUUID()}")
    runCatching {
      d.mkdirs()
      note.writeText(if (adding != null) "$pdf\nadding\n$adding" else "$pdf\npage")
    }
    try {
      return block()
    } finally {
      note.delete()
    }
  }

  /** What the last start found, for the library to say once: the PDF, and the file's name if it was being added. */
  data class Found(val pdf: String, val adding: String?)

  val found: Found?
    get() = prefs?.getString(FOUND_PDF, null)?.let { Found(it, prefs?.getString(FOUND_ADDING, null)) }

  fun forget() {
    prefs?.edit()?.remove(FOUND_PDF)?.remove(FOUND_ADDING)?.apply()
  }

  /**
   * At start: notes the last run left. [crashed]: it ended inside native code (Android's PDF reader is
   * native), or closed on screen for want of memory; any other end (closed quietly in the background,
   * stopped by her) doesn't make a PDF unreadable. Returns the PDFs it marked, for the report.
   */
  fun collectLastRun(crashed: Boolean): List<Found> {
    val notes = dir?.listFiles().orEmpty()
    val marked = ArrayList<Found>()
    for (note in notes) {
      val lines = runCatching { note.readText() }.getOrNull()?.split("\n")
      note.delete()
      if (!crashed || lines == null) continue
      val pdf = lines.firstOrNull()?.takeIf { it.isNotBlank() } ?: continue
      val adding = if (lines.size > 2 && lines[1] == "adding") lines.drop(2).joinToString("\n") else null
      marked += Found(pdf, adding)
    }
    if (marked.isEmpty()) return marked
    bad = bad + marked.map { it.pdf }
    val last = marked.last()
    prefs?.edit()?.putStringSet(BAD, bad)?.putString(FOUND_PDF, last.pdf)?.apply { if (last.adding != null) putString(FOUND_ADDING, last.adding) else remove(FOUND_ADDING) }?.apply()
    for (f in marked) if (f.adding != null) removeFiles(f.pdf)
    return marked
  }

  /** A PDF that crashed while being added: the copy kept and the pages already drawn. */
  private fun removeFiles(pdf: String) {
    imagesDir?.listFiles()?.filter { it.name == "pdf-$pdf.pdf" || it.name.startsWith("pdf-$pdf-p") }?.forEach { it.delete() }
  }
}
