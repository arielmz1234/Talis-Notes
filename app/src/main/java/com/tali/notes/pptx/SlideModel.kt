package com.tali.notes.pptx

/**
 * A slide deck, read and resolved: every colour, size and place worked out from the slide, its
 * layout, its master and the theme, so drawing it needs nothing else. Units are points (1/72 inch).
 * The iPad app has the same model (TaliCore's `SlideModel.swift`); keep them in step.
 */
class Deck(val width: Float, val height: Float, val slides: List<Slide>, val images: (String) -> ByteArray?)

class Slide(val number: Int, val background: Fill, val elements: List<El>)

/** Where an element sits: its box on the slide, turned [rot] degrees clockwise about its middle. */
data class Box(val x: Float, val y: Float, val w: Float, val h: Float, val rot: Float = 0f, val flipH: Boolean = false, val flipV: Boolean = false) {
  val cx: Float get() = x + w / 2
  val cy: Float get() = y + h / 2
}

sealed interface El {
  val box: Box
}

/** A shape: its outline pieces (in the box's own coordinates, 0..w, 0..h), how it's filled and drawn round, and its text. */
/** [textBox]: SmartArt's own place for the text (on the slide, with its own turn), instead of [textRect] in the shape. */
class ShapeEl(override val box: Box, val paths: List<GeoPath>, val fill: Fill, val line: Line?, val text: TextBody?, val shadow: Shadow?, val textRect: TextRect, val textBox: Box? = null, val effects: Effects? = null) : El

class PictureEl(override val box: Box, val image: String, val crop: Crop, val clip: List<GeoPath>?, val line: Line?, val alpha: Float, val recolor: Recolor?, val shadow: Shadow?, val effects: Effects? = null) : El

/** A picture's colour changes: duotone (dark to light between two colours), greyscale, brightness and contrast (-1..1). */
data class Recolor(val duoDark: Int? = null, val duoLight: Int? = null, val grey: Boolean = false, val bright: Float = 0f, val contrast: Float = 0f)

/** A group: its children are placed on the slide already; the group only turns them. */
class GroupEl(override val box: Box, val children: List<El>) : El

class TableEl(override val box: Box, val columns: List<Float>, val rows: List<TableRow>) : El

class TableRow(val height: Float, val cells: List<TableCell>)

/** [span]/[rowSpan] > 1 on the cell that covers others; [covered] on the ones it covers. */
class TableCell(val text: TextBody?, val fill: Fill, val left: Line?, val top: Line?, val right: Line?, val bottom: Line?, val span: Int, val rowSpan: Int, val covered: Boolean)

class ChartEl(override val box: Box, val chart: Chart) : El

/** Fractions cut off each side of a picture. */
data class Crop(val l: Float = 0f, val t: Float = 0f, val r: Float = 0f, val b: Float = 0f)

sealed interface PathCmd {
  data class Move(val x: Float, val y: Float) : PathCmd

  data class Line(val x: Float, val y: Float) : PathCmd

  data class Cubic(val x1: Float, val y1: Float, val x2: Float, val y2: Float, val x: Float, val y: Float) : PathCmd

  object Close : PathCmd
}

/** [shade]: drawn darker (< 0) or lighter (> 0) than the fill, for the sides of cubes, cans and bevels. */
class GeoPath(val cmds: List<PathCmd>, val filled: Boolean = true, val stroked: Boolean = true, val shade: Float = 0f)

sealed interface Fill {
  object None : Fill

  data class Solid(val argb: Int) : Fill

  /**
   * [angle]: degrees, the way colour runs (0 = left to right, 90 = top to bottom); [scaled]: the angle
   * is set in a square that's then stretched to the shape. [radial]: from the focus out.
   */
  data class Gradient(val stops: List<Stop>, val angle: Float, val radial: Boolean, val focusX: Float = 0.5f, val focusY: Float = 0.5f, val scaled: Boolean = false) : Fill

  data class Picture(val image: String, val crop: Crop, val tile: Boolean, val alpha: Float, val recolor: Recolor? = null) : Fill

  /** A two-colour pattern, shown as its colours mixed by how much of each it has. */
  data class Pattern(val fg: Int, val bg: Int, val share: Float) : Fill
}

data class Stop(val pos: Float, val argb: Int)

/** [dash]: on/off lengths in multiples of the width. [cap] 0 flat, 1 round, 2 square; [join] 0 round, 1 bevel, 2 miter. */
data class Line(
  val width: Float,
  val fill: Fill,
  val dash: FloatArray? = null,
  val cap: Int = 0,
  val join: Int = 0,
  val head: ArrowEnd? = null,
  val tail: ArrowEnd? = null,
)

/** [kind]: triangle, stealth, arrow, diamond, oval; sizes 0 small, 1 medium, 2 large. */
data class ArrowEnd(val kind: String, val w: Int, val len: Int)

/**
 * An outer shadow. [sx], [sy] (negative mirrors) and the skews [kx], [ky] (degrees) shape it about its
 * anchor [align] (tl, t, tr, l, ctr, r, bl, b, br): PowerPoint's flattened "floor" shadows. [turns]: shaped
 * in the shape's own frame (rotWithShape), else level on the slide.
 */
data class Shadow(val argb: Int, val blur: Float, val dx: Float, val dy: Float, val sx: Float = 1f, val sy: Float = 1f, val kx: Float = 0f, val ky: Float = 0f, val align: String = "b", val turns: Boolean = true) {
  val shaped get() = sx != 1f || sy != 1f || kx != 0f || ky != 0f
  /** How much the shaping shrinks a blur drawn inside it (Android scales a blur with the canvas), so it can be undone. */
  val blurShrink get() = kotlin.math.sqrt(kotlin.math.abs(sx * sy)).coerceAtLeast(0.05f)
}

/**
 * PowerPoint's other effects on a shape or picture: [softEdge] fades its edges out over that many points;
 * [glow] a soft colour round it; [reflection] a mirrored copy under it fading away.
 */
data class Effects(val softEdge: Float = 0f, val glow: Glow? = null, val reflection: Reflection? = null)

data class Glow(val argb: Int, val radius: Float)

/** [startAlpha] at its top fading to [endAlpha] at [endPos] (0..1) of its height; [dist] below the shape; [scaleY] its height against the shape's. */
data class Reflection(val startAlpha: Float, val endAlpha: Float, val endPos: Float, val dist: Float, val scaleY: Float)

/** [anchor] 0 top, 1 middle, 2 bottom. [vert]: text turned 90 or 270 degrees. */
class TextBody(
  val insetL: Float,
  val insetT: Float,
  val insetR: Float,
  val insetB: Float,
  val anchor: Int,
  val anchorCenter: Boolean,
  val wrap: Boolean,
  val vert: Int,
  val columns: Int,
  val paragraphs: List<Para>,
  val upright: Boolean = false,
  /** Shrink on overflow as saved (sizes times [fontScale], line spacing less [lineReduction]). */
  val fontScale: Float = 1f,
  val lineReduction: Float = 0f,
  /** Shrink on overflow with nothing saved: worked out when drawn, as PowerPoint does. */
  val autofit: Boolean = false,
)

enum class Align { LEFT, CENTER, RIGHT, JUSTIFY, DISTRIBUTED }

/** Line spacing: a share of single spacing, or exact points. */
data class Spacing(val pct: Float? = null, val pts: Float? = null)

class Para(
  val align: Align,
  val rtl: Boolean,
  val marL: Float,
  val indent: Float,
  val lineSpacing: Spacing,
  val spaceBefore: Spacing,
  val spaceAfter: Spacing,
  val bullet: Bullet?,
  val runs: List<Run>,
  /** The size of an empty paragraph (or its end mark). */
  val endSize: Float,
  val endFont: String,
  val tabs: List<Float>,
  val defaultTab: Float,
)

/** [glyph]: a symbol-font bullet drawn as a shape. */
class Bullet(val text: String, val argb: Int, val font: String?, val size: Float, val glyph: Symbols.Glyph? = null)

class Run(
  val text: String,
  val size: Float,
  val bold: Boolean,
  val italic: Boolean,
  val underline: Boolean,
  val strike: Boolean,
  val argb: Int,
  /** The font named in the file (after the theme's +mj/+mn names are looked up). */
  val font: String,
  /** Raised (> 0) or lowered (< 0), as a share of the size. */
  val baseline: Float,
  /** Extra space between letters, in points. */
  val spacing: Float,
  val highlight: Int?,
  val outline: Line? = null,
  val shadow: Shadow? = null,
)

/** A chart drawn from the numbers saved in the file. */
class Chart(
  val kind: ChartKind,
  val horizontal: Boolean,
  /** "clustered", "stacked", "percentStacked" or "standard". */
  val grouping: String,
  val categories: List<String>,
  val series: List<ChartSeries>,
  val title: TextBody?,
  val legend: String?,
  val showValues: Boolean,
  val showPercent: Boolean,
  /** Data labels also naming the series or category, with a legend key, parts joined by [labelSeparator] (", " if null). */
  val showSeries: Boolean = false,
  val showCategory: Boolean = false,
  val labelKey: Boolean = false,
  val labelSeparator: String? = null,
  val holeSize: Float,
  val textArgb: Int,
  val textSize: Float,
  val font: String,
  val gridArgb: Int,
  val axisArgb: Int,
  val gapWidth: Float,
  val overlap: Float,
  val background: Fill,
  val plotBackground: Fill,
  val valueAxis: Boolean,
  val categoryAxis: Boolean,
  val gridLines: Boolean,
  val numberFormat: String?,
  val markers: Boolean,
  val smooth: Boolean,
  /** The chart area's outline, if any. */
  val border: Line? = null,
  /** The category axis's own label size, when it has one ([textSize] otherwise). */
  val categorySize: Float? = null,
  /** A 3D pie's view from above (degrees, rotX), its turn (rotY) and depth (share of the diameter); null for a flat chart. */
  val tilt: Float? = null,
  val turn: Float = 0f,
  val depth: Float = 0f,
  /** The data labels' own colour and boldness, when their text properties give them. */
  val labelArgb: Int? = null,
  val labelBold: Boolean = false,
)

enum class ChartKind { BAR, LINE, PIE, DOUGHNUT, AREA, SCATTER, RADAR }

class ChartSeries(val name: String, val values: List<Double?>, val xValues: List<Double?>?, val fill: Fill, val line: Line?, val pointFills: Map<Int, Fill>)
