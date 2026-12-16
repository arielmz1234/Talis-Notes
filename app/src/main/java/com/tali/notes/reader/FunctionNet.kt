package com.tali.notes.reader

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.stream.IntStream
import kotlin.math.min

/**
 * The small network that finds the symbols of a written function in a picture ([FunctionReader]). It
 * was trained for the app on made-up photos of handwritten functions and runs on the device itself:
 * nothing is sent anywhere, and no library is needed. Its weights are `assets/function-reader.bin`
 * (a signed byte each, a scale for every channel), the layers in the order they run.
 *
 * The iPad app has the same in `FunctionNet.swift`, with the same file: keep the two in step.
 */
class FunctionNet(bytes: ByteArray) {
  /** Channels of [height] × [width] numbers, one channel after the other. */
  class Grid(val channels: Int, val height: Int, val width: Int, val values: FloatArray = FloatArray(channels * height * width)) {
    val plane: Int
      get() = height * width
  }

  /** For every [STRIDE] pixels: how sure it is of each symbol (0..1), and where that symbol's sides, line and size are. */
  class Seen(val symbols: Grid, val places: Grid)

  private class Layer(val out: Int, val inEach: Int, val size: Int, val stride: Int, val groups: Int, val bias: FloatArray, val weights: FloatArray)

  private val layers: List<Layer>

  init {
    val b = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
    require(b.int == 0x31524654) { "not the reader's file" }
    layers =
      List(b.int) {
        val out = b.int
        val inEach = b.int
        val size = b.int
        val stride = b.int
        val groups = b.int
        val scale = FloatArray(out) { b.float }
        val bias = FloatArray(out) { b.float }
        val each = inEach * size * size
        Layer(out, inEach, size, stride, groups, bias, FloatArray(out * each) { i -> b.get() * scale[i / each] })
      }
  }

  /** [ink] is 0 (paper) to 1; its sides must be multiples of 32. */
  fun look(ink: FloatArray, width: Int, height: Int): Seen {
    require(width % 32 == 0 && height % 32 == 0 && ink.size == width * height)
    var next = 0
    fun conv(x: Grid, relu: Boolean = true) = run(layers[next++], x, relu)

    /** Each channel by itself, then mixed, and added to what came in. */
    fun block(x: Grid, deep: Boolean): Grid {
      var y = conv(conv(x, relu = false))
      if (deep) y = conv(y, relu = false)
      for (i in y.values.indices) y.values[i] += x.values[i]
      return y
    }

    var x = conv(conv(Grid(1, height, width, ink)))
    val kept = mutableListOf<Grid>()
    for (level in 0 until 4) {
      if (level > 0) x = conv(conv(x, relu = false))
      repeat(BLOCKS[level]) { x = block(x, deep = level > 0) }
      kept += x
    }
    var y = conv(kept[3])
    for (level in 2 downTo 0) {
      val side = conv(kept[level])
      addDoubled(y, side)
      y = block(side, deep = level > 0)
    }
    y = block(y, deep = false)
    val symbols = conv(conv(y), relu = false)
    val places = conv(conv(y), relu = false)
    for (i in symbols.values.indices) symbols.values[i] = (1.0 / (1.0 + kotlin.math.exp(-symbols.values[i].toDouble()))).toFloat()
    return Seen(symbols, places)
  }

  /** [small] at twice its size, added to [big]. */
  private fun addDoubled(small: Grid, big: Grid) {
    for (c in 0 until big.channels) for (y in 0 until big.height) {
      val from = c * small.plane + (y shr 1) * small.width
      val to = c * big.plane + y * big.width
      for (x in 0 until big.width) big.values[to + x] += small.values[from + (x shr 1)]
    }
  }

  private fun run(l: Layer, x: Grid, relu: Boolean): Grid {
    val h = (x.height + l.stride - 1) / l.stride
    val w = (x.width + l.stride - 1) / l.stride
    val out = Grid(l.out, h, w)
    val plane = h * w
    // The channels are shared out between the device's cores.
    IntStream.range(0, l.out).parallel().forEach { c ->
      val at = c * plane
      val v = out.values
      v.fill(l.bias[c], at, at + plane)
      if (l.size == 1) {
        for (i in 0 until l.inEach) addTimes(v, at, x.values, i * plane, plane, l.weights[c * l.inEach + i])
      } else {
        val first = if (l.groups == 1) 0 else c
        for (i in 0 until l.inEach) spread(l, x, first + i, (c * l.inEach + i) * l.size * l.size, v, at, h, w)
      }
      if (relu) for (i in at until at + plane) if (v[i] < 0f) v[i] = 0f
    }
    return out
  }

  /** One channel of [x] under a [Layer.size] square of weights, added to [v]. */
  private fun spread(l: Layer, x: Grid, channel: Int, weights: Int, v: FloatArray, at: Int, h: Int, w: Int) {
    val half = l.size / 2
    val s = l.stride
    val base = channel * x.plane
    for (ky in 0 until l.size) for (kx in 0 until l.size) {
      val k = l.weights[weights + ky * l.size + kx]
      val dy = ky - half
      val dx = kx - half
      // The columns where this weight's pixel is inside the picture.
      val x0 = if (dx < 0) (-dx + s - 1) / s else 0
      val x1 = min(w, if (dx > 0) (x.width - 1 - dx) / s + 1 else w)
      for (y in 0 until h) {
        val sy = y * s + dy
        if (sy < 0 || sy >= x.height) continue
        val from = base + sy * x.width + dx
        val to = at + y * w
        if (s == 1) addTimes(v, to + x0, x.values, from + x0, x1 - x0, k) else for (i in x0 until x1) v[to + i] += x.values[from + i * s] * k
      }
    }
  }

  /** v += k·x, for [n] numbers: nearly all the work is here. */
  private fun addTimes(v: FloatArray, at: Int, x: FloatArray, from: Int, n: Int, k: Float) {
    for (i in 0 until n) v[at + i] += x[from + i] * k
  }

  companion object {
    const val STRIDE = 4
    private val BLOCKS = intArrayOf(1, 3, 4, 3)

    /** The symbols it knows, in its own order. */
    val SYMBOLS: List<String> = "0123456789xyeπfgh()+−×·÷/=√|!%°,.<>≤≥".map { it.toString() } + listOf("frac", "sin", "cos", "tan", "cot", "sec", "csc", "ln", "log", "arc", "exp")
  }
}
