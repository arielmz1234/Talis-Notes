import TaliCore
import UIKit

struct SelectionChrome {
  var frame: CGRect?
  var outline: [CGPoint] = []
  var resizeChip: CGPoint?
  var moveChip: CGPoint?
  var rotate: (at: CGPoint, stemFrom: CGFloat)?
  var dots: [CGPoint] = []
  /// A curve's add dots: smaller, filled blue with a white rim.
  var addDots: [CGPoint] = []
  /// A table's + dots: pulled they add columns or rows, tapped they add one.
  var plusDots: [CGPoint] = []
  static let plusRadius: CGFloat = 8.5
  var dotRadius: CGFloat = 6.5
  /// The joint of several lines: a dashed line along the longest, its dots (a dot in a halo), and the
  /// fixed end's small ring while one is dragged.
  var jointLine: (CGPoint, CGPoint)?
  var joints: [CGPoint] = []
  var jointPivot: CGPoint?
  var badges: [Measure.Badge] = []
  var angle: Measure.Badge?
  var hints: [(from: CGPoint, to: CGPoint, centre: Bool)] = []
  /// When a move or a dot drag ended: the chips, hidden meanwhile, fade back in from then.
  var chipsBackAt: Date?
  /// Where things snap (world units, drawn at [zoom]): dashed lines where they line up, a small cross where they touch.
  var guides: [SnapGuide] = []
  var zoom: CGFloat = 1

  var isEmpty: Bool {
    frame == nil && outline.isEmpty && resizeChip == nil && moveChip == nil && rotate == nil && dots.isEmpty && addDots.isEmpty && plusDots.isEmpty && badges.isEmpty && angle == nil && hints.isEmpty
      && guides.isEmpty && joints.isEmpty
  }

  /// The box round everything it draws, in the canvas's own coordinates; nil when there's nothing.
  @MainActor var extent: CGRect? {
    var box = CGRect.null
    func add(_ p: CGPoint, _ r: CGFloat) { box = box.union(CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)) }
    func addBadge(_ b: Measure.Badge) {
      let w = CGFloat(SelectionChromeView.badgeWidth(b.label)) + 12, h = CGFloat(Measure.badgeHeight) + 6
      box = box.union(CGRect(x: CGFloat(b.at.x) - w / 2, y: CGFloat(b.at.y) - h / 2, width: w, height: h))
    }
    if let frame { box = box.union(frame) }
    for p in outline { add(p, 2) }
    if let p = resizeChip { add(p, 16) }
    if let p = moveChip { add(p, 16) }
    if let r = rotate {
      add(r.at, 10)
      add(CGPoint(x: r.at.x, y: r.stemFrom), 2)
    }
    for d in dots + addDots { add(d, dotRadius + 4) }
    for d in plusDots { add(d, Self.plusRadius + 4) }
    for j in joints { add(j, 15) }
    if let l = jointLine {
      add(l.0, 6)
      add(l.1, 6)
    }
    for b in badges { addBadge(b) }
    if let angle { addBadge(angle) }
    for h in hints {
      add(h.from, 5)
      add(h.to, 5)
    }
    for g in guides {
      switch g {
      case let .align(vertical, at, from, to):
        let a = CGFloat(at) * zoom, lo = CGFloat(from) * zoom - 16, hi = CGFloat(to) * zoom + 16
        add(vertical ? CGPoint(x: a, y: lo) : CGPoint(x: lo, y: a), 2)
        add(vertical ? CGPoint(x: a, y: hi) : CGPoint(x: hi, y: a), 2)
      case let .touch(p): add(CGPoint(x: CGFloat(p.x) * zoom, y: CGFloat(p.y) * zoom), 6)
      }
    }
    return box.isNull ? nil : box
  }
}

final class SelectionChromeView: UIView {
  /// The colour family's accent (Settings › Colours), light or dark with the screen: the lasso, the
  /// selection's frame, the padlock and other marks on the page follow it (Android's `accentColor`).
  static var accent: UIColor {
    UIColor { t in UIColor(t.userInterfaceStyle == .dark ? ColorTheme.current.dark.accent : ColorTheme.current.light.accent) }
  }
  /// Blue, to stand apart from the lilac lasso (Android's `handleColor`).
  static let handle = UIColor(argb: Int32(bitPattern: 0xFF4F_7BE8))
  private static let badgeFont = UIFont.systemFont(ofSize: 12.5)
  private static let angleFont = UIFont.systemFont(ofSize: 13)
  private static let chipBack: TimeInterval = 0.16

  private var chrome = SelectionChrome()

  override init(frame: CGRect) {
    super.init(frame: frame)
    isOpaque = false
    backgroundColor = .clear
    isUserInteractionEnabled = false
    isHidden = true
    contentMode = .redraw
    layer.zPosition = 11
  }

  required init?(coder: NSCoder) { fatalError() }

  static func badgeWidth(_ label: String) -> Float {
    Float((label as NSString).size(withAttributes: [.font: badgeFont]).width) + 18
  }

  /// Whether what's drawn already covers all of it that's on screen now (or near it).
  func covers(over canvas: UIScrollView) -> Bool {
    if chrome.isEmpty { return true }
    let seen = canvas.bounds.insetBy(dx: -32, dy: -32)
    let want = (chrome.extent?.insetBy(dx: -8, dy: -8).intersection(seen) ?? .null).integral
    return want.isNull || want.isEmpty || (!isHidden && frame.contains(want))
  }

  func show(_ chrome: SelectionChrome, over canvas: UIScrollView) {
    self.chrome = chrome
    // Only as big as what it draws (and no bigger than the screen), in the canvas's own
    // coordinates: it's redrawn at every step of a drag, and redrawing a view the size of the
    // screen each time made carrying things choppy.
    let seen = canvas.bounds.insetBy(dx: -32, dy: -32)
    let area = (chrome.extent?.insetBy(dx: -8, dy: -8).intersection(seen) ?? .null).integral
    isHidden = chrome.isEmpty || area.isNull || area.isEmpty
    guard !isHidden else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    frame = area
    bounds.origin = area.origin
    CATransaction.commit()
    setNeedsDisplay()
  }

  override func draw(_ rect: CGRect) {
    guard let cg = UIGraphicsGetCurrentContext() else { return }
    let c = chrome
    cg.setLineCap(.round)
    cg.setLineJoin(.round)
    dashed(cg) {
      if let f = c.frame { cg.addPath(UIBezierPath(roundedRect: f, cornerRadius: 6).cgPath) }
      if let first = c.outline.first {
        cg.move(to: first)
        for p in c.outline.dropFirst() { cg.addLine(to: p) }
        cg.closePath()
      }
      if let r = c.rotate {
        cg.move(to: CGPoint(x: r.at.x, y: r.stemFrom))
        cg.addLine(to: CGPoint(x: r.at.x, y: r.at.y - 6.5))
      }
    }
    for h in c.hints { hint(cg, h.from, h.to, centre: h.centre) }
    if let r = c.rotate {
      disc(cg, r.at, 6.5)
      cg.addArc(center: r.at, radius: 3.2, startAngle: -.pi / 3, endAngle: -.pi / 3 + 280 * .pi / 180, clockwise: false)
      cg.setStrokeColor(Self.handle.cgColor)
      cg.setLineWidth(2)
      cg.strokePath()
    }
    joint(cg, c)
    for d in c.dots { disc(cg, d, c.dotRadius) }
    for d in c.addDots { addDot(cg, d, c.dotRadius * CGFloat(SelectionHandles.addDotScale)) }
    for d in c.plusDots { plusDot(cg, d) }
    chips(cg, c)
    for b in c.badges { badge(cg, b, Self.badgeFont, extra: 18) }
    if let a = c.angle { badge(cg, a, Self.angleFont, extra: 16) }
    for g in c.guides { guide(cg, g, zoom: c.zoom) }
  }

  private func guide(_ cg: CGContext, _ g: SnapGuide, zoom z: CGFloat) {
    cg.saveGState()
    defer { cg.restoreGState() }
    switch g {
    case let .align(vertical, at, from, to):
      let pad: CGFloat = 14
      let a = CGFloat(at) * z, lo = CGFloat(from) * z - pad, hi = CGFloat(to) * z + pad
      cg.setStrokeColor(Self.accent.cgColor)
      cg.setLineWidth(1.2)
      cg.setLineCap(.butt)
      cg.setLineDash(phase: 0, lengths: [5, 4])
      cg.move(to: vertical ? CGPoint(x: a, y: lo) : CGPoint(x: lo, y: a))
      cg.addLine(to: vertical ? CGPoint(x: a, y: hi) : CGPoint(x: hi, y: a))
      cg.strokePath()
    case let .touch(p):
      // A small cross where they meet, on a soft white halo so it reads over any line.
      let s = CGPoint(x: CGFloat(p.x) * z, y: CGFloat(p.y) * z), k: CGFloat = 2.6
      func cross() {
        cg.move(to: CGPoint(x: s.x - k, y: s.y - k))
        cg.addLine(to: CGPoint(x: s.x + k, y: s.y + k))
        cg.move(to: CGPoint(x: s.x - k, y: s.y + k))
        cg.addLine(to: CGPoint(x: s.x + k, y: s.y - k))
        cg.strokePath()
      }
      cg.setLineCap(.round)
      cg.setStrokeColor(UIColor.white.withAlphaComponent(0.9).cgColor)
      cg.setLineWidth(3.4)
      cross()
      cg.setStrokeColor(Self.accent.cgColor)
      cg.setLineWidth(1.4)
      cross()
    }
  }

  private func dashed(_ cg: CGContext, _ build: () -> Void) {
    cg.saveGState()
    build()
    cg.setStrokeColor(Self.accent.cgColor)
    cg.setLineWidth(1.5)
    cg.setLineCap(.butt)
    cg.setLineDash(phase: 0, lengths: [6, 4])
    cg.strokePath()
    cg.restoreGState()
  }

  /// Android's `drawLineJoint`.
  private func joint(_ cg: CGContext, _ c: SelectionChrome) {
    guard let line = c.jointLine else { return }
    cg.saveGState()
    cg.setStrokeColor(Self.handle.withAlphaComponent(0.6).cgColor)
    cg.setLineWidth(1.5)
    cg.setLineCap(.butt)
    cg.setLineDash(phase: 0, lengths: [4, 4])
    cg.move(to: line.0)
    cg.addLine(to: line.1)
    cg.strokePath()
    cg.restoreGState()
    if let p = c.jointPivot {
      let r = CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)
      cg.setFillColor(UIColor.white.cgColor)
      cg.fillEllipse(in: r)
      cg.setStrokeColor(Self.handle.cgColor)
      cg.setLineWidth(2)
      cg.strokeEllipse(in: r)
    }
    for at in c.joints {
      cg.setStrokeColor(Self.handle.withAlphaComponent(0.27).cgColor)
      cg.setLineWidth(5)
      cg.strokeEllipse(in: CGRect(x: at.x - 11.5, y: at.y - 11.5, width: 23, height: 23))
      disc(cg, at, 7)
      cg.setFillColor(Self.handle.cgColor)
      cg.fillEllipse(in: CGRect(x: at.x - 2.6, y: at.y - 2.6, width: 5.2, height: 5.2))
    }
  }

  private func disc(_ cg: CGContext, _ at: CGPoint, _ radius: CGFloat) {
    let r = CGRect(x: at.x - radius, y: at.y - radius, width: radius * 2, height: radius * 2)
    cg.setFillColor(UIColor.white.cgColor)
    cg.fillEllipse(in: r)
    cg.setStrokeColor(Self.handle.cgColor)
    cg.setLineWidth(2)
    cg.strokeEllipse(in: r)
  }

  /// A curve's add dot: filled in the dots' blue with a white rim, so it reads apart from the points.
  private func addDot(_ cg: CGContext, _ at: CGPoint, _ radius: CGFloat) {
    let rim = radius + 1.5
    cg.setFillColor(UIColor.white.cgColor)
    cg.fillEllipse(in: CGRect(x: at.x - rim, y: at.y - rim, width: rim * 2, height: rim * 2))
    cg.setFillColor(Self.handle.cgColor)
    cg.fillEllipse(in: CGRect(x: at.x - radius, y: at.y - radius, width: radius * 2, height: radius * 2))
  }

  private func plusDot(_ cg: CGContext, _ at: CGPoint) {
    addDot(cg, at, SelectionChrome.plusRadius)
    let arm = SelectionChrome.plusRadius / 2
    cg.setStrokeColor(UIColor.white.cgColor)
    cg.setLineWidth(1.8)
    cg.setLineCap(.round)
    cg.move(to: CGPoint(x: at.x - arm, y: at.y))
    cg.addLine(to: CGPoint(x: at.x + arm, y: at.y))
    cg.move(to: CGPoint(x: at.x, y: at.y - arm))
    cg.addLine(to: CGPoint(x: at.x, y: at.y + arm))
    cg.strokePath()
  }

  private func hint(_ cg: CGContext, _ from: CGPoint, _ to: CGPoint, centre: Bool) {
    let color = Self.accent.withAlphaComponent(200 / 255)
    cg.saveGState()
    cg.setStrokeColor(color.cgColor)
    cg.setLineWidth(2.4)
    cg.setLineDash(phase: 0, lengths: [0.1, 6])
    cg.move(to: from)
    cg.addLine(to: to)
    cg.strokePath()
    cg.restoreGState()
    if centre {
      cg.setFillColor(color.cgColor)
      cg.fillEllipse(in: CGRect(x: from.x - 3, y: from.y - 3, width: 6, height: 6))
    }
  }

  private func chips(_ cg: CGContext, _ c: SelectionChrome) {
    guard c.resizeChip != nil || c.moveChip != nil else { return }
    let back = c.chipsBackAt.map { min(max(Date().timeIntervalSince($0) / Self.chipBack, 0), 1) } ?? 1
    let shown = 1 - pow(1 - back, 3)
    func chip(_ at: CGPoint, _ glyph: () -> Void) {
      cg.saveGState()
      if back < 1 {
        cg.setAlpha(shown)
        cg.translateBy(x: at.x, y: at.y)
        cg.scaleBy(x: 0.85 + 0.15 * shown, y: 0.85 + 0.15 * shown)
        cg.translateBy(x: -at.x, y: -at.y)
      }
      disc(cg, at, 13)
      glyph()
      cg.setStrokeColor(Self.handle.cgColor)
      cg.strokePath()
      cg.restoreGState()
    }
    if let at = c.resizeChip {
      chip(at) {
        let a: CGFloat = 4.6, h: CGFloat = 3.2
        cg.setLineWidth(1.8)
        cg.move(to: CGPoint(x: at.x - a, y: at.y - a))
        cg.addLine(to: CGPoint(x: at.x + a, y: at.y + a))
        cg.move(to: CGPoint(x: at.x - a + h, y: at.y - a))
        cg.addLine(to: CGPoint(x: at.x - a, y: at.y - a))
        cg.addLine(to: CGPoint(x: at.x - a, y: at.y - a + h))
        cg.move(to: CGPoint(x: at.x + a - h, y: at.y + a))
        cg.addLine(to: CGPoint(x: at.x + a, y: at.y + a))
        cg.addLine(to: CGPoint(x: at.x + a, y: at.y + a - h))
      }
    }
    if let at = c.moveChip {
      chip(at) {
        let a: CGFloat = 7.2, h: CGFloat = 2.1
        cg.setLineWidth(1.6)
        cg.move(to: CGPoint(x: at.x - a, y: at.y))
        cg.addLine(to: CGPoint(x: at.x + a, y: at.y))
        cg.move(to: CGPoint(x: at.x, y: at.y - a))
        cg.addLine(to: CGPoint(x: at.x, y: at.y + a))
        for (dx, dy): (CGFloat, CGFloat) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
          let tx = at.x + dx * a, ty = at.y + dy * a
          cg.move(to: CGPoint(x: tx - dx * h - dy * h, y: ty - dy * h - dx * h))
          cg.addLine(to: CGPoint(x: tx, y: ty))
          cg.addLine(to: CGPoint(x: tx - dx * h + dy * h, y: ty - dy * h + dx * h))
        }
      }
    }
    if back < 1 { DispatchQueue.main.async { [weak self] in self?.setNeedsDisplay() } }
  }

  private func badge(_ cg: CGContext, _ b: Measure.Badge, _ font: UIFont, extra: CGFloat) {
    let text = NSAttributedString(string: b.label, attributes: [.font: font, .foregroundColor: UIColor.white])
    let size = text.size()
    let w = size.width + extra, h = CGFloat(Measure.badgeHeight)
    let box = CGRect(x: CGFloat(b.at.x) - w / 2, y: CGFloat(b.at.y) - h / 2, width: w, height: h)
    cg.setFillColor(Self.handle.cgColor)
    cg.addPath(UIBezierPath(roundedRect: box, cornerRadius: h / 2).cgPath)
    cg.fillPath()
    text.draw(at: CGPoint(x: box.midX - size.width / 2, y: box.midY - size.height / 2))
  }
}
