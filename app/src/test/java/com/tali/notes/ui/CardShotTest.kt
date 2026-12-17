package com.tali.notes.ui

import android.graphics.Bitmap
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import com.tali.notes.data.AppSettings
import com.tali.notes.data.Folder
import com.tali.notes.theme.TaliTheme
import com.tali.notes.ui.library.AddToFolderDialog
import com.tali.notes.ui.library.NewNotebookDialog
import com.tali.notes.ui.notebook.FunctionCard
import com.tali.notes.ui.notebook.FunctionEdit
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** The function card and the folder cards on a tablet and a phone, light and dark (app/build/cards), to look over. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], qualifiers = TABLET, application = android.app.Application::class)
class CardShotTest {
  @get:Rule val rule = createComposeRule()

  private val folders =
    listOf(Folder("a", "Mechanics", 0xFF4F7BE8.toInt(), 0, null), Folder("b", "Statics", 0xFF7DC4B2.toInt(), 0, "a"), Folder("c", "Dynamics", 0xFFE59BB8.toInt(), 1, "a"), Folder("d", "Math", 0xFFFB8C00.toInt(), 1, null))

  private fun shot(name: String, dark: Boolean = false, content: @androidx.compose.runtime.Composable () -> Unit) {
    rule.setContent { TaliTheme(darkTheme = dark) { content() } }
    rule.mainClock.advanceTimeBy(900)
    rule.waitForIdle()
    val dir = File("build/cards").apply { mkdirs() }
    rule.onNode(isDialog()).captureToImage().asAndroidBitmap().compress(Bitmap.CompressFormat.PNG, 100, File(dir, "$name.png").outputStream())
  }

  private fun function(name: String, dark: Boolean = false, text: String = "\\f{x^{2}−1}{x+2}", scale: Boolean = false) = shot(name, dark) { FunctionCard(FunctionEdit(text = text, scale = scale), onDismiss = {}, onDraw = {}) }

  @Test fun functionTablet() = function("function")

  @Test fun functionDark() = function("function-dark", dark = true, text = "sin(2x)", scale = true)

  @Test fun functionScale() = function("function-scale", text = "x^{5}", scale = true)

  @Test @Config(qualifiers = PHONE) fun functionPhone() = function("function-phone", text = "x^{2}+\\r{}{x}", scale = true)

  @Test @Config(qualifiers = SIDEWAYS) fun functionSideways() = function("function-sideways")

  /** Buttons that don't fit on one line: every line fills the card, so they line up at both edges. */
  @Test @Config(qualifiers = PHONE) fun leavePhone() = shot("leave-phone") { com.tali.notes.ui.notebook.LeavePdfDialog("Picture", {}, {}, {}) }

  @Test @Config(qualifiers = PHONE) fun leavePhoneLargeText() = shot("leave-phone-large") {
    val d = androidx.compose.ui.platform.LocalDensity.current
    androidx.compose.runtime.CompositionLocalProvider(androidx.compose.ui.platform.LocalDensity provides androidx.compose.ui.unit.Density(d.density, 1.3f)) {
      com.tali.notes.ui.notebook.LeavePdfDialog("Picture", {}, {}, {})
    }
  }

  @Test fun leaveTablet() = shot("leave-tablet") { com.tali.notes.ui.notebook.LeavePdfDialog("Picture", {}, {}, {}) }

  @Test @Config(qualifiers = PHONE) fun settingsPhoneLargeText() = shot("settings-phone-large") {
    val d = androidx.compose.ui.platform.LocalDensity.current
    androidx.compose.runtime.CompositionLocalProvider(androidx.compose.ui.platform.LocalDensity provides androidx.compose.ui.unit.Density(d.density, 1.6f)) {
      com.tali.notes.ui.library.SettingsDialog(AppSettings(), {}, {}, {}, {}, {}, {})
    }
  }

  @Test fun notebook() = shot("new-notebook") { notebookCard() }

  @Test @Config(qualifiers = SIDEWAYS) fun notebookSideways() = shot("new-notebook-sideways") { notebookCard() }

  @Test @Config(qualifiers = PHONE) fun notebookPhone() = shot("new-notebook-phone") { notebookCard() }

  @androidx.compose.runtime.Composable
  private fun notebookCard() =
    NewNotebookDialog(AppSettings(), folders = folders, startFolder = "b", defaultCover = 0xFF9B6BF2.toInt(), onDismiss = {}, importImage = { null }, onAddPaper = {}, onRemovePaper = {}, onCreate = {})

  @Test fun file() = shot("file") { AddToFolderDialog("Where should “Lecture 4” go?", folders, {}) {} }

  /** The arrow folds a folder away; the one chosen inside it gives way to the folder itself. */
  @Test fun folding() {
    var added: String? = "none"
    shot("file-unfolded") { AddToFolderDialog("Where should this picture go?", folders, {}, start = "b") { added = it } }
    rule.onNodeWithText("Statics").assertIsDisplayed()
    rule.onNodeWithContentDescription("Fold").performClick()
    rule.mainClock.advanceTimeBy(900)
    rule.waitForIdle()
    rule.onNode(isDialog()).captureToImage().asAndroidBitmap().compress(Bitmap.CompressFormat.PNG, 100, File("build/cards/file-folded.png").outputStream())
    rule.onNodeWithText("Statics").assertDoesNotExist()
    rule.onNodeWithText("Math").assertIsDisplayed()
    rule.onNodeWithText("Add").performClick()
    assertEquals("a", added)
    rule.onNodeWithContentDescription("Unfold").performClick()
    rule.mainClock.advanceTimeBy(900)
    rule.onNodeWithText("Statics").assertIsDisplayed()
  }

  /** The list opening, frame by frame (app/build/cards/opening-*): the highlight comes in with its row. */
  @Test fun opening() {
    val many = (1..14).map { Folder("f$it", "Folder $it", 0xFF4F7BE8.toInt(), it, null) }
    rule.mainClock.autoAdvance = false
    rule.setContent { TaliTheme(darkTheme = false) { AddToFolderDialog("Where should this go?", many, {}, start = "f9") {} } }
    for (i in 0..12) {
      rule.mainClock.advanceTimeBy(32)
      rule.onNode(isDialog()).captureToImage().asAndroidBitmap().compress(Bitmap.CompressFormat.PNG, 100, File(File("build/cards").apply { mkdirs() }, "opening-%02d.png".format(i)).outputStream())
    }
  }

  @Test fun fileDark() = shot("file-dark", dark = true) { AddToFolderDialog("Where should “Lecture 4” go?", folders, {}) {} }

  @Test @Config(qualifiers = "iw-$SIDEWAYS") fun fileHebrewSideways() = shot("file-hebrew-sideways") { AddToFolderDialog("לאן להוסיף?", folders, {}) {} }
}

private const val TABLET = "w1280dp-h800dp-land-mdpi"
private const val PHONE = "w360dp-h780dp-port-xhdpi"
private const val SIDEWAYS = "w780dp-h360dp-land-xhdpi"
