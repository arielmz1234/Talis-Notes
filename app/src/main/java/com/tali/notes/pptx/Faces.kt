package com.tali.notes.pptx

/**
 * Which bundled font stands in for a font named in a slide, and how. Calibri, Cambria, Arial,
 * Times New Roman and Segoe UI have open fonts made to the same widths (Carlito, Caladea,
 * Liberation Sans and Serif, Selawik), so lines break exactly where PowerPoint breaks them. Other
 * common Office fonts use the nearest of those, stretched by [scale] to their average width
 * (measured against English text). PowerPoint's single line is 1.2 × the size for every font; the
 * font only sets where the baseline sits in it: [descent] (em) above the line's bottom at 100%
 * spacing or less (measured in PowerPoint for the common fonts, the font's own descent for the
 * rest). [ascent] is only used for highlights.
 * The iPad app keeps the same table (TaliCore's `Faces.swift`).
 */
/** [exact]: the stand-in has the same widths (and kerning), so the width table isn't needed. */
data class Face(val family: String, val scale: Float, val ascent: Float, val descent: Float, val boldScale: Float = scale, val heavy: Boolean = false, val exact: Boolean = false)

object Faces {
  const val CARLITO = "Carlito"
  const val CALADEA = "Caladea"
  const val SANS = "LiberationSans"
  const val SERIF = "LiberationSerif"
  const val SELAWIK = "Selawik"
  const val MONO = "mono"

  private val table =
    mapOf(
      "calibri" to Face(CARLITO, 1.000f, 0.9521f, 0.2500f, exact = true),
      "calibri light" to Face(CARLITO, 0.988f, 0.9521f, 0.2375f),
      "cambria" to Face(CALADEA, 1.000f, 0.9502f, 0.2125f, exact = true),
      "cambria math" to Face(CALADEA, 1.000f, 0.9502f, 0.2125f),
      "arial" to Face(SANS, 1.000f, 0.9053f, 0.2125f, exact = true),
      "helvetica" to Face(SANS, 1.000f, 0.9053f, 0.2125f),
      "helvetica neue" to Face(SANS, 1.000f, 0.9053f, 0.2125f),
      "arial black" to Face(SANS, 1.238f, 1.1006f, 0.2000f, heavy = true),
      "arial narrow" to Face(SANS, 0.820f, 0.9219f, 0.2125f),
      "arial nova" to Face(SANS, 0.963f, 0.9819f, 0.2275f),
      "times new roman" to Face(SERIF, 1.000f, 0.8911f, 0.2250f, exact = true),
      "times" to Face(SERIF, 1.000f, 0.8911f, 0.2250f),
      "georgia" to Face(SERIF, 1.093f, 0.9170f, 0.2250f),
      "verdana" to Face(SANS, 1.143f, 1.0054f, 0.2250f),
      "tahoma" to Face(SANS, 1.000f, 1.0005f, 0.2625f),
      "trebuchet ms" to Face(SANS, 1.016f, 0.9390f, 0.2125f),
      "segoe ui" to Face(SELAWIK, 1.000f, 1.0791f, 0.2125f),
      "segoe ui light" to Face(SELAWIK, 0.947f, 1.0791f, 0.2125f),
      "segoe ui semilight" to Face(SELAWIK, 0.970f, 1.0791f, 0.2125f),
      "segoe ui semibold" to Face(SELAWIK, 1.030f, 1.0791f, 0.2250f),
      "segoe ui black" to Face(SELAWIK, 1.080f, 1.0791f, 0.2125f, heavy = true),
      "gadugi" to Face(SELAWIK, 1.000f, 1.0791f, 0.2375f),
      "century gothic" to Face(SANS, 1.086f, 0.9712f, 0.2125f),
      "tw cen mt" to Face(CARLITO, 0.983f, 0.8560f, 0.2500f),
      "tw cen mt condensed" to Face(CARLITO, 0.732f, 0.8271f, 0.2125f),
      "garamond" to Face(SERIF, 0.968f, 0.8618f, 0.2625f),
      "gill sans mt" to Face(CARLITO, 1.006f, 0.9292f, 0.2125f),
      "gill sans" to Face(CARLITO, 1.006f, 0.9292f, 0.2305f),
      "rockwell" to Face(SERIF, 1.133f, 0.9458f, 0.2125f),
      "franklin gothic book" to Face(CARLITO, 1.037f, 0.9165f, 0.2500f),
      "franklin gothic medium" to Face(SANS, 0.965f, 0.9165f, 0.2125f),
      "corbel" to Face(CARLITO, 1.008f, 0.9521f, 0.2000f),
      "candara" to Face(CARLITO, 1.033f, 0.9521f, 0.2500f),
      "constantia" to Face(SERIF, 1.074f, 0.9521f, 0.2375f),
      "consolas" to Face(MONO, 0.917f, 0.9199f, 0.2000f),
      "courier new" to Face(MONO, 1.000f, 0.8325f, 0.2500f),
      "courier" to Face(MONO, 1.000f, 0.8325f, 0.3003f),
      "lucida console" to Face(MONO, 1.000f, 0.7891f, 0.2375f),
      "book antiqua" to Face(SERIF, 1.099f, 0.9604f, 0.2250f),
      "bookman old style" to Face(SERIF, 1.219f, 0.8940f, 0.2625f),
      "century schoolbook" to Face(SERIF, 1.289f, 0.9658f, 0.2625f),
      "century" to Face(SERIF, 1.153f, 0.9858f, 0.2125f),
      "palatino linotype" to Face(SERIF, 1.099f, 1.0498f, 0.2500f),
      "palatino" to Face(SERIF, 1.099f, 1.0498f, 0.2993f),
      "comic sans ms" to Face(SANS, 1.057f, 1.1021f, 0.2875f),
      "impact" to Face(CARLITO, 0.991f, 1.0088f, 0.2125f, heavy = true),
      "aptos" to Face(CARLITO, 1.049f, 1.0098f, 0.2625f, boldScale = 1.081f),
      "aptos display" to Face(CARLITO, 0.982f, 1.0098f, 0.2500f),
      "aptos narrow" to Face(CARLITO, 1.000f, 1.0098f, 0.2625f),
      "aptos light" to Face(CARLITO, 1.030f, 1.0098f, 0.2625f),
      "open sans" to Face(SANS, 1.040f, 1.0693f, 0.2930f),
      "roboto" to Face(SANS, 0.985f, 0.9277f, 0.2441f),
      "lato" to Face(CARLITO, 1.030f, 0.9870f, 0.2130f),
      "montserrat" to Face(SANS, 1.150f, 0.9680f, 0.2510f),
      "david" to Face(SANS, 0.920f, 0.8730f, 0.2080f),
      "miriam" to Face(SANS, 0.960f, 0.8980f, 0.2050f),
      "narkisim" to Face(SANS, 0.950f, 0.8730f, 0.2080f),
      "frank ruehl" to Face(SERIF, 0.950f, 0.8730f, 0.2080f),
      "traditional arabic" to Face(SANS, 1.000f, 1.0600f, 0.5000f),
      "simplified arabic" to Face(SANS, 1.000f, 1.0300f, 0.4900f),
    )

  private val SERIF_HINTS = listOf("serif", "times", "roman", "garamond", "book", "georgia", "palatino", "cambria", "baskerville", "bodoni", "didot", "caslon", "minion", "goudy", "century", "rockwell", "slab")
  private val MONO_HINTS = listOf("mono", "courier", "consol", "code", "typewriter")

  /** The stand-in for [name]. Unknown fonts get the closest family by their name. */
  fun of(name: String?): Face {
    val n = name?.trim()?.lowercase().orEmpty()
    table[n]?.let { return it }
    if (n.isEmpty()) return table.getValue("calibri")
    // "Calibri (Body)", "Segoe UI Historic"… fall to the font they start with.
    table.entries.filter { n.startsWith(it.key + " ") }.maxByOrNull { it.key.length }?.let { return it.value.copy(exact = false) }
    return when {
      MONO_HINTS.any { n.contains(it) } -> Face(MONO, 1f, 0.8325f, 0.3003f)
      SERIF_HINTS.any { n.contains(it) } && !n.contains("sans") -> Face(SERIF, 1f, 0.8911f, 0.2163f)
      else -> Face(SANS, 1f, 0.9053f, 0.2119f)
    }
  }

  /** Whether [name] asks for a light or semibold weight that the bundled family has. */
  fun weight(name: String?): String? {
    val n = name?.lowercase().orEmpty()
    return when {
      n.contains("semibold") || n.contains("demibold") -> "Semibold"
      n.contains("light") -> "Light"
      else -> null
    }
  }
}
