package com.tali.notes.ui.notebook

import android.graphics.Bitmap
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performImeAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.unit.dp
import com.tali.notes.theme.TaliTheme
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Typing a colour's code in the colour picker. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], application = android.app.Application::class)
class ColorCodeTest {
  @get:Rule val rule = createComposeRule()

  private val blue = 0xFF2F6FE0.toInt()
  private var color by mutableIntStateOf(blue)
  private val given = mutableListOf<Int>()

  private fun open() {
    rule.setContent {
      TaliTheme(darkTheme = false) { Box(Modifier.width(392.dp)) { ColorPicker(color, onChange = { given += it; color = it }, onSave = {}) } }
    }
    rule.onNodeWithTag("colour-code", useUnmergedTree = true).performClick()
    rule.waitForIdle()
  }

  private val field get() = rule.onNodeWithTag("colour-code", useUnmergedTree = true)

  @Test fun whatIsKeptOfWhatIsTyped() {
    assertEquals("2F6FE0", ColorCode.typed("#2F6FE0"))
    assertEquals("2F6FE0", ColorCode.typed(" 2F6FE0\n"))
    assertEquals("2f6fe0", ColorCode.typed("color: #2f6fe0;"))
    assertEquals("2F6FE0", ColorCode.typed("2F6FE0FF"))
    assertEquals("", ColorCode.typed("xyz"))
    assertEquals("FF00AA", ColorCode.whole("F0A"))
    assertNull(ColorCode.color("2F6FE"))
    assertEquals(0xFF000000.toInt(), ColorCode.color("000000"))
    // Every colour reads back as itself.
    for (c in 0..0xFFFFFF step 4099) assertEquals(c or 0xFF000000.toInt(), ColorCode.color(ColorCode.of(c)))
  }

  @Test fun aWholeCodeIsTakenExactly() {
    open()
    // Tapping picks out the whole code, so typing replaces it.
    field.performTextInput("e5484d")
    rule.runOnIdle { assertEquals(listOf(0xFFE5484D.toInt()), given) }
    val dir = File("build/cards").apply { mkdirs() }
    rule.onRoot().captureToImage().asAndroidBitmap().compress(Bitmap.CompressFormat.PNG, 100, File(dir, "colour-code.png").outputStream())
  }

  @Test fun pastedWithItsHash() {
    open()
    field.performTextReplacement("#1b1e2b")
    rule.runOnIdle { assertEquals(0xFF1B1E2B.toInt(), color) }
  }

  @Test fun anUnfinishedCodeChangesNothing() {
    open()
    field.performTextReplacement("12")
    field.performImeAction()
    rule.runOnIdle { assertEquals(emptyList<Int>(), given) }
  }

  @Test fun threeCharactersAreShortForSix() {
    open()
    field.performTextReplacement("f0a")
    rule.runOnIdle { assertEquals(blue, color) }
    field.performImeAction()
    rule.runOnIdle { assertEquals(0xFFFF00AA.toInt(), color) }
  }
}
