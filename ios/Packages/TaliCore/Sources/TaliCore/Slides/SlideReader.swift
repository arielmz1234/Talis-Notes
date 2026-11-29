import Foundation

extension PPT {
  public enum ReadError: Error { case notPresentation, missing(String) }

  /// Reads a PowerPoint file (.pptx) into a [Deck] (Android's `PptxReader.kt`, ported line for line;
  /// keep them in step): every slide with its background, its master's and layout's own pictures and
  /// shapes under its own, each placeholder taking what it doesn't say itself from its layout and
  /// master, colours through the slide's colour map, text styles level by level, charts from the
  /// numbers kept in the file, SmartArt from the drawing PowerPoint saves beside it.
  public static func read(_ data: Data) throws -> Deck {
    let pkg = try Package(data: data)
    return try Reader(pkg).read()
  }

  static let emu = 12700.0

  final class Theme: @unchecked Sendable {
    let colors: [String: UInt32]
    let fonts: [String: String]
    let fillStyles: [Node], lineStyles: [Node], bgFillStyles: [Node], effectStyles: [Node]

    init(colors: [String: UInt32], fonts: [String: String], fillStyles: [Node], lineStyles: [Node], bgFillStyles: [Node], effectStyles: [Node]) {
      self.colors = colors
      self.fonts = fonts
      self.fillStyles = fillStyles
      self.lineStyles = lineStyles
      self.bgFillStyles = bgFillStyles
      self.effectStyles = effectStyles
    }

    static let empty = Theme(colors: [:], fonts: [:], fillStyles: [], lineStyles: [], bgFillStyles: [], effectStyles: [])
  }

  final class Master {
    let path: String, root: Node, theme: Theme, themePath: String, clrMap: [String: String]
    var txStyles: Node? { root.child("txStyles") }
    var tree: Node? { root.at("cSld", "spTree") }

    init(path: String, root: Node, theme: Theme, themePath: String, clrMap: [String: String]) {
      self.path = path
      self.root = root
      self.theme = theme
      self.themePath = themePath
      self.clrMap = clrMap
    }
  }

  final class Layout {
    let path: String, root: Node, master: Master
    var tree: Node? { root.at("cSld", "spTree") }

    init(path: String, root: Node, master: Master) {
      self.path = path
      self.root = root
      self.master = master
    }
  }

  /// Where a placeholder is: its kind and number.
  struct Ph {
    let type: String
    let idx: String?
    var group: String {
      switch type {
      case "title", "ctrTitle": "title"
      case "dt", "ftr", "sldNum", "hdr": type
      default: "body"
      }
    }
  }

  /// Maps a group's child coordinates (EMU) to the slide (points): x' = ox + x·sx. Negative scales flip.
  struct Xform {
    var ox: Double, oy: Double, sx: Double, sy: Double
    static let root = Xform(ox: 0, oy: 0, sx: 1 / emu, sy: 1 / emu)

    func box(_ off: Node?, _ ext: Node?, _ rot: Double, _ flipH: Bool, _ flipV: Bool) -> Box {
      let x = Double(off?.long("x") ?? 0), y = Double(off?.long("y") ?? 0)
      let w = Double(ext?.long("cx") ?? 0), h = Double(ext?.long("cy") ?? 0)
      let x1 = ox + x * sx, x2 = ox + (x + w) * sx
      let y1 = oy + y * sy, y2 = oy + (y + h) * sy
      let mirrored = (sx < 0) != (sy < 0)
      return Box(x: min(x1, x2), y: min(y1, y2), w: abs(x2 - x1), h: abs(y2 - y1), rot: mirrored ? -rot : rot, flipH: flipH != (sx < 0), flipV: flipV != (sy < 0))
    }
  }

  /// What a shape needs to be read: the part it lives in (its pictures), colours, the slide's layout and master.
  struct Ctx {
    let part: String
    let scheme: ColorScheme
    let master: Master
    let layout: Layout?
    let slideNumber: Int
    let fromSlide: Bool
    var groupFill: Node?
    var theme: Theme { master.theme }

    func at(_ part: String, _ fromSlide: Bool) -> Ctx {
      Ctx(part: part, scheme: scheme, master: master, layout: layout, slideNumber: slideNumber, fromSlide: fromSlide, groupFill: groupFill)
    }

    func withGroupFill(_ e: Node?) -> Ctx {
      var c = self
      c.groupFill = e ?? groupFill
      return c
    }
  }

  static let fills: Set<String> = ["noFill", "solidFill", "gradFill", "blipFill", "pattFill", "grpFill"]

  static let defaultMap: [String: String] = [
    "bg1": "lt1", "tx1": "dk1", "bg2": "lt2", "tx2": "dk2", "accent1": "accent1", "accent2": "accent2", "accent3": "accent3",
    "accent4": "accent4", "accent5": "accent5", "accent6": "accent6", "hlink": "hlink", "folHlink": "folHlink",
  ]

  static let dashes: [String: [Double]] = [
    "dot": [1, 3], "dash": [4, 3], "lgDash": [8, 3], "dashDot": [4, 3, 1, 3], "lgDashDot": [8, 3, 1, 3], "lgDashDotDot": [8, 3, 1, 3, 1, 3],
    "sysDash": [3, 1], "sysDot": [1, 1], "sysDashDot": [3, 1, 1, 1], "sysDashDotDot": [3, 1, 1, 1, 1, 1],
  ]

  static let medium2Id = "{5C22544A-7EE6-4342-B048-85BDC9FD1C3A}"

  /// PowerPoint's default table style, for a table that names one the file doesn't keep.
  static let medium2 =
    #"<a:tblStyleLst xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"><a:tblStyle styleId="{5C22544A-7EE6-4342-B048-85BDC9FD1C3A}"><a:wholeTbl><a:tcTxStyle><a:schemeClr val="dk1"/></a:tcTxStyle><a:tcStyle><a:tcBdr><a:left><a:ln w="12700"><a:solidFill><a:schemeClr val="lt1"/></a:solidFill></a:ln></a:left><a:right><a:ln w="12700"><a:solidFill><a:schemeClr val="lt1"/></a:solidFill></a:ln></a:right><a:top><a:ln w="12700"><a:solidFill><a:schemeClr val="lt1"/></a:solidFill></a:ln></a:top><a:bottom><a:ln w="12700"><a:solidFill><a:schemeClr val="lt1"/></a:solidFill></a:ln></a:bottom><a:insideH><a:ln w="12700"><a:solidFill><a:schemeClr val="lt1"/></a:solidFill></a:ln></a:insideH><a:insideV><a:ln w="12700"><a:solidFill><a:schemeClr val="lt1"/></a:solidFill></a:ln></a:insideV></a:tcBdr><a:fill><a:solidFill><a:schemeClr val="accent1"><a:tint val="20000"/></a:schemeClr></a:solidFill></a:fill></a:tcStyle></a:wholeTbl><a:band1H><a:tcStyle><a:tcBdr/><a:fill><a:solidFill><a:schemeClr val="accent1"><a:tint val="40000"/></a:schemeClr></a:solidFill></a:fill></a:tcStyle></a:band1H><a:band1V><a:tcStyle><a:tcBdr/><a:fill><a:solidFill><a:schemeClr val="accent1"><a:tint val="40000"/></a:schemeClr></a:solidFill></a:fill></a:tcStyle></a:band1V><a:lastCol><a:tcTxStyle b="on"><a:schemeClr val="lt1"/></a:tcTxStyle><a:tcStyle><a:tcBdr/><a:fill><a:solidFill><a:schemeClr val="accent1"/></a:solidFill></a:fill></a:tcStyle></a:lastCol><a:firstCol><a:tcTxStyle b="on"><a:schemeClr val="lt1"/></a:tcTxStyle><a:tcStyle><a:tcBdr/><a:fill><a:solidFill><a:schemeClr val="accent1"/></a:solidFill></a:fill></a:tcStyle></a:firstCol><a:lastRow><a:tcTxStyle b="on"><a:schemeClr val="lt1"/></a:tcTxStyle><a:tcStyle><a:tcBdr><a:top><a:ln w="38100"><a:solidFill><a:schemeClr val="lt1"/></a:solidFill></a:ln></a:top></a:tcBdr><a:fill><a:solidFill><a:schemeClr val="accent1"/></a:solidFill></a:fill></a:tcStyle></a:lastRow><a:firstRow><a:tcTxStyle b="on"><a:schemeClr val="lt1"/></a:tcTxStyle><a:tcStyle><a:tcBdr><a:bottom><a:ln w="38100"><a:solidFill><a:schemeClr val="lt1"/></a:solidFill></a:ln></a:bottom></a:tcBdr><a:fill><a:solidFill><a:schemeClr val="accent1"/></a:solidFill></a:fill></a:tcStyle></a:firstRow></a:tblStyle></a:tblStyleLst>"#

  final class Reader {
    let pkg: Package
    private var themes: [String: Theme] = [:]
    private var masters: [String: Master] = [:]
    private var layouts: [String: Layout] = [:]
    private var presPath = "ppt/presentation.xml"
    private var defaultTextStyle: Node?
    private var tableStyles: [String: Node] = [:]

    init(_ pkg: Package) { self.pkg = pkg }

    func read() throws -> Deck {
      presPath = pkg.relOfType("", "/officeDocument")?.target ?? "ppt/presentation.xml"
      guard let pres = pkg.xml(presPath), pres.name == "presentation" else { throw ReadError.notPresentation }
      let size = pres.child("sldSz")
      let w = Double(size?.long("cx") ?? 9_144_000) / emu
      let h = Double(size?.long("cy") ?? 6_858_000) / emu
      defaultTextStyle = pres.child("defaultTextStyle")
      readTableStyles()
      let rels = pkg.rels(presPath)
      let paths = pres.child("sldIdLst")?.all("sldId").compactMap { $0.rel("id").flatMap { rels[$0]?.target } } ?? []
      // A slide that can't be read is kept as a blank one, so the others keep their numbers.
      let slides = paths.enumerated().map { i, p in (try? slide(p, i + 1)) ?? Slide(number: i + 1, background: .solid(0xFFFF_FFFF), elements: []) }
      let pkg = self.pkg
      return Deck(width: w, height: h, slides: slides) { pkg.bytes($0) }
    }

    // MARK: parts

    private func theme(_ path: String) -> Theme {
      if let t = themes[path] { return t }
      let root = pkg.xml(path)
      let elements = root?.child("themeElements")
      var colors: [String: UInt32] = [:]
      let plain = ColorScheme(theme: [:], map: [:])
      for c in elements?.child("clrScheme")?.children ?? [] {
        if let v = c.children.lazy.compactMap({ plain.color($0) }).first { colors[c.name] = v }
      }
      var fonts: [String: String] = [:]
      if let fs = elements?.child("fontScheme") {
        for (tag, key) in [("majorFont", "mj"), ("minorFont", "mn")] {
          guard let f = fs.child(tag) else { continue }
          fonts["+\(key)-lt"] = f.child("latin")?.attr("typeface") ?? ""
          fonts["+\(key)-ea"] = f.child("ea")?.attr("typeface") ?? ""
          fonts["+\(key)-cs"] = f.child("cs")?.attr("typeface") ?? ""
          // A script's own font (Hebrew, Arabic), when the theme names one.
          for s in f.all("font") { fonts["+\(key)-\(s.attr("script") ?? "")"] = s.attr("typeface") ?? "" }
        }
      }
      let fmt = elements?.child("fmtScheme")
      let t = Theme(
        colors: colors, fonts: fonts, fillStyles: fmt?.child("fillStyleLst")?.children ?? [], lineStyles: fmt?.child("lnStyleLst")?.children ?? [],
        bgFillStyles: fmt?.child("bgFillStyleLst")?.children ?? [], effectStyles: fmt?.child("effectStyleLst")?.children ?? [])
      themes[path] = t
      return t
    }

    private func master(_ path: String) throws -> Master {
      if let m = masters[path] { return m }
      guard let root = pkg.xml(path) else { throw ReadError.missing(path) }
      let themePath = pkg.relOfType(path, "/theme")?.target
      let m = Master(path: path, root: root, theme: themePath.map(theme) ?? .empty, themePath: themePath ?? "", clrMap: root.child("clrMap")?.attributes ?? defaultMap)
      masters[path] = m
      return m
    }

    private func layout(_ path: String) throws -> Layout {
      if let l = layouts[path] { return l }
      guard let root = pkg.xml(path) else { throw ReadError.missing(path) }
      guard let masterPath = pkg.relOfType(path, "/slideMaster")?.target else { throw ReadError.missing("master") }
      let l = Layout(path: path, root: root, master: try master(masterPath))
      layouts[path] = l
      return l
    }

    private func readTableStyles() {
      let path = pkg.relOfType(presPath, "/tableStyles")?.target ?? "ppt/tableStyles.xml"
      var out: [String: Node] = [:]
      for s in PPT.parse(Data(medium2.utf8))?.all("tblStyle") ?? [] { out[s.attr("styleId") ?? ""] = s }
      for s in pkg.xml(path)?.all("tblStyle") ?? [] { out[s.attr("styleId") ?? ""] = s }
      tableStyles = out
    }

    // MARK: a slide

    func image(_ ctx: Ctx, _ id: String?) -> String? {
      guard let id, let r = pkg.rels(ctx.part)[id], !r.external else { return nil }
      return r.target
    }

    private func slide(_ path: String, _ number: Int) throws -> Slide {
      guard let root = pkg.xml(path) else { throw ReadError.missing(path) }
      guard let layoutPath = pkg.relOfType(path, "/slideLayout")?.target, let lay = try? self.layout(layoutPath) else { throw ReadError.missing("layout") }
      let layout = lay
      let master = layout.master
      // The slide's colour map: the master's, changed by the layout's and then the slide's overrides.
      var map = master.clrMap
      if let o = layout.root.at("clrMapOvr", "overrideClrMapping")?.attributes { map.merge(o) { _, n in n } }
      if let o = root.at("clrMapOvr", "overrideClrMapping")?.attributes { map.merge(o) { _, n in n } }
      let scheme = ColorScheme(theme: master.theme.colors, map: map)
      let ctx = Ctx(part: path, scheme: scheme, master: master, layout: layout, slideNumber: number, fromSlide: true)
      let bg = background(root, path, ctx) ?? background(layout.root, layout.path, ctx) ?? background(master.root, master.path, ctx) ?? .solid(0xFFFF_FFFF)
      var els: [El] = []
      let showMaster = root.flag("showMasterSp") != false
      if showMaster && layout.root.flag("showMasterSp") != false, let t = master.tree { els += tree(t, .root, ctx.at(master.path, false), skip: true) }
      if showMaster, let t = layout.tree { els += tree(t, .root, ctx.at(layout.path, false), skip: true) }
      if let t = root.at("cSld", "spTree") { els += tree(t, .root, ctx, skip: false) }
      return Slide(number: number, background: bg, elements: els)
    }

    private func background(_ root: Node, _ part: String, _ ctx: Ctx) -> Fill? {
      guard let bg = root.at("cSld", "bg") else { return nil }
      if let pr = bg.child("bgPr") {
        return pr.children.first { fills.contains($0.name) }.flatMap { fill($0, ctx.at(part, ctx.fromSlide), nil) } ?? Fill.none
      }
      if let ref = bg.child("bgRef") {
        let idx = ref.int("idx") ?? 0
        let color = ctx.scheme.colorIn(ref)
        let style = idx >= 1001 ? ctx.theme.bgFillStyles[safe: idx - 1001] : ctx.theme.fillStyles[safe: idx - 1]
        return style.flatMap { fill($0, ctx.at(ctx.master.themePath, false), color) } ?? color.map { .solid($0) }
      }
      return nil
    }

    // MARK: shapes

    private func tree(_ parent: Node, _ xf: Xform, _ ctx: Ctx, skip: Bool) -> [El] {
      parent.resolvedChildren.compactMap { element($0, xf, ctx, skip) }
    }

    private func nvPr(_ e: Node) -> Node? { e.children.first { $0.name.hasPrefix("nv") && $0.name.hasSuffix("Pr") } }
    private func phOf(_ e: Node) -> Ph? { nvPr(e)?.at("nvPr", "ph").map { Ph(type: $0.attr("type") ?? "body", idx: $0.attr("idx")) } }
    private func hidden(_ e: Node) -> Bool { nvPr(e)?.child("cNvPr")?.flag("hidden") == true }

    private func element(_ e: Node, _ xf: Xform, _ ctx: Ctx, _ skip: Bool) -> El? {
      guard ["sp", "cxnSp", "pic", "grpSp", "graphicFrame"].contains(e.name), !hidden(e) else { return nil }
      let ph = phOf(e)
      if ph != nil && skip { return nil }
      switch e.name {
      case "sp", "cxnSp": return shape(e, xf, ctx, ph)
      case "pic": return picture(e, xf, ctx, ph)
      case "grpSp": return group(e, xf, ctx)
      default: return frame(e, xf, ctx, ph)
      }
    }

    /// The placeholders this one takes from: its layout's, then its master's.
    private func inherited(_ ph: Ph?, _ ctx: Ctx) -> [Node] {
      guard let ph, ctx.fromSlide, let layout = ctx.layout else { return [] }
      let fromLayout = findPh(layout.tree, ph, byIdx: true)
      let masterPh = fromLayout.flatMap(phOf) ?? ph
      let fromMaster = findPh(ctx.master.tree, masterPh, byIdx: false)
      return [fromLayout, fromMaster].compactMap { $0 }
    }

    /// The part an element was read from: the slide's, its layout's or its master's.
    private func partOf(_ e: Node, _ ctx: Ctx) -> String {
      if let l = ctx.layout, e.document == l.root.document { return l.path }
      if e.document == ctx.master.root.document { return ctx.master.path }
      return ctx.part
    }

    private func findPh(_ tree: Node?, _ ph: Ph, byIdx: Bool) -> Node? {
      guard let tree else { return nil }
      let all = tree.resolvedChildren.filter { phOf($0) != nil }
      if byIdx, let idx = ph.idx, ph.group != "title", let hit = all.first(where: { phOf($0)?.idx == idx }) { return hit }
      if let hit = all.first(where: { phOf($0)?.type == ph.type }) { return hit }
      return all.first { phOf($0)?.group == ph.group }
    }

    private func xfrmOf(_ e: Node) -> Node? { (e.child("spPr") ?? e.child("grpSpPr"))?.child("xfrm") ?? e.child("xfrm") }

    private func boxOf(_ e: Node, _ chain: [Node], _ xf: Xform) -> Box? {
      guard let x = ([e] + chain).lazy.compactMap({ el in self.xfrmOf(el).flatMap { $0.child("off") != nil || $0.child("ext") != nil ? $0 : nil } }).first else { return nil }
      return xf.box(x.child("off"), x.child("ext"), Double(x.long("rot") ?? 0) / 60000, x.flag("flipH") == true, x.flag("flipV") == true)
    }

    private func shape(_ e: Node, _ xf: Xform, _ ctx: Ctx, _ ph: Ph?) -> El? {
      let chain = inherited(ph, ctx)
      guard let box = boxOf(e, chain, xf) else { return nil }
      let sps = ([e] + chain).compactMap { $0.child("spPr") }
      // A placeholder takes its layout's shape style when it has none of its own.
      let style = ([e] + chain).lazy.compactMap { $0.child("style") }.first
      let geom = geometry(sps, box)
      let ownFill = sps.lazy.compactMap { sp in sp.children.first { fills.contains($0.name) } }.first
      let f: Fill
      if let ownFill {
        // A fill from the layout's or master's placeholder finds its picture in that part.
        f = fill(ownFill, ctx.at(partOf(ownFill, ctx), ctx.fromSlide), nil) ?? .none
      } else if let style {
        f = styleFill(style, ctx)
      } else {
        f = .none
      }
      let ln = line(sps.compactMap { $0.child("ln") }.reversed(), style, ctx)
      let sh = shadow(sps.lazy.compactMap { $0.child("effectLst") }.first, style, ctx)
      // SmartArt shapes keep their text in a box of its own, turned by the shape's turn and its own.
      let textBox = e.child("txXfrm").map { xf.box($0.child("off"), $0.child("ext"), box.rot + Double($0.long("rot") ?? 0) / 60000, false, false) }
      let text = textBody(e.child("txBody"), chain, ph, style, ctx, nil)
      let fx = effects(sps.lazy.compactMap { $0.child("effectLst") }.first, style, ctx)
      return .shape(Shape(box: box, paths: geom.paths, fill: f, line: ln, text: text, shadow: sh, textRect: geom.textRect, textBox: textBox, effects: fx))
    }

    private func geometry(_ sps: [Node], _ box: Box) -> Geometry {
      for sp in sps {
        if let pg = sp.child("prstGeom") {
          return Geometries.preset(pg.attr("prst") ?? "rect", box.w, box.h, adj: pg.child("avLst")?.all("gd") ?? []) ?? Geometries.rect(box.w, box.h)
        }
        if let c = sp.child("custGeom") { return Geometries.custom(c, box.w, box.h) }
      }
      return Geometries.rect(box.w, box.h)
    }

    private func picture(_ e: Node, _ xf: Xform, _ ctx: Ctx, _ ph: Ph?) -> El? {
      let chain = inherited(ph, ctx)
      guard let box = boxOf(e, chain, xf), let blipFill = e.child("blipFill"), let blip = blipFill.child("blip"), let img = image(ctx, blip.rel("embed")) else { return nil }
      let sp = e.child("spPr")
      var clip: [GeoPath]?
      if let s = sp, let prst = s.child("prstGeom")?.attr("prst"), prst != "rect" { clip = geometry([s], box).paths }
      if clip == nil, let c = sp?.child("custGeom") { clip = Geometries.custom(c, box.w, box.h).paths }
      let ln = line(sp?.child("ln").map { [$0] } ?? [], e.child("style"), ctx)
      let alpha = Double(blip.child("alphaModFix")?.long("amt") ?? 100_000) / 100_000
      return .picture(Picture(box: box, image: img, crop: crop(blipFill.child("srcRect")), clip: clip, line: ln, alpha: alpha, recolor: recolor(blip, ctx), shadow: shadow(sp?.child("effectLst"), e.child("style"), ctx), effects: effects(sp?.child("effectLst"), e.child("style"), ctx)))
    }

    private func crop(_ r: Node?) -> Crop {
      guard let r else { return Crop() }
      return Crop(l: Double(r.long("l") ?? 0) / 100_000, t: Double(r.long("t") ?? 0) / 100_000, r: Double(r.long("r") ?? 0) / 100_000, b: Double(r.long("b") ?? 0) / 100_000)
    }

    private func group(_ e: Node, _ xf: Xform, _ ctx: Ctx) -> El? {
      let x = e.child("grpSpPr")?.child("xfrm")
      let box = boxOf(e, [], xf) ?? Box(x: 0, y: 0, w: 0, h: 0)
      let off = x?.child("off"), ext = x?.child("ext"), chOff = x?.child("chOff"), chExt = x?.child("chExt")
      func k(_ a: Int64?, _ b: Int64?) -> Double {
        let num = Double(a ?? 1)
        let den = Double(b ?? a ?? 1)
        return den == 0 ? num : num / den
      }
      let kx = k(ext?.long("cx"), chExt?.long("cx") ?? ext?.long("cx"))
      let ky = k(ext?.long("cy"), chExt?.long("cy") ?? ext?.long("cy"))
      let ox = Double(off?.long("x") ?? 0), oy = Double(off?.long("y") ?? 0)
      let cx = Double(chOff?.long("x") ?? 0), cy = Double(chOff?.long("y") ?? 0)
      var child = Xform(ox: xf.ox + xf.sx * (ox - cx * kx), oy: xf.oy + xf.sy * (oy - cy * ky), sx: xf.sx * kx, sy: xf.sy * ky)
      // A flipped group mirrors its children about its own middle.
      if x?.flag("flipH") == true { child = Xform(ox: 2 * box.cx - child.ox, oy: child.oy, sx: -child.sx, sy: child.sy) }
      if x?.flag("flipV") == true { child = Xform(ox: child.ox, oy: 2 * box.cy - child.oy, sx: child.sx, sy: -child.sy) }
      let gFill = e.child("grpSpPr")?.children.first { fills.contains($0.name) }
      var b = box
      b.flipH = false
      b.flipV = false
      return .group(b, tree(e, child, ctx.withGroupFill(gFill), skip: false))
    }

    private func frame(_ e: Node, _ xf: Xform, _ ctx: Ctx, _ ph: Ph?) -> El? {
      let chain = inherited(ph, ctx)
      guard let box = boxOf(e, chain, xf), let data = e.at("graphic", "graphicData") else { return nil }
      let uri = data.attr("uri") ?? ""
      if uri.hasSuffix("/table") { return data.child("tbl").map { table($0, box, ctx) } }
      if uri.hasSuffix("/chart") {
        guard let id = data.child("chart")?.rel("id"), let path = pkg.rels(ctx.part)[id]?.target, let c = ChartReader(self, path, ctx).read() else { return nil }
        return .chart(box, c)
      }
      if uri.hasSuffix("/diagram") { return smartArt(data, box, ctx) }
      // An embedded object (an equation, a sheet): its picture.
      let pic = data.resolvedChildren.lazy.compactMap { k in k.name == "pic" ? k : k.resolvedChildren.first { $0.name == "pic" } }.first
      guard let p = pic, let blip = p.at("blipFill", "blip"), let img = image(ctx, blip.rel("embed")) else { return nil }
      return .picture(Picture(box: box, image: img, crop: crop(p.at("blipFill", "srcRect")), clip: nil, line: nil, alpha: 1, recolor: recolor(blip, ctx), shadow: nil))
    }

    private func find(_ n: Node, _ name: String) -> Node? {
      if n.name == name { return n }
      for c in n.children { if let hit = find(c, name) { return hit } }
      return nil
    }

    private func smartArt(_ data: Node, _ box: Box, _ ctx: Ctx) -> El? {
      guard let dm = data.child("relIds")?.rel("dm"), let dataPath = pkg.rels(ctx.part)[dm]?.target, let dataRoot = pkg.xml(dataPath) else { return nil }
      // The data part names the drawing PowerPoint laid out.
      guard let relId = find(dataRoot, "dataModelExt")?.attr("relId"), let drawingPath = pkg.rels(ctx.part)[relId]?.target,
        let drawing = pkg.xml(drawingPath), let t = drawing.child("spTree")
      else { return nil }
      let xf = Xform(ox: box.x, oy: box.y, sx: 1 / emu, sy: 1 / emu)
      var b = box
      b.flipH = false
      b.flipV = false
      return .group(b, tree(t, xf, ctx.at(drawingPath, false), skip: false))
    }

    // MARK: fills, lines, effects

    /// A fill element; [ph] is the colour that stands for phClr (theme styles).
    func fill(_ e: Node, _ ctx: Ctx, _ ph: UInt32?) -> Fill? {
      switch e.name {
      case "noFill": return Fill.none
      case "solidFill": return ctx.scheme.colorIn(e, ph).map { .solid($0) } ?? Fill.none
      case "gradFill":
        let stops = (e.child("gsLst")?.all("gs") ?? []).compactMap { gs in ctx.scheme.colorIn(gs, ph).map { Stop(pos: Double(gs.long("pos") ?? 0) / 100_000, argb: $0) } }.sorted { $0.pos < $1.pos }
        if stops.isEmpty { return Fill.none }
        if let path = e.child("path"), path.attr("path") != nil {
          let r = path.child("fillToRect")
          // Insets left out are 0; with no rectangle at all the focus is the middle.
          let d: Int64 = r == nil ? 50000 : 0
          let l = Double(r?.long("l") ?? d) / 100_000, t = Double(r?.long("t") ?? d) / 100_000
          let rr = Double(r?.long("r") ?? d) / 100_000, b = Double(r?.long("b") ?? d) / 100_000
          // The focus is the middle of the rectangle these insets leave; PowerPoint centres one turned inside out.
          let fx = l > 1 - rr + 1e-4 ? 0.5 : (l + 1 - rr) / 2
          let fy = t > 1 - b + 1e-4 ? 0.5 : (t + 1 - b) / 2
          return .gradient(stops: stops, angle: 0, radial: true, focusX: fx, focusY: fy, scaled: false)
        }
        return .gradient(stops: stops, angle: Double(e.child("lin")?.long("ang") ?? 0) / 60000, radial: false, focusX: 0.5, focusY: 0.5, scaled: e.child("lin")?.flag("scaled") == true)
      case "blipFill":
        let blip = e.child("blip")
        guard let img = image(ctx, blip?.rel("embed")) else { return Fill.none }
        return .picture(image: img, crop: crop(e.child("srcRect")), tile: e.child("tile") != nil, alpha: Double(blip?.child("alphaModFix")?.long("amt") ?? 100_000) / 100_000, recolor: blip.flatMap { recolor($0, ctx, ph) })
      case "pattFill":
        let fg = ctx.scheme.colorIn(e.child("fgClr"), ph) ?? 0xFF00_0000
        let bg = ctx.scheme.colorIn(e.child("bgClr"), ph) ?? 0xFFFF_FFFF
        let prst = e.attr("prst") ?? ""
        var share = prst.hasPrefix("dk") ? 0.5 : prst.hasPrefix("lt") ? 0.2 : 0.3
        if prst.hasPrefix("pct"), let v = Double(prst.dropFirst(3)) { share = v / 100 }
        return .pattern(fg: fg, bg: bg, share: share)
      case "grpFill": return ctx.groupFill.flatMap { fill($0, ctx, ph) } ?? Fill.none
      default: return nil
      }
    }

    /// A blip's colour changes. [ph] stands for phClr (theme fills recolour with the style's colour).
    private func recolor(_ blip: Node, _ ctx: Ctx, _ ph: UInt32? = nil) -> Recolor? {
      var r: Recolor?
      for k in blip.children {
        switch k.name {
        case "duotone":
          let cs = k.children.compactMap { ctx.scheme.color($0, ph) }
          if cs.count >= 2 {
            var n = r ?? Recolor()
            n.duoDark = cs[0]
            n.duoLight = cs[1]
            r = n
          }
        case "grayscl":
          var n = r ?? Recolor()
          n.grey = true
          r = n
        case "lum":
          var n = r ?? Recolor()
          n.bright = Double(k.long("bright") ?? 0) / 100_000
          n.contrast = Double(k.long("contrast") ?? 0) / 100_000
          r = n
        default: break
        }
      }
      return r
    }

    private func styleFill(_ style: Node, _ ctx: Ctx) -> Fill {
      guard let ref = style.child("fillRef") else { return .none }
      let idx = ref.int("idx") ?? 0
      if idx == 0 { return .none }
      let color = ctx.scheme.colorIn(ref)
      let st = idx >= 1001 ? ctx.theme.bgFillStyles[safe: idx - 1001] : ctx.theme.fillStyles[safe: idx - 1]
      return st.flatMap { fill($0, ctx.at(ctx.master.themePath, false), color) } ?? color.map { .solid($0) } ?? .none
    }

    /// A line from its sources, most general first, over the style's.
    func line(_ lns: [Node], _ style: Node?, _ ctx: Ctx) -> Line? {
      var width: Double?
      var f: Fill?
      var dash: [Double]?
      var cap = 0, join = 0
      var head: ArrowEnd?, tail: ArrowEnd?
      func apply(_ ln: Node, _ ph: UInt32?) {
        if let w = ln.long("w") { width = Double(w) / emu }
        switch ln.attr("cap") {
        case "rnd": cap = 1
        case "sq": cap = 2
        case "flat": cap = 0
        default: break
        }
        for k in ln.children {
          switch k.name {
          case "noFill", "solidFill", "gradFill", "pattFill":
            let v = fill(k, ctx, ph)
            if let c = v?.color { f = .solid(c) } else { f = v }
          case "prstDash": dash = dashes[k.attr("val") ?? ""]
          case "custDash":
            let d = k.all("ds").flatMap { [Double($0.long("d") ?? 100_000) / 100_000, Double($0.long("sp") ?? 100_000) / 100_000] }
            dash = d.isEmpty ? nil : d
          case "round": join = 0
          case "bevel": join = 1
          case "miter": join = 2
          case "headEnd": head = arrow(k)
          case "tailEnd": tail = arrow(k)
          default: break
          }
        }
      }
      if let ref = style?.child("lnRef") {
        let idx = ref.int("idx") ?? 0
        if idx > 0, let ls = ctx.theme.lineStyles[safe: idx - 1] { apply(ls, ctx.scheme.colorIn(ref)) }
      }
      lns.forEach { apply($0, nil) }
      guard let fl = f, !fl.isNone else { return nil }
      return Line(width: width ?? 0.75, fill: fl, dash: dash, cap: cap, join: join, head: head, tail: tail)
    }

    private func arrow(_ e: Node) -> ArrowEnd? {
      guard let type = e.attr("type"), type != "none" else { return nil }
      func size(_ s: String?) -> Int { s == "sm" ? 0 : s == "lg" ? 2 : 1 }
      return ArrowEnd(kind: type, w: size(e.attr("w")), len: size(e.attr("len")))
    }

    func shadowOf(_ effects: Node, _ ctx: Ctx, _ ph: UInt32? = nil) -> Shadow? {
      guard let sh = effects.child("outerShdw"), let color = ctx.scheme.colorIn(sh, ph) else { return nil }
      let dist = Double(sh.long("dist") ?? 0) / emu
      let dir = Double(sh.long("dir") ?? 0) / 60000 * .pi / 180
      return Shadow(argb: color, blur: Double(sh.long("blurRad") ?? 0) / emu, dx: dist * cos(dir), dy: dist * sin(dir),
                    sx: Double(sh.long("sx") ?? 100_000) / 100_000, sy: Double(sh.long("sy") ?? 100_000) / 100_000,
                    kx: Double(sh.long("kx") ?? 0) / 60000, ky: Double(sh.long("ky") ?? 0) / 60000, align: sh.attr("algn") ?? "b", turns: sh.flag("rotWithShape") ?? true)
    }

    private func shadow(_ effects: Node?, _ style: Node?, _ ctx: Ctx) -> Shadow? {
      var list = effects
      if list == nil, let ref = style?.child("effectRef"), let idx = ref.int("idx"), idx > 0 { list = ctx.theme.effectStyles[safe: idx - 1]?.child("effectLst") }
      guard let list else { return nil }
      return shadowOf(list, ctx, style?.child("effectRef").flatMap { ctx.scheme.colorIn($0) })
    }

    /// Soft edges, glow and reflection from an effect list (the shape's own, else its style's).
    private func effects(_ effects: Node?, _ style: Node?, _ ctx: Ctx) -> Effects? {
      var list = effects
      if list == nil, let ref = style?.child("effectRef"), let idx = ref.int("idx"), idx > 0 { list = ctx.theme.effectStyles[safe: idx - 1]?.child("effectLst") }
      guard let list else { return nil }
      var fx = Effects()
      fx.softEdge = Double(list.child("softEdge")?.long("rad") ?? 0) / emu
      if let g = list.child("glow") {
        let rad = Double(g.long("rad") ?? 0) / emu
        if rad > 0.1, let color = ctx.scheme.colorIn(g, style?.child("effectRef").flatMap { ctx.scheme.colorIn($0) }) { fx.glow = Glow(argb: color, radius: rad) }
      }
      if let r = list.child("reflection") {
        // Only the usual kind: mirrored straight down (PowerPoint's reflection presets).
        let sy = Double(r.long("sy") ?? 100_000) / 100_000
        let dir = Double(r.long("dir") ?? 5_400_000) / 60000
        if sy < 0, abs(dir - 90) <= 1 {
          fx.reflection = Reflection(startAlpha: Double(r.long("stA") ?? 100_000) / 100_000, endAlpha: Double(r.long("endA") ?? 0) / 100_000,
                                     endPos: Double(r.long("endPos") ?? 100_000) / 100_000, dist: Double(r.long("dist") ?? 0) / emu, scaleY: -sy)
        }
      }
      if fx.softEdge <= 0.1, fx.glow == nil, fx.reflection == nil { return nil }
      return fx
    }

    // MARK: text

    /// The list styles a shape's text takes from, most general first, before its own.
    private func baseStyles(_ ph: Ph?, _ chain: [Node], _ ctx: Ctx) -> [Node] {
      let tx = ctx.master.txStyles
      let base: [Node?]
      if ph == nil { base = [defaultTextStyle, tx?.child("otherStyle")] } else if ph!.group == "title" { base = [tx?.child("titleStyle")] } else if ph!.group == "body" { base = [tx?.child("bodyStyle")] } else { base = [defaultTextStyle, tx?.child("otherStyle")] }
      // The master's placeholder, then the layout's.
      return base.compactMap { $0 } + chain.reversed().compactMap { $0.at("txBody", "lstStyle") }
    }

    /// A text body. [chain]: the placeholders it inherits from. [cellText]: a table style's text colour and boldness.
    func textBody(_ tx: Node?, _ chain: [Node], _ ph: Ph?, _ style: Node?, _ ctx: Ctx, _ cellText: Node?, cellDefaults: Bool = false) -> TextBody? {
      guard let tx else { return nil }
      let paras = tx.all("p")
      if paras.isEmpty { return nil }
      // Body properties, inherited attribute by attribute.
      let bodies = chain.reversed().compactMap { $0.at("txBody", "bodyPr") } + [tx.child("bodyPr")].compactMap { $0 }
      func battr(_ n: String) -> String? { bodies.reversed().lazy.compactMap { $0.attr(n) }.first }
      let own = tx.child("bodyPr")
      let autofit: Node? = own?.child("normAutofit") ?? ((own?.child("noAutofit") != nil || own?.child("spAutoFit") != nil) ? nil : bodies.reversed().lazy.compactMap { $0.child("normAutofit") }.first)
      let styles = cellDefaults ? [defaultTextStyle, ctx.master.txStyles?.child("otherStyle")].compactMap { $0 } : baseStyles(ph, chain, ctx)
      let fontRef = style?.child("fontRef")
      let ownList = tx.child("lstStyle")
      var out: [Para] = []
      var counters = [Int](repeating: 0, count: 10)
      var counterKind = [String?](repeating: nil, count: 10)
      for p in paras {
        let pPr = p.child("pPr")
        let lvl = min(max(pPr?.int("lvl") ?? 0, 0), 8)
        let props = PProps(self)
        for s in styles {
          if let d = s.child("defPPr") { props.apply(d, ctx) }
          if let d = s.child("lvl\(lvl + 1)pPr") { props.apply(d, ctx) }
        }
        // The shape style's font colour stands over the master's defaults.
        if let fr = fontRef {
          if let c = ctx.scheme.colorIn(fr) { props.r.color = c }
          switch fr.attr("idx") {
          case "major": props.r.latin = "+mj-lt"
          case "minor": props.r.latin = props.r.latin ?? "+mn-lt"
          default: break
          }
        }
        if let ct = cellText {
          if let b = ct.flag("b") { props.r.b = b }
          if let i = ct.flag("i") { props.r.i = i }
          if let c = ct.children.lazy.compactMap({ k in k.name == "fontRef" ? nil : ctx.scheme.color(k) }).first ?? ctx.scheme.colorIn(ct.child("fontRef")) { props.r.color = c }
        }
        if let s = ownList {
          if let d = s.child("defPPr") { props.apply(d, ctx) }
          if let d = s.child("lvl\(lvl + 1)pPr") { props.apply(d, ctx) }
        }
        if let pPr { props.apply(pPr, ctx) }
        var runs: [Run] = []
        for r in p.resolvedChildren {
          switch r.name {
          case "r", "fld":
            let rp = props.r.copy()
            if let rPr = r.child("rPr") { rp.apply(rPr, ctx) }
            var t = r.child("t")?.allText ?? ""
            if r.name == "fld", r.attr("type")?.hasPrefix("slidenum") == true { t = String(ctx.slideNumber) }
            if !t.isEmpty { runs += rp.runs(t, ctx) }
          case "br":
            let rp = props.r.copy()
            if let rPr = r.child("rPr") { rp.apply(rPr, ctx) }
            runs.append(rp.run("\n", ctx))
          default: break
          }
        }
        let endRp = props.r.copy()
        if let e = p.child("endParaRPr") { endRp.apply(e, ctx) }
        let endRun = endRp.run(" ", ctx)
        // Numbers count paragraphs of the same level and kind, and start again after others.
        for deeper in (lvl + 1)..<10 {
          counters[deeper] = 0
          counterKind[deeper] = nil
        }
        let hasText = runs.contains { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        var bullet: Bullet?
        if hasText {
          switch props.buKind {
          case "char": bullet = props.bulletChar(runs.first ?? endRun, ctx)
          case "auto":
            let scheme = props.buAuto ?? "arabicPeriod"
            if counterKind[lvl] != scheme {
              counters[lvl] = 0
              counterKind[lvl] = scheme
            }
            let n = (props.buStart ?? 1) + counters[lvl]
            counters[lvl] += 1
            bullet = props.bulletText(autoNumber(scheme, n), runs.first ?? endRun, ctx, numbered: true)
          case "blip": bullet = props.bulletText("•", runs.first ?? endRun, ctx, numbered: false)
          default: break
          }
        }
        if props.buKind != "auto" {
          counters[lvl] = 0
          counterKind[lvl] = nil
        }
        let align: Align =
          switch props.algn {
          case "ctr": .center
          case "r": .right
          case "just": .justify
          case "dist", "thaiDist", "justLow": .distributed
          default: .left
          }
        out.append(
          Para(
            align: align, rtl: props.rtl == true, marL: props.marL ?? 0, indent: props.indent ?? 0, lineSpacing: props.lnSpc ?? Spacing(pct: 1),
            spaceBefore: props.spcBef ?? Spacing(pts: 0), spaceAfter: props.spcAft ?? Spacing(pts: 0), bullet: bullet, runs: runs, endSize: endRun.size,
            endFont: endRun.font, tabs: props.tabs ?? [], defaultTab: props.defTab ?? 72))
      }
      func ins(_ n: String, _ d: Int64) -> Double { Double(bodies.reversed().lazy.compactMap { $0.long(n) }.first ?? d) / emu }
      let vert = battr("vert").map { $0 == "vert" || $0 == "eaVert" ? 90 : $0 == "vert270" ? 270 : 0 } ?? 0
      let anchor = battr("anchor").map { $0 == "ctr" ? 1 : $0 == "b" ? 2 : 0 } ?? 0
      return TextBody(
        insetL: ins("lIns", 91440), insetT: ins("tIns", 45720), insetR: ins("rIns", 91440), insetB: ins("bIns", 45720), anchor: anchor,
        anchorCenter: battr("anchorCtr").map { $0 == "1" || $0 == "true" } ?? false, wrap: battr("wrap") != "none", vert: vert,
        columns: min(max(Int(battr("numCol") ?? "") ?? 1, 1), 16), paragraphs: out, upright: battr("upright").map { $0 == "1" || $0 == "true" } ?? false,
        fontScale: Double(autofit?.long("fontScale") ?? 100_000) / 100_000, lineReduction: Double(autofit?.long("lnSpcReduction") ?? 0) / 100_000,
        autofit: autofit != nil && autofit?.attr("fontScale") == nil && autofit?.attr("lnSpcReduction") == nil)
    }

    private func autoNumber(_ scheme: String, _ n: Int) -> String {
      let body: String
      if scheme.hasPrefix("romanUc") { body = roman(n) } else if scheme.hasPrefix("romanLc") { body = roman(n).lowercased() } else if scheme.hasPrefix("alphaUc") { body = alpha(n) } else if scheme.hasPrefix("alphaLc") { body = alpha(n).lowercased() } else if scheme.hasPrefix("hebrew2") { body = hebrew(n) } else if scheme.hasPrefix("arabicAlpha") { body = arabicAlpha(n) } else if scheme.hasPrefix("circleNumDb") || scheme.hasPrefix("circleNumWd") { body = (1...20).contains(n) ? String(UnicodeScalar(0x2460 + n - 1)!) : String(n) } else { body = String(n) }
      if scheme.hasSuffix("ParenBoth") { return "(\(body))" }
      if scheme.hasSuffix("ParenR") { return "\(body))" }
      if scheme.hasSuffix("Period") { return "\(body)." }
      if scheme.hasSuffix("Minus") { return "\(body)-" }
      if scheme.hasSuffix("Comma") { return "\(body)," }
      return body
    }

    private func roman(_ n0: Int) -> String {
      var n = min(max(n0, 1), 3999)
      let v = [1000, 900, 500, 400, 100, 90, 50, 40, 10, 9, 5, 4, 1]
      let s = ["M", "CM", "D", "CD", "C", "XC", "L", "XL", "X", "IX", "V", "IV", "I"]
      var out = ""
      for i in v.indices {
        while n >= v[i] {
          out += s[i]
          n -= v[i]
        }
      }
      return out
    }

    private func alpha(_ n: Int) -> String {
      let letter = Character(UnicodeScalar(UInt8(65 + (n - 1) % 26)))
      return String(repeating: letter, count: (n - 1) / 26 + 1)
    }

    private func hebrew(_ n: Int) -> String {
      let ones = Array("אבגדהוזחט"), tens = Array("יכלמנסעפצ"), hundreds = Array("קרשת")
      var out = ""
      var k = min(max(n, 1), 499)
      if k >= 100 {
        out.append(hundreds[min(k / 100 - 1, 3)])
        k %= 100
      }
      if k == 15 { return out + "טו" }
      if k == 16 { return out + "טז" }
      if k >= 10 {
        out.append(tens[k / 10 - 1])
        k %= 10
      }
      if k > 0 { out.append(ones[k - 1]) }
      return out
    }

    private func arabicAlpha(_ n: Int) -> String {
      let letters = Array("أبتثجحخدذرزسشصضطظعغفقكلمنهوي")
      return String(letters[(n - 1) % letters.count])
    }

    /// "+mn-lt" and friends: the theme's font.
    func resolveFont(_ name: String, _ ctx: Ctx) -> String {
      name.hasPrefix("+") ? (ctx.theme.fonts[name] ?? "") : name
    }

    // MARK: tables

    private func table(_ tbl: Node, _ box: Box, _ ctx: Ctx) -> El {
      let pr = tbl.child("tblPr")
      let cols = (tbl.child("tblGrid")?.all("gridCol") ?? []).map { Double($0.long("w") ?? 0) / emu }
      let styleId = pr?.child("tableStyleId")?.allText.trimmingCharacters(in: .whitespacesAndNewlines)
      // A table names its style; one the file doesn't keep is shown in PowerPoint's default.
      let style = pr?.child("tableStyle") ?? styleId.flatMap { tableStyles[$0] ?? tableStyles[medium2Id] }
      let firstRow = pr?.flag("firstRow") == true, lastRow = pr?.flag("lastRow") == true
      let firstCol = pr?.flag("firstCol") == true, lastCol = pr?.flag("lastCol") == true
      let bandRow = pr?.flag("bandRow") == true, bandCol = pr?.flag("bandCol") == true
      let trs = tbl.all("tr")
      let nr = trs.count, nc = cols.count
      var rows: [TableRow] = []
      for (r, tr) in trs.enumerated() {
        var cells: [TableCell] = []
        for (c, tc) in tr.all("tc").enumerated() {
          // The style's parts that cover this cell, weakest first, with the region each covers.
          var parts: [(Node, [Int])] = []
          func add(_ name: String, _ r0: Int, _ c0: Int, _ r1: Int, _ c1: Int) {
            if let p = style?.child(name) { parts.append((p, [r0, c0, r1, c1])) }
          }
          add("wholeTbl", 0, 0, nr - 1, nc - 1)
          let bodyR0 = firstRow ? 1 : 0, bodyR1 = lastRow ? nr - 2 : nr - 1
          let bodyC0 = firstCol ? 1 : 0, bodyC1 = lastCol ? nc - 2 : nc - 1
          if bandCol && c >= bodyC0 && c <= bodyC1 { add((c - bodyC0) % 2 == 0 ? "band1V" : "band2V", 0, c, nr - 1, c) }
          if bandRow && r >= bodyR0 && r <= bodyR1 { add((r - bodyR0) % 2 == 0 ? "band1H" : "band2H", r, 0, r, nc - 1) }
          if lastCol && c == nc - 1 { add("lastCol", 0, c, nr - 1, c) }
          if firstCol && c == 0 { add("firstCol", 0, 0, nr - 1, 0) }
          if lastRow && r == nr - 1 { add("lastRow", r, 0, r, nc - 1) }
          if firstRow && r == 0 { add("firstRow", 0, 0, 0, nc - 1) }
          if firstRow && lastCol && r == 0 && c == nc - 1 { add("neCell", r, c, r, c) }
          if firstRow && firstCol && r == 0 && c == 0 { add("nwCell", r, c, r, c) }
          if lastRow && lastCol && r == nr - 1 && c == nc - 1 { add("seCell", r, c, r, c) }
          if lastRow && firstCol && r == nr - 1 && c == 0 { add("swCell", r, c, r, c) }
          var f: Fill = .none
          var borders: [Line?] = [nil, nil, nil, nil]
          var txStyle: Node?
          let span = tc.int("gridSpan") ?? 1, rowSpan = tc.int("rowSpan") ?? 1
          for (part, reg) in parts {
            if let t = part.child("tcTxStyle") { txStyle = t }
            guard let ts = part.child("tcStyle") else { continue }
            if let k = ts.child("fill")?.children.first, let v = fill(k, ctx, nil) { f = v }
            if let fr = ts.child("fillRef") {
              let idx = fr.int("idx") ?? 0
              let color = ctx.scheme.colorIn(fr)
              f = idx == 0 ? .none : (ctx.theme.fillStyles[safe: idx - 1].flatMap { fill($0, ctx, color) } ?? color.map { .solid($0) } ?? .none)
            }
            guard let bdr = ts.child("tcBdr") else { continue }
            let names = [c == reg[1] ? "left" : "insideV", r == reg[0] ? "top" : "insideH", c + span - 1 >= reg[3] ? "right" : "insideV", r + rowSpan - 1 >= reg[2] ? "bottom" : "insideH"]
            for i in 0..<4 {
              guard let side = bdr.child(names[i]) else { continue }
              if let ln = side.child("ln") {
                borders[i] = line([ln], nil, ctx)
              } else if let ref = side.child("lnRef") {
                let fake = Node(qualified: "style")
                fake.children = [ref]
                borders[i] = line([], fake, ctx)
              } else {
                borders[i] = nil
              }
            }
          }
          let tcPr = tc.child("tcPr")
          if let k = tcPr?.children.first(where: { fills.contains($0.name) }), let v = fill(k, ctx, nil) { f = v }
          for (i, n) in ["lnL", "lnT", "lnR", "lnB"].enumerated() {
            guard let ln = tcPr?.child(n) else { continue }
            if let own = line([ln], nil, ctx) {
              borders[i] = own
            } else if ln.child("noFill") != nil {
              borders[i] = nil
            } else if var b = borders[i], let w = ln.long("w") {
              b.width = Double(w) / emu
              borders[i] = b
            }
          }
          var text = textBody(tc.child("txBody"), [], nil, nil, ctx, txStyle, cellDefaults: true)
          if var t = text {
            t.insetL = Double(tcPr?.long("marL") ?? 91440) / emu
            t.insetT = Double(tcPr?.long("marT") ?? 45720) / emu
            t.insetR = Double(tcPr?.long("marR") ?? 91440) / emu
            t.insetB = Double(tcPr?.long("marB") ?? 45720) / emu
            t.anchor = tcPr?.attr("anchor") == "ctr" ? 1 : tcPr?.attr("anchor") == "b" ? 2 : 0
            t.anchorCenter = false
            t.wrap = true
            t.vert = tcPr?.attr("vert") == "vert" || tcPr?.attr("vert") == "eaVert" ? 90 : tcPr?.attr("vert") == "vert270" ? 270 : 0
            t.columns = 1
            t.fontScale = 1
            t.lineReduction = 0
            t.autofit = false
            text = t
          }
          cells.append(TableCell(text: text, fill: f, left: borders[0], top: borders[1], right: borders[2], bottom: borders[3], span: span, rowSpan: rowSpan, covered: tc.flag("hMerge") == true || tc.flag("vMerge") == true))
        }
        rows.append(TableRow(height: Double(tr.long("h") ?? 0) / emu, cells: cells))
      }
      return .table(Table(box: box, columns: cols, rows: rows))
    }
  }

  /// Paragraph properties, gathered from the list styles down to the paragraph.
  final class PProps {
    unowned let reader: Reader
    var algn: String?
    var rtl: Bool?
    var marL: Double?, indent: Double?
    var lnSpc: Spacing?, spcBef: Spacing?, spcAft: Spacing?
    var buKind: String?, buChar: String?, buAuto: String?
    var buStart: Int?
    var buFont: String?
    var buClr: UInt32?
    var buSzPct: Double?, buSzPts: Double?
    var defTab: Double?
    var tabs: [Double]?
    var r: RProps

    init(_ reader: Reader) {
      self.reader = reader
      r = RProps(reader)
    }

    func spacing(_ e: Node?) -> Spacing? {
      guard let e else { return nil }
      if let p = e.child("spcPct") { return Spacing(pct: Double(p.long("val") ?? 100_000) / 100_000) }
      if let p = e.child("spcPts") { return Spacing(pts: Double(p.long("val") ?? 0) / 100) }
      return nil
    }

    func apply(_ p: Node, _ ctx: Ctx) {
      if let v = p.attr("algn") { algn = v }
      if let v = p.flag("rtl") { rtl = v }
      if let v = p.long("marL") { marL = Double(v) / emu }
      if let v = p.long("indent") { indent = Double(v) / emu }
      if let v = p.long("defTabSz") { defTab = Double(v) / emu }
      if let s = spacing(p.child("lnSpc")) { lnSpc = s }
      if let s = spacing(p.child("spcBef")) { spcBef = s }
      if let s = spacing(p.child("spcAft")) { spcAft = s }
      if let tl = p.child("tabLst") { tabs = tl.all("tab").compactMap { $0.long("pos").map { Double($0) / emu } }.sorted() }
      for k in p.children {
        switch k.name {
        case "buNone": buKind = "none"
        case "buChar":
          buKind = "char"
          buChar = k.attr("char")
        case "buAutoNum":
          buKind = "auto"
          buAuto = k.attr("type")
          buStart = k.int("startAt") ?? 1
        case "buBlip": buKind = "blip"
        case "buFont": buFont = k.attr("typeface")
        case "buFontTx": buFont = nil
        case "buClr": buClr = ctx.scheme.colorIn(k)
        case "buClrTx": buClr = nil
        case "buSzPct":
          buSzPct = Double(k.long("val") ?? 100_000) / 100_000
          buSzPts = nil
        case "buSzPts":
          buSzPts = Double(k.long("val") ?? 0) / 100
          buSzPct = nil
        case "buSzTx":
          buSzPct = nil
          buSzPts = nil
        case "defRPr": r.apply(k, ctx)
        default: break
        }
      }
    }

    func bulletChar(_ first: Run, _ ctx: Ctx) -> Bullet? {
      guard let c = buChar else { return nil }
      let font = buFont.map { reader.resolveFont($0, ctx) }
      return bulletText(Symbols.map(c, font), first, ctx, numbered: false, font: font, glyph: Symbols.glyph(c, font))
    }

    func bulletText(_ text: String, _ first: Run, _ ctx: Ctx, numbered: Bool, font fontIn: String?? = nil, glyph: Symbols.Glyph? = nil) -> Bullet {
      let font: String? = fontIn ?? buFont.map { reader.resolveFont($0, ctx) }
      let size = buSzPts ?? first.size * (buSzPct ?? 1)
      // A number takes the text's font; a symbol its own (mapped to a font that has it).
      let f: String = numbered ? (font ?? first.font) : (font.flatMap { Symbols.isSymbolFont($0) ? nil : $0 } ?? first.font)
      return Bullet(text: text, argb: buClr ?? first.argb, font: f, size: size, glyph: glyph)
    }
  }

  /// Run properties, gathered the same way.
  final class RProps {
    unowned let reader: Reader
    var sz: Double?
    var b: Bool?, i: Bool?, u: Bool?, strike: Bool?
    var color: UInt32?
    var latin: String?, ea: String?, cs: String?, sym: String?
    var baseline: Double?
    var cap: String?
    var spc: Double?
    var highlight: UInt32?
    var shadow: Shadow?
    var link = false

    init(_ reader: Reader) { self.reader = reader }

    func copy() -> RProps {
      let c = RProps(reader)
      c.sz = sz; c.b = b; c.i = i; c.u = u; c.strike = strike; c.color = color
      c.latin = latin; c.ea = ea; c.cs = cs; c.sym = sym; c.baseline = baseline; c.cap = cap
      c.spc = spc; c.highlight = highlight; c.shadow = shadow; c.link = link
      return c
    }

    func apply(_ r: Node, _ ctx: Ctx) {
      if let v = r.long("sz") { sz = Double(v) / 100 }
      if let v = r.flag("b") { b = v }
      if let v = r.flag("i") { i = v }
      if let v = r.attr("u") { u = v != "none" }
      if let v = r.attr("strike") { strike = v != "noStrike" }
      if let v = r.long("baseline") { baseline = Double(v) / 100_000 }
      if let v = r.attr("cap") { cap = v }
      if let v = r.long("spc") { spc = Double(v) / 100 }
      for k in r.children {
        switch k.name {
        case "solidFill": color = ctx.scheme.colorIn(k)
        case "gradFill": color = k.child("gsLst")?.child("gs").flatMap { ctx.scheme.colorIn($0) } ?? color
        case "noFill": color = 0
        case "latin": latin = k.attr("typeface")
        case "ea": ea = k.attr("typeface")
        case "cs": cs = k.attr("typeface")
        case "sym": sym = k.attr("typeface")
        case "highlight": highlight = ctx.scheme.colorIn(k)
        case "effectLst": shadow = reader.shadowOf(k, ctx)
        case "hlinkClick": if k.rel("id")?.isEmpty == false && (k.attr("action") ?? "").isEmpty { link = true }
        default: break
        }
      }
    }

    /// The run, split where small capitals change size (capitals full size, small letters as smaller capitals).
    func runs(_ text: String, _ ctx: Ctx) -> [Run] {
      guard cap == "small" else { return [run(text, ctx)] }
      var out: [Run] = []
      let chars = Array(text)
      var s = 0
      while s < chars.count {
        let lower = chars[s].isLowercase
        var e = s + 1
        while e < chars.count && chars[e].isLowercase == lower { e += 1 }
        var r = run(String(chars[s..<e]).uppercased(), ctx)
        if lower { r.size *= 0.8 }
        out.append(r)
        s = e
      }
      return out
    }

    static func isRtl(_ s: Unicode.Scalar) -> Bool {
      let v = s.value
      return (0x0590...0x08FF).contains(v) || (0xFB1D...0xFDFF).contains(v) || (0xFE70...0xFEFF).contains(v)
    }

    static func isArabic(_ s: Unicode.Scalar) -> Bool {
      let v = s.value
      return (0x0600...0x08FF).contains(v) || (0xFB50...0xFDFF).contains(v) || (0xFE70...0xFEFF).contains(v)
    }

    static func isCjk(_ s: Unicode.Scalar) -> Bool {
      let v = s.value
      return (0x3040...0x30FF).contains(v) || (0x3400...0x4DBF).contains(v) || (0x4E00...0x9FFF).contains(v) || (0xAC00...0xD7AF).contains(v)
    }

    func run(_ text0: String, _ ctx: Ctx) -> Run {
      var text = text0
      let scalars = text.unicodeScalars
      var font = ""
      if scalars.contains(where: Self.isRtl) {
        let script = scalars.contains(where: Self.isArabic) ? "Arab" : "Hebr"
        font = reader.resolveFont(cs ?? "+mn-cs", ctx)
        if font.trimmingCharacters(in: .whitespaces).isEmpty { font = ctx.theme.fonts[String((cs ?? "+mn").prefix(3)) + "-" + script] ?? "" }
      } else if scalars.contains(where: Self.isCjk) {
        font = reader.resolveFont(ea ?? "+mn-ea", ctx)
      }
      if font.trimmingCharacters(in: .whitespaces).isEmpty { font = reader.resolveFont(latin ?? "+mn-lt", ctx) }
      if cap == "all" { text = text.uppercased() }
      let size = sz ?? 18
      let base = baseline ?? 0
      let c: UInt32 = link ? (ctx.scheme.scheme("hlink") ?? color ?? 0xFF05_63C1) : (color ?? 0xFF00_0000)
      return Run(
        text: text, size: base != 0 ? size * 2 / 3 : size, bold: b == true, italic: i == true, underline: u == true || link, strike: strike == true,
        argb: c, font: font, baseline: base, spacing: spc ?? 0, highlight: highlight, shadow: shadow)
    }
  }
}

extension Array {
  subscript(safe i: Int) -> Element? { i >= 0 && i < count ? self[i] : nil }
}
