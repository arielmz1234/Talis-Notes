package com.tali.notes.ui.library

import com.tali.notes.data.copyName
import com.tali.notes.data.numberedName
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = android.app.Application::class)
class FreeNameTest {
  @Test
  fun theNameItselfWhenFree() = assertEquals("New notebook", nextFreeName("New notebook", listOf("Statics")))

  @Test
  fun theNextNumberWhenTaken() = assertEquals("New notebook (2)", nextFreeName("New notebook", listOf("new notebook", "New notebook (1) ", "New notebook (3)")))

  @Test
  fun aGapIsFilled() = assertEquals("New folder (1)", nextFreeName("New folder", listOf("New folder", "New folder (2)")))

  @Test
  fun aNumberedNameCountsOnFromItsStem() = assertEquals("Slides (2)", numberedName("Slides (1)", listOf("Slides", "Slides (1)")))

  @Test
  fun caseAndSpacesDontMakeANameDifferent() = assertEquals("Statics (1)", numberedName(" Statics ", listOf("statics")))

  @Test
  fun aDuplicateIsNamedACopy() = assertEquals("Statics (copy)", copyName("Statics", listOf("Statics")))

  @Test
  fun aSecondCopyIsNumbered() = assertEquals("Statics (copy 3)", copyName("Statics", listOf("Statics", "statics (copy)", "Statics (copy 2)")))

  @Test
  fun aCopyOfACopyCountsOnFromTheOriginal() = assertEquals("Statics (copy 2)", copyName("Statics (copy)", listOf("Statics", "Statics (copy)")))

  @Test
  @Config(qualifiers = "iw")
  fun aCopyIsNamedInTheAppsLanguage() {
    assertEquals("סטטיקה (עותק)", copyName("סטטיקה", emptyList()))
    // One made while the app was in English still counts as a copy.
    assertEquals("Statics (עותק)", copyName("Statics (copy)", listOf("Statics", "Statics (copy)")))
  }
}
