package com.tali.notes.ui.components

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.addPathNodes
import androidx.compose.ui.unit.dp

/** Outline icons Material doesn't have, drawn on the same 24 dp grid with a matching stroke. */
object TaliIcons {
  private fun outline(name: String, vararg paths: String, width: Float = 1.8f): ImageVector =
    ImageVector.Builder(name, 24.dp, 24.dp, 24f, 24f)
      .apply {
        paths.forEach { d ->
          addPath(
            pathData = addPathNodes(d),
            fill = null,
            stroke = SolidColor(Color.Black),
            strokeLineWidth = width,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
          )
        }
      }
      .build()

  /** Short round dashes along an ellipse, as path data: a dotted loop drawn with the icon's stroke. */
  private fun dottedEllipse(cx: Float, cy: Float, rx: Float, ry: Float, dashes: Int, start: Float = 0f): String = buildString {
    val step = (2 * Math.PI / dashes).toFloat()
    for (i in 0 until dashes) {
      val t0 = start + i * step
      val pts = (0..2).map { k -> t0 + step * 0.42f * k / 2f }.map { t -> (cx + rx * kotlin.math.cos(t)) to (cy + ry * kotlin.math.sin(t)) }
      append("M${pts[0].first} ${pts[0].second} L${pts[1].first} ${pts[1].second} L${pts[2].first} ${pts[2].second} ")
    }
  }

  /** A solid waving hand, the same as the iPad and iPhone app's hello card. */
  val WavingHand: ImageVector by lazy {
    ImageVector.Builder("Waving hand", 24.dp, 24.dp, 24f, 24f)
      .addPath(addPathNodes("M8.03 2.91 L15.13 10.01 M4.54 4.19 L12.33 11.99 M2.85 7.21 L10.47 14.84 M2.91 11.87 L10.24 19.20"), fill = null, stroke = SolidColor(Color.Black), strokeLineWidth = 2.45f, strokeLineCap = StrokeCap.Round)
      .addPath(addPathNodes("M16.00 9.13 L17.11 10.24 C17.51 10.07 17.63 9.77 17.45 9.25 C16.76 7.21 16.23 6.34 15.94 5.41 C15.59 3.49 17.57 2.97 18.21 4.54 L20.83 9.54 C21.88 11.58 22.23 13.03 22.23 14.60 C22.23 18.85 18.50 22.23 14.66 22.23 C12.22 22.23 10.59 21.00 9.31 19.78 L8.20 15.42 L8.55 14.43 L9.66 12.16 L10.18 11.64 L11.99 9.83 L12.68 9.37 Z"), fill = SolidColor(Color.Black))
      .build()
  }

  /** The things picked up as one object: a dotted frame round two shapes. */
  val Group: ImageVector by lazy { outline("Group", "M4 7 V5 A1 1 0 0 1 5 4 H7 M17 4 H19 A1 1 0 0 1 20 5 V7 M20 17 V19 A1 1 0 0 1 19 20 H17 M7 20 H5 A1 1 0 0 1 4 19 V17", "M8 8 H13.4 V13.4 H8 Z", "M16 10.8 V16 H10.8") }

  /** Taking a group apart again: two separate shapes and a cut between them. */
  val Ungroup: ImageVector by lazy { outline("Ungroup", "M4 4 H11 V11 H4 Z", "M13 13 H20 V20 H13 Z", "M15.2 8.8 L19 5 M5 19 L8.8 15.2") }

  /** The lasso (loop) selection: the lasso drawn dotted, with its tail. */
  val LassoDotted: ImageVector by lazy {
    outline("Lasso", dottedEllipse(12f, 9.3f, 8.2f, 5.5f, 12), "M8.2 14.2 C6.9 15.4 7.2 17.1 8.8 17.5 C10.2 17.9 10.4 19.2 9.4 20.4")
  }

  /** Rectangle selection: a dotted rectangle with a corner being pulled out. */
  val RectSelect: ImageVector by lazy {
    outline("Rectangle select", "M4.5 5.5 H6.5 M9 5.5 H11 M13.5 5.5 H15.5 M18 5.5 H19.5 V7 M19.5 9.5 V11.5 M19.5 14 V15.5 M4.5 5.5 V7 M4.5 9.5 V11.5 M4.5 14 V16 M4.5 18.5 H6 M8.5 18.5 H10.5 M13 18.5 H14", "M16.4 15.4 L20.6 19.6 M20.6 16.6 V19.6 H17.6")
  }

  /** Free-form selection (trace over or touch things): a dotted circle. */
  val FreeSelect: ImageVector by lazy {
    outline("Free form", dottedEllipse(12f, 12f, 8.4f, 8.4f, 12, 0.13f))
  }

  /** A filled half and its outlined reflection, either side of a gap. */
  private fun mirror(name: String, filled: String, outlined: String): ImageVector =
    ImageVector.Builder(name, 24.dp, 24.dp, 24f, 24f)
      .apply {
        addPath(pathData = addPathNodes(filled), fill = SolidColor(Color.Black), stroke = SolidColor(Color.Black), strokeLineWidth = 1.6f, strokeLineJoin = StrokeJoin.Round)
        addPath(pathData = addPathNodes(outlined), fill = null, stroke = SolidColor(Color.Black), strokeLineWidth = 1.6f, strokeLineCap = StrokeCap.Round, strokeLineJoin = StrokeJoin.Round)
      }
      .build()

  /** Mirror left to right: a tall wedge filled on the left, its reflection outlined on the right. */
  val MirrorHorizontal: ImageVector by lazy {
    mirror("Mirror left to right", "M10.4 4.6 L10.4 19.4 L4.2 16.6 L5.6 7.2 Z", "M13.6 4.6 L13.6 19.4 L19.8 16.6 L18.4 7.2 Z")
  }

  /** Mirror upside down: a wide wedge filled on top, its reflection outlined below. */
  val MirrorVertical: ImageVector by lazy {
    mirror("Mirror upside down", "M4.6 10.4 L19.4 10.4 L16.6 4.2 L7.2 5.6 Z", "M4.6 13.6 L19.4 13.6 L16.6 19.8 L7.2 18.4 Z")
  }

  // The notebook's tool icons drawn as the iPad app shows them (the owner, 29 Nov 2026): the
  // screenshot lasso, Shapes, insert a picture, the mic and the keyboard.

  /** The screenshot lasso: a small camera inside the corners of a frame. */
  val ScreenshotLasso: ImageVector by lazy {
    outline(
      "Screenshot lasso",
      "M3.5 8.2 V5.7 A2.2 2.2 0 0 1 5.7 3.5 H8.2",
      "M15.8 3.5 H18.3 A2.2 2.2 0 0 1 20.5 5.7 V8.2",
      "M20.5 15.8 V18.3 A2.2 2.2 0 0 1 18.3 20.5 H15.8",
      "M8.2 20.5 H5.7 A2.2 2.2 0 0 1 3.5 18.3 V15.8",
      "M7.4 10.7 A1.3 1.3 0 0 1 8.7 9.4 H9.9 L10.8 8.2 H13.2 L14.1 9.4 H15.3 A1.3 1.3 0 0 1 16.6 10.7 V14.9 A1.3 1.3 0 0 1 15.3 16.2 H8.7 A1.3 1.3 0 0 1 7.4 14.9 Z",
      "M13.9 12.7 A1.9 1.9 0 1 1 10.1 12.7 A1.9 1.9 0 1 1 13.9 12.7 Z",
    )
  }

  /** Shapes: a square in front of a circle. */
  val Shapes: ImageVector by lazy {
    outline(
      "Shapes",
      "M5 10.5 H12 A1.5 1.5 0 0 1 13.5 12 V19 A1.5 1.5 0 0 1 12 20.5 H5 A1.5 1.5 0 0 1 3.5 19 V12 A1.5 1.5 0 0 1 5 10.5 Z",
      "M8.58 10.5 A6 6 0 1 1 13.5 15.42",
    )
  }

  /** Insert a picture: a photo (hills and a sun) with a plus at its corner. */
  val AddPicture: ImageVector by lazy {
    outline(
      "Insert",
      "M13.6 4.5 H5.6 A2.1 2.1 0 0 0 3.5 6.6 V17.4 A2.1 2.1 0 0 0 5.6 19.5 H17.4 A2.1 2.1 0 0 0 19.5 17.4 V11.2",
      "M3.8 16.6 L8.4 12.2 L11.8 15.3 L14 13.3 L19.2 17.8",
      "M10.2 8.9 A1.3 1.3 0 1 1 7.6 8.9 A1.3 1.3 0 1 1 10.2 8.9 Z",
      "M18.6 2.6 V8.4",
      "M15.7 5.5 H21.5",
    )
  }

  /** The mic: its head, the stand round it and its stem. */
  val Mic: ImageVector by lazy {
    outline(
      "Mic",
      "M12 3.4 A3 3 0 0 1 15 6.4 V11.4 A3 3 0 0 1 9 11.4 V6.4 A3 3 0 0 1 12 3.4 Z",
      "M6 11 A6 6 0 0 0 18 11",
      "M12 17 V20.6",
    )
  }

  /** The keyboard: two rows of keys and a space bar. */
  val Keyboard: ImageVector by lazy {
    outline(
      "Keyboard",
      "M4.6 6.4 H19.4 A2.1 2.1 0 0 1 21.5 8.5 V15.5 A2.1 2.1 0 0 1 19.4 17.6 H4.6 A2.1 2.1 0 0 1 2.5 15.5 V8.5 A2.1 2.1 0 0 1 4.6 6.4 Z",
      "M7 9.9 L7.01 9.9 M9.5 9.9 L9.51 9.9 M12 9.9 L12.01 9.9 M14.5 9.9 L14.51 9.9 M17 9.9 L17.01 9.9",
      "M8.25 12.4 L8.26 12.4 M10.75 12.4 L10.76 12.4 M13.25 12.4 L13.26 12.4 M15.75 12.4 L15.76 12.4",
      "M8.6 14.9 H15.4",
    )
  }

  /** The iPad app's eraser (SF Symbols' `eraser`): a rounded block tilted up to the right, its rubber end set off by a line. */
  val Eraser: ImageVector by lazy {
    outline(
      "Eraser",
      "M4.58 14.05 L14.05 4.58 Q15.32 3.30 16.60 4.58 L19.42 7.40 Q20.70 8.68 19.42 9.95 L9.95 19.42 Q8.68 20.70 7.40 19.42 L4.58 16.60 Q3.30 15.32 4.58 14.05 Z",
      "M7.47 11.15 L12.85 16.53",
    )
  }

  /** [Eraser] for the main toolbar: a touch longer and fuller, as it looked slim beside the other tools there (the owner). */
  val EraserTool: ImageVector by lazy {
    outline(
      "EraserTool",
      "M4.07 13.43 L13.43 4.07 Q14.83 2.67 16.23 4.07 L19.93 7.77 Q21.33 9.17 19.93 10.57 L10.57 19.93 Q9.17 21.33 7.77 19.93 L4.07 16.23 Q2.67 14.83 4.07 13.43 Z",
      "M6.89 10.61 L13.39 17.11",
    )
  }

  /** The iPad app's bin (SF Symbols' `trash`): a lid with its handle over a can with three upright lines, narrowing a touch to rounded feet. Spans y 3-21 (with its stroke 2.1-21.9), like Material's icons beside it, so its base lines up with theirs. */
  val Trash: ImageVector by lazy {
    outlineWithDetail(
      "Trash",
      listOf(
        "M3.6 6 H20.4",
        "M9 6 V4.4 Q9 3 10.4 3 H13.6 Q15 3 15 4.4 V6",
        "M5.4 6 L6.3 19.4 Q6.45 21 8 21 H16 Q17.55 21 17.7 19.4 L18.6 6",
      ),
      // The can's three lines.
      listOf("M9.2 9.4 V17.8", "M12 9.4 V17.8", "M14.8 9.4 V17.8"),
    )
  }

  /**
   * The iPad app's All notebooks (SF Symbols' `book.pages`), traced from its screenshot: a page
   * tilted a little as if being turned (top and bottom rise to the right), four lines of writing
   * following it, and the edge of the page behind on the right, its bottom line fading out leftwards.
   */
  val AllNotebooks: ImageVector by lazy {
    ImageVector.Builder("AllNotebooks", 24.dp, 24.dp, 24f, 24f)
      .apply {
        fun line(d: String, brush: androidx.compose.ui.graphics.Brush = SolidColor(Color.Black)) = addPath(
          pathData = addPathNodes(d),
          fill = null,
          stroke = brush,
          strokeLineWidth = 1.35f,
          strokeLineCap = StrokeCap.Round,
          strokeLineJoin = StrokeJoin.Round,
        )
        line("M4.38 5.1 Q4.38 3.55 5.9 3.45 C10 3.35 12.4 2.4 15 2.3 Q16.52 2.25 16.52 3.8 L16.52 17.9 Q16.52 19.4 15 19.5 L5.9 20.3 Q4.38 20.43 4.38 18.9 Z")
        line("M7.6 6.95 Q11 6.95 14.1 6.35")
        line("M7.3 9.92 Q11 9.92 14 9.3")
        line("M7.2 12.9 Q10.8 12.85 13.8 12.18")
        line("M7.2 15.87 Q8.8 15.85 10.2 15.63")
        // The page behind: its right edge, then its bottom running left and fading away.
        line("M19.5 4.4 V19.2 Q19.5 20.7 18 20.82 L16.5 20.95")
        line(
          "M16.5 20.95 L7.8 21.7",
          androidx.compose.ui.graphics.Brush.linearGradient(
            listOf(Color.Black, Color.Transparent),
            start = androidx.compose.ui.geometry.Offset(16.5f, 20.95f),
            end = androidx.compose.ui.geometry.Offset(7.8f, 21.7f),
          ),
        )
      }
      .build()
  }

  /** [outline], plus inner detail lines a touch thinner so they stay apart at 20 dp. */
  /**
   * The iPad app's Whole page (SF Symbols' `arrow.up.left.and.arrow.down.right`, traced from its
   * screenshot): two arrows on one diagonal, a small gap between them in the middle, each with a
   * square head at its corner.
   */
  val WholePage: ImageVector by lazy {
    outlineWithDetail(
      "WholePage",
      listOf("M5.2 10.6 V5.2 H10.6", "M18.8 13.4 V18.8 H13.4", "M5.6 5.6 L10.8 10.8", "M13.2 13.2 L18.4 18.4"),
      emptyList(),
      width = 1.4f,
    )
  }

  /**
   * The iPad app's Write between pages (SF Symbols' `arrow.up.and.down.text.horizontal`, traced from
   * its screenshot): an up-and-down arrow with solid heads beside four lines of text, the last shorter.
   */
  val WriteBetweenPages: ImageVector by lazy {
    ImageVector.Builder("WriteBetweenPages", 24.dp, 24.dp, 24f, 24f)
      .apply {
        fun line(d: String) = addPath(
          pathData = addPathNodes(d),
          fill = null,
          stroke = SolidColor(Color.Black),
          strokeLineWidth = 1.35f,
          strokeLineCap = StrokeCap.Round,
          strokeLineJoin = StrokeJoin.Round,
        )
        fun solid(d: String) = addPath(
          pathData = addPathNodes(d),
          fill = SolidColor(Color.Black),
          stroke = SolidColor(Color.Black),
          strokeLineWidth = 0.6f,
          strokeLineJoin = StrokeJoin.Round,
        )
        line("M4.6 7 V17")
        solid("M4.6 4.6 L6.6 7.6 H2.6 Z")
        solid("M4.6 19.4 L6.6 16.4 H2.6 Z")
        line("M10 5.8 H21")
        line("M10 9.8 H21")
        line("M10 13.8 H21")
        line("M10 17.8 H16.4")
      }
      .build()
  }

  private fun outlineWithDetail(name: String, paths: List<String>, detail: List<String>, width: Float = 1.8f, detailWidth: Float = 1.4f, solid: String? = null): ImageVector =
    ImageVector.Builder(name, 24.dp, 24.dp, 24f, 24f)
      .apply {
        fun line(d: String, width: Float) = addPath(
          pathData = addPathNodes(d),
          fill = null,
          stroke = SolidColor(Color.Black),
          strokeLineWidth = width,
          strokeLineCap = StrokeCap.Round,
          strokeLineJoin = StrokeJoin.Round,
        )
        paths.forEach { line(it, width) }
        detail.forEach { line(it, detailWidth) }
        // Filled, with what lies inside it cut out.
        solid?.let { addPath(pathData = addPathNodes(it), pathFillType = androidx.compose.ui.graphics.PathFillType.EvenOdd, fill = SolidColor(Color.Black)) }
      }
      .build()

  val Lasso: ImageVector by lazy {
    outline(
      "Lasso",
      "M12 3.8 C7.3 3.8 3.8 6.3 3.8 9.3 C3.8 12.3 7.3 14.8 12 14.8 C16.7 14.8 20.2 12.3 20.2 9.3 C20.2 6.3 16.7 3.8 12 3.8 Z",
      "M8.2 14.2 C6.9 15.4 7.2 17.1 8.8 17.5 C10.2 17.9 10.4 19.2 9.4 20.4",
    )
  }

  /** Finger hold picks up: a fingertip pressing on a ring, with arrows up and to each side (it can be carried). */
  val HoldPick: ImageVector by lazy {
    outlineWithDetail(
      "HoldPick",
      listOf(
        "M9.6 17 V9 a1.5 1.5 0 0 1 3 0 V14.4",
        "M12.6 13.6 a1.4 1.4 0 0 1 2.8 0 V14.8",
        "M15.4 14.4 a1.3 1.3 0 0 1 2.6 0 V18.2 c0 2.5 -2 4.3 -4.4 4.3 h-2.2 c-1.5 0 -2.6 -0.7 -3.4 -1.9 L5.6 17.4 a1.3 1.3 0 0 1 2.1 -1.5 L9.6 18",
        "M13.95 9.54 A3 3 0 1 0 8.25 9.54",
      ),
      listOf(
        "M11.1 4.2 V1.6 M9.6 3 L11.1 1.6 L12.6 3",
        "M6.8 8.6 H4.2 M5.6 7.1 L4.2 8.6 L5.6 10.1",
        "M15.4 8.6 H18 M16.6 7.1 L18 8.6 L16.6 10.1",
      ),
      width = 1.6f,
      detailWidth = 1.5f,
    )
  }

  /** A laser pointer: a slim pen body aimed down-left, with a beam to a small dot that glows. */
  val Laser: ImageVector by lazy {
    outline(
      "Laser",
      "M20.2 3.8 L13.4 10.6",
      "M21.4 5 L14.6 11.8 L12.2 9.4 L19 2.6 Z",
      "M10.6 13.4 L7.4 16.6",
      "M5.6 20.4 A1.9 1.9 0 1 1 5.6 16.6 A1.9 1.9 0 1 1 5.6 20.4 Z",
      "M3 15.2 L2.2 14.4",
      "M8.6 21 L9.4 21.8",
    )
  }

  /**
   * Quick open (recent notebooks): a notebook with its spine and a line of writing, and a rewind
   * clock badge over its lower-right corner. The notebook's outline stops short of the clock, so
   * the badge sits in front of it with a little air around it.
   */
  val RecentNotebook: ImageVector by lazy {
    outline(
      "Recent notebooks",
      "M10.4 19 H5 A1.5 1.5 0 0 1 3.5 17.5 V4 A1.5 1.5 0 0 1 5 2.5 H13 A1.5 1.5 0 0 1 14.5 4 V10.9",
      "M6.6 2.5 V19",
      "M9 6.6 H11.9",
      "M9 9.6 H11",
      "M12.47 14.89 A5 5 0 1 1 12.47 19.11",
      "M14.35 14.21 L12.47 14.89 L11.79 13.01",
      "M17 14.6 V17 L18.7 18.1",
    )
  }

  val Pages: ImageVector by lazy {
    outline("Pages", "M6 3.5 H14.5 L18.5 7.5 V20.5 H6 Z", "M14.5 3.5 V7.5 H18.5", "M9 12 H15.5", "M9 15.5 H15.5")
  }

  // The pages' actions, as the iPad app has them (SF Symbols); with Eraser and Trash above.

  /** `plus.magnifyingglass`. */
  val LookCloser: ImageVector by lazy { outlineWithDetail("LookCloser", listOf("M16.6 10.2 A6.4 6.4 0 1 1 3.8 10.2 A6.4 6.4 0 1 1 16.6 10.2 Z", "M14.9 14.9 L20.2 20.2"), listOf("M10.2 7.4 V13", "M7.4 10.2 H13"), width = 1.6f) }

  /** `doc.badge.plus`: a page with its corner folded and a plus on a disc at its foot. */
  val PageAdd: ImageVector by lazy {
    outlineWithDetail(
      "PageAdd",
      listOf("M7.75 11.7 V5.7 Q7.75 3.7 9.75 3.7 H13.4 Q14 3.7 14.5 4.2 L18.8 8.5 Q19.3 9 19.3 9.6 V17 Q19.3 19 17.3 19 H13", "M13.6 3.9 V8 Q13.6 9.4 15 9.4 H19.1"),
      emptyList(),
      width = 1.6f,
      solid = "M7.75 13.1 A3.95 3.95 0 1 1 7.75 21 A3.95 3.95 0 1 1 7.75 13.1 Z M7.15 14.8 V16.45 H5.5 V17.65 H7.15 V19.3 H8.35 V17.65 H10 V16.45 H8.35 V14.8 Z",
    )
  }

  /** `doc.on.doc`: a page with its corner folded over another. */
  val DuplicatePage: ImageVector by lazy {
    outline(
      "DuplicatePage",
      "M5.2 9 Q5.2 7.2 7 7.2 H9.7 Q10.3 7.2 10.8 7.7 L14.7 11.6 Q15.2 12.1 15.2 12.7 V18.5 Q15.2 20.3 13.4 20.3 H7 Q5.2 20.3 5.2 18.5 Z",
      "M9.8 7.4 V11.3 Q9.8 12.6 11.1 12.6 H15",
      "M8.7 5.4 Q8.7 3.7 10.4 3.7 H13.4 Q14 3.7 14.5 4.2 L18.3 8 Q18.8 8.5 18.8 9.1 V15 Q18.8 16.8 17 16.8",
      "M13.6 3.9 V7.2 Q13.6 8.5 14.9 8.5 H18.6",
      width = 1.6f,
    )
  }

  /** `square.grid.2x2`. */
  val Grid: ImageVector by lazy {
    fun box(x: Float, y: Float) = "M${x + 1.2f} $y H${x + 5.4f} Q${x + 6.6f} $y ${x + 6.6f} ${y + 1.2f} V${y + 5.4f} Q${x + 6.6f} ${y + 6.6f} ${x + 5.4f} ${y + 6.6f} H${x + 1.2f} Q$x ${y + 6.6f} $x ${y + 5.4f} V${y + 1.2f} Q$x $y ${x + 1.2f} $y Z"
    outline("Grid", box(4f, 4f), box(13.4f, 4f), box(4f, 13.4f), box(13.4f, 13.4f), width = 1.6f)
  }

  /** `arrow.up.right`. */
  val GoTo: ImageVector by lazy { outline("GoTo", "M6.2 17.8 L17.4 6.6", "M8.8 6.4 H17.6 V15.2") }
}
