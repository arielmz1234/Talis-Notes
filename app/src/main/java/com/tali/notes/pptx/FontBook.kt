package com.tali.notes.pptx

import android.graphics.Paint
import android.graphics.Typeface
import android.text.TextPaint

/** The bundled slide fonts as Android typefaces (assets/pptx/fonts), and paints set up for a run. */
object FontBook {
  /** Loads a bundled font file by name ("Carlito-Bold.ttf"); the app reads its assets, tests the folder. */
  @Volatile var loader: ((String) -> Typeface?)? = null

  private val cache = HashMap<String, Typeface>()

  @Synchronized
  fun typeface(font: String, bold: Boolean, italic: Boolean): Typeface {
    val face = Faces.of(font)
    val b = bold || face.heavy
    val key = "${face.family}|$b|$italic|${Faces.weight(font)}"
    cache[key]?.let { return it }
    val style = (if (b) Typeface.BOLD else 0) or (if (italic) Typeface.ITALIC else 0)
    val tf: Typeface =
      if (face.family == Faces.MONO) Typeface.create(Typeface.MONOSPACE, style)
      else {
        val weight = Faces.weight(font)
        val file =
          when {
            face.family == Faces.SELAWIK -> "Selawik-" + (if (b) "Bold" else weight ?: "Regular") + ".ttf"
            else -> face.family + "-" + when {
              b && italic -> "BoldItalic"
              b -> "Bold"
              italic -> "Italic"
              else -> "Regular"
            } + ".ttf"
          }
        val loaded = loader?.invoke(file)
        when {
          loaded == null -> Typeface.create(if (face.family == Faces.SERIF || face.family == Faces.CALADEA) Typeface.SERIF else Typeface.SANS_SERIF, style)
          // Selawik has no italics: slant the upright one.
          face.family == Faces.SELAWIK && italic -> Typeface.create(loaded, Typeface.ITALIC)
          else -> loaded
        }
      }
    cache[key] = tf
    return tf
  }

  fun paint(font: String, size: Float, bold: Boolean, italic: Boolean, argb: Int, spacing: Float = 0f): TextPaint {
    val face = Faces.of(font)
    val p = TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG or Paint.LINEAR_TEXT_FLAG)
    p.typeface = typeface(font, bold, italic)
    p.textSize = size.coerceAtLeast(0.1f)
    p.textScaleX = if (bold) face.boldScale else face.scale
    p.color = argb
    p.isLinearText = true
    p.isSubpixelText = true
    p.hinting = Paint.HINTING_OFF
    if (spacing != 0f && size > 0f) p.letterSpacing = spacing / (size * p.textScaleX)
    return p
  }
}
