package com.tali.notes.pptx

import kotlin.math.abs
import kotlin.math.pow
import org.w3c.dom.Element

/**
 * Office colours: a colour element (srgbClr, schemeClr, sysClr, prstClr, hslClr, scrgbClr) and its
 * changes (alpha, lumMod, lumOff, tint, shade, satMod…), worked out as PowerPoint does: tint and
 * shade in linear light, luminance and saturation in HSL.
 */
class ColorScheme(private val theme: Map<String, Int>, private val map: Map<String, String>) {
  fun withMap(override: Map<String, String>?): ColorScheme = if (override.isNullOrEmpty()) this else ColorScheme(theme, map + override)

  /** A scheme name (bg1, tx1, accent1, dk2…) as a colour. */
  fun scheme(name: String): Int? {
    val mapped = map[name] ?: name
    return theme[mapped] ?: theme[name]
  }

  /** The colour inside a fill-like element (its first colour child), or null. [ph] stands for phClr. */
  fun colorIn(parent: Element?, ph: Int? = null): Int? = parent?.kids()?.firstNotNullOfOrNull { color(it, ph) }

  /** A colour element, or null if [e] isn't one. */
  fun color(e: Element, ph: Int? = null): Int? {
    val base: Int =
      when (e.local) {
        "srgbClr" -> e.attr("val")?.let(::hex) ?: return null
        "schemeClr" -> {
          val v = e.attr("val") ?: return null
          if (v == "phClr") ph ?: 0xFF000000.toInt() else scheme(v) ?: 0xFF000000.toInt()
        }
        "sysClr" -> e.attr("lastClr")?.let(::hex) ?: if (e.attr("val") == "window") 0xFFFFFFFF.toInt() else 0xFF000000.toInt()
        "prstClr" -> PRESET[e.attr("val")?.lowercase()] ?: 0xFF000000.toInt()
        "hslClr" -> {
          val h = (e.long("hue") ?: 0) / 60000f
          val s = (e.long("sat") ?: 0) / 100000f
          val l = (e.long("lum") ?: 0) / 100000f
          fromHsl(h, s, l, 1f)
        }
        "scrgbClr" -> {
          val r = toGamma((e.long("r") ?: 0) / 100000f)
          val g = toGamma((e.long("g") ?: 0) / 100000f)
          val b = toGamma((e.long("b") ?: 0) / 100000f)
          argb(1f, r, g, b)
        }
        else -> return null
      }
    return modify(base, e)
  }

  companion object {
    fun hex(s: String): Int? = s.trim().toLongOrNull(16)?.let { (0xFF000000 or (it and 0xFFFFFF)).toInt() }

    private val PRESET =
      mapOf(
        "black" to 0xFF000000.toInt(), "white" to 0xFFFFFFFF.toInt(), "red" to 0xFFFF0000.toInt(), "green" to 0xFF008000.toInt(),
        "blue" to 0xFF0000FF.toInt(), "yellow" to 0xFFFFFF00.toInt(), "gray" to 0xFF808080.toInt(), "grey" to 0xFF808080.toInt(),
        "orange" to 0xFFFFA500.toInt(), "purple" to 0xFF800080.toInt(), "cyan" to 0xFF00FFFF.toInt(), "magenta" to 0xFFFF00FF.toInt(),
        "ltgray" to 0xFFD3D3D3.toInt(), "dkgray" to 0xFFA9A9A9.toInt(), "navy" to 0xFF000080.toInt(), "silver" to 0xFFC0C0C0.toInt(),
        "lime" to 0xFF00FF00.toInt(), "maroon" to 0xFF800000.toInt(), "olive" to 0xFF808000.toInt(), "teal" to 0xFF008080.toInt(),
      )

    fun a(c: Int) = (c ushr 24 and 0xFF) / 255f

    fun r(c: Int) = (c shr 16 and 0xFF) / 255f

    fun g(c: Int) = (c shr 8 and 0xFF) / 255f

    fun b(c: Int) = (c and 0xFF) / 255f

    fun argb(a: Float, r: Float, g: Float, b: Float): Int {
      fun q(v: Float) = (v.coerceIn(0f, 1f) * 255f + 0.5f).toInt()
      return (q(a) shl 24) or (q(r) shl 16) or (q(g) shl 8) or q(b)
    }

    fun withAlpha(c: Int, alpha: Float): Int = argb(a(c) * alpha, r(c), g(c), b(c))

    private fun toLinear(c: Float) = if (c <= 0.04045f) c / 12.92f else ((c + 0.055f) / 1.055f).toDouble().pow(2.4).toFloat()

    private fun toGamma(c: Float) = if (c <= 0.0031308f) c * 12.92f else (1.055 * c.toDouble().pow(1 / 2.4) - 0.055).toFloat()

    /** The colour changes inside [e], in order. */
    fun modify(base: Int, e: Element): Int {
      var al = a(base)
      var r = r(base)
      var g = g(base)
      var b = b(base)
      for (m in e.kids()) {
        val v = (m.long("val") ?: 0) / 100000f
        when (m.local) {
          "alpha" -> al = v
          "alphaMod" -> al *= v
          "alphaOff" -> al += v
          "tint" -> {
            r = toGamma(1 - (1 - toLinear(r)) * v)
            g = toGamma(1 - (1 - toLinear(g)) * v)
            b = toGamma(1 - (1 - toLinear(b)) * v)
          }
          "shade" -> {
            r = toGamma(toLinear(r) * v)
            g = toGamma(toLinear(g) * v)
            b = toGamma(toLinear(b) * v)
          }
          "lumMod", "lumOff", "satMod", "satOff", "hueMod", "hueOff", "lum", "sat", "hue" -> {
            val hsl = toHsl(r, g, b)
            when (m.local) {
              "lumMod" -> hsl[2] *= v
              "lumOff" -> hsl[2] += v
              "lum" -> hsl[2] = v
              "satMod" -> hsl[1] *= v
              "satOff" -> hsl[1] += v
              "sat" -> hsl[1] = v
              "hueMod" -> hsl[0] *= v
              "hueOff" -> hsl[0] += (m.long("val") ?: 0) / 60000f
              "hue" -> hsl[0] = (m.long("val") ?: 0) / 60000f
            }
            val c = fromHsl(((hsl[0] % 360f) + 360f) % 360f, hsl[1].coerceIn(0f, 1f), hsl[2].coerceIn(0f, 1f), 1f)
            r = r(c)
            g = g(c)
            b = b(c)
          }
          "comp" -> {
            val hsl = toHsl(r, g, b)
            val c = fromHsl((hsl[0] + 180f) % 360f, hsl[1], hsl[2], 1f)
            r = r(c)
            g = g(c)
            b = b(c)
          }
          "inv" -> {
            r = 1 - r
            g = 1 - g
            b = 1 - b
          }
          "gray" -> {
            val y = 0.3f * r + 0.59f * g + 0.11f * b
            r = y
            g = y
            b = y
          }
          "red" -> r = v
          "green" -> g = v
          "blue" -> b = v
          "redMod" -> r *= v
          "greenMod" -> g *= v
          "blueMod" -> b *= v
          "redOff" -> r += v
          "greenOff" -> g += v
          "blueOff" -> b += v
        }
      }
      return argb(al, r, g, b)
    }

    fun toHsl(r: Float, g: Float, b: Float): FloatArray {
      val max = maxOf(r, g, b)
      val min = minOf(r, g, b)
      val l = (max + min) / 2
      if (max == min) return floatArrayOf(0f, 0f, l)
      val d = max - min
      val s = if (l > 0.5f) d / (2 - max - min) else d / (max + min)
      val h =
        when (max) {
          r -> ((g - b) / d + (if (g < b) 6 else 0)) * 60f
          g -> ((b - r) / d + 2) * 60f
          else -> ((r - g) / d + 4) * 60f
        }
      return floatArrayOf(h, s, l)
    }

    fun fromHsl(h: Float, s: Float, l: Float, alpha: Float): Int {
      if (s == 0f) return argb(alpha, l, l, l)
      val q = if (l < 0.5f) l * (1 + s) else l + s - l * s
      val p = 2 * l - q
      fun hue(t0: Float): Float {
        var t = t0
        if (t < 0) t += 1
        if (t > 1) t -= 1
        return when {
          t < 1f / 6 -> p + (q - p) * 6 * t
          t < 1f / 2 -> q
          t < 2f / 3 -> p + (q - p) * (2f / 3 - t) * 6
          else -> p
        }
      }
      val hh = h / 360f
      return argb(alpha, hue(hh + 1f / 3), hue(hh), hue(hh - 1f / 3))
    }

    /** [a] to [b] by [t], mixed in linear light as PowerPoint blends gradients (alpha straight). */
    fun mixLinear(a: Int, b: Int, t: Float): Int {
      fun ch(x: Float, y: Float) = toGamma(toLinear(x) + (toLinear(y) - toLinear(x)) * t)
      return argb(a(a) + (a(b) - a(a)) * t, ch(r(a), r(b)), ch(g(a), g(b)), ch(b(a), b(b)))
    }

    /**
     * Gradient stops as PowerPoint blends them (measured in its exports): a plain two-colour gradient,
     * one stop at 0% and one at 100%, is eased with smoothstep (3t² − 2t³) and blended in linear
     * light, so steps are added for a renderer that blends in sRGB; any other gradient (stops
     * elsewhere, or more than two) blends straight in sRGB and is kept as it is.
     */
    fun linearStops(stops: List<Stop>, steps: Int = 12): List<Stop> {
      if (stops.size != 2 || stops[0].pos > 0.001f || stops[1].pos < 0.999f) return stops
      val out = ArrayList<Stop>()
      for (i in 0 until stops.size - 1) {
        val s0 = stops[i]
        val s1 = stops[i + 1]
        for (k in 0 until steps) {
          val t = k / steps.toFloat()
          out += Stop(s0.pos + (s1.pos - s0.pos) * t, mixLinear(s0.argb, s1.argb, t * t * (3 - 2 * t)))
        }
      }
      out += stops.last()
      return out
    }

    /** Lighter (amount > 0) or darker (< 0), for the sides of 3D presets. */
    fun shaded(c: Int, amount: Float): Int {
      if (abs(amount) < 1e-3) return c
      val f = if (amount < 0) 1 + amount else 1f
      return if (amount < 0) argb(a(c), r(c) * f, g(c) * f, b(c) * f)
      else argb(a(c), r(c) + (1 - r(c)) * amount, g(c) + (1 - g(c)) * amount, b(c) + (1 - b(c)) * amount)
    }
  }
}
