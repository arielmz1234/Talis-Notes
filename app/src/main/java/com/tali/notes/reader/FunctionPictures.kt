package com.tali.notes.reader

import android.content.Context
import android.graphics.Bitmap
import android.util.Log
import com.tali.notes.geometry.Rect
import kotlin.math.ceil

/** Functions in the camera's and gallery's pictures, read on the device with [FunctionReader]. Off the main thread only. */
object FunctionPictures {
  private var net: FunctionNet? = null

  @Synchronized
  private fun net(context: Context): FunctionNet = net ?: FunctionNet(context.assets.open("function-reader.bin").use { it.readBytes() }).also { net = it }

  /** What's written inside [crop] (parts of the picture), as the function card's text; null when there's nothing it knows. */
  fun read(context: Context, picture: Bitmap, crop: Rect): String? =
    runCatching { FunctionReader(net(context)).read(grey(picture, crop)) }.onFailure { Log.w("FunctionReader", "read", it) }.getOrNull()

  /** Where the writing nearest the middle is, with a little room round it, in parts of the picture. */
  fun find(context: Context, picture: Bitmap): Rect? =
    runCatching { FunctionReader(net(context)).find(grey(picture, Rect(0f, 0f, 1f, 1f))) }.onFailure { Log.w("FunctionReader", "find", it) }.getOrNull()

  private fun grey(b: Bitmap, crop: Rect): Grey {
    val l = (crop.left * b.width).toInt().coerceIn(0, b.width - 1)
    val t = (crop.top * b.height).toInt().coerceIn(0, b.height - 1)
    val w = (ceil(crop.right * b.width).toInt() - l).coerceIn(1, b.width - l)
    val h = (ceil(crop.bottom * b.height).toInt() - t).coerceIn(1, b.height - t)
    val out = FloatArray(w * h)
    val line = IntArray(w)
    for (y in 0 until h) {
      b.getPixels(line, 0, w, l, t + y, w, 1)
      for (x in 0 until w) {
        val p = line[x]
        out[y * w + x] = 0.299f * ((p shr 16) and 0xff) + 0.587f * ((p shr 8) and 0xff) + 0.114f * (p and 0xff)
      }
    }
    return Grey(out, w, h)
  }
}
