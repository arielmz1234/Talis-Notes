import CoreGraphics
import CoreText
import Foundation
import TaliCore

/// Draws a chart in its box (slide points, y down), laid out as Office lays charts out by default
/// (Android's `ChartPainter.kt`, the same steps).
final class SlideChartPainter {
  let cg: CGContext
  let chart: PPT.Chart
  let box: PPT.Box
  let lineH: Double
  /// Data labels, drawn after every bar, line and slice so none hides one (as PowerPoint does).
  private var labels: [() -> Void] = []

  init(_ cg: CGContext, _ chart: PPT.Chart, _ box: PPT.Box) {
    self.cg = cg
    self.chart = chart
    self.box = box
    lineH = chart.textSize * 1.2
  }

  /// [data]: a data label, in the labels' own colour and boldness.
  private func label(_ s: String, size: Double? = nil, data: Bool = false) -> CTLine {
    let f = SlideFonts.font(chart.font, size: size ?? chart.textSize, bold: data && chart.labelBold, italic: false)
    let argb = data ? (chart.labelArgb ?? chart.textArgb) : chart.textArgb
    return CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): f.font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): SlideColor.cg(argb)]))
  }

  private func width(_ s: String, size: Double? = nil, data: Bool = false) -> Double { CTLineGetTypographicBounds(label(s, size: size, data: data), nil, nil, nil) }

  private func text(_ s: String, _ x: Double, _ y: Double, size: Double? = nil, data: Bool = false) { SlideTextLayout.drawLine(cg, label(s, size: size, data: data), x: x, y: y) }

  /// The category axis's own label size, and its line height.
  private var catSize: Double { chart.categorySize ?? chart.textSize }
  private var catLineH: Double { catSize * 1.2 }

  /// [s] broken at its spaces into lines no wider than [w] (a word wider than that keeps a line of its own).
  private func wrap(_ s: String, _ w: Double) -> [String] {
    if width(s, size: catSize) <= w { return [s] }
    var out: [String] = []
    var line = ""
    for word in s.split(separator: " ").map(String.init) {
      let tried = line.isEmpty ? word : line + " " + word
      if !line.isEmpty && width(tried, size: catSize) > w { out.append(line); line = word } else { line = tried }
    }
    if !line.isEmpty { out.append(line) }
    return out.isEmpty ? [s] : out
  }

  func draw() {
    cg.saveGState()
    cg.translateBy(x: box.x, y: box.y)
    cg.clip(to: CGRect(x: -2, y: -2, width: box.w + 4, height: box.h + 4))
    fill(chart.background, CGRect(x: 0, y: 0, width: box.w, height: box.h))
    if let ln = chart.border, let color = ln.fill.color {
      let h = ln.width / 2
      cg.setStrokeColor(SlideColor.cg(color))
      cg.setLineWidth(ln.width)
      cg.stroke(CGRect(x: h, y: h, width: box.w - ln.width, height: box.h - ln.width))
    }
    var area = CGRect(x: box.w * 0.02 + 4, y: 6, width: box.w * 0.96 - 8, height: box.h - 12)
    if let t = chart.title {
      let layout = SlideTextLayout(t, width: area.width)
      layout.draw(cg, left: area.minX, top: area.minY, right: area.maxX)
      area = CGRect(x: area.minX, y: area.minY + layout.height + 6, width: area.width, height: area.height - layout.height - 6)
    }
    area = legend(area)
    switch chart.kind {
    case .pie, .doughnut: pie(area)
    default: axes(area)
    }
    for l in labels { l() }
    cg.restoreGState()
  }

  private func fill(_ f: PPT.Fill, _ r: CGRect) {
    guard let c = f.color else { return }
    cg.setFillColor(SlideColor.cg(c))
    cg.fill(r)
  }

  private var lineKey: Bool { chart.kind == .line || chart.kind == .scatter || chart.kind == .radar }

  private func entries() -> [(String, UInt32)] {
    if chart.kind == .pie || chart.kind == .doughnut, let s = chart.series.first {
      return chart.categories.indices.map { i in (chart.categories[i], (s.pointFills[i] ?? s.fill).color ?? 0) }
    }
    return chart.series.map { s in (s.name, lineKey ? (s.line?.fill.color ?? s.fill.color ?? 0) : (s.fill.color ?? 0)) }
  }

  /// Draws the legend where it goes and returns what's left for the plot.
  private func legend(_ area: CGRect) -> CGRect {
    guard let pos = chart.legend else { return area }
    let items = entries()
    if items.isEmpty { return area }
    let key = chart.textSize * 0.7, gap = chart.textSize * 0.5
    let widths = items.map { key + gap / 2 + width($0.0) }
    func item(_ i: Int, _ x: Double, _ yMid: Double) {
      cg.setFillColor(SlideColor.cg(items[i].1))
      cg.setStrokeColor(SlideColor.cg(items[i].1))
      if lineKey {
        cg.setLineWidth(2.25)
        cg.move(to: CGPoint(x: x, y: yMid))
        cg.addLine(to: CGPoint(x: x + key * 1.6, y: yMid))
        cg.strokePath()
      } else {
        cg.fill(CGRect(x: x, y: yMid - key / 2, width: key, height: key))
      }
      text(items[i].0, x + (lineKey ? key * 1.6 : key) + gap / 2, yMid + chart.textSize * 0.35)
    }
    if pos == "b" || pos == "t" {
      let total = widths.reduce(0, +) + gap * 2 * Double(items.count - 1)
      var x = area.midX - min(total, area.width) / 2
      let y = pos == "b" ? area.maxY - lineH / 2 : area.minY + lineH / 2
      for i in items.indices {
        item(i, x, y)
        x += widths[i] + gap * 2
      }
      return pos == "b" ? CGRect(x: area.minX, y: area.minY, width: area.width, height: area.height - lineH - 6) : CGRect(x: area.minX, y: area.minY + lineH + 6, width: area.width, height: area.height - lineH - 6)
    }
    let w = (widths.max() ?? 0) + key
    var y = area.midY - Double(items.count) * lineH / 2 + lineH / 2
    let x = pos == "l" ? area.minX : area.maxX - w
    for i in items.indices {
      item(i, x, y)
      y += lineH
    }
    return pos == "l" ? CGRect(x: area.minX + w + 8, y: area.minY, width: area.width - w - 8, height: area.height) : CGRect(x: area.minX, y: area.minY, width: area.width - w - 8, height: area.height)
  }

  private func format(_ v: Double, percent: Bool = false) -> String {
    let f = chart.numberFormat ?? "General"
    if percent || f.contains("%") {
      let d = f.split(separator: ".").dropFirst().first.map { part in part.prefix { ch in ch == "0" }.count } ?? 0
      return String(format: "%.\(d)f%%", v * 100)
    }
    if f == "General" || f.isEmpty {
      if abs(v - v.rounded()) < 1e-9 { return String(Int64(v.rounded())) }
      var s = String(format: "%.10g", v)
      if s.contains(".") { while s.hasSuffix("0") { s.removeLast() }; if s.hasSuffix(".") { s.removeLast() } }
      return s
    }
    let decimals = f.split(separator: ".").dropFirst().first.map { part in part.prefix { ch in ch == "0" || ch == "#" }.filter { ch in ch == "0" }.count } ?? 0
    let nf = NumberFormatter()
    nf.locale = Locale(identifier: "en_US")
    nf.minimumFractionDigits = decimals
    nf.maximumFractionDigits = decimals
    nf.usesGroupingSeparator = f.contains(",")
    nf.numberStyle = .decimal
    let prefix = String(f.prefix { ch in "$€£₪".contains(ch) })
    return prefix + (nf.string(from: NSNumber(value: v)) ?? "")
  }

  /// A tidy axis for values between [lo] and [hi]: the finest step of 1, 2 or 5 (times a power of
  /// ten) that leaves room for its labels along [length], the top a step past the largest value
  /// plus a twentieth, as Excel picks it.
  private func scale(_ lo0: Double, _ hi0: Double, _ length: Double) -> (Double, Double, Double) {
    let lo = min(0, lo0)
    var hi = max(0, hi0)
    if hi == lo { hi = lo + 1 }
    let range = hi - lo
    let top = hi + (hi0 > 0 ? range * 0.05 : 0)
    let bottom = lo0 < 0 ? lo - range * 0.05 : lo
    // Measured: 10 pt labels 20 points a step, 12 pt 24-29; a hidden axis as if its labels were 10 pt.
    let most = max(2, Int(length / (2 * (chart.valueAxis ? chart.textSize : 10))))
    var mag = pow(10, floor(log10(range / Double(most))) - 1)
    while true {
      for m in [1.0, 2.0, 5.0] {
        let step = m * mag
        let n = ceil(top / step - 1e-9) - floor(bottom / step + 1e-9)
        if Int(n) <= most { return (floor(bottom / step + 1e-9) * step, ceil(top / step - 1e-9) * step, step) }
      }
      mag *= 10
    }
  }

  private func axes(_ area0: CGRect) {
    let stacked = chart.grouping.contains("tacked")
    let percent = chart.grouping == "percentStacked"
    let n = max(1, chart.categories.count)
    var lo = 0.0, hi = 0.0
    if stacked {
      for i in 0..<n {
        var pos = 0.0, neg = 0.0
        for s in chart.series {
          let v = (i < s.values.count ? s.values[i] : nil) ?? 0
          if v >= 0 { pos += v } else { neg += v }
        }
        hi = max(hi, pos)
        lo = min(lo, neg)
      }
      if percent { hi = 1; lo = 0 }
    } else {
      for s in chart.series { for v in s.values.compactMap({ $0 }) { hi = max(hi, v); lo = min(lo, v) } }
    }
    let horizontal = chart.horizontal && chart.kind == .bar
    let (vmin, vmax, step): (Double, Double, Double) = percent ? (0.0, 1.0, 0.1) : scale(lo, hi, horizontal ? area0.width * 0.5 : area0.height - lineH * 2)
    var ticks: [Double] = []
    var t = vmin
    while t <= vmax + step * 1e-6 {
      ticks.append(t)
      t += step
    }
    let valueLabels = ticks.map { format($0, percent: percent) }
    let valW = chart.valueAxis && !horizontal ? (valueLabels.map { width($0) }.max() ?? 0) + 6 : 0
    let catLabelW = chart.categories.map { width($0, size: catSize) }.max() ?? 0
    // Under the plot, a label wider than its slot wraps at its spaces, as PowerPoint does.
    let slotGuess = (area0.width - valW - 4) / Double(n)
    let catLines = chart.categoryAxis && !horizontal ? chart.categories.map { wrap($0, slotGuess) } : []
    let catH = chart.categoryAxis && !horizontal ? catLineH * Double(catLines.map(\.count).max() ?? 1) + 4 : 0
    let catW = chart.categoryAxis && horizontal ? catLabelW + 8 : 0
    let valH = chart.valueAxis && horizontal ? lineH + 4 : 0
    let plot = CGRect(x: area0.minX + valW + catW, y: area0.minY + chart.textSize * 0.6, width: area0.width - valW - catW - 4, height: area0.height - chart.textSize * 0.6 - catH - valH)
    guard plot.width > 4, plot.height > 4 else { return }
    fill(chart.plotBackground, plot)
    func vy(_ v: Double) -> Double { plot.maxY - (v - vmin) / (vmax - vmin) * plot.height }
    func vx(_ v: Double) -> Double { plot.minX + (v - vmin) / (vmax - vmin) * plot.width }
    cg.setStrokeColor(SlideColor.cg(chart.gridArgb))
    cg.setLineWidth(0.75)
    for (i, v) in ticks.enumerated() {
      if horizontal {
        let x = vx(v)
        if chart.gridLines { cg.move(to: CGPoint(x: x, y: plot.minY)); cg.addLine(to: CGPoint(x: x, y: plot.maxY)); cg.strokePath() }
        if chart.valueAxis { text(valueLabels[i], x - width(valueLabels[i]) / 2, plot.maxY + chart.textSize + 2) }
      } else {
        let y = vy(v)
        if chart.gridLines { cg.move(to: CGPoint(x: plot.minX, y: y)); cg.addLine(to: CGPoint(x: plot.maxX, y: y)); cg.strokePath() }
        if chart.valueAxis { text(valueLabels[i], plot.minX - 6 - width(valueLabels[i]), y + chart.textSize * 0.35) }
      }
    }
    let slot = (horizontal ? plot.height : plot.width) / Double(n)
    if chart.categoryAxis {
      for (i, s) in chart.categories.enumerated() {
        if horizontal {
          // Bars run bottom to top in category order, as Office draws them.
          text(s, plot.minX - 6 - width(s, size: catSize), plot.maxY - slot * (Double(i) + 0.5) + catSize * 0.35, size: catSize)
        } else {
          let cx = chart.kind == .area ? (n > 1 ? plot.minX + plot.width * Double(i) / Double(n - 1) : plot.midX) : plot.minX + slot * (Double(i) + 0.5)
          for (li, part) in (i < catLines.count ? catLines[i] : [s]).enumerated() {
            text(part, cx - width(part, size: catSize) / 2, plot.maxY + catSize + 3 + Double(li) * catLineH, size: catSize)
          }
        }
      }
    }
    switch chart.kind {
    case .bar:
      let k = Double(max(1, chart.series.count))
      let gap = chart.gapWidth / 100
      let ov = stacked ? 1 : chart.overlap / 100
      let barW = slot / (stacked ? 1 + gap : k - (k - 1) * ov + gap)
      let start = barW * gap / 2
      var posBase = [Double](repeating: 0, count: n), negBase = [Double](repeating: 0, count: n)
      for (si, s) in chart.series.enumerated() {
        for (i, v0) in s.values.enumerated() where i < n {
          guard let v0 else { continue }
          var v = v0
          if percent {
            let total = chart.series.reduce(0.0) { $0 + abs((i < $1.values.count ? $1.values[i] : nil) ?? 0) }
            v /= total > 0 ? total : 1
          }
          let base = stacked ? (v >= 0 ? posBase[i] : negBase[i]) : 0
          let top = base + v
          if stacked { if v >= 0 { posBase[i] = top } else { negBase[i] = top } }
          let off = stacked ? 0 : Double(si) * barW * (1 - ov)
          cg.setFillColor(SlideColor.cg((s.pointFills[i] ?? s.fill).color ?? 0))
          let r: CGRect
          if horizontal {
            let y0 = plot.maxY - slot * Double(i) - start - off - barW
            let a = vx(max(min(base, top), vmin)), b = vx(max(base, top))
            r = CGRect(x: a, y: y0, width: b - a, height: barW)
          } else {
            let x0 = plot.minX + slot * Double(i) + start + off
            let a = vy(max(base, top)), b = vy(max(min(base, top), vmin))
            r = CGRect(x: x0, y: a, width: barW, height: b - a)
          }
          cg.fill(r)
          let lines = labelLines(s, i, v0, nil)
          let key = (s.pointFills[i] ?? s.fill).color ?? 0
          if horizontal { drawLabel(lines, r.maxX + 3, r.midY, above: false, key: key, left: true) } else { drawLabel(lines, r.midX, stacked ? r.midY : r.minY - 3, above: !stacked, key: key) }
        }
      }
    case .line, .area, .radar, .scatter:
      var base = [Double](repeating: 0, count: n)
      for s in chart.series {
        var pts: [CGPoint] = []
        var at: [Int] = []
        for (i, v0) in s.values.enumerated() where i < n {
          guard var v = v0 else { continue }
          at.append(i)
          if stacked {
            v += base[i]
            base[i] = v
          }
          let x: Double
          if chart.kind == .scatter, let xs = s.xValues {
            let xmax = max(xs.compactMap { $0 }.max() ?? 1, 1e-9)
            x = plot.minX + ((i < xs.count ? xs[i] : nil) ?? Double(i)) / xmax * plot.width
          } else if chart.kind == .area {
            x = n > 1 ? plot.minX + plot.width * Double(i) / Double(n - 1) : plot.midX
          } else {
            x = plot.minX + slot * (Double(i) + 0.5)
          }
          pts.append(CGPoint(x: x, y: vy(v)))
        }
        guard let first = pts.first, let last = pts.last else { continue }
        let path = CGMutablePath()
        path.addLines(between: pts)
        if chart.kind == .area {
          let a = path.mutableCopy()!
          a.addLine(to: CGPoint(x: last.x, y: vy(0)))
          a.addLine(to: CGPoint(x: first.x, y: vy(0)))
          a.closeSubpath()
          cg.setFillColor(SlideColor.cg(s.fill.color ?? 0))
          cg.addPath(a)
          cg.fillPath()
        } else {
          let color = s.line?.fill.color ?? s.fill.color ?? 0
          if chart.kind != .scatter || s.line != nil {
            cg.setStrokeColor(SlideColor.cg(color))
            cg.setLineWidth(s.line?.width ?? 2.25)
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            cg.addPath(path)
            cg.strokePath()
          }
          if chart.markers || chart.kind == .scatter {
            cg.setFillColor(SlideColor.cg(color))
            for p in pts { cg.fillEllipse(in: CGRect(x: p.x - 2.5, y: p.y - 2.5, width: 5, height: 5)) }
          }
        }
        for (k, p) in pts.enumerated() {
          let i = at[k]
          drawLabel(labelLines(s, i, s.values[i], nil), p.x, p.y - 5, above: true, key: s.line?.fill.color ?? s.fill.color ?? 0)
        }
      }
    default: break
    }
    if chart.categoryAxis {
      cg.setStrokeColor(SlideColor.cg(chart.axisArgb))
      cg.setLineWidth(0.75)
      let zero = min(max(0, vmin), vmax)
      if horizontal { cg.move(to: CGPoint(x: vx(zero), y: plot.minY)); cg.addLine(to: CGPoint(x: vx(zero), y: plot.maxY)) } else { cg.move(to: CGPoint(x: plot.minX, y: vy(zero))); cg.addLine(to: CGPoint(x: plot.maxX, y: vy(zero))) }
      cg.strokePath()
    }
  }

  private func pie(_ area: CGRect) {
    guard let s = chart.series.first else { return }
    let vals = s.values.map { max(0, $0 ?? 0) }
    let total = vals.reduce(0, +)
    guard total > 0 else { return }
    // A 3D pie is seen from [tilt] degrees above: its top squashed to sin(tilt), its rim [depth] thick.
    let k = chart.tilt.map { sin($0 * .pi / 180) } ?? 1
    let wall = chart.tilt.map { chart.depth * cos($0 * .pi / 180) } ?? 0
    let d = min(area.width, area.height / (k + wall)) * 0.92
    let h = d * wall
    let c = CGPoint(x: area.midX, y: area.midY - h / 2)
    let start = -90 + chart.turn
    var a = start
    let hole = chart.kind == .doughnut ? min(max(chart.holeSize, 0.1), 0.9) : 0
    // The top ellipse: a circle squashed by k about the centre.
    let squash = CGAffineTransform(translationX: c.x, y: c.y).scaledBy(x: 1, y: k).translatedBy(x: -c.x, y: -c.y)
    if h > 0.1 {
      // The rim first: each slice's part of the front half (0...180 degrees, below the middle), darker.
      var b = start
      for (i, v) in vals.enumerated() {
        let sweep = v / total * 360
        for turn in [-360.0, 0, 360] {
          let s0 = max(b + turn, 0), s1 = min(b + turn + sweep, 180)
          guard s1 > s0 else { continue }
          let rim = CGMutablePath()
          rim.addArc(center: c, radius: d / 2, startAngle: s0 * .pi / 180, endAngle: s1 * .pi / 180, clockwise: false, transform: squash)
          let low = squash.concatenating(CGAffineTransform(translationX: 0, y: h))
          rim.addArc(center: c, radius: d / 2, startAngle: s1 * .pi / 180, endAngle: s0 * .pi / 180, clockwise: true, transform: low)
          rim.closeSubpath()
          cg.setFillColor(SlideColor.cg(PPT.ColorScheme.mixLinear((s.pointFills[i] ?? s.fill).color ?? 0, 0xFF00_0000, 0.35)))
          cg.addPath(rim)
          cg.fillPath()
        }
        b += sweep
      }
    }
    for (i, v) in vals.enumerated() {
      let sweep = v / total * 360
      let path = CGMutablePath()
      let a0 = a * .pi / 180, a1 = (a + sweep) * .pi / 180
      if hole > 0 {
        path.addArc(center: c, radius: d / 2, startAngle: a0, endAngle: a1, clockwise: false)
        path.addArc(center: c, radius: d * hole / 2, startAngle: a1, endAngle: a0, clockwise: true)
      } else {
        path.move(to: c)
        path.addArc(center: c, radius: d / 2, startAngle: a0, endAngle: a1, clockwise: false, transform: squash)
      }
      path.closeSubpath()
      cg.setFillColor(SlideColor.cg((s.pointFills[i] ?? s.fill).color ?? 0))
      cg.addPath(path)
      cg.fillPath()
      cg.setStrokeColor(SlideColor.cg(0xFFFF_FFFF))
      cg.setLineWidth(0.75)
      cg.addPath(path)
      cg.strokePath()
      let lines = labelLines(s, i, v, v / total)
      if !lines.isEmpty {
        let mid = (a + sweep / 2) * .pi / 180
        let rr = hole > 0 ? d / 2 * (1 + hole) / 2 : d / 2 * 0.65
        drawLabel(lines, c.x + rr * cos(mid), c.y + rr * k * sin(mid), above: false, key: (s.pointFills[i] ?? s.fill).color ?? 0)
      }
      a += sweep
    }
  }
}

extension SlideChartPainter {
  /// A data label's lines, as PowerPoint writes them: series name, category name, value and
  /// percentage (each only if asked for), joined by the chart's separator (", " if none) and
  /// wrapped at word breaks to a fifth of the chart's width.
  fileprivate func labelLines(_ s: PPT.ChartSeries, _ i: Int, _ v: Double?, _ share: Double?) -> [String] {
    var parts: [String] = []
    if chart.showSeries { parts.append(s.name) }
    if chart.showCategory, i < chart.categories.count { parts.append(chart.categories[i]) }
    if chart.showValues, let v { parts.append(format(v)) }
    if chart.showPercent, let share { parts.append("\(Int((share * 100).rounded()))%") }
    parts = parts.filter { !$0.isEmpty }
    if parts.isEmpty { return [] }
    let most = max(box.w * 0.2, width("00000"))
    var out: [String] = []
    for para in parts.joined(separator: chart.labelSeparator ?? ", ").split(separator: "\n", omittingEmptySubsequences: false) {
      var line = ""
      for w in para.split(separator: " ", omittingEmptySubsequences: false) {
        let t = line.isEmpty ? String(w) : line + " " + w
        if !line.isEmpty && width(t) > most {
          out.append(line)
          line = String(w)
        } else {
          line = t
        }
      }
      out.append(line)
    }
    return out
  }

  /// Label lines centred on [x] (or starting there, [left]); [y] is the last line's baseline when
  /// [above], else the block's middle. A legend key (the series' colour) goes before the first line.
  fileprivate func drawLabel(_ lines: [String], _ x: Double, _ y: Double, above: Bool, key: UInt32, left: Bool = false) {
    guard !lines.isEmpty else { return }
    labels.append { [self] in
      let size = chart.textSize * 0.6
      let keyW = chart.labelKey ? size + chart.textSize * 0.25 : 0
      let n = Double(lines.count)
      for (k, s) in lines.enumerated() {
        let base = above ? y - lineH * (n - 1 - Double(k)) : y + chart.textSize * 0.35 + lineH * (Double(k) - (n - 1) / 2)
        let extra = k == 0 ? keyW : 0
        let x0 = left ? x : x - (width(s, data: true) + extra) / 2
        if extra > 0 {
          cg.setFillColor(SlideColor.cg(key))
          let cy = base - chart.textSize * 0.35
          cg.fill(CGRect(x: x0, y: cy - size / 2, width: size, height: size))
        }
        text(s, x0 + extra, base, data: true)
      }
    }
  }
}
