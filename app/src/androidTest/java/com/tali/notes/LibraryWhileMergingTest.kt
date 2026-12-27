package com.tali.notes

import android.app.UiAutomation
import android.graphics.Rect
import android.os.SystemClock
import android.view.InputDevice
import android.view.MotionEvent
import android.view.accessibility.AccessibilityNodeInfo
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.tali.notes.backup.DriveBackup
import com.tali.notes.model.PaperStyle
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

/**
 * The real library, with another device's changes being merged in from Google Drive all the while:
 * the folder she opens shows its own notebooks (Tali's video, 27 Dec 2026: the heading changed, the
 * notebooks under it stayed the last folder's). Emulator only (`am instrument`): it adds notebooks.
 */
@RunWith(AndroidJUnit4::class)
class LibraryWhileMergingTest {
  private val ui: UiAutomation = InstrumentationRegistry.getInstrumentation().uiAutomation
  private val app = InstrumentationRegistry.getInstrumentation().targetContext.applicationContext as TalisApp

  private val made = mutableListOf<String>()

  @After fun done() {
    DriveBackup.merging.value = false
    // With their notebooks, so the next run's folders are in sight in the side menu.
    runBlocking { made.forEach { app.repository.deleteFolder(it) } }
  }

  private fun nodes(): List<AccessibilityNodeInfo> {
    val out = mutableListOf<AccessibilityNodeInfo>()
    // Read afresh: the kept copy of the screen can be several taps old.
    if (android.os.Build.VERSION.SDK_INT >= 34) ui.clearCache()
    fun walk(n: AccessibilityNodeInfo?) { n ?: return; out += n; for (i in 0 until n.childCount) walk(n.getChild(i)) }
    walk(ui.rootInActiveWindow)
    return out
  }

  private fun shown() = nodes().mapNotNull { it.text?.toString() ?: it.contentDescription?.toString() }.filter { it.startsWith("Book ") }.map { it.substring(5, 6) }.toSet()

  /** Where folder [name] is in the side menu (the leftmost place its name is shown). */
  private fun placeOf(name: String): Rect = nodes().filter { it.text?.toString() == name }.map { n -> Rect().also(n::getBoundsInScreen) }.minBy { it.left }

  private fun tap(r: Rect) {
    val t = SystemClock.uptimeMillis()
    for ((action, at) in listOf(MotionEvent.ACTION_DOWN to t, MotionEvent.ACTION_UP to t + 40)) {
      val e = MotionEvent.obtain(t, at, action, r.exactCenterX(), r.exactCenterY(), 0)
      e.source = InputDevice.SOURCE_TOUCHSCREEN
      ui.injectInputEvent(e, true)
      e.recycle()
    }
  }

  @Test fun aFolderShowsItsOwnNotebooksWhileMerging() {
    app.settings.update { it.copy(seenTips = it.seenTips + setOf("welcome-restore", "tour", "backup-nudge")) }
    val stamp = SystemClock.uptimeMillis() % 100000
    val names = listOf("A", "B", "C").associateWith { "Fold$it$stamp" }
    runBlocking {
      for ((k, folder) in names) {
        val f = app.repository.createFolder(folder, 0xFF7C6BD6.toInt()).also { made += it.id }
        repeat(3) { app.repository.create("Book $k$it $stamp", PaperStyle.DOTS, f.id) }
      }
    }
    ActivityScenario.launch(MainActivity::class.java).use {
      SystemClock.sleep(3000)
      val places = names.mapValues { placeOf(it.value) }
      val wrong = mutableListOf<String>()
      for (merging in listOf(false, true)) {
        DriveBackup.merging.value = merging
        SystemClock.sleep(500)
        for ((i, k) in "ABCACBABCBAC".withIndex()) {
          tap(places.getValue(k.toString()))
          SystemClock.sleep(700)
          val s = shown()
          android.util.Log.i("MergingTest", "merging=$merging tap $i folder $k shows $s")
          if (s != setOf(k.toString())) wrong += "merging=$merging tap $i: $k shows $s"
        }
      }
      assertEquals(emptyList<String>(), wrong)
    }
  }

  /** The folder on screen holds still while they come in; then what left is gone and what came is there. */
  @Test fun theOpenFolderHoldsStillThenItAllLands() {
    app.settings.update { it.copy(seenTips = it.seenTips + setOf("welcome-restore", "tour", "backup-nudge")) }
    val stamp = SystemClock.uptimeMillis() % 100000
    val folder = runBlocking { app.repository.createFolder("Hold$stamp", 0xFF7C6BD6.toInt()).also { made += it.id } }
    val books = runBlocking { listOf("K", "L").map { app.repository.create("Book $it $stamp", PaperStyle.DOTS, folder.id) } }
    ActivityScenario.launch(MainActivity::class.java).use {
      SystemClock.sleep(2500)
      tap(placeOf("Hold$stamp"))
      SystemClock.sleep(700)
      DriveBackup.merging.value = true
      SystemClock.sleep(200)
      runBlocking {
        app.repository.delete(books[0].id)
        app.repository.create("Book M $stamp", PaperStyle.DOTS, folder.id)
      }
      SystemClock.sleep(700)
      assertEquals(setOf("K", "L"), shown())
      DriveBackup.merging.value = false
      SystemClock.sleep(2500)
      assertEquals(setOf("L", "M"), shown())
    }
  }
}
