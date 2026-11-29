package com.tali.notes.pptx

/**
 * Bullets in the symbol fonts (Wingdings 1-3, Symbol), which tablets don't have. The plain shapes
 * among them (triangles, squares, dots, diamonds) are drawn as shapes, at the size and place each
 * has in its font (measured from the fonts: em fractions, y up from the baseline); the others are
 * shown as the Unicode character that looks like them.
 */
object Symbols {
  enum class Kind { TRI_RIGHT, TRI_LEFT, TRI_UP, TRI_DOWN, SQUARE, SQUARE_OUTLINE, CIRCLE, CIRCLE_OUTLINE, DIAMOND, BOX_SHADOW }

  /** A shape bullet: its box in em, y up from the baseline, and how far it moves the pen. */
  data class Glyph(val kind: Kind, val x0: Float, val y0: Float, val x1: Float, val y1: Float, val advance: Float)

  private fun g(kind: Kind, x0: Double, y0: Double, x1: Double, y1: Double, adv: Double) = Glyph(kind, x0.toFloat(), y0.toFloat(), x1.toFloat(), y1.toFloat(), adv.toFloat())

  private val shapes: Map<String, Map<Int, Glyph>> =
    mapOf(
      "wingdings" to
        mapOf(
          0x6C to g(Kind.CIRCLE, 0.084, 0.072, 0.663, 0.650, 0.747),
          0x6E to g(Kind.SQUARE, 0.084, 0.072, 0.663, 0.650, 0.747),
          0x6F to g(Kind.SQUARE_OUTLINE, 0.084, 0.0, 0.807, 0.723, 0.891),
          0x71 to g(Kind.BOX_SHADOW, 0.084, 0.0, 0.807, 0.723, 0.891),
          0x75 to g(Kind.DIAMOND, 0.084, -0.047, 0.902, 0.771, 0.986),
          0x77 to g(Kind.DIAMOND, 0.084, 0.157, 0.493, 0.566, 0.578),
          0x73 to g(Kind.DIAMOND, 0.084, 0.157, 0.374, 0.566, 0.458),
          0x74 to g(Kind.DIAMOND, 0.084, -0.047, 0.663, 0.771, 0.747),
          0xA7 to g(Kind.SQUARE, 0.084, 0.217, 0.374, 0.506, 0.458),
          0x9F to g(Kind.CIRCLE, 0.084, 0.217, 0.374, 0.506, 0.458),
          0x9E to g(Kind.CIRCLE, 0.084, 0.289, 0.229, 0.434, 0.313),
          0xA0 to g(Kind.SQUARE, 0.084, 0.289, 0.229, 0.434, 0.313),
          0xA1 to g(Kind.CIRCLE_OUTLINE, 0.084, 0.0, 0.807, 0.723, 0.891),
          0xA8 to g(Kind.SQUARE_OUTLINE, 0.084, 0.0, 0.807, 0.723, 0.891),
        ),
      "wingdings 2" to
        mapOf(
          0x96 to g(Kind.CIRCLE, 0.084, 0.265, 0.277, 0.458, 0.361),
          0x97 to g(Kind.CIRCLE, 0.084, 0.168, 0.470, 0.554, 0.554),
          0x98 to g(Kind.CIRCLE, 0.084, 0.0, 0.807, 0.723, 0.891),
          0xA0 to g(Kind.SQUARE, 0.084, 0.265, 0.277, 0.458, 0.361),
          0xA1 to g(Kind.SQUARE, 0.084, 0.168, 0.470, 0.554, 0.554),
          0xA2 to g(Kind.SQUARE, 0.084, 0.0, 0.807, 0.723, 0.891),
          0xA3 to g(Kind.SQUARE_OUTLINE, 0.084, 0.0, 0.807, 0.723, 0.891),
          0xA4 to g(Kind.SQUARE_OUTLINE, 0.084, 0.0, 0.807, 0.723, 0.891),
          0xAC to g(Kind.DIAMOND, 0.084, 0.259, 0.289, 0.463, 0.373),
          0xAD to g(Kind.DIAMOND, 0.084, 0.225, 0.357, 0.498, 0.441),
          0xAE to g(Kind.DIAMOND, 0.084, 0.089, 0.629, 0.634, 0.713),
          0xBE to g(Kind.SQUARE, 0.190, 0.106, 0.701, 0.617, 0.891),
          0xBF to g(Kind.DIAMOND, 0.084, 0.0, 0.807, 0.723, 0.891),
        ),
      "wingdings 3" to
        mapOf(
          0x70 to g(Kind.TRI_UP, 0.072, 0.0, 0.907, 0.723, 0.979),
          0x71 to g(Kind.TRI_DOWN, 0.072, 0.0, 0.907, 0.723, 0.979),
          0x74 to g(Kind.TRI_LEFT, 0.072, -0.056, 0.795, 0.779, 0.879),
          0x75 to g(Kind.TRI_RIGHT, 0.084, -0.056, 0.807, 0.779, 0.879),
          0x7D to g(Kind.TRI_RIGHT, 0.084, 0.0, 0.446, 0.723, 0.530),
          0x84 to g(Kind.TRI_RIGHT, 0.216, 0.048, 0.758, 0.674, 0.891),
          0xAD to g(Kind.SQUARE, 0.048, 0.265, 0.241, 0.458, 0.289),
          0xAE to g(Kind.SQUARE, 0.048, 0.265, 0.193, 0.458, 0.241),
        ),
      "symbol" to
        mapOf(
          0xB7 to g(Kind.CIRCLE, 0.0, 0.103, 0.357, 0.460, 0.460),
          0xA8 to g(Kind.DIAMOND, 0.0, -0.015, 0.456, 0.564, 0.753),
        ),
    )

  /** Characters for the rest (Unicode look-alikes). */
  private val chars: Map<String, Map<Int, String>> =
    mapOf(
      "wingdings" to mapOf(0x76 to "❖", 0xD8 to "➢", 0xFC to "✔", 0xFB to "✘", 0xAB to "★", 0xE0 to "➔", 0xE8 to "➔", 0xF0 to "⇨", 0x46 to "☞", 0x4A to "☺", 0x7B to "❀", 0xA2 to "◯", 0x6D to "❍", 0xD5 to "⌫"),
      "wingdings 2" to mapOf(0x50 to "✓", 0x4F to "✗", 0x52 to "☑", 0x53 to "☒", 0xB7 to "✦"),
      "wingdings 3" to mapOf(0x86 to "➤", 0xB4 to "➡", 0xC6 to "➡", 0xA2 to "➡", 0x22 to "→", 0x5B to "⇨"),
      "symbol" to mapOf(0x2D to "−", 0xAE to "→", 0xDE to "⇒", 0xD8 to "¬", 0xB0 to "°", 0xA7 to "♣", 0xA9 to "♥", 0xAA to "♠"),
    )

  fun isSymbolFont(font: String): Boolean = font.lowercase().let { it.startsWith("wingdings") || it == "symbol" || it == "webdings" || it == "marlett" }

  /** A symbol font's character code: Office may store it as is or in the private-use area at F000. */
  private fun code(c: String): Int? {
    val ch = c.firstOrNull() ?: return null
    val v = ch.code
    return if (v in 0xF000..0xF0FF) v - 0xF000 else v
  }

  fun glyph(c: String, font: String?): Glyph? {
    font ?: return null
    return shapes[font.lowercase()]?.get(code(c) ?: return null)
  }

  /** The text to show for a bullet character in [font]. */
  fun map(c: String, font: String?): String {
    if (font == null || !isSymbolFont(font)) return c.ifEmpty { "•" }
    val k = code(c) ?: return "•"
    return chars[font.lowercase()]?.get(k) ?: if (k in 0x20..0x7E && font.lowercase() == "symbol") k.toChar().toString() else "•"
  }
}
