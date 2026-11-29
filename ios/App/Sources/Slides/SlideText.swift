import CoreGraphics
import CoreText
import Foundation
import TaliCore

/// Lays out and draws a slide's text the way PowerPoint does (Android's `TextLayout.kt`, the same
/// rules): lines broken at word boundaries by the widths of the fonts the slide names, a single line
/// 1.2 × the size times the paragraph's spacing with the baseline set by the font, space before (not
/// for the first paragraph) and after, bullets and numbers hanging at the indent, tabs, alignment,
/// justification and right-to-left text (Core Text orders it). Units are points, y down.
final class SlideTextLayout {
  struct Line {
    let para: Int
    let start: Int
    let end: Int
    let x0: Double
    let width: Double
    let top: Double
    let height: Double
    let baseline: Double
    let first: Bool
    let last: Bool
    let forced: Bool
    let advances: [Double]
  }

  private struct P {
    let para: PPT.Para
    let text: NSString
    let runAt: [Int]
    /// Each UTF-16 unit's advance as laid out (the real font's widths when placed).
    let advances: [Double]
    /// Each unit's advance in the font that draws it.
    let own: [Double]
    let fonts: [SlideFonts.Picked]
  }

  private let body: PPT.TextBody
  private let width: Double
  private let fontScale: Double
  private let lineReduction: Double
  private var paras: [P] = []
  private(set) var lines: [Line] = []
  private(set) var height = 0.0
  private(set) var contentWidth = 0.0
  private let paragraphs: [PPT.Para]

  init(_ body: PPT.TextBody, width: Double, fontScale: Double? = nil, lineReduction: Double? = nil) {
    self.body = body
    self.width = width
    let fs = fontScale ?? body.fontScale, red = lineReduction ?? body.lineReduction
    self.fontScale = fs
    self.lineReduction = red
    if fs == 1 && red == 0 {
      paragraphs = body.paragraphs
    } else {
      // Shrunk to fit: sizes times the font scale, line spacing given as a share less the reduction.
      paragraphs = body.paragraphs.map { p in
        var q = p
        if let pct = p.lineSpacing.pct { q.lineSpacing = PPT.Spacing(pct: max(pct - red, 0.1)) }
        if var b = p.bullet {
          b.size *= fs
          q.bullet = b
        }
        q.runs = p.runs.map { r in
          var n = r
          n.size *= fs
          n.spacing *= fs
          return n
        }
        q.endSize = p.endSize * fs
        return q
      }
    }
    layout()
  }

  static func isRtl(_ s: String) -> Bool {
    for u in s.unicodeScalars {
      let v = u.value
      if (0x0590...0x08FF).contains(v) || (0xFB1D...0xFDFF).contains(v) || (0xFE70...0xFEFF).contains(v) { return true }
      if CharacterSet.letters.contains(u) { return false }
    }
    return false
  }

  /// The attributes a run is drawn with (its font, colour, letter spacing on top of [extra]).
  private static func attributes(_ font: SlideFonts.Picked, _ r: PPT.Run) -> [NSAttributedString.Key: Any] {
    // Only the ligatures a script needs (Arabic): letters are placed one by one, and a "ti" or "fl"
    // ligature given one letter's kerning lost its second letter.
    [NSAttributedString.Key(kCTFontAttributeName as String): font.font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): SlideColor.cg(r.argb),
     NSAttributedString.Key(kCTLigatureAttributeName as String): 0]
  }

  private func prepare(_ p: PPT.Para) -> P {
    let text = p.runs.map(\.text).joined() as NSString
    let n = text.length
    var runAt = [Int](repeating: 0, count: n)
    var adv = [Double](repeating: 0, count: n)
    var own = [Double](repeating: 0, count: n)
    let fonts = p.runs.map { SlideFonts.font($0.font, size: $0.size, bold: $0.bold, italic: $0.italic) }
    var s = 0
    for (ri, r) in p.runs.enumerated() {
      let len = (r.text as NSString).length
      let e = s + len
      for i in s..<e { runAt[i] = ri }
      if len > 0 {
        // The run measured on its own, glyph by glyph, each glyph's advance to its first letter.
        let attr = NSAttributedString(string: r.text, attributes: Self.attributes(fonts[ri], r))
        let line = CTLineCreateWithAttributedString(attr)
        for run in (CTLineGetGlyphRuns(line) as? [CTRun]) ?? [] {
          let count = CTRunGetGlyphCount(run)
          var idx = [CFIndex](repeating: 0, count: count)
          var advs = [CGSize](repeating: .zero, count: count)
          CTRunGetStringIndices(run, CFRange(location: 0, length: count), &idx)
          CTRunGetAdvances(run, CFRange(location: 0, length: count), &advs)
          for g in 0..<count where idx[g] < len { adv[s + idx[g]] += Double(advs[g].width) }
        }
        for i in s..<e {
          adv[i] += r.spacing
          own[i] = adv[i]
        }
        // A font without a matching stand-in: each letter as wide as in the real font.
        if !fonts[ri].real && !PPT.Faces.of(r.font).exact && !Self.isRtl(r.text), let table = PPT.Widths.of(r.font, bold: r.bold, italic: r.italic) {
          for i in s..<e {
            guard let scalar = UnicodeScalar(text.character(at: i)) else { continue }
            if let w = PPT.Widths.width(table, Character(scalar)) { adv[i] = w * r.size + r.spacing }
          }
        }
      }
      s = e
    }
    for i in 0..<n where text.character(at: i) == 9 || text.character(at: i) == 10 { adv[i] = 0 }
    return P(para: p, text: text, runAt: runAt, advances: adv, own: own, fonts: fonts)
  }

  /// The line's height and where its baseline sits, as PowerPoint sets them (measured).
  private func metrics(_ p: P, _ start: Int, _ end: Int, withBullet: Bool) -> (Double, Double, Double) {
    var size = 0.0, desc = 0.0, any = false
    for i in start..<max(start, end) {
      if p.text.character(at: i) == 10 { continue }
      let r = p.para.runs[p.runAt[i]]
      let s = r.baseline != 0 ? r.size * 1.5 : r.size
      size = max(size, s)
      desc = max(desc, PPT.Faces.of(r.font).descent * s)
      any = true
    }
    if !any {
      size = p.para.endSize
      desc = PPT.Faces.of(p.para.endFont).descent * size
    }
    if withBullet, let b = p.para.bullet, b.size > size {
      size = b.size
      desc = max(desc, PPT.Faces.of(b.font).descent * b.size)
    }
    let single = 1.2 * size
    let h = p.para.lineSpacing.pts ?? single * (p.para.lineSpacing.pct ?? 1)
    let base = h <= single + 0.01 ? h - desc : max(0.755 * h, single - desc)
    return (h, base, single)
  }

  /// Space before or after: points, or a share of a single line (as tightened by shrink on overflow).
  private func spacing(_ s: PPT.Spacing, _ single: Double) -> Double { s.pts ?? (s.pct ?? 0) * single * (1 - lineReduction) }

  private func bulletAdvance(_ p: PPT.Para) -> Double {
    guard let b = p.bullet else { return 0 }
    if let g = b.glyph { return g.advance * b.size }
    let f = SlideFonts.font(b.font ?? p.runs.first?.font ?? p.endFont, size: b.size, bold: false, italic: false)
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: b.text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): f.font]))
    return CTLineGetTypographicBounds(line, nil, nil, nil)
  }

  /// Where lines may break: the starts of the line-break tokens.
  private static func breaks(_ text: NSString) -> Set<Int> {
    var out = Set<Int>()
    let tok = CFStringTokenizerCreate(nil, text as CFString, CFRange(location: 0, length: text.length), kCFStringTokenizerUnitLineBreak, nil)
    while CFStringTokenizerAdvanceToNextToken(tok) != [] {
      out.insert(CFStringTokenizerGetCurrentTokenRange(tok).location)
    }
    // After spaces, too (the tokenizer leaves them in the token before).
    for i in 1..<max(1, text.length) where text.character(at: i - 1) == 32 && text.character(at: i) != 32 { out.insert(i) }
    return out
  }

  private func nextTab(_ p: PPT.Para, _ x: Double) -> Double {
    for t in p.tabs where t > x + 0.01 { return t }
    let step = p.defaultTab > 1 ? p.defaultTab : 72
    var t = max(p.tabs.last.flatMap { $0 > x ? $0 : nil } ?? 0, 0)
    while t <= x + 0.01 { t += step }
    return t
  }

  private func layout() {
    var y = 0.0
    for (pi, para) in paragraphs.enumerated() {
      let p = prepare(para)
      paras.append(p)
      let n = p.text.length
      let bi = Self.breaks(p.text)
      let bulletEnd = para.bullet != nil ? para.marL + para.indent + bulletAdvance(para) : 0
      var start = 0
      var first = true
      var paraLines: [Line] = []
      repeat {
        let x0 = first ? (para.bullet != nil ? max(para.marL, bulletEnd) : para.marL + para.indent) : para.marL
        let avail = width - x0
        var adv = [Double](repeating: 0, count: n)
        var x = 0.0, i = start, lastBreak = -1, end = n, forced = false, next = n
        while i < n {
          let c = p.text.character(at: i)
          if c == 10 {
            end = i
            next = i + 1
            forced = true
            break
          }
          let a = c == 9 ? nextTab(para, x0 + x) - (x0 + x) : p.advances[i]
          let white = c == 32 || c == 9 || c == 0xA0
          if body.wrap && !white && x + a > avail + 0.01 && i > start {
            end = lastBreak > start ? lastBreak : i
            next = end
            break
          }
          adv[i] = a
          x += a
          i += 1
          if i < n && bi.contains(i) { lastBreak = i }
        }
        if i >= n && !forced {
          end = n
          next = n
        }
        // Spaces at the end of a line hang past it.
        var contentEnd = end
        while contentEnd > start, [32, 0xA0, 9].contains(p.text.character(at: contentEnd - 1)) { contentEnd -= 1 }
        var w = 0.0
        for k in start..<max(start, contentEnd) { w += adv[k] }
        let (h, base, _) = metrics(p, start, end, withBullet: first)
        paraLines.append(Line(para: pi, start: start, end: contentEnd, x0: x0, width: w, top: 0, height: h, baseline: base, first: first, last: false, forced: forced, advances: adv))
        contentWidth = max(contentWidth, x0 + w)
        start = next
        first = false
      } while start < n
      if paraLines.isEmpty {
        let (h, base, _) = metrics(p, 0, 0, withBullet: false)
        paraLines.append(Line(para: pi, start: 0, end: 0, x0: para.marL + para.indent, width: 0, top: 0, height: h, baseline: base, first: true, last: false, forced: false, advances: []))
      }
      // A paragraph ending in a line break has an empty line after it.
      if n > 0 && p.text.character(at: n - 1) == 10 {
        let (h, base, _) = metrics(p, n, n, withBullet: false)
        paraLines.append(Line(para: pi, start: n, end: n, x0: para.marL, width: 0, top: 0, height: h, baseline: base, first: false, last: false, forced: false, advances: [Double](repeating: 0, count: n)))
      }
      let firstSingle = metrics(p, paraLines[0].start, paraLines[0].end, withBullet: true).2
      let lastSingle = metrics(p, paraLines[paraLines.count - 1].start, paraLines[paraLines.count - 1].end, withBullet: false).2
      // PowerPoint leaves out the space before a text's first paragraph.
      if pi > 0 { y += spacing(para.spaceBefore, firstSingle) }
      for (k, l) in paraLines.enumerated() {
        lines.append(Line(para: l.para, start: l.start, end: l.end, x0: l.x0, width: l.width, top: y, height: l.height, baseline: y + l.baseline, first: l.first, last: k == paraLines.count - 1, forced: l.forced, advances: l.advances))
        y += l.height
      }
      y += spacing(para.spaceAfter, lastSingle)
    }
    height = y
  }

  /// Draws the text with its top at [top], between [left] and [right], on a y-down context.
  func draw(_ cg: CGContext, left: Double, top: Double, right: Double) {
    for l in lines {
      let p = paras[l.para]
      let para = p.para
      let rtl = para.rtl
      let y = top + l.baseline
      let areaL = rtl ? left : left + l.x0
      let areaR = rtl ? right - l.x0 : right
      let free = (areaR - areaL) - l.width
      let justify = (para.align == .justify && !l.last && !l.forced) || para.align == .distributed
      let startX: Double
      switch para.align {
      case _ where justify: startX = rtl ? areaR - l.width - free : areaL
      case .center: startX = areaL + free / 2
      case .right: startX = areaR - l.width
      default: startX = areaL
      }
      var adv = l.advances
      if justify && free > 0 {
        let spaces = (l.start..<max(l.start, l.end)).filter { p.text.character(at: $0) == 32 }
        if !spaces.isEmpty {
          for k in spaces { adv[k] += free / Double(spaces.count) }
        } else if para.align == .distributed && l.end - l.start > 1 {
          for k in l.start..<(l.end - 1) { adv[k] += free / Double(l.end - l.start - 1) }
        }
      }
      if l.first { drawBullet(cg, para, left: left, right: right, y: y) }
      if l.end > l.start { drawRuns(cg, p, l, adv, x: startX, y: y, rtl: rtl) }
    }
  }

  private func drawBullet(_ cg: CGContext, _ para: PPT.Para, left: Double, right: Double, y: Double) {
    guard let b = para.bullet else { return }
    let bx = para.marL + para.indent
    if let g = b.glyph {
      let s = b.size
      let w = g.advance * s
      let x = para.rtl ? right - bx - w : left + bx
      let l0 = x + g.x0 * s, r0 = x + g.x1 * s, t0 = y - g.y1 * s, b0 = y - g.y0 * s
      let path = CGMutablePath()
      let mx = (l0 + r0) / 2, my = (t0 + b0) / 2
      switch g.kind {
      case .triRight: path.addLines(between: [CGPoint(x: l0, y: t0), CGPoint(x: r0, y: my), CGPoint(x: l0, y: b0)])
      case .triLeft: path.addLines(between: [CGPoint(x: r0, y: t0), CGPoint(x: l0, y: my), CGPoint(x: r0, y: b0)])
      case .triUp: path.addLines(between: [CGPoint(x: l0, y: b0), CGPoint(x: mx, y: t0), CGPoint(x: r0, y: b0)])
      case .triDown: path.addLines(between: [CGPoint(x: l0, y: t0), CGPoint(x: mx, y: b0), CGPoint(x: r0, y: t0)])
      case .square: path.addRect(CGRect(x: l0, y: t0, width: r0 - l0, height: b0 - t0))
      case .circle: path.addEllipse(in: CGRect(x: l0, y: t0, width: r0 - l0, height: b0 - t0))
      case .diamond: path.addLines(between: [CGPoint(x: mx, y: t0), CGPoint(x: r0, y: my), CGPoint(x: mx, y: b0), CGPoint(x: l0, y: my)])
      case .squareOutline, .boxShadow, .circleOutline:
        let t = (r0 - l0) * 0.08
        let outer = CGRect(x: l0, y: t0, width: r0 - l0, height: b0 - t0)
        if g.kind == .circleOutline {
          path.addEllipse(in: outer)
          path.addEllipse(in: outer.insetBy(dx: t, dy: t))
        } else {
          path.addRect(outer)
          path.addRect(outer.insetBy(dx: t, dy: t))
          if g.kind == .boxShadow {
            path.addRect(CGRect(x: r0, y: t0 + t * 2, width: t * 1.5, height: b0 - t0 - t * 0.5))
            path.addRect(CGRect(x: l0 + t * 2, y: b0, width: r0 - l0 - t * 2, height: t * 1.5))
          }
        }
      }
      path.closeSubpath()
      cg.setFillColor(SlideColor.cg(b.argb))
      cg.addPath(path)
      cg.fillPath(using: g.kind == .squareOutline || g.kind == .circleOutline || g.kind == .boxShadow ? .evenOdd : .winding)
      return
    }
    let f = SlideFonts.font(b.font ?? para.runs.first?.font ?? para.endFont, size: b.size, bold: false, italic: false)
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: b.text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): f.font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): SlideColor.cg(b.argb)]))
    let w = CTLineGetTypographicBounds(line, nil, nil, nil)
    let x = para.rtl ? right - bx - w : left + bx
    Self.drawLine(cg, line, x: x, y: y)
  }

  static func drawLine(_ cg: CGContext, _ line: CTLine, x: Double, y: Double) {
    cg.saveGState()
    cg.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
    cg.textPosition = CGPoint(x: x, y: y)
    CTLineDraw(line, cg)
    cg.restoreGState()
  }

  /// One line: its letters as an attributed line whose kerning puts each one where the layout
  /// placed it (the real font's widths, justification), drawn by Core Text in visual order.
  private func drawRuns(_ cg: CGContext, _ p: P, _ l: Line, _ adv: [Double], x: Double, y: Double, rtl: Bool) {
    let range = NSRange(location: l.start, length: l.end - l.start)
    let text = p.text.substring(with: range)
    let attr = NSMutableAttributedString(string: text)
    var k = l.start
    while k < l.end {
      let ri = p.runAt[k]
      var e = k
      while e < l.end && p.runAt[e] == ri { e += 1 }
      let r = p.para.runs[ri]
      attr.addAttributes(Self.attributes(p.fonts[ri], r), range: NSRange(location: k - l.start, length: e - k))
      k = e
    }
    // Each letter's place: kerning adds what the layout gives it beyond the font's own width
    // (tabs are spaces stretched to their stop).
    for i in l.start..<l.end {
      let extra = adv[i] - p.own[i]
      if abs(extra) > 0.001 { attr.addAttribute(NSAttributedString.Key(kCTKernAttributeName as String), value: extra, range: NSRange(location: i - l.start, length: 1)) }
    }
    var dir = rtl ? CTWritingDirection.rightToLeft : .leftToRight
    let style = withUnsafeBytes(of: &dir) { buf in
      var setting = CTParagraphStyleSetting(spec: .baseWritingDirection, valueSize: MemoryLayout<CTWritingDirection>.size, value: buf.baseAddress!)
      return CTParagraphStyleCreate(&setting, 1)
    }
    attr.addAttribute(NSAttributedString.Key(kCTParagraphStyleAttributeName as String), value: style, range: NSRange(location: 0, length: attr.length))
    let line = CTLineCreateWithAttributedString(attr)
    // Highlights, shadows, underlines and strikes per run.
    var k2 = l.start
    while k2 < l.end {
      let ri = p.runAt[k2]
      var e = k2
      while e < l.end && p.runAt[e] == ri { e += 1 }
      let r = p.para.runs[ri]
      let a = Double(CTLineGetOffsetForStringIndex(line, k2 - l.start, nil))
      let b = Double(CTLineGetOffsetForStringIndex(line, e - l.start, nil))
      let x0 = x + min(a, b), x1 = x + max(a, b)
      let shift = r.baseline != 0 ? -r.baseline * r.size * 1.5 : 0
      if let h = r.highlight {
        let f = PPT.Faces.of(r.font)
        cg.setFillColor(SlideColor.cg(h))
        cg.fill(CGRect(x: x0, y: y - f.ascent * r.size, width: x1 - x0, height: (f.ascent + f.descent) * r.size))
      }
      if r.underline || r.strike {
        cg.setFillColor(SlideColor.cg(r.argb))
        let t = max(r.size * 0.06, 0.5)
        if r.underline { cg.fill(CGRect(x: x0, y: y + shift + r.size * 0.12, width: x1 - x0, height: t)) }
        if r.strike { cg.fill(CGRect(x: x0, y: y + shift - r.size * 0.27, width: x1 - x0, height: t)) }
      }
      k2 = e
    }
    cg.saveGState()
    cg.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
    for run in (CTLineGetGlyphRuns(line) as? [CTRun]) ?? [] {
      let sr = CTRunGetStringRange(run)
      let ri = p.runAt[min(l.start + sr.location, max(l.start, l.end - 1))]
      let r = p.para.runs[ri]
      let shift = r.baseline != 0 ? -r.baseline * r.size * 1.5 : 0
      cg.saveGState()
      if let sh = r.shadow {
        let v = cg.ctm
        let off = CGSize(width: v.a * sh.dx + v.c * sh.dy, height: v.b * sh.dx + v.d * sh.dy)
        cg.setShadow(offset: off, blur: sh.blur * (v.a * v.a + v.b * v.b).squareRoot(), color: SlideColor.cg(sh.argb))
      }
      cg.textPosition = CGPoint(x: x, y: y + shift)
      if r.argb >> 24 != 0 { CTRunDraw(run, cg, CFRange(location: 0, length: 0)) }
      cg.restoreGState()
    }
    cg.restoreGState()
  }
}

/// Colours for Core Graphics.
enum SlideColor {
  static let space = CGColorSpace(name: CGColorSpace.sRGB)!

  static func cg(_ argb: UInt32) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat(argb >> 16 & 0xFF) / 255, CGFloat(argb >> 8 & 0xFF) / 255, CGFloat(argb & 0xFF) / 255, CGFloat(argb >> 24 & 0xFF) / 255])!
  }
}
