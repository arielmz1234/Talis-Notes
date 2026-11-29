package com.tali.notes.pptx

import java.io.File
import kotlin.math.cos
import kotlin.math.sin
import org.w3c.dom.Element

/**
 * Reads a PowerPoint file (.pptx) into a [Deck]: every slide in order with its background, and its
 * master's and layout's own pictures and shapes under its own, each placeholder taking what it
 * doesn't say itself (place, outline, text styles, insets) from its layout and master, colours from
 * the theme through the slide's colour map, text styles level by level. Charts are read from the
 * numbers kept in the file ([ChartReader]), SmartArt from the drawing PowerPoint saves beside it.
 */
class PptxDocument(file: File) : AutoCloseable {
  private val pkg = OfficePackage(file)
  private val reader = PptxReader(pkg)
  val deck: Deck = reader.read()

  /** Parts that couldn't be read and were left out. */
  val failures: List<Throwable> get() = reader.failures

  override fun close() = pkg.close()
}

class PptxException(message: String) : Exception(message)

internal class Theme(
  val colors: Map<String, Int>,
  val fonts: Map<String, String>,
  val fillStyles: List<Element>,
  val lineStyles: List<Element>,
  val bgFillStyles: List<Element>,
  val effectStyles: List<Element>,
)

internal class Master(val path: String, val root: Element, val theme: Theme, val themePath: String, val clrMap: Map<String, String>) {
  val txStyles = root.child("txStyles")
  val tree = root.at("cSld", "spTree")
}

internal class Layout(val path: String, val root: Element, val master: Master) {
  val tree = root.at("cSld", "spTree")
}

/** Where a placeholder is: its kind and number. */
internal data class Ph(val type: String, val idx: String?) {
  /** The kind as masters keep it. */
  val group: String
    get() =
      when (type) {
        "title", "ctrTitle" -> "title"
        "dt", "ftr", "sldNum", "hdr" -> type
        else -> "body"
      }
}

/** Maps a group's child coordinates (EMU) to the slide (points): x' = ox + x·sx. Negative scales flip. */
internal data class Xform(val ox: Float, val oy: Float, val sx: Float, val sy: Float) {
  fun box(off: Element?, ext: Element?, rot: Float, flipH: Boolean, flipV: Boolean): Box {
    val x = (off?.long("x") ?: 0).toFloat()
    val y = (off?.long("y") ?: 0).toFloat()
    val w = (ext?.long("cx") ?: 0).toFloat()
    val h = (ext?.long("cy") ?: 0).toFloat()
    val x1 = ox + x * sx
    val x2 = ox + (x + w) * sx
    val y1 = oy + y * sy
    val y2 = oy + (y + h) * sy
    val mirrored = (sx < 0) != (sy < 0)
    return Box(minOf(x1, x2), minOf(y1, y2), kotlin.math.abs(x2 - x1), kotlin.math.abs(y2 - y1), if (mirrored) -rot else rot, flipH != (sx < 0), flipV != (sy < 0))
  }

  companion object {
    val ROOT = Xform(0f, 0f, 1f / EMU, 1f / EMU)
  }
}

internal const val EMU = 12700f

internal class PptxReader(val pkg: OfficePackage) {
  private val themes = HashMap<String, Theme>()
  private val masters = HashMap<String, Master>()
  private val layouts = HashMap<String, Layout>()
  private lateinit var presPath: String
  private var defaultTextStyle: Element? = null
  private var tableStyles: Map<String, Element> = emptyMap()
  private var defaultTableStyle: String? = null

  /** What couldn't be read (left out), for tests and reports. */
  val failures = ArrayList<Throwable>()

  fun read(): Deck {
    presPath = pkg.relOfType("", "/officeDocument")?.target ?: "ppt/presentation.xml"
    val pres = pkg.xml(presPath) ?: throw PptxException("not a presentation")
    if (pres.local != "presentation") throw PptxException("not a presentation")
    val size = pres.child("sldSz")
    val w = (size?.long("cx") ?: 9144000L) / EMU
    val h = (size?.long("cy") ?: 6858000L) / EMU
    defaultTextStyle = pres.child("defaultTextStyle")
    readTableStyles()
    val rels = pkg.rels(presPath)
    val slidePaths = pres.child("sldIdLst")?.children("sldId")?.mapNotNull { rels[it.rel("id") ?: return@mapNotNull null]?.target }.orEmpty()
    // A slide that can't be read is kept as a blank one, so the others keep their numbers.
    val slides = slidePaths.mapIndexed { i, p -> runCatching { slide(p, i + 1) }.onFailure { failures += it }.getOrElse { Slide(i + 1, Fill.Solid(0xFFFFFFFF.toInt()), emptyList()) } }
    return Deck(w, h, slides) { path -> pkg.bytes(path) }
  }

  // ---- parts ----

  private fun theme(path: String): Theme =
    themes.getOrPut(path) {
      val root = pkg.xml(path)
      val elements = root?.child("themeElements")
      val colors = HashMap<String, Int>()
      elements?.child("clrScheme")?.kids()?.forEach { c ->
        val v = c.kids().firstNotNullOfOrNull { ColorScheme(emptyMap(), emptyMap()).color(it) }
        if (v != null) colors[c.local] = v
      }
      val fonts = HashMap<String, String>()
      elements?.child("fontScheme")?.let { fs ->
        for ((tag, key) in listOf("majorFont" to "mj", "minorFont" to "mn")) {
          val f = fs.child(tag) ?: continue
          fonts["+$key-lt"] = f.child("latin")?.attr("typeface").orEmpty()
          fonts["+$key-ea"] = f.child("ea")?.attr("typeface").orEmpty()
          fonts["+$key-cs"] = f.child("cs")?.attr("typeface").orEmpty()
          // A script's own font (Hebrew, Arabic), when the theme names one.
          f.children("font").forEach { s -> fonts["+$key-${s.attr("script")}"] = s.attr("typeface").orEmpty() }
        }
      }
      val fmt = elements?.child("fmtScheme")
      Theme(
        colors,
        fonts,
        fmt?.child("fillStyleLst")?.kids().orEmpty(),
        fmt?.child("lnStyleLst")?.kids().orEmpty(),
        fmt?.child("bgFillStyleLst")?.kids().orEmpty(),
        fmt?.child("effectStyleLst")?.kids().orEmpty(),
      )
    }

  private fun master(path: String): Master =
    masters.getOrPut(path) {
      val root = pkg.xml(path) ?: throw PptxException("missing master")
      val themePath = pkg.relOfType(path, "/theme")?.target
      val theme = themePath?.let(::theme) ?: Theme(emptyMap(), emptyMap(), emptyList(), emptyList(), emptyList(), emptyList())
      val map = root.child("clrMap")?.let(::attrMap) ?: DEFAULT_MAP
      Master(path, root, theme, themePath.orEmpty(), map)
    }

  private fun layout(path: String): Layout =
    layouts.getOrPut(path) {
      val root = pkg.xml(path) ?: throw PptxException("missing layout")
      val masterPath = pkg.relOfType(path, "/slideMaster")?.target ?: throw PptxException("layout without master")
      Layout(path, root, master(masterPath))
    }

  private fun attrMap(e: Element): Map<String, String> {
    val out = HashMap<String, String>()
    val a = e.attributes
    for (i in 0 until a.length) out[a.item(i).local] = a.item(i).nodeValue
    return out
  }

  private fun readTableStyles() {
    val path = pkg.relOfType(presPath, "/tableStyles")?.target ?: "ppt/tableStyles.xml"
    val root = pkg.xml(path)
    val fromFile = root?.children("tblStyle")?.associateBy { it.attr("styleId").orEmpty() }.orEmpty()
    val builtIn = OfficePackage.parseXml(MEDIUM_STYLE_2.toByteArray())?.children("tblStyle")?.associateBy { it.attr("styleId").orEmpty() }.orEmpty()
    tableStyles = builtIn + fromFile
    defaultTableStyle = root?.attr("def")
  }

  // ---- a slide ----

  /** What a shape needs to be read: the part it lives in (its pictures), colours, and the slide's layout and master. */
  inner class Ctx(val part: String, val scheme: ColorScheme, val master: Master, val layout: Layout?, val slideNumber: Int, val fromSlide: Boolean, val groupFill: Element? = null) {
    val theme get() = master.theme

    fun at(part: String, fromSlide: Boolean) = Ctx(part, scheme, master, layout, slideNumber, fromSlide, groupFill)

    fun withGroupFill(e: Element?) = Ctx(part, scheme, master, layout, slideNumber, fromSlide, e ?: groupFill)

    fun image(id: String?): String? = id?.let { pkg.rels(part)[it] }?.takeUnless { it.external }?.target
  }

  private fun slide(path: String, number: Int): Slide {
    val root = pkg.xml(path) ?: throw PptxException("missing slide")
    val layoutPath = pkg.relOfType(path, "/slideLayout")?.target
    val layout = layoutPath?.let { runCatching { layout(it) }.getOrNull() }
    val master = layout?.master ?: throw PptxException("slide without layout")
    // The slide's colour map: the master's, changed by the layout's and then the slide's overrides.
    var map = master.clrMap
    fun over(e: Element?): Map<String, String>? = e?.at("clrMapOvr", "overrideClrMapping")?.let(::attrMap)
    over(layout.root)?.let { map = map + it }
    over(root)?.let { map = map + it }
    val scheme = ColorScheme(master.theme.colors, map)
    val ctx = Ctx(path, scheme, master, layout, number, fromSlide = true)
    val bg = background(root, path, ctx) ?: background(layout.root, layout.path, ctx) ?: background(master.root, master.path, ctx) ?: Fill.Solid(0xFFFFFFFF.toInt())
    val els = ArrayList<El>()
    val showMaster = root.flag("showMasterSp") != false
    if (showMaster && layout.root.flag("showMasterSp") != false) master.tree?.let { els += tree(it, Xform.ROOT, ctx.at(master.path, false), skipPlaceholders = true) }
    if (showMaster) layout.tree?.let { els += tree(it, Xform.ROOT, ctx.at(layout.path, false), skipPlaceholders = true) }
    root.at("cSld", "spTree")?.let { els += tree(it, Xform.ROOT, ctx, skipPlaceholders = false) }
    return Slide(number, bg, els)
  }

  private fun background(root: Element, part: String, ctx: Ctx): Fill? {
    val bg = root.at("cSld", "bg") ?: return null
    bg.child("bgPr")?.let { pr -> return fillOf(pr, ctx.at(part, ctx.fromSlide)) ?: Fill.None }
    bg.child("bgRef")?.let { ref ->
      val idx = ref.int("idx") ?: 0
      val color = ctx.scheme.colorIn(ref)
      val style = if (idx >= 1001) ctx.theme.bgFillStyles.getOrNull(idx - 1001) else ctx.theme.fillStyles.getOrNull(idx - 1)
      return style?.let { fill(it, ctx.at(ctx.master.themePath, false), color) } ?: color?.let { Fill.Solid(it) }
    }
    return null
  }

  // ---- shapes ----

  private fun tree(parent: Element, xf: Xform, ctx: Ctx, skipPlaceholders: Boolean): List<El> =
    parent.resolvedKids().mapNotNull { e ->
      runCatching { element(e, xf, ctx, skipPlaceholders) }.onFailure { failures += it }.getOrNull()
    }

  private fun nvPr(e: Element): Element? = e.kids().firstOrNull { it.local.startsWith("nv") && it.local.endsWith("Pr") }

  private fun phOf(e: Element): Ph? = nvPr(e)?.at("nvPr", "ph")?.let { Ph(it.attr("type") ?: "body", it.attr("idx")) }

  private fun hidden(e: Element) = nvPr(e)?.child("cNvPr")?.flag("hidden") == true

  private fun element(e: Element, xf: Xform, ctx: Ctx, skipPlaceholders: Boolean): El? {
    if (e.local !in setOf("sp", "cxnSp", "pic", "grpSp", "graphicFrame")) return null
    if (hidden(e)) return null
    val ph = phOf(e)
    if (ph != null && skipPlaceholders) return null
    return when (e.local) {
      "sp", "cxnSp" -> shape(e, xf, ctx, ph)
      "pic" -> picture(e, xf, ctx, ph)
      "grpSp" -> group(e, xf, ctx)
      "graphicFrame" -> frame(e, xf, ctx, ph)
      else -> null
    }
  }

  /** The placeholders this one takes from: its layout's, then its master's. */
  private fun inherited(ph: Ph?, ctx: Ctx): List<Element> {
    if (ph == null || !ctx.fromSlide) return emptyList()
    val layout = ctx.layout ?: return emptyList()
    val fromLayout = findPh(layout.tree, ph, byIdx = true)
    val masterPh = (fromLayout?.let(::phOf) ?: ph)
    val fromMaster = findPh(ctx.master.tree, masterPh, byIdx = false)
    return listOfNotNull(fromLayout, fromMaster)
  }

  /** The part an element was read from: the slide's, its layout's or its master's. */
  private fun partOf(e: Element, ctx: Ctx): String =
    when {
      ctx.layout != null && e.ownerDocument === ctx.layout.root.ownerDocument -> ctx.layout.path
      e.ownerDocument === ctx.master.root.ownerDocument -> ctx.master.path
      else -> ctx.part
    }

  private fun findPh(tree: Element?, ph: Ph, byIdx: Boolean): Element? {
    tree ?: return null
    val all = tree.resolvedKids().filter { phOf(it) != null }
    if (byIdx && ph.idx != null && ph.group != "title") all.firstOrNull { phOf(it)?.idx == ph.idx }?.let { return it }
    all.firstOrNull { phOf(it)?.type == ph.type }?.let { return it }
    return all.firstOrNull { phOf(it)?.group == ph.group }
  }

  private fun xfrmOf(e: Element): Element? = (e.child("spPr") ?: e.child("grpSpPr"))?.child("xfrm") ?: e.child("xfrm")

  private fun boxOf(e: Element, chain: List<Element>, xf: Xform): Box? {
    val x = (listOf(e) + chain).firstNotNullOfOrNull { el -> xfrmOf(el)?.takeIf { it.child("off") != null || it.child("ext") != null } } ?: return null
    val rot = (x.long("rot") ?: 0) / 60000f
    return xf.box(x.child("off"), x.child("ext"), rot, x.flag("flipH") == true, x.flag("flipV") == true)
  }

  private fun shape(e: Element, xf: Xform, ctx: Ctx, ph: Ph?): El? {
    val chain = inherited(ph, ctx)
    val box = boxOf(e, chain, xf) ?: return null
    val sps = (listOf(e) + chain).mapNotNull { it.child("spPr") }
    // A placeholder takes its layout's shape style when it has none of its own.
    val style = (listOf(e) + chain).firstNotNullOfOrNull { it.child("style") }
    val geom = geometry(sps, box)
    val ownFill = sps.firstNotNullOfOrNull { sp -> sp.kids().firstOrNull { it.local in FILLS } }
    val fill =
      when {
        // A fill from the layout's or master's placeholder finds its picture in that part.
        ownFill != null -> fill(ownFill, ctx.at(partOf(ownFill, ctx), ctx.fromSlide), null) ?: Fill.None
        style != null -> styleFill(style, ctx)
        else -> Fill.None
      }
    val line = line(sps.mapNotNull { it.child("ln") }.reversed(), style, ctx)
    val shadow = shadow(sps.firstNotNullOfOrNull { it.child("effectLst") }, style, ctx)
    // SmartArt shapes keep their text in a box of its own, turned by the shape's turn and its own.
    val txXfrm = e.child("txXfrm")
    val textBox = txXfrm?.let { xf.box(it.child("off"), it.child("ext"), box.rot + (it.long("rot") ?: 0) / 60000f, false, false) }
    val text = textBody(e.child("txBody"), chain, ph, style, ctx, null)
    val effects = effects(sps.firstNotNullOfOrNull { it.child("effectLst") }, style, ctx)
    return ShapeEl(box, geom.paths, fill, line, text, shadow, geom.textRect, textBox, effects)
  }

  private fun geometry(sps: List<Element>, box: Box): Geometry {
    for (sp in sps) {
      sp.child("prstGeom")?.let { pg ->
        val name = pg.attr("prst") ?: "rect"
        return ShapeGeometry.preset(name, box.w, box.h, pg.child("avLst")?.children("gd").orEmpty()) ?: ShapeGeometry.rect(box.w, box.h)
      }
      sp.child("custGeom")?.let { return ShapeGeometry.custom(it, box.w, box.h) }
    }
    return ShapeGeometry.rect(box.w, box.h)
  }

  private fun picture(e: Element, xf: Xform, ctx: Ctx, ph: Ph?): El? {
    val chain = inherited(ph, ctx)
    val box = boxOf(e, chain, xf) ?: return null
    val blipFill = e.child("blipFill") ?: return null
    val blip = blipFill.child("blip") ?: return null
    val image = ctx.image(blip.rel("embed")) ?: return null
    val sp = e.child("spPr")
    val clip = sp?.let { s -> (s.child("prstGeom")?.attr("prst"))?.takeIf { it != "rect" }?.let { geometry(listOf(s), box).paths } }
      ?: sp?.child("custGeom")?.let { ShapeGeometry.custom(it, box.w, box.h).paths }
    val line = line(listOfNotNull(sp?.child("ln")), e.child("style"), ctx)
    val alpha = (blip.child("alphaModFix")?.long("amt") ?: 100000) / 100000f
    return PictureEl(box, image, crop(blipFill.child("srcRect")), clip, line, alpha, recolor(blip, ctx), shadow(sp?.child("effectLst"), e.child("style"), ctx), effects(sp?.child("effectLst"), e.child("style"), ctx))
  }

  private fun crop(r: Element?): Crop =
    if (r == null) Crop()
    else Crop((r.long("l") ?: 0) / 100000f, (r.long("t") ?: 0) / 100000f, (r.long("r") ?: 0) / 100000f, (r.long("b") ?: 0) / 100000f)

  private fun group(e: Element, xf: Xform, ctx: Ctx): El? {
    val x = e.child("grpSpPr")?.child("xfrm")
    val box = boxOf(e, emptyList(), xf) ?: Box(0f, 0f, 0f, 0f)
    val off = x?.child("off")
    val ext = x?.child("ext")
    val chOff = x?.child("chOff")
    val chExt = x?.child("chExt")
    val kx = ((ext?.long("cx") ?: 1).toFloat() / (chExt?.long("cx") ?: ext?.long("cx") ?: 1).toFloat().takeIf { it != 0f }.let { it ?: 1f })
    val ky = ((ext?.long("cy") ?: 1).toFloat() / (chExt?.long("cy") ?: ext?.long("cy") ?: 1).toFloat().takeIf { it != 0f }.let { it ?: 1f })
    val ox = (off?.long("x") ?: 0).toFloat()
    val oy = (off?.long("y") ?: 0).toFloat()
    val cx = (chOff?.long("x") ?: 0).toFloat()
    val cy = (chOff?.long("y") ?: 0).toFloat()
    var child = Xform(xf.ox + xf.sx * (ox - cx * kx), xf.oy + xf.sy * (oy - cy * ky), xf.sx * kx, xf.sy * ky)
    // A flipped group mirrors its children about its own middle.
    if (x?.flag("flipH") == true) child = Xform(2 * box.cx - child.ox, child.oy, -child.sx, child.sy)
    if (x?.flag("flipV") == true) child = Xform(child.ox, 2 * box.cy - child.oy, child.sx, -child.sy)
    val gFill = e.child("grpSpPr")?.kids()?.firstOrNull { it.local in FILLS }
    val kids = tree(e, child, ctx.withGroupFill(gFill), skipPlaceholders = false)
    return GroupEl(box.copy(flipH = false, flipV = false), kids)
  }

  private fun frame(e: Element, xf: Xform, ctx: Ctx, ph: Ph?): El? {
    val chain = inherited(ph, ctx)
    val box = boxOf(e, chain, xf) ?: return null
    val data = e.at("graphic", "graphicData") ?: return null
    val uri = data.attr("uri").orEmpty()
    return when {
      uri.endsWith("/table") -> data.child("tbl")?.let { table(it, box, ctx) }
      uri.endsWith("/chart") -> {
        val id = data.child("chart")?.rel("id") ?: return null
        val path = pkg.rels(ctx.part)[id]?.target ?: return null
        ChartReader(this, path, ctx).read()?.let { ChartEl(box, it) }
      }
      uri.endsWith("/diagram") -> smartArt(data, box, ctx)
      else -> {
        // An embedded object (an equation, a sheet): its picture.
        val pic = data.resolvedKids().firstNotNullOfOrNull { k -> if (k.local == "pic") k else k.resolvedKids().firstOrNull { it.local == "pic" } }
        pic?.let { p ->
          val blip = p.at("blipFill", "blip") ?: return null
          val img = ctx.image(blip.rel("embed")) ?: return null
          PictureEl(box, img, crop(p.at("blipFill", "srcRect")), null, null, 1f, recolor(blip, ctx), null)
        }
      }
    }
  }

  private fun smartArt(data: Element, box: Box, ctx: Ctx): El? {
    val dm = data.child("relIds")?.rel("dm") ?: return null
    val dataPath = pkg.rels(ctx.part)[dm]?.target ?: return null
    val dataRoot = pkg.xml(dataPath)
    // The data part names the drawing PowerPoint laid out; else the drawing beside it.
    val relId = dataRoot?.getElementsByTagNameNS("*", "dataModelExt")?.let { if (it.length > 0) (it.item(0) as Element).attr("relId") else null }
    val drawingPath = relId?.let { pkg.rels(ctx.part)[it]?.target } ?: return null
    val drawing = pkg.xml(drawingPath) ?: return null
    val tree = drawing.child("spTree") ?: return null
    val xf = Xform(box.x, box.y, 1f / EMU, 1f / EMU)
    val kids = tree(tree, xf, ctx.at(drawingPath, false), skipPlaceholders = false)
    return GroupEl(box.copy(flipH = false, flipV = false), kids)
  }

  // ---- fills, lines, effects ----

  private fun fillOf(parent: Element, ctx: Ctx): Fill? = parent.kids().firstOrNull { it.local in FILLS }?.let { fill(it, ctx, null) }

  /** A fill element; [ph] is the colour that stands for phClr (theme styles). */
  fun fill(e: Element, ctx: Ctx, ph: Int?): Fill? =
    when (e.local) {
      "noFill" -> Fill.None
      "solidFill" -> ctx.scheme.colorIn(e, ph)?.let { Fill.Solid(it) } ?: Fill.None
      "gradFill" -> {
        val stops = e.child("gsLst")?.children("gs")?.mapNotNull { gs -> ctx.scheme.colorIn(gs, ph)?.let { Stop((gs.long("pos") ?: 0) / 100000f, it) } }?.sortedBy { it.pos }.orEmpty()
        if (stops.isEmpty()) Fill.None
        else {
          val path = e.child("path")
          if (path != null && path.attr("path") != null) {
            val r = path.child("fillToRect")
            // Insets left out are 0; with no rectangle at all the focus is the middle.
            val d = if (r == null) 50000L else 0L
            val l = (r?.long("l") ?: d) / 100000f
            val t = (r?.long("t") ?: d) / 100000f
            val rr = (r?.long("r") ?: d) / 100000f
            val b = (r?.long("b") ?: d) / 100000f
            // The focus is the middle of the rectangle these insets leave; PowerPoint centres one turned inside out.
            val fx = if (l > 1 - rr + 1e-4f) 0.5f else (l + 1 - rr) / 2
            val fy = if (t > 1 - b + 1e-4f) 0.5f else (t + 1 - b) / 2
            Fill.Gradient(stops, 0f, true, fx, fy)
          } else Fill.Gradient(stops, (e.child("lin")?.long("ang") ?: 0) / 60000f, false, scaled = e.child("lin")?.flag("scaled") == true)
        }
      }
      "blipFill" -> {
        val blip = e.child("blip")
        val img = ctx.image(blip?.rel("embed"))
        if (img == null) Fill.None
        else Fill.Picture(img, crop(e.child("srcRect")), e.child("tile") != null, (blip?.child("alphaModFix")?.long("amt") ?: 100000) / 100000f, blip?.let { recolor(it, ctx, ph) })
      }
      "pattFill" -> {
        val fg = ctx.scheme.colorIn(e.child("fgClr"), ph) ?: 0xFF000000.toInt()
        val bg = ctx.scheme.colorIn(e.child("bgClr"), ph) ?: 0xFFFFFFFF.toInt()
        val prst = e.attr("prst").orEmpty()
        val share = Regex("pct(\\d+)").find(prst)?.groupValues?.get(1)?.toFloatOrNull()?.div(100f) ?: if (prst.startsWith("dk")) 0.5f else if (prst.startsWith("lt")) 0.2f else 0.3f
        Fill.Pattern(fg, bg, share)
      }
      "grpFill" -> ctx.groupFill?.let { fill(it, ctx, ph) } ?: Fill.None
      else -> null
    }

  /** A blip's colour changes. [ph] stands for phClr (theme fills recolour with the style's colour). */
  private fun recolor(blip: Element, ctx: Ctx, ph: Int? = null): Recolor? {
    var r: Recolor? = null
    for (k in blip.kids()) {
      when (k.local) {
        "duotone" -> {
          val cs = k.kids().mapNotNull { ctx.scheme.color(it, ph) }
          if (cs.size >= 2) r = (r ?: Recolor()).copy(duoDark = cs[0], duoLight = cs[1])
        }
        "grayscl" -> r = (r ?: Recolor()).copy(grey = true)
        "lum" -> r = (r ?: Recolor()).copy(bright = (k.long("bright") ?: 0) / 100000f, contrast = (k.long("contrast") ?: 0) / 100000f)
      }
    }
    return r
  }

  private fun styleFill(style: Element, ctx: Ctx): Fill {
    val ref = style.child("fillRef") ?: return Fill.None
    val idx = ref.int("idx") ?: 0
    if (idx == 0) return Fill.None
    val color = ctx.scheme.colorIn(ref)
    val st = if (idx >= 1001) ctx.theme.bgFillStyles.getOrNull(idx - 1001) else ctx.theme.fillStyles.getOrNull(idx - 1)
    return st?.let { fill(it, ctx.at(ctx.master.themePath, false), color) } ?: color?.let { Fill.Solid(it) } ?: Fill.None
  }

  /** A line from its sources, most general first ([lns] from the inherited ones to the shape's own), over the style's. */
  fun line(lns: List<Element>, style: Element?, ctx: Ctx): Line? {
    var width: Float? = null
    var fill: Fill? = null
    var dash: FloatArray? = null
    var cap = 0
    var join = 0
    var head: ArrowEnd? = null
    var tail: ArrowEnd? = null
    fun apply(ln: Element, ph: Int?) {
      ln.long("w")?.let { width = it / EMU }
      when (ln.attr("cap")) {
        "rnd" -> cap = 1
        "sq" -> cap = 2
        "flat" -> cap = 0
      }
      ln.kids().forEach { k ->
        when (k.local) {
          "noFill", "solidFill", "gradFill", "pattFill" -> {
            val f = fill(k, ctx, ph)
            fill =
              when (f) {
                is Fill.Gradient -> Fill.Solid(f.stops.first().argb)
                is Fill.Pattern -> Fill.Solid(f.fg)
                else -> f
              }
          }
          "prstDash" -> dash = DASHES[k.attr("val")]
          "custDash" -> dash = k.children("ds").flatMap { listOf((it.long("d") ?: 100000) / 100000f, (it.long("sp") ?: 100000) / 100000f) }.toFloatArray().takeIf { it.isNotEmpty() }
          "round" -> join = 0
          "bevel" -> join = 1
          "miter" -> join = 2
          "headEnd" -> head = arrow(k)
          "tailEnd" -> tail = arrow(k)
        }
      }
    }
    style?.child("lnRef")?.let { ref ->
      val idx = ref.int("idx") ?: 0
      if (idx > 0) ctx.theme.lineStyles.getOrNull(idx - 1)?.let { apply(it, ctx.scheme.colorIn(ref)) }
    }
    lns.forEach { apply(it, null) }
    val f = fill ?: return null
    if (f is Fill.None) return null
    return Line(width ?: 0.75f, f, dash, cap, join, head, tail)
  }

  private fun arrow(e: Element): ArrowEnd? {
    val type = e.attr("type") ?: return null
    if (type == "none") return null
    fun size(s: String?) = when (s) { "sm" -> 0; "lg" -> 2; else -> 1 }
    return ArrowEnd(type, size(e.attr("w")), size(e.attr("len")))
  }

  private fun shadowFrom(sh: Element, color: Int, dist: Float, dir: Double) =
    Shadow(
      color, (sh.long("blurRad") ?: 0) / EMU, (dist * cos(dir)).toFloat(), (dist * sin(dir)).toFloat(),
      sx = (sh.long("sx") ?: 100000) / 100000f, sy = (sh.long("sy") ?: 100000) / 100000f,
      kx = (sh.long("kx") ?: 0) / 60000f, ky = (sh.long("ky") ?: 0) / 60000f, align = sh.attr("algn") ?: "b", turns = sh.flag("rotWithShape") ?: true,
    )

  /** An effect list's outer shadow, if it has one. */
  private fun shadowOf(effects: Element, ctx: Ctx): Shadow? {
    val sh = effects.child("outerShdw") ?: return null
    val color = ctx.scheme.colorIn(sh) ?: return null
    val dist = (sh.long("dist") ?: 0) / EMU
    val dir = Math.toRadians((sh.long("dir") ?: 0) / 60000.0)
    return shadowFrom(sh, color, dist, dir)
  }

  private fun shadow(effects: Element?, style: Element?, ctx: Ctx): Shadow? {
    val list =
      effects
        ?: style?.child("effectRef")?.let { ref ->
          val idx = ref.int("idx") ?: 0
          if (idx > 0) ctx.theme.effectStyles.getOrNull(idx - 1)?.child("effectLst") else null
        }
    val sh = list?.child("outerShdw") ?: return null
    val color = ctx.scheme.colorIn(sh, style?.child("effectRef")?.let { ctx.scheme.colorIn(it) }) ?: return null
    val dist = (sh.long("dist") ?: 0) / EMU
    val dir = Math.toRadians((sh.long("dir") ?: 0) / 60000.0)
    return shadowFrom(sh, color, dist, dir)
  }

  /** Soft edges, glow and reflection from an effect list (the shape's own, else its style's). */
  private fun effects(effects: Element?, style: Element?, ctx: Ctx): Effects? {
    val list =
      effects
        ?: style?.child("effectRef")?.let { ref ->
          val idx = ref.int("idx") ?: 0
          if (idx > 0) ctx.theme.effectStyles.getOrNull(idx - 1)?.child("effectLst") else null
        }
        ?: return null
    val soft = (list.child("softEdge")?.long("rad") ?: 0) / EMU
    val glow = list.child("glow")?.let { g ->
      val rad = (g.long("rad") ?: 0) / EMU
      val color = ctx.scheme.colorIn(g, style?.child("effectRef")?.let { ctx.scheme.colorIn(it) })
      if (rad > 0.1f && color != null) Glow(color, rad) else null
    }
    val reflection = list.child("reflection")?.let { r ->
      // Only the usual kind: mirrored straight down (PowerPoint's reflection presets).
      val sy = (r.long("sy") ?: 100000) / 100000f
      val dir = (r.long("dir") ?: 5400000) / 60000f
      if (sy >= 0f || kotlin.math.abs(dir - 90f) > 1f) null
      else Reflection((r.long("stA") ?: 100000) / 100000f, (r.long("endA") ?: 0) / 100000f, (r.long("endPos") ?: 100000) / 100000f, (r.long("dist") ?: 0) / EMU, -sy)
    }
    if (soft <= 0.1f && glow == null && reflection == null) return null
    return Effects(soft.toFloat(), glow, reflection)
  }

  // ---- text ----

  /** The list styles a shape's text takes from, most general first, before its own. */
  private fun baseStyles(ph: Ph?, chain: List<Element>, ctx: Ctx): List<Element> {
    val tx = ctx.master.txStyles
    val base =
      when {
        ph == null -> listOfNotNull(defaultTextStyle, tx?.child("otherStyle"))
        ph.group == "title" -> listOfNotNull(tx?.child("titleStyle"))
        ph.group == "body" -> listOfNotNull(tx?.child("bodyStyle"))
        else -> listOfNotNull(defaultTextStyle, tx?.child("otherStyle"))
      }
    // The master's placeholder, then the layout's.
    val inherited = chain.reversed().mapNotNull { it.at("txBody", "lstStyle") }
    return base + inherited
  }

  /**
   * A text body. [chain]: the placeholders it inherits from (layout's, master's). [cellText]: a
   * table style's text colour and boldness, over the inherited styles.
   */
  fun textBody(tx: Element?, chain: List<Element>, ph: Ph?, style: Element?, ctx: Ctx, cellText: Element?, cellDefaults: Boolean = false): TextBody? {
    tx ?: return null
    val paras = tx.children("p")
    if (paras.isEmpty()) return null
    // Body properties, inherited attribute by attribute.
    val bodies = chain.reversed().mapNotNull { it.at("txBody", "bodyPr") } + listOfNotNull(tx.child("bodyPr"))
    fun battr(n: String) = bodies.lastNotNullOrNull { it.attr(n) }
    val own = tx.child("bodyPr")
    val autofit = own?.child("normAutofit") ?: if (own?.child("noAutofit") != null || own?.child("spAutoFit") != null) null else bodies.lastNotNullOrNull { it.child("normAutofit") }
    val fontScale = 1f
    val savedScale = (autofit?.long("fontScale") ?: 100000) / 100000f
    val savedReduction = (autofit?.long("lnSpcReduction") ?: 0) / 100000f
    val styles = (if (cellDefaults) listOfNotNull(defaultTextStyle, ctx.master.txStyles?.child("otherStyle")) else baseStyles(ph, chain, ctx))
    val fontRef = style?.child("fontRef")
    val own2 = tx.child("lstStyle")
    val out = ArrayList<Para>()
    val counters = IntArray(10)
    val counterKind = arrayOfNulls<String>(10)
    for (p in paras) {
      val pPr = p.child("pPr")
      val lvl = (pPr?.int("lvl") ?: 0).coerceIn(0, 8)
      val props = PProps()
      for (s in styles) {
        s.child("defPPr")?.let { props.apply(it, ctx) }
        s.child("lvl${lvl + 1}pPr")?.let { props.apply(it, ctx) }
      }
      // The shape style's font colour stands over the master's defaults.
      fontRef?.let { fr ->
        ctx.scheme.colorIn(fr)?.let { props.r.color = it }
        when (fr.attr("idx")) {
          "major" -> props.r.latin = "+mj-lt"
          "minor" -> props.r.latin = props.r.latin ?: "+mn-lt"
        }
      }
      cellText?.let { ct ->
        ct.flag("b")?.let { props.r.b = it }
        ct.flag("i")?.let { props.r.i = it }
        (ct.kids().firstNotNullOfOrNull { k -> if (k.local == "fontRef") null else ctx.scheme.color(k) } ?: ctx.scheme.colorIn(ct.child("fontRef")))?.let { props.r.color = it }
      }
      own2?.let { s ->
        s.child("defPPr")?.let { props.apply(it, ctx) }
        s.child("lvl${lvl + 1}pPr")?.let { props.apply(it, ctx) }
      }
      pPr?.let { props.apply(it, ctx) }
      val runs = ArrayList<Run>()
      for (r in p.resolvedKids()) {
        when (r.local) {
          "r", "fld" -> {
            val rp = props.r.copy()
            r.child("rPr")?.let { rp.apply(it, ctx) }
            var t = r.child("t")?.text.orEmpty()
            if (r.local == "fld" && r.attr("type")?.startsWith("slidenum") == true) t = ctx.slideNumber.toString()
            if (t.isNotEmpty()) runs += rp.runs(t, fontScale, ctx)
          }
          "br" -> {
            val rp = props.r.copy()
            r.child("rPr")?.let { rp.apply(it, ctx) }
            runs += rp.run("\n", fontScale, ctx)
          }
        }
      }
      val endRp = props.r.copy()
      p.child("endParaRPr")?.let { endRp.apply(it, ctx) }
      val endRun = endRp.run(" ", fontScale, ctx)
      // Numbers count paragraphs of the same level and kind, and start again after others.
      for (deeper in lvl + 1 until 10) {
        counters[deeper] = 0
        counterKind[deeper] = null
      }
      val hasText = runs.any { it.text.isNotBlank() }
      val bullet: Bullet? =
        if (!hasText) null
        else
          when (props.buKind) {
            "char" -> props.bulletChar(runs.firstOrNull() ?: endRun, fontScale, ctx)
            "auto" -> {
              val scheme = props.buAuto ?: "arabicPeriod"
              if (counterKind[lvl] != scheme) {
                counters[lvl] = 0
                counterKind[lvl] = scheme
              }
              val n = (props.buStart ?: 1) + counters[lvl]
              counters[lvl]++
              props.bulletText(autoNumber(scheme, n), runs.firstOrNull() ?: endRun, fontScale, ctx, numbered = true)
            }
            "blip" -> props.bulletText("•", runs.firstOrNull() ?: endRun, fontScale, ctx, numbered = false)
            else -> null
          }
      if (props.buKind != "auto") {
        counters[lvl] = 0
        counterKind[lvl] = null
      }
      val lineSpacing = props.lnSpc ?: Spacing(pct = 1f)
      out +=
        Para(
          align =
            when (props.algn) {
              "ctr" -> Align.CENTER
              "r" -> Align.RIGHT
              "just" -> Align.JUSTIFY
              "dist", "thaiDist", "justLow" -> Align.DISTRIBUTED
              else -> Align.LEFT
            },
          rtl = props.rtl == true,
          marL = props.marL ?: 0f,
          indent = props.indent ?: 0f,
          lineSpacing = lineSpacing,
          spaceBefore = props.spcBef ?: Spacing(pts = 0f),
          spaceAfter = props.spcAft ?: Spacing(pts = 0f),
          bullet = bullet,
          runs = runs,
          endSize = endRun.size,
          endFont = endRun.font,
          tabs = props.tabs.orEmpty(),
          defaultTab = props.defTab ?: 72f,
        )
    }
    fun ins(n: String, d: Long) = (bodies.lastNotNullOrNull { it.long(n) } ?: d) / EMU
    val vert =
      when (battr("vert")) {
        "vert", "eaVert" -> 90
        "vert270" -> 270
        else -> 0
      }
    return TextBody(
      insetL = ins("lIns", 91440),
      insetT = ins("tIns", 45720),
      insetR = ins("rIns", 91440),
      insetB = ins("bIns", 45720),
      anchor = when (battr("anchor")) { "ctr" -> 1; "b" -> 2; else -> 0 },
      anchorCenter = battr("anchorCtr")?.let { it == "1" || it == "true" } == true,
      wrap = battr("wrap") != "none",
      vert = vert,
      columns = battr("numCol")?.toIntOrNull()?.coerceIn(1, 16) ?: 1,
      paragraphs = out,
      upright = battr("upright")?.let { it == "1" || it == "true" } == true,
      fontScale = savedScale,
      lineReduction = savedReduction,
      autofit = autofit != null && autofit.attr("fontScale") == null && autofit.attr("lnSpcReduction") == null,
    )
  }

  /** A table cell's text, as the cell's own, over the table style's text. */
  fun cellText(tx: Element?, cellStyle: Element?, ctx: Ctx): TextBody? = textBody(tx, emptyList(), null, null, ctx, cellStyle, cellDefaults = true)

  private fun autoNumber(scheme: String, n: Int): String {
    val body =
      when {
        scheme.startsWith("romanUc") -> roman(n)
        scheme.startsWith("romanLc") -> roman(n).lowercase()
        scheme.startsWith("alphaUc") -> alpha(n)
        scheme.startsWith("alphaLc") -> alpha(n).lowercase()
        scheme.startsWith("hebrew2") -> hebrew(n)
        scheme.startsWith("arabicAlpha") -> arabicAlpha(n)
        scheme.startsWith("circleNumDb") || scheme.startsWith("circleNumWd") -> if (n in 1..20) (0x2460 + n - 1).toChar().toString() else n.toString()
        else -> n.toString()
      }
    return when {
      scheme.endsWith("ParenBoth") -> "($body)"
      scheme.endsWith("ParenR") -> "$body)"
      scheme.endsWith("Period") -> "$body."
      scheme.endsWith("Minus") -> "$body-"
      scheme.endsWith("Comma") -> "$body,"
      else -> body
    }
  }

  private fun roman(n0: Int): String {
    var n = n0.coerceIn(1, 3999)
    val v = intArrayOf(1000, 900, 500, 400, 100, 90, 50, 40, 10, 9, 5, 4, 1)
    val s = arrayOf("M", "CM", "D", "CD", "C", "XC", "L", "XL", "X", "IX", "V", "IV", "I")
    val sb = StringBuilder()
    for (i in v.indices) while (n >= v[i]) {
      sb.append(s[i])
      n -= v[i]
    }
    return sb.toString()
  }

  private fun alpha(n: Int): String {
    val letter = ('A' + (n - 1) % 26)
    return letter.toString().repeat((n - 1) / 26 + 1)
  }

  private fun hebrew(n: Int): String {
    val ones = "אבגדהוזחט"
    val tens = "יכלמנסעפצ"
    val hundreds = "קרשת"
    val sb = StringBuilder()
    var k = n.coerceIn(1, 499)
    if (k >= 100) {
      sb.append(hundreds[(k / 100 - 1).coerceAtMost(3)])
      k %= 100
    }
    if (k == 15) return sb.append("טו").toString()
    if (k == 16) return sb.append("טז").toString()
    if (k >= 10) {
      sb.append(tens[k / 10 - 1])
      k %= 10
    }
    if (k > 0) sb.append(ones[k - 1])
    return sb.toString()
  }

  private fun arabicAlpha(n: Int): String {
    val letters = "أبتثجحخدذرزسشصضطظعغفقكلمنهوي"
    return letters[(n - 1) % letters.length].toString()
  }

  /** Paragraph properties, gathered from the list styles down to the paragraph. */
  inner class PProps {
    var algn: String? = null
    var rtl: Boolean? = null
    var marL: Float? = null
    var indent: Float? = null
    var lnSpc: Spacing? = null
    var spcBef: Spacing? = null
    var spcAft: Spacing? = null
    var buKind: String? = null
    var buChar: String? = null
    var buAuto: String? = null
    var buStart: Int? = null
    var buFont: String? = null
    var buClr: Int? = null
    var buSzPct: Float? = null
    var buSzPts: Float? = null
    var defTab: Float? = null
    var tabs: List<Float>? = null
    var r = RProps()

    fun spacing(e: Element?): Spacing? {
      e ?: return null
      e.child("spcPct")?.let { return Spacing(pct = (it.long("val") ?: 100000) / 100000f) }
      e.child("spcPts")?.let { return Spacing(pts = (it.long("val") ?: 0) / 100f) }
      return null
    }

    fun apply(p: Element, ctx: Ctx) {
      p.attr("algn")?.let { algn = it }
      p.flag("rtl")?.let { rtl = it }
      p.long("marL")?.let { marL = it / EMU }
      p.long("indent")?.let { indent = it / EMU }
      p.long("defTabSz")?.let { defTab = it / EMU }
      spacing(p.child("lnSpc"))?.let { lnSpc = it }
      spacing(p.child("spcBef"))?.let { spcBef = it }
      spacing(p.child("spcAft"))?.let { spcAft = it }
      p.child("tabLst")?.let { tl -> tabs = tl.children("tab").mapNotNull { it.long("pos")?.div(EMU) }.sorted() }
      for (k in p.kids()) {
        when (k.local) {
          "buNone" -> buKind = "none"
          "buChar" -> {
            buKind = "char"
            buChar = k.attr("char")
          }
          "buAutoNum" -> {
            buKind = "auto"
            buAuto = k.attr("type")
            buStart = k.int("startAt") ?: 1
          }
          "buBlip" -> buKind = "blip"
          "buFont" -> buFont = k.attr("typeface")
          "buFontTx" -> buFont = null
          "buClr" -> buClr = ctx.scheme.colorIn(k)
          "buClrTx" -> buClr = null
          "buSzPct" -> {
            buSzPct = (k.long("val") ?: 100000) / 100000f
            buSzPts = null
          }
          "buSzPts" -> {
            buSzPts = (k.long("val") ?: 0) / 100f
            buSzPct = null
          }
          "buSzTx" -> {
            buSzPct = null
            buSzPts = null
          }
          "defRPr" -> r.apply(k, ctx)
        }
      }
    }

    fun bulletChar(first: Run, scale: Float, ctx: Ctx): Bullet? {
      val c = buChar ?: return null
      val font = buFont?.let { resolveFont(it, ctx) }
      return bulletText(Symbols.map(c, font), first, scale, ctx, numbered = false, font = font, glyph = Symbols.glyph(c, font))
    }

    fun bulletText(text: String, first: Run, scale: Float, ctx: Ctx, numbered: Boolean, font: String? = buFont?.let { resolveFont(it, ctx) }, glyph: Symbols.Glyph? = null): Bullet {
      val size = buSzPts?.let { it * scale } ?: (first.size * (buSzPct ?: 1f))
      // A number takes the text's font; a symbol its own (mapped to a font that has it).
      val f = if (numbered) (font ?: first.font) else font?.takeUnless { Symbols.isSymbolFont(it) } ?: first.font
      return Bullet(text, buClr ?: first.argb, f, size, glyph)
    }
  }

  /** Run properties, gathered the same way. */
  inner class RProps {
    var sz: Float? = null
    var b: Boolean? = null
    var i: Boolean? = null
    var u: Boolean? = null
    var strike: Boolean? = null
    var color: Int? = null
    var latin: String? = null
    var ea: String? = null
    var cs: String? = null
    var sym: String? = null
    var baseline: Float? = null
    var cap: String? = null
    var spc: Float? = null
    var highlight: Int? = null
    var shadow: Shadow? = null
    var link = false

    fun copy(): RProps {
      val c = RProps()
      c.sz = sz
      c.b = b
      c.i = i
      c.u = u
      c.strike = strike
      c.color = color
      c.latin = latin
      c.ea = ea
      c.cs = cs
      c.sym = sym
      c.baseline = baseline
      c.cap = cap
      c.spc = spc
      c.highlight = highlight
      c.shadow = shadow
      c.link = link
      return c
    }

    fun apply(r: Element, ctx: Ctx) {
      r.long("sz")?.let { sz = it / 100f }
      r.flag("b")?.let { b = it }
      r.flag("i")?.let { i = it }
      r.attr("u")?.let { u = it != "none" }
      r.attr("strike")?.let { strike = it != "noStrike" }
      r.long("baseline")?.let { baseline = it / 100000f }
      r.attr("cap")?.let { cap = it }
      r.long("spc")?.let { spc = it / 100f }
      for (k in r.kids()) {
        when (k.local) {
          "solidFill" -> color = ctx.scheme.colorIn(k)
          "gradFill" -> color = k.child("gsLst")?.child("gs")?.let { ctx.scheme.colorIn(it) } ?: color
          "noFill" -> color = 0
          "latin" -> latin = k.attr("typeface")
          "ea" -> ea = k.attr("typeface")
          "cs" -> cs = k.attr("typeface")
          "sym" -> sym = k.attr("typeface")
          "highlight" -> highlight = ctx.scheme.colorIn(k)
          "effectLst" -> shadow = shadowOf(k, ctx)
          "hlinkClick" -> if (k.rel("id")?.isNotEmpty() == true && k.attr("action").isNullOrEmpty()) link = true
        }
      }
    }

    /** The run, split where small capitals change size (capitals full size, small letters as smaller capitals). */
    fun runs(text: String, scale: Float, ctx: Ctx): List<Run> {
      if (cap != "small") return listOf(run(text, scale, ctx))
      val out = ArrayList<Run>()
      var s = 0
      while (s < text.length) {
        val lower = text[s].isLowerCase()
        var e = s + 1
        while (e < text.length && text[e].isLowerCase() == lower) e++
        val r = run(text.substring(s, e).uppercase(), scale, ctx)
        out += if (lower) Run(r.text, r.size * 0.8f, r.bold, r.italic, r.underline, r.strike, r.argb, r.font, r.baseline, r.spacing, r.highlight, r.outline, r.shadow) else r
        s = e
      }
      return out
    }

    fun run(text0: String, scale: Float, ctx: Ctx): Run {
      var text = text0
      val complex = text.any { Character.getDirectionality(it).let { d -> d == Character.DIRECTIONALITY_RIGHT_TO_LEFT || d == Character.DIRECTIONALITY_RIGHT_TO_LEFT_ARABIC } }
      val cjk = text.any { Character.UnicodeScript.of(it.code).let { s -> s == Character.UnicodeScript.HAN || s == Character.UnicodeScript.HIRAGANA || s == Character.UnicodeScript.KATAKANA || s == Character.UnicodeScript.HANGUL } }
      var font =
        when {
          complex -> {
            val script = if (text.any { Character.UnicodeScript.of(it.code) == Character.UnicodeScript.ARABIC }) "Arab" else "Hebr"
            resolveFont(cs ?: "+mn-cs", ctx).ifBlank { ctx.theme.fonts[(cs ?: "+mn").take(3) + "-" + script].orEmpty() }
          }
          cjk -> resolveFont(ea ?: "+mn-ea", ctx)
          else -> ""
        }
      if (font.isBlank()) font = resolveFont(latin ?: "+mn-lt", ctx)
      if (cap == "all") text = text.uppercase()
      val size = (sz ?: 18f) * scale
      val base = baseline ?: 0f
      val shown = if (base != 0f) size * 2f / 3f else size
      val c = if (link) ctx.scheme.scheme("hlink") ?: color ?: 0xFF0563C1.toInt() else color ?: 0xFF000000.toInt()
      return Run(
        text = text,
        size = shown,
        bold = b == true,
        italic = i == true,
        underline = u == true || link,
        strike = strike == true,
        argb = c,
        font = font,
        baseline = base,
        spacing = spc ?: 0f,
        highlight = highlight,
        shadow = shadow,
      )
    }
  }

  /** "+mn-lt" and friends: the theme's font; a script's own when it has one. */
  fun resolveFont(name: String, ctx: Ctx): String {
    if (!name.startsWith("+")) return name
    return ctx.theme.fonts[name].orEmpty()
  }

  // ---- tables ----

  private fun table(tbl: Element, box: Box, ctx: Ctx): El {
    val pr = tbl.child("tblPr")
    val cols = tbl.child("tblGrid")?.children("gridCol")?.map { (it.long("w") ?: 0) / EMU }.orEmpty()
    val styleId = pr?.child("tableStyleId")?.text?.trim()
    // A table names its style; one the file doesn't keep is shown in PowerPoint's default.
    val style = pr?.child("tableStyle") ?: styleId?.let { tableStyles[it] ?: tableStyles[MEDIUM_2_ID] }
    val firstRow = pr?.flag("firstRow") == true
    val lastRow = pr?.flag("lastRow") == true
    val firstCol = pr?.flag("firstCol") == true
    val lastCol = pr?.flag("lastCol") == true
    val bandRow = pr?.flag("bandRow") == true
    val bandCol = pr?.flag("bandCol") == true
    val trs = tbl.children("tr")
    val nr = trs.size
    val nc = cols.size
    val rows =
      trs.mapIndexed { r, tr ->
        val tcs = tr.children("tc")
        val cells =
          tcs.mapIndexed { c, tc ->
            // The style's parts that cover this cell, weakest first.
            val parts = ArrayList<Pair<Element, IntArray>>() // part, region (r0, c0, r1, c1)
            fun add(name: String, r0: Int, c0: Int, r1: Int, c1: Int) {
              style?.child(name)?.let { parts += it to intArrayOf(r0, c0, r1, c1) }
            }
            add("wholeTbl", 0, 0, nr - 1, nc - 1)
            val bodyR0 = if (firstRow) 1 else 0
            val bodyR1 = if (lastRow) nr - 2 else nr - 1
            val bodyC0 = if (firstCol) 1 else 0
            val bodyC1 = if (lastCol) nc - 2 else nc - 1
            if (bandCol && c in bodyC0..bodyC1) add(if ((c - bodyC0) % 2 == 0) "band1V" else "band2V", 0, c, nr - 1, c)
            if (bandRow && r in bodyR0..bodyR1) add(if ((r - bodyR0) % 2 == 0) "band1H" else "band2H", r, 0, r, nc - 1)
            if (lastCol && c == nc - 1) add("lastCol", 0, c, nr - 1, c)
            if (firstCol && c == 0) add("firstCol", 0, 0, nr - 1, 0)
            if (lastRow && r == nr - 1) add("lastRow", r, 0, r, nc - 1)
            if (firstRow && r == 0) add("firstRow", 0, 0, 0, nc - 1)
            if (firstRow && lastCol && r == 0 && c == nc - 1) add("neCell", r, c, r, c)
            if (firstRow && firstCol && r == 0 && c == 0) add("nwCell", r, c, r, c)
            if (lastRow && lastCol && r == nr - 1 && c == nc - 1) add("seCell", r, c, r, c)
            if (lastRow && firstCol && r == nr - 1 && c == 0) add("swCell", r, c, r, c)
            var fill: Fill = Fill.None
            val borders = arrayOfNulls<Line?>(4)
            val bordersSet = BooleanArray(4)
            var txStyle: Element? = null
            val span = tc.int("gridSpan") ?: 1
            val rowSpan = tc.int("rowSpan") ?: 1
            for ((part, reg) in parts) {
              part.child("tcTxStyle")?.let { txStyle = it }
              val ts = part.child("tcStyle") ?: continue
              ts.child("fill")?.let { f -> f.kids().firstOrNull()?.let { k -> fill(k, ctx, null)?.let { fill = it } } }
              ts.child("fillRef")?.let { fr -> fill = styleFillRef(fr, ctx) }
              val bdr = ts.child("tcBdr") ?: continue
              val names = arrayOf(
                if (c == reg[1]) "left" else "insideV",
                if (r == reg[0]) "top" else "insideH",
                if (c + span - 1 >= reg[3]) "right" else "insideV",
                if (r + rowSpan - 1 >= reg[2]) "bottom" else "insideH",
              )
              for (i in 0 until 4) {
                val side = bdr.child(names[i]) ?: continue
                val ln = side.child("ln")
                val lnRef = side.child("lnRef")
                borders[i] =
                  when {
                    ln != null -> line(listOf(ln), null, ctx)
                    lnRef != null -> line(emptyList(), side.ownerDocument.createElementNS(null, "style").also { s -> s.appendChild(lnRef.cloneNode(true)) }, ctx)
                    else -> null
                  }
                bordersSet[i] = true
              }
            }
            val tcPr = tc.child("tcPr")
            tcPr?.kids()?.firstOrNull { it.local in FILLS }?.let { f -> fill = fill(f, ctx, null) ?: fill }
            val own = arrayOf("lnL", "lnT", "lnR", "lnB")
            for (i in 0 until 4) {
              val ln = tcPr?.child(own[i]) ?: continue
              val base = borders[i]
              borders[i] = line(listOf(ln), null, ctx) ?: if (ln.child("noFill") != null) null else base?.let { b -> ln.long("w")?.let { b.copy(width = it / EMU) } ?: b }
            }
            val text = cellText(tc.child("txBody"), txStyle, ctx)?.let { t ->
              TextBody(
                insetL = (tcPr?.long("marL") ?: 91440) / EMU,
                insetT = (tcPr?.long("marT") ?: 45720) / EMU,
                insetR = (tcPr?.long("marR") ?: 91440) / EMU,
                insetB = (tcPr?.long("marB") ?: 45720) / EMU,
                anchor = when (tcPr?.attr("anchor")) { "ctr" -> 1; "b" -> 2; else -> 0 },
                anchorCenter = false,
                wrap = true,
                vert = when (tcPr?.attr("vert")) { "vert", "eaVert" -> 90; "vert270" -> 270; else -> 0 },
                columns = 1,
                paragraphs = t.paragraphs,
              )
            }
            TableCell(text, fill, borders[0], borders[1], borders[2], borders[3], span, rowSpan, covered = tc.flag("hMerge") == true || tc.flag("vMerge") == true)
          }
        TableRow((tr.long("h") ?: 0) / EMU, cells)
      }
    return TableEl(box, cols, rows)
  }

  private fun styleFillRef(ref: Element, ctx: Ctx): Fill {
    val idx = ref.int("idx") ?: 0
    val color = ctx.scheme.colorIn(ref)
    if (idx == 0) return Fill.None
    return ctx.theme.fillStyles.getOrNull(idx - 1)?.let { fill(it, ctx, color) } ?: color?.let { Fill.Solid(it) } ?: Fill.None
  }

  companion object {
    val FILLS = setOf("noFill", "solidFill", "gradFill", "blipFill", "pattFill", "grpFill")

    val DEFAULT_MAP =
      mapOf(
        "bg1" to "lt1", "tx1" to "dk1", "bg2" to "lt2", "tx2" to "dk2",
        "accent1" to "accent1", "accent2" to "accent2", "accent3" to "accent3", "accent4" to "accent4", "accent5" to "accent5", "accent6" to "accent6",
        "hlink" to "hlink", "folHlink" to "folHlink",
      )

    val DASHES =
      mapOf(
        "solid" to null,
        "dot" to floatArrayOf(1f, 3f),
        "dash" to floatArrayOf(4f, 3f),
        "lgDash" to floatArrayOf(8f, 3f),
        "dashDot" to floatArrayOf(4f, 3f, 1f, 3f),
        "lgDashDot" to floatArrayOf(8f, 3f, 1f, 3f),
        "lgDashDotDot" to floatArrayOf(8f, 3f, 1f, 3f, 1f, 3f),
        "sysDash" to floatArrayOf(3f, 1f),
        "sysDot" to floatArrayOf(1f, 1f),
        "sysDashDot" to floatArrayOf(3f, 1f, 1f, 1f),
        "sysDashDotDot" to floatArrayOf(3f, 1f, 1f, 1f, 1f, 1f),
      )

    const val MEDIUM_2_ID = "{5C22544A-7EE6-4342-B048-85BDC9FD1C3A}"

    /** PowerPoint's default table style, for a table that names none the file keeps. */
    const val MEDIUM_STYLE_2 =
      """<a:tblStyleLst xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"><a:tblStyle styleId="{5C22544A-7EE6-4342-B048-85BDC9FD1C3A}"><a:wholeTbl><a:tcTxStyle><a:schemeClr val="dk1"/></a:tcTxStyle><a:tcStyle><a:tcBdr><a:left><a:ln w="12700"><a:solidFill><a:schemeClr val="lt1"/></a:solidFill></a:ln></a:left><a:right><a:ln w="12700"><a:solidFill><a:schemeClr val="lt1"/></a:solidFill></a:ln></a:right><a:top><a:ln w="12700"><a:solidFill><a:schemeClr val="lt1"/></a:solidFill></a:ln></a:top><a:bottom><a:ln w="12700"><a:solidFill><a:schemeClr val="lt1"/></a:solidFill></a:ln></a:bottom><a:insideH><a:ln w="12700"><a:solidFill><a:schemeClr val="lt1"/></a:solidFill></a:ln></a:insideH><a:insideV><a:ln w="12700"><a:solidFill><a:schemeClr val="lt1"/></a:solidFill></a:ln></a:insideV></a:tcBdr><a:fill><a:solidFill><a:schemeClr val="accent1"><a:tint val="20000"/></a:schemeClr></a:solidFill></a:fill></a:tcStyle></a:wholeTbl><a:band1H><a:tcStyle><a:tcBdr/><a:fill><a:solidFill><a:schemeClr val="accent1"><a:tint val="40000"/></a:schemeClr></a:solidFill></a:fill></a:tcStyle></a:band1H><a:band1V><a:tcStyle><a:tcBdr/><a:fill><a:solidFill><a:schemeClr val="accent1"><a:tint val="40000"/></a:schemeClr></a:solidFill></a:fill></a:tcStyle></a:band1V><a:lastCol><a:tcTxStyle b="on"><a:schemeClr val="lt1"/></a:tcTxStyle><a:tcStyle><a:tcBdr/><a:fill><a:solidFill><a:schemeClr val="accent1"/></a:solidFill></a:fill></a:tcStyle></a:lastCol><a:firstCol><a:tcTxStyle b="on"><a:schemeClr val="lt1"/></a:tcTxStyle><a:tcStyle><a:tcBdr/><a:fill><a:solidFill><a:schemeClr val="accent1"/></a:solidFill></a:fill></a:tcStyle></a:firstCol><a:lastRow><a:tcTxStyle b="on"><a:schemeClr val="lt1"/></a:tcTxStyle><a:tcStyle><a:tcBdr><a:top><a:ln w="38100"><a:solidFill><a:schemeClr val="lt1"/></a:solidFill></a:ln></a:top></a:tcBdr><a:fill><a:solidFill><a:schemeClr val="accent1"/></a:solidFill></a:fill></a:tcStyle></a:lastRow><a:firstRow><a:tcTxStyle b="on"><a:schemeClr val="lt1"/></a:tcTxStyle><a:tcStyle><a:tcBdr><a:bottom><a:ln w="38100"><a:solidFill><a:schemeClr val="lt1"/></a:solidFill></a:ln></a:bottom></a:tcBdr><a:fill><a:solidFill><a:schemeClr val="accent1"/></a:solidFill></a:fill></a:tcStyle></a:firstRow></a:tblStyle></a:tblStyleLst>"""
  }
}

private inline fun <T, R> List<T>.lastNotNullOrNull(f: (T) -> R?): R? {
  for (i in indices.reversed()) f(this[i])?.let { return it }
  return null
}
