import CoreGraphics
import CoreText
import Foundation
import ImageIO
import TaliCore

/// Draws a slide onto a y-down context whose units are the slide's points (Android's
/// `SlidePainter.kt`, the same steps). [pixelsPerPoint] is how sharp pictures need to be decoded.
final class SlidePainter {
  private let deck: PPT.Deck
  private let pixelsPerPoint: Double
  private var images: [String: CGImage?] = [:]

  init(_ deck: PPT.Deck, pixelsPerPoint: Double) {
    self.deck = deck
    self.pixelsPerPoint = pixelsPerPoint
  }

  func draw(_ cg: CGContext, _ slide: PPT.Slide) {
    cg.saveGState()
    let all = CGRect(x: 0, y: 0, width: deck.width, height: deck.height)
    cg.clip(to: all)
    paintFill(cg, slide.background, all, nil)
    for el in slide.elements { element(cg, el) }
    cg.restoreGState()
  }

  private func element(_ cg: CGContext, _ el: PPT.El) {
    switch el {
    case .shape(let s): shape(cg, s)
    case .picture(let p): picture(cg, p)
    case .group(let box, let kids):
      cg.saveGState()
      if box.rot != 0 { rotate(cg, box.rot, box.cx, box.cy) }
      for k in kids { element(cg, k) }
      cg.restoreGState()
    case .table(let t): table(cg, t)
    case .chart(let box, let chart): SlideChartPainter(cg, chart, box).draw()
    }
  }

  private func rotate(_ cg: CGContext, _ deg: Double, _ cx: Double, _ cy: Double) {
    cg.translateBy(x: cx, y: cy)
    cg.rotate(by: deg * .pi / 180)
    cg.translateBy(x: -cx, y: -cy)
  }

  /// Into the box's own coordinates: turned about its middle, flipped when asked.
  private func placed(_ cg: CGContext, _ box: PPT.Box, flips: Bool) {
    cg.translateBy(x: box.x, y: box.y)
    if box.rot != 0 { rotate(cg, box.rot, box.w / 2, box.h / 2) }
    if flips && box.flipH {
      cg.translateBy(x: box.w, y: 0)
      cg.scaleBy(x: -1, y: 1)
    }
    if flips && box.flipV {
      cg.translateBy(x: 0, y: box.h)
      cg.scaleBy(x: 1, y: -1)
    }
  }

  static func path(_ g: PPT.GeoPath) -> CGPath {
    let p = CGMutablePath()
    var started = false
    for c in g.cmds {
      switch c {
      case .move(let x, let y):
        p.move(to: CGPoint(x: x, y: y))
        started = true
      case .line(let x, let y):
        if !started { p.move(to: CGPoint(x: x, y: y)); started = true } else { p.addLine(to: CGPoint(x: x, y: y)) }
      case .cubic(let x1, let y1, let x2, let y2, let x, let y):
        if !started { p.move(to: CGPoint(x: x1, y: y1)); started = true }
        p.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: x1, y: y1), control2: CGPoint(x: x2, y: y2))
      case .close:
        if started { p.closeSubpath() }
      }
    }
    return p
  }

  private func shape(_ cg: CGContext, _ s: PPT.Shape) {
    let box = s.box
    cg.saveGState()
    placed(cg, box, flips: true)
    let paths = s.paths.map { ($0, Self.path($0)) }
    let bounds = CGRect(x: 0, y: 0, width: box.w, height: box.h)
    if let sh = s.shadow, !s.fill.isNone, sh.shaped {
      // The shadow falls the same way on the slide whichever way the shape is turned.
      let a = -box.rot * .pi / 180
      var dx = sh.dx * cos(a) - sh.dy * sin(a), dy = sh.dx * sin(a) + sh.dy * cos(a)
      if box.flipH { dx = -dx }
      if box.flipV { dy = -dy }
      let outline = CGMutablePath()
      for (g, p) in paths where g.filled { outline.addPath(p) }
      shapedShadow(cg, sh, box, dx: dx, dy: dy, outline, lineWidth: 0)
    } else if let sh = s.shadow, !s.fill.isNone {
      cg.saveGState()
      shadow(cg, sh)
      cg.setFillColor(SlideColor.cg(sh.argb))
      for (g, p) in paths where g.filled {
        cg.addPath(p)
        cg.fillPath()
      }
      cg.restoreGState()
    }
    let outline = CGMutablePath()
    for (g, p) in paths where g.filled { outline.addPath(p) }
    if let glow = s.effects?.glow, !s.fill.isNone { self.glow(cg, glow, outline, box) }
    // The reflection shows the text too (in the shape's own frame: only when it isn't mirrored or a SmartArt box).
    var reflectedText: (() -> Void)?
    if let t = s.text, s.textBox == nil, !box.flipH, !box.flipV {
      let r = s.textRect
      reflectedText = { self.text(cg, t, CGRect(x: r.l, y: r.t, width: r.r - r.l, height: r.b - r.t)) }
    }
    withEffects(cg, s.effects, box, outline, reflected: reflectedText) {
      for (g, p) in paths where g.filled { paintFill(cg, s.fill, bounds, p, shade: g.shade) }
      if let ln = s.line { for (g, p) in paths where g.stroked { stroke(cg, ln, p, g) } }
    }
    cg.restoreGState()
    guard let t = s.text else { return }
    if let tb = s.textBox {
      cg.saveGState()
      cg.translateBy(x: tb.x, y: tb.y)
      if tb.rot != 0 { rotate(cg, tb.rot, tb.w / 2, tb.h / 2) }
      text(cg, t, CGRect(x: 0, y: 0, width: tb.w, height: tb.h))
      cg.restoreGState()
      return
    }
    // Text turns with the shape but never mirrors; upside-down when flipped vertically.
    cg.saveGState()
    cg.translateBy(x: box.x, y: box.y)
    if box.rot != 0 { rotate(cg, box.rot, box.w / 2, box.h / 2) }
    if box.flipV { rotate(cg, 180, box.w / 2, box.h / 2) }
    let r = s.textRect
    let tl = box.flipH ? box.w - r.r : r.l
    text(cg, t, CGRect(x: tl, y: r.t, width: r.r - r.l, height: r.b - r.t))
    cg.restoreGState()
  }

  /// A shadow falling the same way on the slide whatever the context's turn (offsets are in device space).
  private func shadow(_ cg: CGContext, _ sh: PPT.Shadow) {
    let v = cg.ctm
    let off = CGSize(width: v.a * sh.dx + v.c * sh.dy, height: v.b * sh.dx + v.d * sh.dy)
    cg.setShadow(offset: off, blur: sh.blur * (v.a * v.a + v.b * v.b).squareRoot(), color: SlideColor.cg(sh.argb))
  }

  /// A text body in [rect] (insets inside it), shrunk to fit when it asks and overflows.
  func text(_ cg: CGContext, _ t: PPT.TextBody, _ rect0: CGRect) {
    if t.paragraphs.allSatisfy({ $0.runs.isEmpty && $0.bullet == nil }) { return }
    cg.saveGState()
    var rect = rect0
    if t.vert == 90 || t.vert == 270 {
      rotate(cg, t.vert == 90 ? 90 : -90, rect0.midX, rect0.midY)
      rect = CGRect(x: rect0.midX - rect0.height / 2, y: rect0.midY - rect0.width / 2, width: rect0.height, height: rect0.width)
    }
    let left = rect.minX + t.insetL, right = rect.maxX - t.insetR
    let top = rect.minY + t.insetT, bottom = rect.maxY - t.insetB
    var layout = SlideTextLayout(t, width: max(1, right - left))
    // Shrink on overflow, as PowerPoint works it out when nothing was saved: line spacing tightens
    // by up to 20% first, then the text shrinks in steps of 7.5%.
    if t.autofit && layout.height > bottom - top + 0.5 {
      let tries: [(Double, Double)] = [(1, 0.1), (1, 0.2)] + (1...10).map { (1 - 0.075 * Double($0), 0.2) }
      for (fs, red) in tries {
        layout = SlideTextLayout(t, width: max(1, right - left), fontScale: fs, lineReduction: red)
        if layout.height <= bottom - top + 0.5 { break }
      }
    }
    let y: Double
    switch t.anchor {
    case 1: y = top + (bottom - top - layout.height) / 2
    case 2: y = bottom - layout.height
    default: y = top
    }
    if t.anchorCenter {
      let dx = ((right - left) - layout.contentWidth) / 2
      layout.draw(cg, left: left + dx, top: y, right: left + dx + layout.contentWidth)
    } else {
      layout.draw(cg, left: left, top: y, right: right)
    }
    cg.restoreGState()
  }

  private func paintFill(_ cg: CGContext, _ fill: PPT.Fill, _ bounds: CGRect, _ path: CGPath?, shade: Double = 0) {
    switch fill {
    case .none: return
    case .solid(let c):
      cg.setFillColor(SlideColor.cg(PPT.ColorScheme.shaded(c, shade)))
      if let path {
        cg.addPath(path)
        cg.fillPath()
      } else {
        cg.fill(bounds)
      }
    case .pattern(let fg, let bg, let share):
      cg.setFillColor(SlideColor.cg(PPT.ColorScheme.shaded(PPT.ColorScheme.mix(bg, fg, share), shade)))
      if let path {
        cg.addPath(path)
        cg.fillPath()
      } else {
        cg.fill(bounds)
      }
    case .gradient(let stops0, let angle, let radial, let fx, let fy, let scaled):
      let stops = PPT.ColorScheme.linearStops(stops0)
      let colors = (stops.count == 1 ? [stops[0], stops[0]] : stops).map { SlideColor.cg(PPT.ColorScheme.shaded($0.argb, shade)) } as CFArray
      var locations: [CGFloat] = stops.count == 1 ? [0, 1] : stops.map { CGFloat(min(max($0.pos, 0), 1)) }
      guard let gradient = CGGradient(colorsSpace: SlideColor.space, colors: colors, locations: &locations) else { return }
      cg.saveGState()
      if let path {
        cg.addPath(path)
        cg.clip()
      } else {
        cg.clip(to: bounds)
      }
      let options: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
      if radial {
        let c = CGPoint(x: bounds.minX + bounds.width * fx, y: bounds.minY + bounds.height * fy)
        let r = [hypot(c.x - bounds.minX, c.y - bounds.minY), hypot(bounds.maxX - c.x, c.y - bounds.minY), hypot(c.x - bounds.minX, bounds.maxY - c.y), hypot(bounds.maxX - c.x, bounds.maxY - c.y)].max() ?? 1
        cg.drawRadialGradient(gradient, startCenter: c, startRadius: 0, endCenter: c, endRadius: max(r, 1), options: options)
      } else {
        let a = angle * .pi / 180
        let dx = cos(a), dy = sin(a)
        if scaled {
          // Set in a unit square, then stretched over the box.
          cg.translateBy(x: bounds.minX, y: bounds.minY)
          cg.scaleBy(x: max(bounds.width, 0.01), y: max(bounds.height, 0.01))
          let half = (abs(dx) + abs(dy)) / 2
          cg.drawLinearGradient(gradient, start: CGPoint(x: 0.5 - dx * half, y: 0.5 - dy * half), end: CGPoint(x: 0.5 + dx * half, y: 0.5 + dy * half), options: options)
        } else {
          let half = (abs(bounds.width * dx) + abs(bounds.height * dy)) / 2
          cg.drawLinearGradient(gradient, start: CGPoint(x: bounds.midX - dx * half, y: bounds.midY - dy * half), end: CGPoint(x: bounds.midX + dx * half, y: bounds.midY + dy * half), options: options)
        }
      }
      cg.restoreGState()
    case .picture(let image, let crop, let tile, let alpha, let recolor):
      guard let img = bitmap(image, recolor) else { return }
      cg.saveGState()
      if let path {
        cg.addPath(path)
        cg.clip()
      } else {
        cg.clip(to: bounds)
      }
      cg.setAlpha(alpha)
      if tile {
        let w = Double(img.width) / pixelsPerPoint, h = Double(img.height) / pixelsPerPoint
        var y = bounds.minY
        while y < bounds.maxY && w > 0.5 && h > 0.5 {
          var x = bounds.minX
          while x < bounds.maxX {
            drawImage(cg, img, CGRect(x: x, y: y, width: w, height: h))
            x += w
          }
          y += h
        }
      } else {
        drawCropped(cg, img, crop, bounds)
      }
      cg.restoreGState()
    }
  }

  /// A picture into [rect] on a y-down context (Core Graphics draws pictures y-up).
  private func drawImage(_ cg: CGContext, _ img: CGImage, _ rect: CGRect) {
    cg.saveGState()
    cg.translateBy(x: rect.minX, y: rect.maxY)
    cg.scaleBy(x: 1, y: -1)
    cg.interpolationQuality = .high
    cg.draw(img, in: CGRect(origin: .zero, size: rect.size))
    cg.restoreGState()
  }

  private func drawCropped(_ cg: CGContext, _ img: CGImage, _ crop: PPT.Crop, _ bounds: CGRect) {
    let fw = 1 - crop.l - crop.r, fh = 1 - crop.t - crop.b
    guard fw > 1e-4, fh > 1e-4 else { return }
    let iw = bounds.width / fw, ih = bounds.height / fh
    cg.saveGState()
    cg.clip(to: bounds)
    drawImage(cg, img, CGRect(x: bounds.minX - crop.l * iw, y: bounds.minY - crop.t * ih, width: iw, height: ih))
    cg.restoreGState()
  }

  private func stroke(_ cg: CGContext, _ ln: PPT.Line, _ path: CGPath, _ g: PPT.GeoPath) {
    guard let color = ln.fill.color else { return }
    let w = max(ln.width, 0.25)
    cg.saveGState()
    cg.setStrokeColor(SlideColor.cg(color))
    cg.setLineWidth(w)
    cg.setLineCap(ln.cap == 1 ? .round : ln.cap == 2 ? .square : .butt)
    cg.setLineJoin(ln.join == 1 ? .bevel : ln.join == 2 ? .miter : .round)
    cg.setMiterLimit(8)
    if let d = ln.dash {
      var iv = d.map { $0 * w }
      // Round and square caps grow each dash by the width: take it off the dash, give it to the gap.
      if ln.cap != 0 {
        for i in stride(from: 0, to: iv.count, by: 2) {
          let cut = min(iv[i] - 0.01, w)
          iv[i] -= cut
          if i + 1 < iv.count { iv[i + 1] += cut }
        }
      }
      cg.setLineDash(phase: 0, lengths: iv.map { CGFloat($0) })
    }
    cg.addPath(path)
    cg.strokePath()
    cg.restoreGState()
    let open = !g.cmds.contains { if case .close = $0 { true } else { false } }
    if open && (ln.head != nil || ln.tail != nil) { arrows(cg, ln, g, color, w) }
  }

  /// Arrowheads at an open path's ends, along its first and last pieces.
  private func arrows(_ cg: CGContext, _ ln: PPT.Line, _ g: PPT.GeoPath, _ color: UInt32, _ w: Double) {
    var pts: [(Double, Double, Double, Double)] = [] // each piece: from, to (control point side)
    var cur = (0.0, 0.0)
    for c in g.cmds {
      switch c {
      case .move(let x, let y): cur = (x, y)
      case .line(let x, let y):
        pts.append((cur.0, cur.1, x, y))
        cur = (x, y)
      case .cubic(let x1, let y1, let x2, let y2, let x, let y):
        // Start along the first control point, end along the second.
        pts.append((cur.0, cur.1, x1 == cur.0 && y1 == cur.1 ? x2 : x1, y1 == cur.1 && x1 == cur.0 ? y2 : y1))
        pts.append((x2 == x && y2 == y ? x1 : x2, y2 == y && x2 == x ? y1 : y2, x, y))
        cur = (x, y)
      case .close: break
      }
    }
    guard let first = pts.first, let last = pts.last else { return }
    if let h = ln.head { arrowHead(cg, h, first.0, first.1, first.0 - first.2, first.1 - first.3, color, w) }
    if let t = ln.tail { arrowHead(cg, t, last.2, last.3, last.2 - last.0, last.3 - last.1, color, w) }
  }

  /// An arrowhead with its tip at (x, y), pointing along (dx, dy). Sizes as PowerPoint's: 2, 3 or 5 line widths.
  private func arrowHead(_ cg: CGContext, _ e: PPT.ArrowEnd, _ x: Double, _ y: Double, _ dx0: Double, _ dy0: Double, _ color: UInt32, _ w0: Double) {
    let n = hypot(dx0, dy0)
    guard n > 0 else { return }
    let dx = dx0 / n, dy = dy0 / n
    let w = max(w0, 1)
    let sizes = [2.0, 3.0, 5.0]
    let hw = sizes[e.w] * w / 2, hl = sizes[e.len] * w
    let nx = -dy, ny = dx
    let p = CGMutablePath()
    cg.saveGState()
    cg.setFillColor(SlideColor.cg(color))
    cg.setStrokeColor(SlideColor.cg(color))
    switch e.kind {
    case "triangle":
      p.addLines(between: [CGPoint(x: x, y: y), CGPoint(x: x - dx * hl + nx * hw, y: y - dy * hl + ny * hw), CGPoint(x: x - dx * hl - nx * hw, y: y - dy * hl - ny * hw)])
      p.closeSubpath()
      cg.addPath(p)
      cg.fillPath()
    case "stealth":
      p.addLines(between: [CGPoint(x: x, y: y), CGPoint(x: x - dx * hl + nx * hw, y: y - dy * hl + ny * hw), CGPoint(x: x - dx * hl * 0.6, y: y - dy * hl * 0.6), CGPoint(x: x - dx * hl - nx * hw, y: y - dy * hl - ny * hw)])
      p.closeSubpath()
      cg.addPath(p)
      cg.fillPath()
    case "arrow":
      p.addLines(between: [CGPoint(x: x - dx * hl + nx * hw, y: y - dy * hl + ny * hw), CGPoint(x: x, y: y), CGPoint(x: x - dx * hl - nx * hw, y: y - dy * hl - ny * hw)])
      cg.setLineWidth(w0)
      cg.setLineCap(.round)
      cg.setLineJoin(.round)
      cg.addPath(p)
      cg.strokePath()
    case "diamond":
      p.addLines(between: [CGPoint(x: x + dx * hl / 2, y: y + dy * hl / 2), CGPoint(x: x + nx * hw, y: y + ny * hw), CGPoint(x: x - dx * hl / 2, y: y - dy * hl / 2), CGPoint(x: x - nx * hw, y: y - ny * hw)])
      p.closeSubpath()
      cg.addPath(p)
      cg.fillPath()
    case "oval":
      cg.translateBy(x: x, y: y)
      cg.rotate(by: atan2(dy, dx))
      cg.fillEllipse(in: CGRect(x: -hl / 2, y: -hw, width: hl, height: hw * 2))
    default: break
    }
    cg.restoreGState()
  }

  // MARK: pictures

  /// A picture from the deck, decoded about as sharp as the whole slide could need, recoloured.
  private func bitmap(_ path: String, _ recolor: PPT.Recolor?) -> CGImage? {
    let key = path + (recolor == nil ? "" : "#\(recolor!.duoDark ?? 0)-\(recolor!.duoLight ?? 0)-\(recolor!.grey)-\(recolor!.bright)-\(recolor!.contrast)")
    if let hit = images[key] { return hit }
    var img: CGImage?
    if let data = deck.images(path), let src = CGImageSourceCreateWithData(data as CFData, nil) {
      let need = min(max(max(deck.width, deck.height) * pixelsPerPoint, 256), 4096)
      let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: need, kCGImageSourceCreateThumbnailWithTransform: true]
      img = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
      if let r = recolor, let i = img { img = Self.recolored(i, r) }
    }
    images[key] = img
    return img
  }

  /// A picture's colour changes, pixel by pixel: greyscale, contrast and brightness, then duotone.
  static func recolored(_ img: CGImage, _ r: PPT.Recolor) -> CGImage? {
    let w = img.width, h = img.height
    guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: SlideColor.space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let data = ctx.data else { return img }
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    let px = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
    let c = max(1 + r.contrast, 0)
    let off = r.bright * 255 + 128 * (1 - c)
    let duo = r.duoDark.flatMap { d in r.duoLight.map { (d, $0) } }
    for i in stride(from: 0, to: w * h * 4, by: 4) {
      let a = Double(px[i + 3])
      if a == 0 { continue }
      // Un-premultiplied.
      var cr = Double(px[i]) * 255 / a, cgg = Double(px[i + 1]) * 255 / a, cb = Double(px[i + 2]) * 255 / a
      if r.grey {
        let y = 0.213 * cr + 0.715 * cgg + 0.072 * cb
        cr = y; cgg = y; cb = y
      }
      if r.bright != 0 || r.contrast != 0 {
        cr = cr * c + off; cgg = cgg * c + off; cb = cb * c + off
      }
      if let (d, l) = duo {
        let lum = (0.299 * cr + 0.587 * cgg + 0.114 * cb) / 255
        cr = (PPT.ColorScheme.r(d) + (PPT.ColorScheme.r(l) - PPT.ColorScheme.r(d)) * lum) * 255
        cgg = (PPT.ColorScheme.g(d) + (PPT.ColorScheme.g(l) - PPT.ColorScheme.g(d)) * lum) * 255
        cb = (PPT.ColorScheme.b(d) + (PPT.ColorScheme.b(l) - PPT.ColorScheme.b(d)) * lum) * 255
      }
      px[i] = UInt8(min(max(cr * a / 255, 0), 255))
      px[i + 1] = UInt8(min(max(cgg * a / 255, 0), 255))
      px[i + 2] = UInt8(min(max(cb * a / 255, 0), 255))
    }
    return ctx.makeImage()
  }

  private func picture(_ cg: CGContext, _ pic: PPT.Picture) {
    guard let img = bitmap(pic.image, pic.recolor) else { return }
    let box = pic.box
    cg.saveGState()
    placed(cg, box, flips: true)
    let bounds = CGRect(x: 0, y: 0, width: box.w, height: box.h)
    let clip = pic.clip.map { $0.map(Self.path) }
    if let sh = pic.shadow, sh.shaped {
      let outline = CGMutablePath()
      if let clip { for p in clip { outline.addPath(p) } } else { outline.addRect(bounds) }
      shapedShadow(cg, sh, box, dx: sh.dx, dy: sh.dy, outline, lineWidth: pic.line.flatMap { $0.fill.color != nil ? $0.width : nil } ?? 0)
    } else if let sh = pic.shadow {
      cg.saveGState()
      shadow(cg, sh)
      cg.setFillColor(SlideColor.cg(sh.argb))
      if let clip { for p in clip { cg.addPath(p) } } else { cg.addRect(bounds) }
      // The shadow is of the whole picture, its frame included (PowerPoint's framed picture styles).
      if let ln = pic.line, ln.fill.color != nil {
        cg.setStrokeColor(SlideColor.cg(sh.argb))
        cg.setLineWidth(ln.width)
        cg.setLineJoin(.miter)
        cg.drawPath(using: .fillStroke)
      } else {
        cg.fillPath()
      }
      cg.restoreGState()
    }
    let outline = CGMutablePath()
    if let clip { for p in clip { outline.addPath(p) } } else { outline.addRect(bounds) }
    if let glow = pic.effects?.glow { self.glow(cg, glow, outline, box) }
    withEffects(cg, pic.effects, box, outline) {
      cg.saveGState()
      if clip != nil {
        cg.addPath(outline)
        cg.clip()
      }
      cg.setAlpha(pic.alpha)
      drawCropped(cg, img, pic.crop, bounds)
      cg.restoreGState()
      if let ln = pic.line {
        if let shapes = pic.clip {
          for g in shapes { stroke(cg, ln, Self.path(g), g) }
        } else {
          stroke(cg, ln, CGPath(rect: bounds, transform: nil), PPT.GeoPath(cmds: [.close]))
        }
      }
    }
    cg.restoreGState()
  }

  // MARK: effects

  /// A shadow scaled and skewed about its anchor in the box (a flattened "floor" shadow), drawn as a
  /// blurred mask: a CG shadow would show the squashed shape it's cast from.
  private func shapedShadow(_ cg: CGContext, _ sh: PPT.Shadow, _ box: PPT.Box, dx: Double, dy: Double, _ outline: CGPath, lineWidth: Double) {
    // The box's own frame on the slide (turn and mirroring), so a level shadow can be shaped on the slide.
    var frame = CGAffineTransform.identity
    if !sh.turns {
      let c = CGAffineTransform(translationX: box.w / 2, y: box.h / 2)
      var m = CGAffineTransform.identity
      if box.flipV { m = m.concatenating(CGAffineTransform(scaleX: 1, y: -1)) }
      if box.flipH { m = m.concatenating(CGAffineTransform(scaleX: -1, y: 1)) }
      m = m.concatenating(CGAffineTransform(rotationAngle: box.rot * .pi / 180))
      frame = c.inverted().concatenating(m).concatenating(c)
    }
    // Anchored on the box as it is before turning (as PowerPoint does).
    let r = CGRect(x: 0, y: 0, width: box.w, height: box.h)
    let ax = ["tl", "l", "bl"].contains(sh.align) ? r.minX : ["tr", "r", "br"].contains(sh.align) ? r.maxX : r.midX
    let ay = ["tl", "t", "tr"].contains(sh.align) ? r.minY : ["bl", "b", "br"].contains(sh.align) ? r.maxY : r.midY
    var t = frame
      .concatenating(CGAffineTransform(translationX: -ax, y: -ay))
      .concatenating(CGAffineTransform(scaleX: sh.sx, y: sh.sy))
      .concatenating(CGAffineTransform(a: 1, b: tan(sh.ky * .pi / 180), c: tan(sh.kx * .pi / 180), d: 1, tx: 0, ty: 0))
      .concatenating(CGAffineTransform(translationX: ax, y: ay))
      .concatenating(frame.inverted())
      .concatenating(CGAffineTransform(translationX: dx, y: dy))
    guard let path = outline.copy(using: &t) else { return }
    let reach = sh.blur * 2 + lineWidth + 2
    let room = path.boundingBox.insetBy(dx: -reach, dy: -reach)
    guard room.width > 0, room.height > 0, let mask = Self.blurredMask(room, blur: sh.blur, { m in
      m.addPath(path)
      if lineWidth > 0 {
        m.setLineWidth(lineWidth * (abs(sh.sx * sh.sy)).squareRoot())
        m.setLineJoin(.miter)
        m.drawPath(using: .fillStroke)
      } else {
        m.fillPath()
      }
    }) else { return }
    cg.saveGState()
    cg.clip(to: room, mask: mask)
    cg.setFillColor(SlideColor.cg(sh.argb))
    cg.fill(room)
    cg.restoreGState()
  }

  /// A soft colour round [outline], reaching about [radius] out from it, under the shape.
  private func glow(_ cg: CGContext, _ g: PPT.Glow, _ outline: CGPath, _ box: PPT.Box) {
    let room = CGRect(x: -g.radius * 2, y: -g.radius * 2, width: box.w + g.radius * 4, height: box.h + g.radius * 4)
    guard let mask = Self.blurredMask(room, blur: g.radius * Self.glowBlur, { m in
      m.addPath(outline)
      m.setLineWidth(g.radius)
      m.setLineJoin(.round)
      m.drawPath(using: .fillStroke)
    }) else { return }
    cg.saveGState()
    cg.clip(to: room, mask: mask)
    cg.setFillColor(SlideColor.cg(g.argb))
    cg.fill(room)
    cg.restoreGState()
  }

  /// Draws [body] with its edges faded (soft edges: the outline shrunk and blurred, so it reaches
  /// nothing at the edge and everything a radius in, like PowerPoint), then its reflection under it
  /// (with [reflected] drawn in it too: the shape's text).
  private func withEffects(_ cg: CGContext, _ fx: PPT.Effects?, _ box: PPT.Box, _ outline: CGPath, reflected: (() -> Void)? = nil, _ body: () -> Void) {
    guard let fx else { return body() }
    let soft = fx.softEdge
    var softMask: CGImage?
    let room = CGRect(x: -soft, y: -soft, width: box.w + soft * 2, height: box.h + soft * 2)
    if soft > 0.1 {
      let sx = max(0.01, (box.w - 2 * Self.softInset * soft) / box.w), sy = max(0.01, (box.h - 2 * Self.softInset * soft) / box.h)
      var k = CGAffineTransform(translationX: box.w / 2, y: box.h / 2).scaledBy(x: sx, y: sy).translatedBy(x: -box.w / 2, y: -box.h / 2)
      let inner = outline.copy(using: &k) ?? outline
      softMask = Self.blurredMask(room, blur: soft * Self.softBlur) { m in
        m.addPath(inner)
        m.fillPath()
      }
    }
    func faded() {
      guard let softMask else { return body() }
      cg.saveGState()
      cg.clip(to: room, mask: softMask)
      body()
      cg.restoreGState()
    }
    faded()
    guard let r = fx.reflection else { return }
    let top = box.h + r.dist, height = box.h * r.scaleY
    let area = CGRect(x: -box.w, y: top, width: box.w * 3, height: height)
    guard let fade = Self.fadeMask(r) else { return }
    cg.saveGState()
    cg.clip(to: area)
    cg.clip(to: area, mask: fade)
    cg.translateBy(x: 0, y: top + height)
    cg.scaleBy(x: 1, y: -r.scaleY)
    faded()
    reflected?()
    cg.restoreGState()
  }

  /// Blur radii against the effect's radius, as on Android (CG's shadow blur is about twice the
  /// Gaussian's deviation; Android's blur radius about 1.73 times it).
  private static let softBlur = 0.79
  private static let glowBlur = 0.52
  /// How far in a soft edge is half faded, against its radius.
  private static let softInset = 0.85
  private static let maskScale = 3.0

  /// A grey mask over [room] (white = shown): what [draw] fills, blurred by [blur] points. Drawn
  /// unflipped, so it lines up when clipped to in the y-down slide context.
  private static func blurredMask(_ room: CGRect, blur: Double, _ draw: (CGContext) -> Void) -> CGImage? {
    let k = min(maskScale, 2400 / max(room.width, room.height))
    let w = max(1, Int((room.width * k).rounded(.up))), h = max(1, Int((room.height * k).rounded(.up)))
    guard let m = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
    m.setFillColor(gray: 0, alpha: 1)
    m.fill(CGRect(x: 0, y: 0, width: w, height: h))
    // Drawn off to the left with its shadow thrown back into the picture: only the blurred shadow lands.
    let away = Double(w) + blur * k * 4 + 10
    m.setShadow(offset: CGSize(width: away, height: 0), blur: blur * k, color: CGColor(gray: 1, alpha: 1))
    m.scaleBy(x: k, y: k)
    m.translateBy(x: -room.minX - away / k, y: -room.minY)
    m.setFillColor(gray: 1, alpha: 1)
    m.setStrokeColor(gray: 1, alpha: 1)
    draw(m)
    return m.makeImage()
  }

  /// A reflection's fade, top to bottom: [startAlpha] down to [endAlpha] at [endPos] of its height.
  private static func fadeMask(_ r: PPT.Reflection) -> CGImage? {
    let h = 256
    guard let m = CGContext(data: nil, width: 1, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
    // Row y of the unflipped bitmap lands y down the area in the slide's y-down context.
    for y in 0..<h {
      let t = min(1, (Double(y) + 0.5) / Double(h) / max(r.endPos, 0.001))
      let a = r.startAlpha + (r.endAlpha - r.startAlpha) * t
      m.setFillColor(gray: a, alpha: 1)
      m.fill(CGRect(x: 0, y: y, width: 1, height: 1))
    }
    return m.makeImage()
  }

  // MARK: tables

  private func table(_ cg: CGContext, _ t: PPT.Table) {
    let box = t.box
    var xs = [0.0]
    for c in t.columns { xs.append(xs.last! + c) }
    func cellWidth(_ ci: Int, _ span: Int) -> Double { xs[min(ci + span, t.columns.count)] - xs[ci] }
    // Rows grow to fit their text.
    let heights: [Double] = t.rows.map { row in
      var h = row.height
      for (ci, cell) in row.cells.enumerated() where !cell.covered && cell.rowSpan <= 1 && ci < t.columns.count {
        guard let tx = cell.text else { continue }
        let w = cellWidth(ci, cell.span) - tx.insetL - tx.insetR
        h = max(h, SlideTextLayout(tx, width: max(1, w)).height + tx.insetT + tx.insetB)
      }
      return h
    }
    var ys = [0.0]
    for h in heights { ys.append(ys.last! + h) }
    cg.saveGState()
    cg.translateBy(x: box.x, y: box.y)
    if box.rot != 0 { rotate(cg, box.rot, box.w / 2, box.h / 2) }
    func rect(_ ri: Int, _ ci: Int, _ cell: PPT.TableCell) -> CGRect {
      let x0 = xs[ci], x1 = xs[min(ci + cell.span, t.columns.count)]
      let y0 = ys[ri], y1 = ys[min(ri + cell.rowSpan, t.rows.count)]
      return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }
    for (ri, row) in t.rows.enumerated() { for (ci, cell) in row.cells.enumerated() where !cell.covered && ci < t.columns.count { paintFill(cg, cell.fill, rect(ri, ci, cell), nil) } }
    for (ri, row) in t.rows.enumerated() { for (ci, cell) in row.cells.enumerated() where !cell.covered && ci < t.columns.count { if let tx = cell.text { text(cg, tx, rect(ri, ci, cell)) } } }
    for (ri, row) in t.rows.enumerated() {
      for (ci, cell) in row.cells.enumerated() where !cell.covered && ci < t.columns.count {
        let r = rect(ri, ci, cell)
        func edge(_ ln: PPT.Line?, _ a: CGPoint, _ b: CGPoint) {
          guard let ln, let c = ln.fill.color else { return }
          cg.saveGState()
          cg.setStrokeColor(SlideColor.cg(c))
          cg.setLineWidth(ln.width)
          if let d = ln.dash { cg.setLineDash(phase: 0, lengths: d.map { CGFloat($0 * ln.width) }) }
          cg.move(to: a)
          cg.addLine(to: b)
          cg.strokePath()
          cg.restoreGState()
        }
        edge(cell.left, CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.minX, y: r.maxY))
        edge(cell.top, CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY))
        edge(cell.right, CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY))
        edge(cell.bottom, CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY))
      }
    }
    cg.restoreGState()
  }
}
