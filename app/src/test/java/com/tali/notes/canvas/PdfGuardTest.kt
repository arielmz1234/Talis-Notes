package com.tali.notes.canvas

import com.tali.notes.geometry.Rect
import com.tali.notes.model.ImageItem
import java.io.File
import java.util.UUID
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/**
 * A PDF that crashes Android's PDF reader is read only once (the iPad app's PdfGuardTests). The
 * crash itself can't be made in a test, so these leave the note a crash would leave.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = android.app.Application::class)
class PdfGuardTest {
  private lateinit var context: android.content.Context
  private val folder get() = File(context.filesDir, "pdf-reading")

  @Before
  fun setUp() {
    context = RuntimeEnvironment.getApplication()
    PdfGuard.install(context)
  }

  private fun notes() = folder.listFiles().orEmpty().toList()

  private fun leaveNote(pdf: String, text: String) {
    folder.mkdirs()
    File(folder, "$pdf.x").writeText(text)
  }

  @Test
  fun theNoteIsThereOnlyWhileReading() {
    val pdf = UUID.randomUUID().toString()
    var during = 0
    PdfGuard.reading(pdf) { during = notes().size }
    assertEquals(1, during)
    assertEquals(0, notes().size)
    assertFalse(PdfGuard.isBad(pdf))
  }

  @Test
  fun aPdfReadWhenTheAppCrashedIsNeverReadAgain() {
    val pdf = UUID.randomUUID().toString()
    leaveNote(pdf, "$pdf\npage")
    PdfGuard.collectLastRun(crashed = true)
    assertTrue(PdfGuard.isBad(pdf))
    assertEquals(PdfGuard.Found(pdf, null), PdfGuard.found)
    assertEquals(0, notes().size)
    // Still marked after the app starts again.
    PdfGuard.install(context)
    assertTrue(PdfGuard.isBad(pdf))
    // Its page comes from its picture: nothing drawn from the PDF, even with the PDF there.
    val images = File(context.filesDir, "images").apply { mkdirs() }
    File(images, "pdf-$pdf.pdf").writeText("%PDF-1.4")
    val item = ImageItem(id = "p", z = 0L, file = SharpPdf.pageFileName(pdf, 0), rect = Rect(0f, 0f, 100f, 140f))
    assertNull(PdfSource(images).render(item, k = 1f))
  }

  @Test
  fun aQuietEndBlamesNoPdf() {
    val pdf = UUID.randomUUID().toString()
    leaveNote(pdf, "$pdf\nadding\nSlides.pdf")
    PdfGuard.forget()
    PdfGuard.collectLastRun(crashed = false)
    assertFalse(PdfGuard.isBad(pdf))
    assertNull(PdfGuard.found)
    assertEquals(0, notes().size)
  }

  @Test
  fun aPdfThatCrashedWhileBeingAddedIsNamedAndItsFilesGo() {
    val pdf = UUID.randomUUID().toString()
    val images = File(context.filesDir, "images").apply { mkdirs() }
    val kept = File(images, "pdf-$pdf.pdf").apply { writeText("%PDF-1.4") }
    val page = File(images, SharpPdf.pageFileName(pdf, 0)).apply { writeText("jpg") }
    leaveNote(pdf, "$pdf\nadding\nLecture 3.pdf")
    PdfGuard.collectLastRun(crashed = true)
    assertEquals(PdfGuard.Found(pdf, "Lecture 3.pdf"), PdfGuard.found)
    assertFalse(kept.exists())
    assertFalse(page.exists())
  }
}
