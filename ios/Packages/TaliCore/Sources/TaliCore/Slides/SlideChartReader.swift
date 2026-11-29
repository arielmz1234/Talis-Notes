import Foundation

extension PPT {
  /// A chart from the numbers its part keeps (Android's `ChartReader.kt`): kind, series, colours as
  /// Office's chart styles pick them, labels, legend and axes.
  struct ChartReader {
    let reader: Reader
    let path: String
    let ctx: Ctx

    init(_ reader: Reader, _ path: String, _ ctx: Ctx) {
      self.reader = reader
      self.path = path
      self.ctx = ctx.at(path, false)
    }

    static let kinds: [String: ChartKind] = [
      "barChart": .bar, "bar3DChart": .bar, "lineChart": .line, "line3DChart": .line, "pieChart": .pie, "pie3DChart": .pie, "ofPieChart": .pie,
      "doughnutChart": .doughnut, "areaChart": .area, "area3DChart": .area, "scatterChart": .scatter, "radarChart": .radar, "bubbleChart": .scatter,
    ]

    func read() -> Chart? {
      guard let root = reader.pkg.xml(path), let chart = root.child("chart"), let plot = chart.child("plotArea"),
        let typeEl = plot.resolvedChildren.first(where: { Self.kinds[$0.name] != nil }), let kind = Self.kinds[typeEl.name]
      else { return nil }
      // Office's chart style (1-48): 1 grey, 2 every accent, 3-8 one accent each, every 8 styles.
      var styleNo = root.resolvedChildren.first { $0.name == "style" }?.int("val") ?? 2
      if styleNo > 100 { styleNo -= 100 }
      styleNo = min(max(styleNo, 1), 48)
      let style = (styleNo - 1) % 8 + 1
      // Its rows (every 8 styles) set what a chart leaves out, measured in PowerPoint: line widths, and
      // row 5 a white framed chart with the colour tinted 20% behind the plot, row 6 a black one.
      let row = (styleNo - 1) / 8
      // A chart naming no style at all draws its gridlines and axes black (PowerPoint, measured).
      let lineGrey: UInt32 = root.resolvedChildren.contains { $0.name == "style" } ? Self.styleGrey : 0xFF00_0000
      let vary = typeEl.child("varyColors")?.flag("val") ?? (kind == .pie || kind == .doughnut)
      let sers = typeEl.all("ser").sorted { ($0.child("order")?.int("val") ?? 0) < ($1.child("order")?.int("val") ?? 0) }
      var categories: [String] = []
      var series: [ChartSeries] = []
      for (i, s) in sers.enumerated() {
        let idx = s.child("idx")?.int("val") ?? i
        let name = s.child("tx").flatMap { tx in tx.child("v")?.allText ?? cache(tx.child("strRef"))?.first } ?? ""
        if categories.isEmpty, let cat = s.child("cat") ?? s.child("xVal") { categories = strings(cat) }
        let values = numbers(s.child("val") ?? s.child("yVal"))
        let xValues = kind == .scatter ? s.child("xVal").map(numbers) : nil
        let sp = s.child("spPr")
        let auto = autoColor(idx, sers.count, style)
        let fill = sp?.children.first { fills.contains($0.name) }.flatMap { reader.fill($0, ctx, nil) } ?? .solid(auto)
        let lineKind = kind == .line || kind == .scatter || kind == .radar
        let defaultLine = lineKind ? Line(width: Self.rowLine[row], fill: .solid(auto), cap: 1, join: 0) : nil
        var line = defaultLine
        if let ln = sp?.child("ln") {
          if let own = reader.line([ln], nil, ctx) {
            line = own
          } else if ln.child("noFill") != nil {
            line = nil
          } else if var d = defaultLine, let w = ln.long("w") {
            d.width = Double(w) / emu
            line = d
          }
        }
        var points: [Int: Fill] = [:]
        if vary { for k in values.indices { points[k] = .solid(autoColor(k, values.count, style)) } }
        for dp in s.all("dPt") {
          guard let pi = dp.child("idx")?.int("val") else { continue }
          if let f = dp.child("spPr")?.children.first(where: { fills.contains($0.name) }).flatMap({ reader.fill($0, ctx, nil) }) { points[pi] = f }
        }
        series.append(ChartSeries(name: name, values: values, xValues: xValues, fill: fill, line: line, pointFills: points))
      }
      if series.isEmpty { return nil }
      let labels = sers.first?.child("dLbls") ?? typeEl.child("dLbls")
      // Labels on: each part PowerPoint shows. A part the file leaves out counts as shown (PowerPoint
      // reads a missing switch as on; its own files always write every one).
      let labelsOn = labels != nil && labels?.child("delete")?.flag("val") != true
      func shows(_ name: String) -> Bool { labelsOn && (labels?.child(name)?.flag("val") ?? true) }
      let showVal = shows("showVal")
      let showPct = (kind == .pie || kind == .doughnut) && shows("showPercent")
      let separator = labels?.child("separator").map(\.text).flatMap { $0.isEmpty ? nil : $0 }
      let valAx = plot.child("valAx")
      let catAx = plot.child("catAx") ?? plot.child("dateAx") ?? plot.all("valAx")[safe: 1]
      let txPr = root.child("txPr")
      let axisTx = (valAx ?? catAx)?.child("txPr")
      let defRPr = axisTx?.at("p", "pPr", "defRPr") ?? txPr?.at("p", "pPr", "defRPr")
      let textSize = Double(defRPr?.long("sz") ?? txPr?.at("p", "pPr", "defRPr")?.long("sz") ?? 1000) / 100
      let textArgb = defRPr?.child("solidFill").flatMap { ctx.scheme.colorIn($0) } ?? (row == 5 ? 0xFFFF_FFFF : ctx.scheme.scheme("tx1") ?? 0xFF00_0000)
      let font = defRPr?.child("latin")?.attr("typeface").map { reader.resolveFont($0, ctx) } ?? reader.resolveFont("+mn-lt", ctx)
      let grid = valAx?.child("majorGridlines")
      let gridArgb = grid?.at("spPr", "ln").flatMap { reader.line([$0], nil, ctx)?.fill.color } ?? lineGrey
      let axisArgb = catAx?.at("spPr", "ln").flatMap { reader.line([$0], nil, ctx)?.fill.color } ?? lineGrey
      let autoDeleted = chart.child("autoTitleDeleted")?.flag("val") == true
      var title: TextBody?
      if let t = chart.child("title") {
        if let rich = t.at("tx", "rich") {
          title = reader.textBody(rich, [], nil, nil, ctx, nil, cellDefaults: true)
        } else if series.count == 1 && !series[0].name.isEmpty {
          title = simpleText(series[0].name, 14, textArgb, font)
        }
      } else if !autoDeleted && series.count == 1 && (kind == .pie || kind == .doughnut) && !series[0].name.isEmpty {
        title = simpleText(series[0].name, 14, textArgb, font)
      }
      let grouping = typeEl.child("grouping")?.attr("val") ?? "clustered"
      let gap = Double(typeEl.child("gapWidth")?.int("val") ?? 150)
      let overlap = Double(typeEl.child("overlap")?.int("val") ?? (grouping.contains("tacked") ? 100 : 0))
      let ownBg = root.child("spPr")?.children.first { fills.contains($0.name) }
      let bg = ownBg.flatMap { reader.fill($0, ctx, nil) } ?? (row == 4 ? .solid(0xFFFF_FFFF) : row == 5 ? .solid(0xFF00_0000) : .none)
      let border = root.child("spPr")?.child("ln").flatMap { reader.line([$0], nil, ctx) } ?? (row == 4 && ownBg == nil ? Line(width: 0.75, fill: .solid(Self.styleGrey)) : nil)
      let tinted = ColorScheme.mixLinear(style <= 2 ? 0xFF00_0000 : (ctx.scheme.scheme("accent\(style - 2)") ?? 0xFF00_0000), 0xFFFF_FFFF, 0.8)
      let plotBg = plot.child("spPr")?.children.first { fills.contains($0.name) }.flatMap { reader.fill($0, ctx, nil) }
        ?? (row == 4 ? .solid(tinted) : row == 5 ? .solid(0xFF3F_3F3F) : .none)
      let markers = typeEl.child("marker")?.flag("val") ?? sers.contains { s in (s.at("marker", "symbol")?.attr("val")).map { $0 != "none" } ?? false }
      let n = max(1, series.map(\.values.count).max() ?? 1)
      return Chart(
        kind: kind, horizontal: typeEl.child("barDir")?.attr("val") == "bar", grouping: grouping,
        categories: categories.isEmpty ? (1...n).map { String($0) } : categories, series: series, title: title,
        legend: chart.child("legend").map { $0.child("legendPos")?.attr("val") ?? "r" }, showValues: showVal, showPercent: showPct,
        showSeries: shows("showSerName"), showCategory: shows("showCatName"), labelKey: shows("showLegendKey"), labelSeparator: separator,
        holeSize: Double(typeEl.child("holeSize")?.int("val") ?? 50) / 100, textArgb: textArgb, textSize: textSize, font: font, gridArgb: gridArgb,
        axisArgb: axisArgb, gapWidth: gap, overlap: overlap, background: bg, plotBackground: plotBg,
        valueAxis: valAx != nil && valAx?.child("delete")?.flag("val") != true, categoryAxis: catAx != nil && catAx?.child("delete")?.flag("val") != true,
        gridLines: grid != nil, numberFormat: valAx?.child("numFmt")?.attr("formatCode"), markers: markers, smooth: sers.contains { $0.child("smooth")?.flag("val") == true },
        border: border, categorySize: catAx?.child("txPr")?.at("p", "pPr", "defRPr")?.long("sz").map { Double($0) / 100 },
        tilt: typeEl.name == "pie3DChart" ? min(max(Double(chart.at("view3D", "rotX")?.int("val") ?? 30), 1), 90) : nil,
        turn: Double(chart.at("view3D", "rotY")?.int("val") ?? 0),
        depth: Double(chart.at("view3D", "depthPercent")?.int("val") ?? 100) / 100 * Self.pieDepth,
        labelArgb: labels?.at("txPr", "p", "pPr", "defRPr")?.child("solidFill").flatMap { ctx.scheme.colorIn($0) },
        labelBold: labels?.at("txPr", "p", "pPr", "defRPr")?.flag("b") == true)
    }

    /// Gridlines, axes and the row-5 frame, in every style.
    static let styleGrey: UInt32 = 0xFF86_8686
    /// Line widths by style row (points).
    static let rowLine: [Double] = [2.25, 3.5, 3.5, 5.5, 3.5, 3.5]
    /// A 3D pie's thickness at depthPercent 100, as a share of its diameter (measured).
    static let pieDepth = 0.1

    private func simpleText(_ t: String, _ size: Double, _ argb: UInt32, _ font: String) -> TextBody {
      let run = Run(text: t, size: size, bold: false, italic: false, underline: false, strike: false, argb: argb, font: font, baseline: 0, spacing: 0, highlight: nil, shadow: nil)
      let p = Para(align: .center, rtl: false, marL: 0, indent: 0, lineSpacing: Spacing(pct: 1), spaceBefore: Spacing(pts: 0), spaceAfter: Spacing(pts: 0), bullet: nil, runs: [run], endSize: size, endFont: font, tabs: [], defaultTab: 72)
      return TextBody(insetL: 0, insetT: 0, insetR: 0, insetB: 0, anchor: 0, anchorCenter: false, wrap: true, vert: 0, columns: 1, paragraphs: [p])
    }

    /// Series colours as Office picks them. Colourful (style 2): the six accents, then darker, then
    /// lighter. Grey (1) and one accent (3-8): shades of one colour, measured in PowerPoint: grey runs
    /// darkest, lightest, then inwards; one accent runs dark to light.
    private func autoColor(_ i: Int, _ count: Int, _ style: Int) -> UInt32 {
      if style != 2 {
        let base: UInt32 = style == 1 ? 0xFF80_8080 : (ctx.scheme.scheme("accent\(style - 2)") ?? 0xFF44_72C4)
        if count <= 1 { return base }
        var rank = i % count
        if style == 1 {
          var order: [Int] = []
          var lo = 0, hi = count - 1
          while lo <= hi {
            order.append(lo)
            if hi != lo { order.append(hi) }
            lo += 1
            hi -= 1
          }
          rank = order[i % count]
        }
        let t = -1 + 2 * Double(rank) / Double(count - 1)
        return t < 0 ? ColorScheme.mixLinear(base, 0xFF00_0000, -t * 0.4) : ColorScheme.mixLinear(base, 0xFFFF_FFFF, t * 0.32)
      }
      let accent = ctx.scheme.scheme("accent\(i % 6 + 1)") ?? 0xFF44_72C4
      let round = i / 6
      if round == 0 { return accent }
      let hsl = ColorScheme.toHsl(ColorScheme.r(accent), ColorScheme.g(accent), ColorScheme.b(accent))
      let l = round % 2 == 1 ? hsl.2 * 0.6 : hsl.2 * 0.8 + 0.2
      return ColorScheme.fromHsl(hsl.0, hsl.1, min(max(l, 0), 1), 1)
    }

    private func cache(_ ref: Node?) -> [String]? {
      guard let c = ref?.child("strCache") ?? ref?.child("numCache") else { return nil }
      var out = [String](repeating: "", count: c.child("ptCount")?.int("val") ?? 0)
      for pt in c.all("pt") {
        guard let i = pt.int("idx"), i >= 0, i < 100_000 else { continue }
        while out.count <= i { out.append("") }
        out[i] = pt.child("v")?.allText ?? ""
      }
      return out
    }

    private func strings(_ cat: Node) -> [String] {
      if let r = cat.child("strRef") { return cache(r) ?? [] }
      if let r = cat.child("numRef") { return (cache(r) ?? []).map(tidyNumber) }
      if let lit = cat.child("strLit") { return lit.all("pt").map { $0.child("v")?.allText ?? "" } }
      if let lvl = cat.child("multiLvlStrRef")?.child("multiLvlStrCache")?.child("lvl") { return lvl.all("pt").map { $0.child("v")?.allText ?? "" } }
      return []
    }

    private func numbers(_ v: Node?) -> [Double?] {
      guard let v else { return [] }
      if let lit = v.child("numLit") { return lit.all("pt").map { $0.child("v").flatMap { Double($0.allText) } } }
      return (cache(v.child("numRef")) ?? []).map { Double($0) }
    }

    private func tidyNumber(_ s: String) -> String {
      guard let d = Double(s), d == d.rounded(), abs(d) < 1e15 else { return s }
      return String(Int64(d))
    }
  }
}
