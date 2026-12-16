package com.tali.notes.export

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.pdf.PdfDocument
import androidx.ink.rendering.android.canvas.CanvasStrokeRenderer
import com.tali.notes.canvas.Camera
import com.tali.notes.canvas.ItemRenderer
import com.tali.notes.canvas.Pages
import com.tali.notes.data.ImageStore
import com.tali.notes.canvas.PaperRenderer
import com.tali.notes.geometry.Rect
import com.tali.notes.ink.Brushes
import com.tali.notes.model.CanvasItem
import com.tali.notes.model.CustomPaper
import com.tali.notes.model.ImageItem
import com.tali.notes.model.PaperStyle
import java.io.File
import kotlin.math.ceil
import kotlin.math.floor

enum class PdfLayout(val label: String) {
  A4_PAGES("A4 pages"),
  ONE_PAGE("One page, fitted to content"),

  /** Each imported PDF page (a slide) becomes a page again, with her notes around it. */
  PDF_PAGES("Same pages as the PDF"),
}

/** How a PDF trades picture sharpness for file size. Writing always stays sharp lines. */
enum class PdfQuality(val label: String, val detail: String, private val dpi: Float?) {
  /** Pictures, slides and picture backgrounds at full resolution. */
  BEST("Best", "Pictures and slides at full resolution. The largest file.", null),

  /** Pictures reduced to print quality, 150 dpi at the size they print. */
  BALANCED("Balanced", "Pictures and slides at print quality. A medium file.", 150f),

  /** Pictures reduced to screen quality, 75 dpi: easy to send. */
  LIGHT("Light", "Pictures and slides at screen quality, easy to send. The smallest file.", 75f);

  /** Pixels per world unit (1/160 inch) pictures are reduced to, or null to keep them whole. */
  val imagePxPerDp: Float? = dpi?.let { it / 160f }
}

/** Software rendering for previews and PDFs; never touches the live screen. */
object Exporter {
  /** PDF points per world unit: 72 pt per inch, 160 dp per inch. */
  private const val PT_PER_DP = 72f / 160f
  private const val A4_W_PT = 595
  private const val A4_H_PT = 842
  private const val MARGIN_DP = 48f
  /** Imported PDF pages in a Best export (drawn from the PDF itself). */
  private const val PDF_PAGE_DPI = 300f

  private fun renderer(images: ImageStore, dark: Boolean) =
    ItemRenderer(CanvasStrokeRenderer.create(forcePathRendering = true, textureStore = Brushes.textureStore), images, sync = true).also { it.dark = dark }

  /**
   * What a paged notebook's library card shows of its first [page]: its top, card-shaped. A page
   * much wider than the card (a slide) is shown whole, with blank above and below, rather than
   * cut at the sides; draw only the items on [page] then.
   */
  fun previewRegion(page: Rect): Rect =
    if (page.width / page.height > 1.5f) {
      val h = page.width / CARD_ASPECT
      Rect(page.left, page.center.y - h / 2, page.right, page.center.y + h / 2)
    } else {
      Rect(page.left, page.top, page.right, minOf(page.bottom, page.top + page.width / CARD_ASPECT))
    }

  /** A library card's preview, width over height. */
  private const val CARD_ASPECT = 1.32f

  /**
   * Renders the region [world] into a bitmap of the given width, keeping the aspect ratio. [page] is
   * the A4 page the region lies on in a paged notebook (a picture background fills it).
   */
  fun thumbnail(
    items: Collection<CanvasItem>,
    world: Rect,
    paper: PaperStyle,
    widthPx: Int,
    images: ImageStore,
    dark: Boolean = false,
    originY: Float = 0f,
    custom: CustomPaper? = null,
    page: Rect? = null,
    clip: ((CanvasItem) -> Rect?)? = null,
  ): Bitmap {
    val heightPx = (widthPx * world.height / world.width).toInt().coerceIn(1, widthPx * 2)
    val bmp = Bitmap.createBitmap(widthPx, heightPx, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bmp)
    val scale = widthPx / world.width
    val camera = Camera(scale).apply { set(com.tali.notes.data.Viewport(world.left, world.top, 1f)) }
    val renderer = paperRenderer(dark, custom, images).apply {
      this.originY = originY
      pageRect = page
    }
    if (page != null && (world.top < page.top || world.bottom > page.bottom)) {
      // A wide page shown whole leaves room above and below it: plain paper there, since the
      // paper's lines and squares belong to the page alone (a grid round a slide looked wrong).
      paperRenderer(dark, null, images).draw(canvas, PaperStyle.BLANK, camera, widthPx, heightPx)
      val m = camera.worldToScreen
      val r = android.graphics.RectF(page.left, page.top, page.right, page.bottom).also { m.mapRect(it) }
      canvas.save()
      canvas.clipRect(r)
      renderer.draw(canvas, paper, camera, widthPx, heightPx)
      canvas.restore()
    } else {
      renderer.draw(canvas, paper, camera, widthPx, heightPx)
    }
    canvas.concat(camera.worldToScreen)
    renderer(images, dark).also { it.clipFor = clip }.drawAll(canvas, items.filter { it.bounds.intersects(world) }, camera.worldToScreen)
    return bmp
  }

  /**
   * A picture of the region [world] as it looks on the page, [pxPerUnit] pixels per world unit:
   * the paper (in a paged notebook each A4 page [layout] has, on the [desk] around them), then
   * everything on it, shown only on its page as on screen ([clip]). Used by the screenshot lasso.
   */
  fun snapshot(
    items: Collection<CanvasItem>,
    world: Rect,
    pxPerUnit: Float,
    images: ImageStore,
    paper: PaperStyle,
    dark: Boolean,
    custom: CustomPaper?,
    layout: Pages,
    pageCount: Int?,
    desk: Int,
    clip: ((CanvasItem) -> Rect?)?,
  ): Bitmap {
    val w = (world.width * pxPerUnit).toInt().coerceAtLeast(1)
    val h = (world.height * pxPerUnit).toInt().coerceAtLeast(1)
    val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bmp)
    val camera = Camera(pxPerUnit).apply { set(com.tali.notes.data.Viewport(world.left, world.top, 1f)) }
    val pr = paperRenderer(dark, custom, images)
    if (pageCount != null) {
      canvas.drawColor(desk)
      for (i in 0 until pageCount) {
        val r = layout.rect(i)
        if (!r.intersects(world)) continue
        val a = camera.toScreen(com.tali.notes.geometry.Pt(r.left, r.top))
        val b = camera.toScreen(com.tali.notes.geometry.Pt(r.right, r.bottom))
        canvas.save()
        canvas.clipRect(a.x, a.y, b.x, b.y)
        pr.originY = r.top
        pr.pageRect = r
        pr.draw(canvas, paper, camera, w, h)
        canvas.restore()
      }
    } else {
      pr.draw(canvas, paper, camera, w, h)
    }
    canvas.concat(camera.worldToScreen)
    renderer(images, dark).also { it.clipFor = clip }.drawAll(canvas, items.filter { it.bounds.intersects(world) }, camera.worldToScreen)
    return bmp
  }

  private fun paperRenderer(dark: Boolean, custom: CustomPaper?, images: ImageStore) =
    PaperRenderer().apply {
      this.dark = dark
      this.custom = custom
      customImage = custom?.image?.let(images::loadNow)
    }

  /** A4 page size in world units (dp), matching the PDF's points. */
  val A4_WIDTH = A4_W_PT / PT_PER_DP
  val A4_HEIGHT = A4_H_PT / PT_PER_DP

  /**
   * [fixedPages] lays A4 pages on the canvas's fixed page grid (the one the page guides show),
   * starting at the top-left of the canvas; otherwise the pages are centred on the writing. A paged
   * notebook ([pageCount] set) exports exactly its own pages, empty ones included. [dark] exports
   * dark paper as it looks on screen. [only] exports just those pages of a paged notebook (counted
   * from 0), in the notebook's order; as one long page they're joined one under the other, with no gaps.
   */
  fun pdf(
    items: Collection<CanvasItem>,
    paper: PaperStyle,
    layout: PdfLayout,
    out: File,
    images: ImageStore,
    fixedPages: Boolean = false,
    pageCount: Int? = null,
    dark: Boolean = false,
    custom: CustomPaper? = null,
    quality: PdfQuality = PdfQuality.BEST,
    landscape: Boolean = false,
    inkBetweenPages: Boolean = false,
    pageAspect: Float? = null,
    only: Set<Int>? = null,
  ) {
    // A notebook's pages are A4; a PDF or picture item's are its own shape, and so are the PDF's.
    val pageLayout = Pages.of(landscape, pageAspect)
    val content = items.map { it.bounds }.reduceOrNull(Rect::union)?.outset(MARGIN_DP) ?: Rect(0f, 0f, 1322f, 1871f)
    val chosen = if (pageCount != null) only?.filter { it in 0 until pageCount }?.sorted()?.takeIf { it.isNotEmpty() }?.map(pageLayout::rect) else null
    val pages: List<Rect> =
      if (chosen != null) chosen
      else when (layout) {
        PdfLayout.ONE_PAGE -> splitTall(content)
        PdfLayout.A4_PAGES if pageCount != null -> pageLayout.all(pageCount)
        PdfLayout.A4_PAGES -> {
          val grid = if (fixedPages) fixedA4Pages(items) else a4Pages(content)
          grid.filter { page -> items.any { it.bounds.intersects(page) } }.ifEmpty { grid.take(1) }
        }
        PdfLayout.PDF_PAGES -> pdfPages(items).ifEmpty { splitTall(content) }
      }
    val doc = PdfDocument()
    // A paged notebook's writing shows only on its page, as on screen.
    val r = renderer(images, dark).apply {
      imagePxPerDp = quality.imagePxPerDp
      if (pageCount != null) clipFor = { item -> pageLayout.clipFor(item, pageCount, inkBetweenPages) }
    }
    val paperRenderer = paperRenderer(dark, custom, images).apply {
      print = true
      // A picture background shrinks like any picture (it fills an A4 page).
      val limit = quality.imagePxPerDp
      val bmp = customImage
      if (limit != null && bmp != null && bmp.width > pageLayout.width * limit) {
        val w = (pageLayout.width * limit).toInt()
        customImage = Bitmap.createScaledBitmap(bmp, w, (bmp.height.toLong() * w / bmp.width).toInt().coerceAtLeast(1), true)
      }
    }
    // At Best, pages of an imported PDF are drawn again from the PDF itself at 300 dpi, not from their pictures.
    val source = if (quality == PdfQuality.BEST) com.tali.notes.canvas.PdfSource(images.dir) else null
    // What goes on each page of the PDF: one of [pages], or for chosen pages as one long page as many as a PDF page can hold.
    fun points(size: Float) = ceil(size * PT_PER_DP).toInt()
    val sheets = if (chosen != null && layout == PdfLayout.ONE_PAGE) pages.chunked((MAX_PDF_PT / points(pageLayout.height)).coerceAtLeast(1)) else pages.map { listOf(it) }
    try {
      sheets.forEachIndexed { i, sheet ->
        val wPt = points(sheet.maxOf { it.width })
        val page = doc.startPage(PdfDocument.PageInfo.Builder(wPt, sheet.sumOf { points(it.height) }, i + 1).create())
        var top = 0
        for (world in sheet) {
          val hPt = points(world.height)
          paperRenderer.originY = if (pageCount != null) world.top else 0f
          paperRenderer.pageRect = if (pageCount != null) world else null
          val canvas = page.canvas
          canvas.save()
          canvas.translate(0f, top.toFloat())
          if (sheet.size > 1) canvas.clipRect(0, 0, wPt, hPt)
          val camera = Camera(PT_PER_DP).apply { set(com.tali.notes.data.Viewport(world.left, world.top, 1f)) }
          paperRenderer.draw(canvas, paper, camera, wPt, hPt)
          canvas.save()
          canvas.concat(camera.worldToScreen)
          val onPage = items.filter { it.bounds.intersects(world) }
          val sharp =
            source?.let { s ->
              onPage.filterIsInstance<com.tali.notes.model.ImageItem>().filter { com.tali.notes.canvas.SharpPdf.sourceOf(it.file) != null }.mapNotNull { item ->
                runCatching { s.render(item, k = PDF_PAGE_DPI / 160f) }.getOrNull()?.let { item.id to com.tali.notes.canvas.SharpPdf.Patch(it, item.rect, item.rect) }
              }.toMap()
            }.orEmpty()
          r.sharp = { sharp }
          r.drawAll(canvas, onPage, camera.worldToScreen)
          canvas.restore()
          canvas.restore()
          top += hPt
        }
        doc.finishPage(page)
      }
      out.parentFile?.mkdirs()
      out.outputStream().use { doc.writeTo(it) }
    } finally {
      source?.close()
      doc.close()
    }
  }

  /** The longest a PDF page may be, in points (a little under 200 inches). */
  private const val MAX_PDF_PT = 14000

  /** PDF pages max out at 200 inches; very tall canvases are split into several tall pages. */
  private fun splitTall(content: Rect): List<Rect> {
    val maxDp = MAX_PDF_PT / PT_PER_DP
    if (content.height <= maxDp && content.width <= maxDp) return listOf(content)
    val out = mutableListOf<Rect>()
    var top = content.top
    while (top < content.bottom) {
      out += Rect(content.left, top, content.left + minOf(content.width, maxDp), minOf(content.bottom, top + maxDp))
      top += maxDp
    }
    return out
  }

  /**
   * One page per imported PDF page, top to bottom. Each page also takes the notes written around
   * it: anything whose middle lies between this page's top and the next page's top.
   */
  private fun pdfPages(items: Collection<CanvasItem>): List<Rect> {
    val pages = items.filterIsInstance<ImageItem>().filter { it.pdfPage }.sortedBy { it.rect.top }
    if (pages.isEmpty()) return emptyList()
    val others = items.filter { !(it is ImageItem && it.pdfPage) }
    return pages.mapIndexed { i, page ->
      val bandTop = if (i == 0) Float.NEGATIVE_INFINITY else page.rect.top
      val bandBottom = pages.getOrNull(i + 1)?.rect?.top ?: Float.POSITIVE_INFINITY
      others.filter { it.bounds.center.y in bandTop..<bandBottom }.map { it.bounds }.fold(page.rect) { acc, r -> acc.union(r) }
    }
  }

  /** The A4 pages of the fixed grid that the writing touches, row by row. */
  private fun fixedA4Pages(items: Collection<CanvasItem>): List<Rect> {
    val b = items.map { it.bounds }.reduceOrNull(Rect::union) ?: return listOf(Rect(0f, 0f, A4_WIDTH, A4_HEIGHT))
    val out = mutableListOf<Rect>()
    for (row in floor(b.top / A4_HEIGHT).toInt()..floor(b.bottom / A4_HEIGHT).toInt()) {
      for (col in floor(b.left / A4_WIDTH).toInt()..floor(b.right / A4_WIDTH).toInt()) {
        out += Rect(col * A4_WIDTH, row * A4_HEIGHT, (col + 1) * A4_WIDTH, (row + 1) * A4_HEIGHT)
      }
    }
    return out
  }

  /** Tiles the content into A4 portrait pages, row by row, top to bottom. */
  private fun a4Pages(content: Rect): List<Rect> {
    val pw = A4_W_PT / PT_PER_DP
    val ph = A4_H_PT / PT_PER_DP
    val cols = ceil(content.width / pw).toInt().coerceAtLeast(1)
    val rows = ceil(content.height / ph).toInt().coerceAtLeast(1)
    // Centre the grid of pages on the content.
    val left = content.center.x - cols * pw / 2f
    val top = content.top
    val out = mutableListOf<Rect>()
    for (row in 0 until rows) for (col in 0 until cols) {
      out += Rect(left + col * pw, top + row * ph, left + (col + 1) * pw, top + (row + 1) * ph)
    }
    return out
  }
}
