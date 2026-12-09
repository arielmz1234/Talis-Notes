package com.tali.notes.canvas

import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.RenderNode
import com.tali.notes.geometry.Rect
import kotlin.math.ceil
import kotlin.math.floor

/**
 * Splits the infinite canvas into square tiles, each recorded once into a GPU display list.
 * Panning and zooming just replay the lists; only tiles touched by an edit are re-recorded.
 *
 * Zoomed out, a tile can hold hundreds of strokes, and replaying the list draws every one of them
 * again each frame (one draw per stroke), which made scrolling a full page slow on Mali tablets.
 * So, at screen sharpness up to [LAYER_MAX_SCALE], a tile with many items is also kept as a picture
 * ([layers]: a GPU layer rendered from its display list at the current zoom); scrolling then just
 * places the pictures. The display list stays the single source: an edit re-records it and the
 * picture follows. Each picture reaches [MARGIN] past its tile and is drawn clipped to the tile, so
 * neighbouring tiles meet on whole pixels with no seam.
 */
class TileCache(private val renderer: ItemRenderer) {
  private class Tile(val node: RenderNode, val layer: RenderNode) {
    var dirty = true
    var lastUsed = 0L
    var recordedScale = 0f
    var waiting = false
    var count = 0

    /** The zoom the picture was rendered at, or 0 when it has to be rendered again. */
    var layerScale = 0f

    /** Where between screen pixels its corner was when it was rendered (see [recordLayer]). */
    var phaseX = 0f
    var phaseY = 0f
  }

  private val tiles = HashMap<Long, Tile>()
  private var frame = 0L
  private val hint = Matrix()
  private val corner = FloatArray(2)

  /** Keep busy tiles as pictures when zoomed out (see the class comment). Off only for comparing. */
  var layers = true

  /** Screen pixels per world unit up to which busy tiles are kept as pictures. */
  var layerMaxScale = LAYER_MAX_SCALE

  /** Items hidden from tiles while they're being dragged or edited (drawn live on top instead). */
  var hidden: Set<String> = emptySet()
    set(value) {
      if (field == value) return
      val changed = (field - value) + (value - field)
      field = value
      changed.forEach { id -> boundsOf(id)?.let(::invalidate) }
      onHidden(value)
    }

  var boundsOf: (String) -> Rect? = { null }

  /** Told which items were just hidden (picked up to be moved or edited). */
  var onHidden: (Set<String>) -> Unit = {}

  // Tiles record what reaches MARGIN past them, so a change there is theirs too.
  fun invalidate(worldRect: Rect) {
    forEachKey(worldRect.outset(2f + MARGIN)) { key -> tiles[key]?.dirty = true }
  }

  fun invalidateAll() = tiles.values.forEach { it.dirty = true }

  /** Re-records tiles that left out strokes still being built. Returns whether there were any. */
  fun refreshWaiting(): Boolean {
    var any = false
    tiles.values.forEach {
      if (it.waiting) {
        it.dirty = true
        any = true
      }
    }
    return any
  }

  /**
   * Once the view settles, tiles in view recorded at a noticeably different zoom are recorded
   * again. Ink sizes a stroke's soft edge by the zoom a tile was recorded at, so zoomed in it looked
   * blurry until she zoomed or scrolled further, and zoomed out a thin line could drop out.
   * Pictures are rendered again at exactly the zoom and place she stopped at, so at rest they match
   * the display lists pixel for pixel. Returns whether any were.
   */
  fun refreshForScale(visible: Rect, scale: Float, worldToScreen: Matrix): Boolean {
    var any = false
    forEachKey(visible) { key ->
      val t = tiles[key] ?: return@forEachKey
      if (t.recordedScale == 0f || t.dirty) return@forEachKey
      val ratio = scale / t.recordedScale
      if (ratio > 1.1f || ratio < 0.9f) {
        t.dirty = true
        any = true
      } else if (t.layerScale != 0f && (t.layerScale != scale || offPhase(t, key, worldToScreen))) {
        t.layerScale = 0f
        any = true
      }
    }
    return any
  }

  /** Draws visible tiles. The canvas must already be transformed to world coordinates by [worldToScreen]. */
  fun draw(canvas: Canvas, visible: Rect, scale: Float, worldToScreen: Matrix, doc: Document) {
    frame++
    val pictures = layers && scale <= layerMaxScale
    forEachKey(visible) { key ->
      val tile = tiles.getOrPut(key) { Tile(RenderNode("tile"), RenderNode("tile picture")) }
      // Re-record after big zoom changes so textures and tessellation stay crisp, and when the
      // renderer dropped the recording (it does that to tiles that went off screen for a while).
      if (stale(tile, scale)) record(tile, key, scale, doc)
      drawTile(canvas, tile, key, scale, worldToScreen, pictures)
    }
    // Pictures are only kept for tiles on screen: memory stays about one screen's worth.
    tiles.values.forEach { t ->
      if (t.lastUsed != frame && t.layerScale != 0f) {
        t.layer.discardDisplayList()
        t.layerScale = 0f
      }
    }
    if (tiles.size > MAX_TILES) evict()
  }

  private fun stale(tile: Tile, scale: Float): Boolean {
    val ratio = if (tile.recordedScale == 0f) 0f else scale / tile.recordedScale
    return tile.dirty || !tile.node.hasDisplayList() || ratio > 2.5f || (ratio in 0.01f..0.3f)
  }

  /** Its picture can be drawn at [scale] as it is (while zooming, a little scaled). */
  private fun Tile.layerReady(scale: Float): Boolean {
    val off = if (layerScale == 0f) 0f else scale / layerScale
    return off in LAYER_SLACK_LOW..LAYER_SLACK_HIGH && layer.hasDisplayList()
  }

  private fun drawTile(canvas: Canvas, tile: Tile, key: Long, scale: Float, worldToScreen: Matrix, pictures: Boolean) {
    val left = (key shr 32).toInt() * SIZE.toFloat()
    val top = key.toInt() * SIZE.toFloat()
    tile.lastUsed = frame
    canvas.save()
    canvas.clipRect(left, top, left + SIZE, top + SIZE)
    if (pictures && tile.count >= LAYER_MIN_ITEMS) {
      // While zooming, a picture is drawn a little scaled; past that it's rendered again.
      if (!tile.layerReady(scale)) recordLayer(tile, key, scale, worldToScreen)
      canvas.translate(left - MARGIN, top - MARGIN)
      canvas.scale(1f / tile.layerScale, 1f / tile.layerScale)
      canvas.translate(-tile.phaseX, -tile.phaseY)
      canvas.drawRenderNode(tile.layer)
    } else {
      canvas.drawRenderNode(tile.node)
    }
    canvas.restore()
  }

  private fun record(tile: Tile, key: Long, scale: Float, doc: Document) {
    val tx = (key shr 32).toInt()
    val ty = key.toInt()
    val left = tx * SIZE - MARGIN
    val top = ty * SIZE - MARGIN
    val side = SIZE + 2 * MARGIN
    val rect = Rect(left.toFloat(), top.toFloat(), (left + side).toFloat(), (top + side).toFloat())
    tile.node.setPosition(left, top, left + side, top + side)
    tile.node.clipToBounds = true
    val c = tile.node.beginRecording()
    try {
      c.translate(-left.toFloat(), -top.toFloat())
      hint.setScale(scale, scale)
      val items = doc.intersecting(rect)
      tile.count = items.size
      tile.waiting = renderer.drawAll(c, items, hint, hidden, deferUnbuilt = true)
    } finally {
      tile.node.endRecording()
    }
    tile.dirty = false
    tile.recordedScale = scale
    // Its picture is rendered again from the new recording.
    tile.layerScale = 0f
  }

  /** Where between screen pixels the corner of tile [key]'s picture falls now. */
  private fun phaseOf(key: Long, worldToScreen: Matrix): Pair<Float, Float> {
    corner[0] = (key shr 32).toInt() * SIZE.toFloat() - MARGIN
    corner[1] = key.toInt() * SIZE.toFloat() - MARGIN
    worldToScreen.mapPoints(corner)
    return (corner[0] - floor(corner[0])) to (corner[1] - floor(corner[1]))
  }

  private fun offPhase(t: Tile, key: Long, worldToScreen: Matrix): Boolean {
    val (x, y) = phaseOf(key, worldToScreen)
    return kotlin.math.abs(x - t.phaseX) > PHASE_SLACK || kotlin.math.abs(y - t.phaseY) > PHASE_SLACK
  }

  /**
   * The tile's picture at [scale]: its display list rendered into a GPU layer of screen pixels,
   * shifted by where its corner falls between pixels right now, so the picture's pixels sit exactly
   * on the screen's and it's copied, not resampled. While the view moves it's drawn a fraction of a
   * pixel off (a little soft, unseen in motion); once it settles it's rendered again in step.
   */
  private fun recordLayer(tile: Tile, key: Long, scale: Float, worldToScreen: Matrix) {
    val left = (key shr 32).toInt() * SIZE.toFloat()
    val top = key.toInt() * SIZE.toFloat()
    val (phaseX, phaseY) = phaseOf(key, worldToScreen)
    val px = ceil((SIZE + 2 * MARGIN) * scale).toInt() + 1
    tile.layer.setPosition(0, 0, px, px)
    tile.layer.setUseCompositingLayer(true, null)
    val c = tile.layer.beginRecording(px, px)
    try {
      c.translate(phaseX, phaseY)
      c.scale(scale, scale)
      c.translate(-(left - MARGIN), -(top - MARGIN))
      c.drawRenderNode(tile.node)
    } finally {
      tile.layer.endRecording()
    }
    tile.layerScale = scale
    tile.phaseX = phaseX
    tile.phaseY = phaseY
  }

  private fun evict() {
    tiles.entries.sortedBy { it.value.lastUsed }.take(tiles.size - MAX_TILES / 2).forEach {
      it.value.node.discardDisplayList()
      it.value.layer.discardDisplayList()
      tiles.remove(it.key)
    }
  }

  private inline fun forEachKey(r: Rect, action: (Long) -> Unit) {
    val x0 = floor(r.left / SIZE).toInt()
    val x1 = floor(r.right / SIZE).toInt()
    val y0 = floor(r.top / SIZE).toInt()
    val y1 = floor(r.bottom / SIZE).toInt()
    for (ty in y0..y1) for (tx in x0..x1) action((tx.toLong() shl 32) or (ty.toLong() and 0xFFFFFFFFL))
  }

  companion object {
    /** Tile side in world units. */
    const val SIZE = 768

    /** How far a tile's recording reaches past its sides, in world units (2+ pixels at any zoom). */
    private const val MARGIN = 32
    private const val MAX_TILES = 160

    /** Screen pixels per world unit up to which busy tiles are kept as pictures (100% zoom at 240 dpi, 75% at 320). */
    const val LAYER_MAX_SCALE = 1.5f

    /** Tiles with fewer items are cheap to draw as they are. */
    private const val LAYER_MIN_ITEMS = 24

    /** While zooming, a picture is stretched this far before it's rendered again. */
    private const val LAYER_SLACK_LOW = 0.87f
    private const val LAYER_SLACK_HIGH = 1.15f

    /** How far between pixels a resting picture may be before it's rendered again in step. */
    private const val PHASE_SLACK = 0.02f
  }
}
