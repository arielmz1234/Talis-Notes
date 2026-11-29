package com.tali.notes.pptx

import java.io.InputStream

/**
 * How wide each letter is in the common Office fonts (assets/pptx/widths.txt: thousandths of an
 * em, measured from the fonts themselves; Latin with the letters of Spanish, French and
 * Portuguese). Text in a font with no metric-matched open version is laid out with these widths,
 * so lines break where PowerPoint breaks them, whatever font draws the letters.
 */
object Widths {
  /** Opens the table; the app points it at its assets, tests at the file. */
  @Volatile var source: (() -> InputStream)? = null

  private class Table(val index: Map<Char, Int>, val fonts: Map<String, FloatArray>)

  private val table: Table by lazy {
    val lines = source?.invoke()?.bufferedReader()?.use { it.readLines() }.orEmpty()
    val chars = lines.firstOrNull()?.removePrefix("chars:")?.split(',')?.mapNotNull { it.toIntOrNull(16)?.toChar() }.orEmpty()
    val index = chars.withIndex().associate { it.value to it.index }
    val fonts = HashMap<String, FloatArray>()
    for (l in lines.drop(1)) {
      val parts = l.split('|')
      if (parts.size != 3) continue
      fonts[parts[0] + "|" + parts[1]] = parts[2].split(',').map { it.toFloatOrNull()?.div(1000f) ?: -1f }.toFloatArray()
    }
    Table(index, fonts)
  }

  /** The widths for [font] in this style (the nearest style it has), or null if it isn't in the table. */
  fun of(font: String, bold: Boolean, italic: Boolean): FloatArray? {
    val n = font.trim().lowercase()
    val t = table.fonts
    val order = when {
      bold && italic -> listOf("bi", "b", "i", "r")
      bold -> listOf("b", "r")
      italic -> listOf("i", "r")
      else -> listOf("r")
    }
    for (s in order) t["$n|$s"]?.let { return it }
    return null
  }

  /** [c]'s width in em from [widths], or null if the table doesn't have it. */
  fun width(widths: FloatArray, c: Char): Float? = table.index[c]?.let { i -> widths[i].takeIf { it >= 0f } }
}
