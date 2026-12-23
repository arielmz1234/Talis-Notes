import ImageIO
import PencilKit
import SwiftUI
import TaliCore
import UIKit

/// The tool in use (the parts ported so far).
enum Tool: Equatable {
  case pen(String)  // a PenSlot id
  case eraser
  case lasso
  case shape
  case fill
  /// Points at things with a glowing trail that fades away; nothing is kept.
  case laser
  /// Typed text (Android's `Tool.TEXT`): a tap on the page puts a text box there and opens the
  /// keyboard; a drag sets its width.
  case text
}

/// A stroke as the page draws it: how PencilKit draws it (kept to its page), where, and for the
/// highlighter the outline the notebook fills instead (see `HighlightLook`).
struct PageInk: @unchecked Sendable {
  var stroke: InkStroke
  var pk: PKStroke
  var box: CGRect
  var outline: CGPath?
  /// The line it's drawn along, worked out once; nil for strokes drawn as an outline.
  var lines: InkLines?
  /// What cuts it off, when anything does (most strokes lie wholly on their page).
  var clip: UIBezierPath?

  init(_ stroke: InkStroke, mask: UIBezierPath?) {
    let drawn = stroke.drawnPoints
    self.init(stroke, pk: stroke.pkStroke(mask: mask, drawn: drawn), mask: mask, drawn: drawn)
  }

  init(_ stroke: InkStroke, pk: PKStroke, mask: UIBezierPath?, drawn: [InkInput]? = nil) {
    self.stroke = stroke
    self.pk = pk
    lines = InkLook(pen: stroke.pen, line: stroke.line, square: stroke.square) == nil ? stroke.lines(drawn ?? stroke.drawnPoints) : nil
    let outline = HighlightLook.drawnByNotebook(stroke) ? HighlightLook.outline(stroke, mask: mask) : nil
    // What it covers as drawn: a highlight the notebook draws itself reaches past PencilKit's own
    // bounds, and a tile repainting just the box left the rest behind where it was (copies of a
    // marker stroke wherever it was moved, 30 Nov 2026).
    var box = pk.renderBounds
    if let outline { box = box.union(outline.boundingBoxOfPath) }
    box = box.insetBy(dx: -2, dy: -2)
    clip = mask.flatMap { $0.cgPath.isRect(nil) && $0.bounds.contains(box) ? nil : $0 }
    if let mask { box = box.intersection(mask.bounds.insetBy(dx: -1, dy: -1)) }
    self.box = box.isNull ? .zero : box
    self.outline = outline
  }
}

/// What the page layer draws besides paper: pictures, fills, shapes, text and all the writing,
/// in one stack (Android's `drawAll`).
struct UnderItems: @unchecked Sendable {
  var shapes: [ShapeRow] = []
  var pictures: [PlacedPicture] = []
  /// Pages of an imported PDF, drawn from the PDF itself (sharp at any zoom) instead of their pictures.
  var pdfPages: [(id: String, rect: CGRect, page: SharpPage)] = []
  /// Typed text boxes (drawn as real text, sharp at any zoom).
  var texts: [TextRow] = []
  /// Filled areas: pictures behind the writing and the shapes (see FillTool.swift).
  var fills: [FillPicture] = []
  /// Locked writing, kept out of PencilKit's drawing (see PageItems.swift), and how it's drawn.
  private(set) var lockedInk: [InkStroke] = []
  private(set) var lockedDrawn: [PageInk] = []
  /// The rest of the writing, as the canvas's drawing has it now (PencilKit keeps it but shows none
  /// of it: see InkStack.swift).
  var ink: [PageInk] = []

  mutating func setLockedInk(_ strokes: [InkStroke], mask: (InkStroke) -> UIBezierPath?) {
    let had = Dictionary(lockedDrawn.map { ($0.stroke.id, $0) }, uniquingKeysWith: { a, _ in a })
    lockedInk = strokes
    lockedDrawn = strokes.map { s in had[s.id].flatMap { $0.stroke == s ? $0 : nil } ?? PageInk(s, mask: mask(s)) }
  }
}

/// Paper, pictures, shapes, text and writing for the page column, drawn by `PageTiles` off the main
/// thread so they stay sharp at any zoom. Everything it reads is set from the main thread before it's
/// asked to draw.
final class PagesLayer: CALayer, @unchecked Sendable {
  /// The page is drawn in two sets of tiles (see `TileStack`): what's behind the writing, and the
  /// writing, shapes, text and pictures brought to the front, over it.
  enum Part: Sendable { case all, backdrop, content }

  /// Everything a tile is drawn from. Tiles are drawn on background threads while the main thread
  /// changes these, so they're only ever read or written under the lock, and a tile draws from its
  /// own copy: read bare, a tile could take hold of the old lists just as the main thread let them go
  /// (the iPad crashed drawing covered writing, 28 Nov 2026).
  private struct State {
    var layout = Pages.portrait
    var count = 1
    var paper = PaperSpec(style: .GRID)
    var picture: CGImage?
    var under = UnderItems()
    var drawsPaper = true
    var endless: CGSize?
    /// Bumped by every change, so a tile knows what it was drawn from.
    var version = 0
  }

  private let lock = NSLock()
  nonisolated(unsafe) private var state = State()

  private func read<T>(_ f: (State) -> T) -> T {
    lock.lock()
    defer { lock.unlock() }
    return f(state)
  }

  private func write(_ f: (inout State) -> Void) {
    lock.lock()
    // The old values are let go once the lock is open again, out of the tiles' way.
    let old = state
    f(&state)
    state.version += 1
    lock.unlock()
    withExtendedLifetime(old) {}
  }

  var version: Int { read(\.version) }

  var layout: Pages {
    get { read(\.layout) }
    set { write { $0.layout = newValue } }
  }
  var count: Int {
    get { read(\.count) }
    set { write { $0.count = newValue } }
  }
  var paper: PaperSpec {
    get { read(\.paper) }
    set { write { $0.paper = newValue } }
  }
  /// A picture paper's image, once loaded.
  var picture: CGImage? {
    get { read(\.picture) }
    set { write { $0.picture = newValue } }
  }
  var under: UnderItems {
    get { read(\.under) }
    set { write { $0.under = newValue } }
  }
  /// The imported PDF pages here.
  var pdfPages: [(id: String, rect: CGRect, page: SharpPage)] { read(\.under.pdfPages) }
  /// Something a tile draws from got better (a PDF page's sharp picture is in): tiles drawn before are older.
  func touch() { write { _ in } }
  /// Off when the paper is already painted (a PDF export painting it over a whole long page).
  var drawsPaper: Bool {
    get { read(\.drawsPaper) }
    set { write { $0.drawsPaper = newValue } }
  }
  /// An endless canvas's size so far (paper all over it); nil for pages.
  var endless: CGSize? {
    get { read(\.endless) }
    set { write { $0.endless = newValue } }
  }

  var worldSize: CGSize {
    let s = read { $0 }
    return s.endless ?? CGSize(width: CGFloat(s.layout.width), height: CGFloat(s.layout.rect(max(s.count, 1) - 1).bottom))
  }

  /// Draws what's under [cg]'s clip at [scale] points (or pixels) per world unit. [print] draws the
  /// paper as printed paper (the PDF). [pdf]: how an imported PDF's pages are drawn (see
  /// `SharpPage.Way`). Returns the version of the page it drew.
  @discardableResult
  /// Whether anything over the paper (writing, shapes, text, pictures brought to the front) reaches
  /// [rect]: the writing's tiles where there's none hold no picture at all.
  func hasContent(in rect: CGRect) -> Bool {
    let under = read(\.under)
    if under.ink.contains(where: { $0.box.intersects(rect) }) || under.lockedDrawn.contains(where: { $0.box.intersects(rect) }) { return true }
    if under.texts.contains(where: { TextLook.frame($0).intersects(rect) }) { return true }
    if under.fills.contains(where: { CGRect($0.row.rect).intersects(rect) }) { return true }
    if under.pictures.contains(where: { $0.row.front && $0.rect.intersects(rect) }) { return true }
    return under.shapes.contains { s in
      guard let b = s.geometry.bounds(s.size) else { return true }
      let reach = CGFloat(ShapeOutline.cornerReach(size: s.size)) + CGFloat(s.size) * 2
      return CGRect(b).insetBy(dx: -reach, dy: -reach).intersects(rect)
    }
  }

  /// [part]: only what's behind the writing (paper, PDF pages, pictures at the back), or only
  /// what's over it (see `TileStack`); everything by default (PDF export, thumbnails).
  /// [pixels]: how many of the picture's pixels a world unit takes, so detail too small to see is left out
  /// (nil: every point is drawn).
  func paint(in cg: CGContext, scale given: CGFloat? = nil, print: Bool = false, pdf: SharpPage.Way = .lines, part: Part = .all, pixels: CGFloat? = nil) -> Int {
    // One copy of everything, taken at once (see `State`).
    let s = read { $0 }
    let layout = s.layout, count = s.count, paper = s.paper, picture = s.picture, under = s.under, drawsPaper = s.drawsPaper, endless = s.endless
    let rect = cg.boundingBoxOfClipPath
    let scale = given ?? max(cg.ctm.a / max(contentsScale, 1), 0.01)
    let behind = part != .content
    if behind, drawsPaper, let endless {
      let area = rect.intersection(CGRect(origin: .zero, size: endless))
      if !area.isNull { PaperPainter.draw(paper, area: area, endless: true, in: cg, scale: scale, print: print, picture: picture) }
    } else if behind, drawsPaper {
      for i in 0..<max(count, 1) {
        let page = CGRect(layout.rect(i))
        guard page.intersects(rect) else { continue }
        PaperPainter.draw(paper, area: page, in: cg, scale: scale, print: print, picture: picture)
      }
    }
    if behind {
      for p in under.pdfPages where p.rect.intersects(rect) { p.page.draw(in: p.rect, cg, pdf) }
    }
    func draw(_ pic: PlacedPicture) {
      guard pic.rect.intersects(rect) else { return }
      cg.saveGState()
      cg.translateBy(x: pic.rect.minX, y: pic.rect.maxY)
      cg.scaleBy(x: 1, y: -1)
      cg.interpolationQuality = .high
      cg.draw(pic.image, in: CGRect(origin: .zero, size: pic.rect.size))
      cg.restoreGState()
    }
    // Pictures sit behind everything like paper until they're brought to the front; then they're
    // drawn among the shapes and text by their place in the stack (Android's `drawAll`).
    // In their own order in the stack, so Send to back puts one behind another picture too.
    if behind {
      for pic in under.pictures.filter({ !$0.row.front }).sorted(by: { $0.row.z < $1.row.z }) { draw(pic) }
    }
    if part == .backdrop { return s.version }
    // Fills are with the writing, under it: deleting one lets the paper through at once, as a stroke does.
    for f in under.fills where CGRect(f.row.rect).intersects(rect) { f.draw(in: cg) }
    // Shapes have sharp corners, as drawn with a ruler (round ends on open lines).
    cg.setLineCap(.round)
    cg.setLineJoin(.miter)
    cg.setMiterLimit(CGFloat(ShapeOutline.miterLimit))
    func draw(_ s: ShapeRow) {
      if let b = s.geometry.bounds(s.size) {
        let reach = CGFloat(ShapeOutline.cornerReach(size: s.size)) + CGFloat(s.size) * 2
        guard CGRect(b).insetBy(dx: -reach, dy: -reach).intersects(rect) else { return }
      }
      let path = s.outlinePath()
      for (outline, fill) in s.filledAreas {
        let f = CGMutablePath()
        f.addLines(between: outline.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) })
        f.closeSubpath()
        cg.addPath(f)
        cg.setFillColor(UIColor(argb: fill).cgColor)
        cg.fillPath()
      }
      cg.addPath(path)
      cg.setStrokeColor(UIColor(argb: paper.dark ? DarkInk.onDarkPaper(s.inkColor) : s.inkColor).cgColor)
      cg.setLineWidth(CGFloat(s.size))
      cg.strokePath()
    }
    func draw(_ text: TextRow) {
      var t = text
      let box = TextLook.frame(t)
      guard box.intersects(rect) else { return }
      if paper.dark { t.color = DarkInk.onDarkPaper(t.color) }
      UIGraphicsPushContext(cg)
      TextLook.attributed(t).draw(with: CGRect(x: box.minX, y: box.minY, width: box.width, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin, context: nil)
      UIGraphicsPopContext()
    }
    // Everything over the pictures behind goes by its place in the stack (Android's `drawAll`); equal
    // places keep shapes under text under pictures under writing, each in its own order. The
    // highlighter goes first, under all of it: shapes, text and pictures as well as writing, whenever
    // it was drawn (it stayed over shapes drawn before it: Tali's video, 5 Dec 2026).
    let front = under.pictures.filter(\.row.front)
    var ink: [PageInk] = under.lockedDrawn.filter { $0.box.intersects(rect) }
    ink += under.ink.filter { $0.box.intersects(rect) }
    let marked = ink.filter { $0.stroke.pen.isHighlighter }
    ink.removeAll { $0.stroke.pen.isHighlighter }
    func marker(_ s: ShapeRow) -> Bool { s.pen.hasPrefix(PenType.HIGHLIGHTER.rawValue) }
    var stack: [(z: Int64, kind: Int, index: Int)] = under.shapes.indices.filter { !marker(under.shapes[$0]) }.map { (under.shapes[$0].z, 0, $0) }
    stack += under.texts.indices.map { (under.texts[$0].z, 1, $0) }
    stack += front.indices.map { (front[$0].row.z, 2, $0) }
    stack += ink.indices.map { (ink[$0].stroke.z, 3, $0) }
    // Writing next to other writing in the stack is drawn in one go, the highlighter under the rest
    // (as Android draws it).
    var run: [PageInk] = []
    func flush() {
      guard !run.isEmpty else { return }
      let marks = run.filter { $0.outline != nil }, lines = run.filter { $0.outline == nil }
      run = []
      for m in marks {
        guard let outline = m.outline else { continue }
        cg.addPath(outline)
        cg.setFillColor(HighlightLook.colour(m.stroke, dark: paper.dark))
        cg.fillPath()
      }
      // Drawn as vector lines (`InkStroke.draw`, measured to match PencilKit's widths), as the live
      // ink is: PencilKit rendering a picture of them for every tile cost 10-60 ms a tile on an iPad
      // Pro 10.5 (29 Nov 2026), which made zooming load and the page lag behind.
      for l in lines {
        cg.saveGState()
        if let m = l.clip {
          cg.addPath(m.cgPath)
          cg.clip()
        }
        if let lines = l.lines {
          lines.draw(in: cg, colour: UIColor(argb: paper.dark ? DarkInk.onDarkPaper(l.stroke.color) : l.stroke.color).cgColor, px: pixels)
        } else {
          l.stroke.draw(in: cg, dark: paper.dark)
        }
        cg.restoreGState()
      }
    }
    run = marked.sorted { $0.stroke.z < $1.stroke.z }
    flush()
    for s in under.shapes.filter(marker).sorted(by: { $0.z < $1.z }) { draw(s) }
    for item in stack.sorted(by: { ($0.z, $0.kind, $0.index) < ($1.z, $1.kind, $1.index) }) {
      if item.kind == 3 {
        run.append(ink[item.index])
        continue
      }
      flush()
      switch item.kind {
      case 0: draw(under.shapes[item.index])
      case 1: draw(under.texts[item.index])
      default: draw(front[item.index])
      }
    }
    flush()
    return s.version
  }
}

extension ShapeRow {
  /// Its outline as a path, in world units times [z]: a line that comes back to its start is
  /// closed, so with mitred joins it has sharp corners all the way round (see `ShapeOutline`). A
  /// sampled curve (a circle, an arc, a curve) bends smoothly through the middles of its sides
  /// (`ShapeOutline.smoothBends`, as Android's `ShapeOutline.path`), so it never looks made of
  /// straight lines however far it's zoomed in.
  func outlinePath(scale z: CGFloat = 1) -> CGPath {
    let path = CGMutablePath()
    for piece in outlinePieces where piece.points.count > 1 {
      let pts = piece.points.map { CGPoint(x: CGFloat($0.x) * z, y: CGFloat($0.y) * z) }
      let smooth = ShapeOutline.smoothBends(piece)
      guard smooth.contains(true) else {
        path.addLines(between: pts)
        if piece.closed { path.closeSubpath() }
        continue
      }
      let n = pts.count
      func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
      func bend(_ i: Int, to next: CGPoint) {
        if smooth[i] {
          path.addQuadCurve(to: next, control: pts[i])
        } else {
          path.addLine(to: pts[i])
          path.addLine(to: next)
        }
      }
      if piece.closed {
        // Start halfway along the last side, so every corner (the first one too) is treated alike.
        path.move(to: mid(pts[n - 1], pts[0]))
        for i in 0..<n { bend(i, to: mid(pts[i], pts[(i + 1) % n])) }
        path.closeSubpath()
      } else {
        path.move(to: pts[0])
        for i in 1..<(n - 1) { bend(i, to: mid(pts[i], pts[i + 1])) }
        path.addLine(to: pts[n - 1])
      }
    }
    return path
  }
}

extension CAShapeLayer {
  /// Drawn as shapes are: sharp corners, round ends on open lines.
  func drawsShapes() {
    lineCap = .round
    lineJoin = .miter
    miterLimit = CGFloat(ShapeOutline.miterLimit)
  }
}

/// How a text box looks (Android's `TextItem.layoutFor`): the sans-serif system font at its size, lines
/// 1.3 times the size apart, each paragraph running the way its first letters do (Hebrew from the right).
enum TextLook {
  static func attributed(_ t: TextRow) -> NSAttributedString {
    let s = NSMutableAttributedString(string: t.text, attributes: attributes(size: CGFloat(t.fontSize), color: t.color))
    setDirections(s)
    return s
  }

  static func attributes(size: CGFloat, color: Int32) -> [NSAttributedString.Key: Any] {
    [.font: UIFont.systemFont(ofSize: size), .foregroundColor: UIColor(argb: color), .paragraphStyle: paragraph(size: size, rightToLeft: false)]
  }

  /// Each paragraph runs the way its first letters do (Android's FIRSTSTRONG_LTR), not the way the
  /// app's language does: English stays on the left in Hebrew, Hebrew on the right in English.
  static func setDirections(_ s: NSMutableAttributedString) {
    let text = s.string
    guard let size = (s.length > 0 ? s.attribute(.font, at: 0, effectiveRange: nil) as? UIFont : nil)?.pointSize else { return }
    for p in TextDirection.paragraphs(text) {
      let r = NSRange(p.range.lowerBound..<(p.range.upperBound < text.endIndex ? text.index(after: p.range.upperBound) : p.range.upperBound), in: text)
      s.addAttribute(.paragraphStyle, value: paragraph(size: size, rightToLeft: p.rightToLeft), range: r)
    }
  }

  private static func paragraph(size: CGFloat, rightToLeft: Bool) -> NSParagraphStyle {
    let p = NSMutableParagraphStyle()
    p.minimumLineHeight = size * CGFloat(TextRow.line)
    p.maximumLineHeight = size * CGFloat(TextRow.line)
    p.baseWritingDirection = rightToLeft ? .rightToLeft : .leftToRight
    p.alignment = rightToLeft ? .right : .left
    return p
  }

  /// How tall the laid-out text is in world units.
  static func textHeight(_ t: TextRow) -> Float {
    Float(ceil(attributed(t).boundingRect(with: CGSize(width: CGFloat(t.width), height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin, context: nil).height))
  }

  /// Just the text, with a small margin round it (Android's `TextItem.textBounds`): the lasso picks a
  /// text box up by its words, not by the box around them, which can be much wider or taller.
  static func textFrame(_ t: TextRow) -> CGRect {
    guard !t.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return frame(t) }
    let storage = NSTextStorage(attributedString: attributed(t))
    let layout = NSLayoutManager()
    let container = NSTextContainer(size: CGSize(width: CGFloat(t.width), height: .greatestFiniteMagnitude))
    container.lineFragmentPadding = 0
    layout.addTextContainer(container)
    storage.addLayoutManager(layout)
    layout.ensureLayout(for: container)
    var used = CGRect.null
    layout.enumerateLineFragments(forGlyphRange: layout.glyphRange(for: container)) { _, usedRect, _, _, _ in
      if usedRect.width > 0.5 { used = used.union(usedRect) }
    }
    guard !used.isNull else { return frame(t) }
    let m = CGFloat(t.fontSize) * 0.25
    return used.offsetBy(dx: CGFloat(t.x), dy: CGFloat(t.y)).insetBy(dx: -m, dy: -m)
  }

  /// How wide [t]'s text is laid out no wider than [wrapAt] (world units): its longest line, with a
  /// little room so it wraps the same way in a box that wide. An empty box is a letter or so wide.
  static func fittedWidth(_ t: TextRow, wrapAt: Float) -> Float {
    let least = t.fontSize * 0.6
    guard !t.text.isEmpty else { return least }
    let storage = NSTextStorage(attributedString: attributed(t))
    let layout = NSLayoutManager()
    let container = NSTextContainer(size: CGSize(width: CGFloat(wrapAt), height: .greatestFiniteMagnitude))
    container.lineFragmentPadding = 0
    layout.addTextContainer(container)
    storage.addLayoutManager(layout)
    layout.ensureLayout(for: container)
    var widest: CGFloat = 0
    layout.enumerateLineFragments(forGlyphRange: layout.glyphRange(for: container)) { _, usedRect, _, _, _ in
      widest = max(widest, usedRect.width)
    }
    return min(max(Float(ceil(widest)) + 2, least), max(wrapAt, least))
  }

  /// Whether [t] hugs its text (it was fitted, not sized by hand): as wide as its text and no taller.
  static func hugs(_ t: TextRow) -> Bool {
    abs(fittedWidth(t, wrapAt: t.width) - t.width) <= 3 && t.height <= textHeight(t) + 2
  }

  /// The box it fills: its width, and the taller of the text, a line and its own height.
  static func frame(_ t: TextRow) -> CGRect {
    let h = max(textHeight(t), t.fontSize * TextRow.line, t.height)
    return CGRect(x: CGFloat(t.x), y: CGFloat(t.y), width: CGFloat(t.width), height: CGFloat(h))
  }
}

/// PencilKit's canvas, telling the notebook when its size changes (so the page is fitted as soon as
/// it has one) and showing VoiceOver the text box being typed in, which PencilKit hides like all of its
/// subviews.
final class NoteCanvasView: PKCanvasView {
  /// The canvas got a new size (it appeared, the notebook slid in, the device turned).
  var onResize: () -> Void = {}
  private var laidOutSize: CGSize = .zero
  /// Whether the scroll view's own pinch may zoom (pages); an endless canvas zooms with its own
  /// pinch (Endless.swift). Turning the scroll view's pinch off isn't enough: the scroll view turns it
  /// back on whenever its zoom limits are set, and then it zoomed straight past the resistance.
  var ownPinchAllowed: () -> Bool = { true }

  /// What's picked up is being carried: the page never scrolls with that touch, even if the scroll
  /// view has switched its own pan back on meanwhile.
  var pageHeld: () -> Bool = { false }

  /// A finger or the pen is landing on the canvas (hovering doesn't count).
  var onTouchDown: (UIEvent?) -> Void = { _ in }

  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    if event?.type == .touches { onTouchDown(event) }
    return super.hitTest(point, with: event)
  }

  override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
    if g === pinchGestureRecognizer, !ownPinchAllowed() { return false }
    if g === panGestureRecognizer, pageHeld() { return false }
    return super.gestureRecognizerShouldBegin(g)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    if bounds.size != laidOutSize {
      laidOutSize = bounds.size
      onResize()
    }
    quietSystemMenus()
  }

  /// The notebook's own hold (Paste) and menus only. PencilKit's canvas has a hold of its own that
  /// brings up the system's "Select All" and "Insert Space" menu, which covered the app's Paste
  /// bubble and couldn't be used (the owner, 25 Nov 2026). Its holds and menus are switched off,
  /// here and in its own views, as they come.
  var ownHolds: [UIGestureRecognizer] = []

  private func quietSystemMenus() {
    func quiet(_ v: UIView) {
      for i in v.interactions where i is UIEditMenuInteraction || i is UIContextMenuInteraction { v.removeInteraction(i) }
      for g in v.gestureRecognizers ?? [] where g is UILongPressGestureRecognizer && g.isEnabled && !ownHolds.contains(where: { $0 === g }) { g.isEnabled = false }
    }
    quiet(self)
    for v in subviews where !(v is UITextView) { quiet(v) }
  }

  override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool { false }

  var typing: [UIView] = [] {
    didSet { UIAccessibility.post(notification: .layoutChanged, argument: typing.first) }
  }

  override var accessibilityElements: [Any]? {
    get { typing.isEmpty ? super.accessibilityElements : typing }
    set { super.accessibilityElements = newValue }
  }

  override var isAccessibilityElement: Bool {
    get { typing.isEmpty && super.isAccessibilityElement }
    set { super.isAccessibilityElement = newValue }
  }
}

/// The page column with everything on it, drawn in tiles (see PageTiles.swift).
final class PagesView: UIView {
  override class var layerClass: AnyClass { PagesLayer.self }
  var pages: PagesLayer { layer as! PagesLayer }
  private(set) lazy var tiles = TileStack(host: layer, painter: pages)

  override init(frame: CGRect) {
    super.init(frame: frame)
    isOpaque = false
    backgroundColor = .clear
    isUserInteractionEnabled = false
  }

  required init?(coder: NSCoder) { fatalError() }

  var worldSize: CGSize { pages.worldSize }
}

/// The notebook's canvas: PencilKit draws the live stroke with Apple Pencil's low latency, and every
/// finished stroke is stored the Android way (`InkCodec`) so backups move between platforms. The
/// drawing is kept in world units (zoom 1 = 100%); pages sit underneath.
struct NoteCanvas: UIViewRepresentable {
  let notebook: NotebookMeta
  let db: NotesDb
  var tool: Tool
  var pens: [PenSlot]
  var viewOnly = false
  /// How far down the toolbars reach over the canvas (Android's `topClearance`: two rows when narrow).
  var topClearance: CGFloat = 104
  /// Room the slide strip takes on the left (points): pages are placed beside it (Android's `leftInset`).
  var leftInset: CGFloat = 0
  var settings: CanvasSettings
  /// Lets the notebook screen ask for page pictures.
  var bridge: CanvasBridge? = nil
  var eraser = EraserSettings()
  /// The shape the Shapes tool draws.
  var shape: ShapeSource = .kind(.LINE)
  var onUndoState: (Bool, Bool) -> Void
  var onPageCount: (Int) -> Void
  /// Where what's picked up is on screen, or nil; for the selection menu.
  var onSelection: (SelectionInfo?) -> Void = { _ in }
  /// Only where what's picked up is on screen, every frame the page scrolls or zooms: for the menu alone.
  var onSelectionMoved: (CGRect) -> Void = { _ in }
  /// A short message at the bottom ("Copied — hold anywhere to paste it").
  var onHint: (String) -> Void = { _ in }
  /// The text box being typed in, for the bar above it, or nil.
  var onTextBar: (TextBarInfo?) -> Void = { _ in }
  /// A hold on the page offering Paste there (window coordinates), or nil.
  var onPasteOffer: (CGPoint?) -> Void = { _ in }
  /// A menu of the notebook's own is open over the page (a tool's panel, the phone's tools): the next
  /// touch that would draw only closes it.
  var menuOpen = false
  var onCloseMenus: () -> Void = {}
  /// Apple Pencil was double-tapped or squeezed, with what the system's settings say it should do.
  var onPencil: (PencilGesture.Preference) -> Void = { _ in }
  /// A picture just taken with the screenshot lasso, to save, share or copy.
  var onScreenshot: (URL) -> Void = { _ in }
  /// The page in the middle of the screen and the zoom, as they change (for the page and zoom chips).
  var onView: (Int, CGFloat) -> Void = { _, _ in }
  @Binding var command: CanvasCommand?

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  func makeUIView(context: Context) -> PKCanvasView {
    let c = context.coordinator
    let v = NoteCanvasView()
    v.delegate = c
    v.drawingPolicy = .pencilOnly
    if ProcessInfo.processInfo.arguments.contains("-uitest") { v.drawingPolicy = .anyInput }
    v.backgroundColor = .clear
    v.isOpaque = false
    // PencilKit lightens dark ink in dark mode; the page is white unless the notebook has dark paper,
    // so the canvas keeps the paper's own style (ink stays as written, as on Android).
    v.overrideUserInterfaceStyle = settings.dark ? .dark : .light
    // Tap 2 fingers to undo, 3 to redo (Android's smart undo), when it's on.
    for n in [2, 3] {
      let tap = FingersTapRecognizer(target: c, action: n == 2 ? #selector(Coordinator.twoFingerTap) : #selector(Coordinator.threeFingerTap))
      tap.numberOfTouchesRequired = n
      tap.cancelsTouchesInView = false
      v.addGestureRecognizer(tap)
    }
    c.applied = settings
    c.installSelection(on: v)
    c.installHoldToShape(on: v)
    c.installEraser(on: v)
    c.installShapeTool(on: v)
    c.installFillTool(on: v)
    c.installTextBoxes(on: v)
    c.installOwnInk(on: v)
    c.installPencilGestures(on: v)
    c.installEndlessPinch(on: v)
    c.installPagePull(on: v)
    PencilSeen.changed = { [weak c] in c?.applyTool() }
    bridge?.coordinator = c
    v.minimumZoomScale = Coordinator.pagesLeastZoom
    v.maximumZoomScale = 6
    // A pinch stops at the limits, as on Android. UIKit's bounce back from past them threw the page
    // off and glided it back (the page's own layout doesn't follow that animation; 2 Dec 2026).
    v.bouncesZoom = false
    v.showsVerticalScrollIndicator = false
    v.showsHorizontalScrollIndicator = false
    v.contentInsetAdjustmentBehavior = .never
    v.alwaysBounceVertical = true
    let pages = PagesView(frame: .zero)
    pages.pages.layout = notebook.pageLayout
    pages.pages.paper = settings.paper
    pages.pages.picture = settings.paper.picture
    v.insertSubview(pages, at: 0)
    let paper = PaperUnderlay(frame: .zero)
    v.insertSubview(paper, at: 0)
    c.canvas = v
    c.pages = pages
    c.underlay = paper
    c.installPageChrome(on: v, above: pages)
    v.onResize = { [weak c] in
      c?.updateContent()
      c?.drawChrome()
    }
    v.onTouchDown = { [weak c] e in c?.touchDown(e) }
    v.pageHeld = { [weak c] in c?.lasso.holdingPage ?? false }
    c.open()
    return v
  }

  func updateUIView(_ v: PKCanvasView, context: Context) {
    let c = context.coordinator
    c.parent = self
    c.applySettings()
    c.applyTool()
    if c.appliedInset != leftInset {
      c.appliedInset = leftInset
      DispatchQueue.main.async { c.insetChanged() }
    }
    if let cmd = command {
      DispatchQueue.main.async {
        // Once only: the view can be updated again before this runs (two undos came of one tap), so
        // the command is taken before it's carried out.
        guard command == cmd else { return }
        command = nil
        c.run(cmd)
      }
    }
  }

  static func dismantleUIView(_ v: PKCanvasView, coordinator: Coordinator) {
    coordinator.saveNow()
    coordinator.history?.removeAllActions()
  }

  @MainActor
  final class Coordinator: NSObject, PKCanvasViewDelegate {
    var parent: NoteCanvas
    weak var canvas: PKCanvasView?
    weak var pages: PagesView?
    /// Every stroke put in the canvas's drawing, with how the page draws it (see HighlightInk.swift).
    var inkTable = InkTable()
    /// Plain paper under the tiles (see PagePatch.swift).
    weak var underlay: PaperUnderlay?
    /// The endless canvas's own pinch (see Endless.swift).
    var endlessPinch = EndlessPinchState()
    /// The zoom the selection's frame and dots were last drawn for.
    var chromeZoom: CGFloat = 0
    /// What's stored, in drawing order, with the key that recognises each stroke in the PKDrawing.
    var stored: [(key: StrokeKey, stroke: InkStroke)] = []
    var pageCount = 1
    /// The highest z among shapes, so new items go on top of them.
    var shapeZ: Int64 = 0
    /// On while the canvas's drawing is set from here, so its change isn't taken for her writing.
    var loading = false
    /// The drawing last set from here (`setDrawing`). PencilKit can report a drawing set from code
    /// after `loading` is off again (seen on CI's iOS): taken for writing, a selection's live move
    /// was stored part way and its outline stayed behind while the fill went on.
    private var ownDrawing: PKDrawing?

    /// Sets the canvas's drawing from here (inside `loading`), remembering it so PencilKit's report
    /// of it, however late, isn't taken for her writing.
    /// Returns the area (world units) whose writing changed, if any.
    @discardableResult
    func setDrawing(_ d: PKDrawing) -> CGRect? {
      guard let canvas else { return nil }
      canvas.drawing = d
      ownDrawing = canvas.drawing
      return refreshInk(d)
    }
    /// The window's undo manager outlives this screen, so its steps are dropped on leaving: kept,
    /// Undo stayed lit after reopening with nothing real behind it (Android starts each visit fresh).
    weak var history: UndoManager?
    private var didFit = false
    private var saveWork: DispatchWorkItem?

    init(_ parent: NoteCanvas) {
      self.parent = parent
      pageCount = max(parent.notebook.pages ?? 1, 1)
    }

    /// Recognises a PencilKit stroke across changes: its untransformed path, so a lasso move
    /// (which only changes the transform) keeps the same item.
    struct StrokeKey: Hashable {
      let created: TimeInterval
      let count: Int
      let first: CGPoint
      let last: CGPoint
      let color: Int32

      init(_ s: PKStroke) {
        created = s.path.creationDate.timeIntervalSinceReferenceDate
        count = s.path.count
        first = s.path.first?.location ?? .zero
        last = s.path.last?.location ?? .zero
        color = s.ink.color.argb
      }

      static func == (a: StrokeKey, b: StrokeKey) -> Bool {
        a.created == b.created && a.count == b.count && a.first == b.first && a.last == b.last && a.color == b.color
      }
      func hash(into h: inout Hasher) {
        h.combine(created)
        h.combine(count)
        h.combine(first.x)
        h.combine(first.y)
      }
    }

    var layout: Pages { parent.notebook.pageLayout }
    var paged: Bool { parent.notebook.pages != nil }

    /// Nil when a stroke that began at [y] isn't cut off anywhere.
    func pageClip(startingAt y: Float) -> CGRect? {
      guard paged, let r = layout.clip(anchorY: y, count: pageCount, between: parent.settings.between) else { return nil }
      return CGRect(r)
    }

    /// The page a stroke belongs to (where it began), as a PencilKit mask.
    func mask(for s: InkStroke) -> UIBezierPath? {
      guard let first = s.inputs.points.first, let page = pageClip(startingAt: first.y) else { return nil }
      return UIBezierPath(rect: page)
    }

    /// Highlighter under the writing, as Android draws it; each keeps its own order.
    static func highlighterFirst<T>(_ items: [T], _ stroke: (T) -> InkStroke) -> [T] {
      items.filter { stroke($0).pen.isHighlighter } + items.filter { !stroke($0).pen.isHighlighter }
    }

    /// Whether the notebook's writing is in yet (a big notebook opens first and gets it a moment later).
    private(set) var filled = false

    /// Opens the notebook. A big one is on screen at once, with its paper, and its writing is made
    /// ready off the main thread: done before it showed, tapping one on an older iPad did nothing for
    /// about three seconds (the owner's video, 23 Dec 2026). Nothing can be written until it's in.
    func open() {
      guard paged, let canvas, let rows = try? parent.db.items(of: parent.notebook.id, kind: 0), rows.count >= InkWork.big else { return load() }
      canvas.isUserInteractionEnabled = false
      applyPinchMode()
      updateContent()
      applyTool()
      reportUndo()
      let layout = self.layout, count = pageCount, between = parent.settings.between, hidden = Self.hiddenSpot
      let began = CACurrentMediaTime()
      DispatchQueue.global(qos: .userInitiated).async {
        let ready = InkWork.ready(rows, hidden: hidden) { y in layout.clip(anchorY: y, count: count, between: between).map { CGRect($0) } }
        let took = CACurrentMediaTime() - began
        DispatchQueue.main.async { [weak self] in
          // Loaded meanwhile for another reason (a page added): it has everything.
          guard let self, !self.filled else { return }
          FrameMeter.shared.event("big notebook: \(rows.count) strokes ready in \(Int(took * 1000))ms")
          self.load(ready)
        }
      }
    }

    /// Reads the notebook in. [made]: strokes made ready already; the rest are made here.
    func load(_ made: [String: ReadyInk] = [:]) {
      guard let canvas else { return }
      let began = CACurrentMediaTime()
      loading = true
      // Drawn afresh; the page as it was stays up until the new one is.
      pages?.tiles.reset()
      inkTable = InkTable()
      let rows = (try? parent.db.items(of: parent.notebook.id)) ?? []
      var ready = made
      let layout = self.layout, count = pageCount, between = parent.settings.between, isPaged = paged
      let clip: @Sendable (Float) -> CGRect? = { y in isPaged ? layout.clip(anchorY: y, count: count, between: between).map { CGRect($0) } : nil }
      let left = rows.filter { r in
        guard r.kind == 0 else { return false }
        guard let had = ready[r.id], had.row == r else { return true }
        return had.clip != had.shown.stroke.inputs.points.first.flatMap { clip($0.y) }
      }
      ready.merge(InkWork.ready(left, hidden: Self.hiddenSpot, clip: clip)) { _, new in new }
      var inks: [ReadyInk] = []
      shapeZ = 0
      var under = UnderItems()
      var lockedStrokes: [InkStroke] = []
      // Pictures and fills already decoded are kept; new ones are decoded off the main thread, so
      // opening a notebook with photos doesn't stall its opening (they come in a moment later).
      let had = pages?.pages.under
      var pictureSlots: [Slot<PlacedPicture, PictureRow>] = []
      var fillSlots: [Slot<FillPicture, ItemRow>] = []
      for row in rows {
        if row.kind == 0 {
          guard let ink = ready[row.id] else { continue }
          if ink.shown.stroke.locked { lockedStrokes.append(ink.shown.stroke) } else { inks.append(ink) }
          continue
        }
        if let text = TextRow(row) {
          under.texts.append(text)
          continue
        }
        if let shape = ShapeRow(row) {
          under.shapes.append(shape)
          shapeZ = max(shapeZ, row.z)
          continue
        }
        if let fillRow = FillRow(row) {
          if let known = had?.fills.first(where: { $0.row == fillRow }) { fillSlots.append(.ready(known)) } else { fillSlots.append(.later(row)) }
          shapeZ = max(shapeZ, row.z)
          continue
        }
        if row.kind == 2, let sharp = SharpPage.of(row) {
          under.pdfPages.append(sharp)
          continue
        }
        if row.kind == 2, let p = PictureRow(row) {
          if let known = had?.pictures.first(where: { $0.row == p }) { pictureSlots.append(.ready(known)) } else { pictureSlots.append(.later(p)) }
          continue
        }
      }
      under.setLockedInk(lockedStrokes) { self.mask(for: $0) }
      under.pictures = pictureSlots.compactMap(\.ready)
      under.fills = fillSlots.compactMap(\.ready)
      let drawn = Self.highlighterFirst(inks) { $0.shown.stroke }
      for d in drawn { inkTable.byKey[d.key] = d.shown }
      under.ink = drawn.map(\.shown)
      pages?.pages.under = under
      decodeLater(pictureSlots, fillSlots)
      stored = drawn.map { ($0.key.stroke, $0.shown.stroke) }
      // The page has it already, just as the drawing does, so there's nothing to work out from it.
      canvas.drawing = PKDrawing(strokes: drawn.map(\.pk))
      ownDrawing = canvas.drawing
      loading = false
      let waited = !canvas.isUserInteractionEnabled
      filled = true
      canvas.isUserInteractionEnabled = true
      applyPinchMode()
      updateContent()
      applyTool()
      reportUndo()
      // The strip's pages wait for the writing too.
      if waited { DispatchQueue.main.async { [weak self] in self?.parent.bridge?.strip.redrawAll() } }
      if inks.count >= InkWork.big { FrameMeter.shared.event("notebook read in: \(inks.count) strokes, main thread \(Int((CACurrentMediaTime() - began) * 1000))ms") }
    }

    /// Bumped by each load: decoded pictures from an older one are dropped.
    var loadTicket = 0

    /// Decodes the pictures and fills [load] hadn't yet, off the main thread, then puts every one in
    /// its place in the stack and redraws where they are.
    private func decodeLater(_ pictures: [Slot<PlacedPicture, PictureRow>], _ fills: [Slot<FillPicture, ItemRow>]) {
      loadTicket += 1
      guard pictures.contains(where: { $0.ready == nil }) || fills.contains(where: { $0.ready == nil }) else { return }
      let ticket = loadTicket
      nonisolated(unsafe) let pictures = pictures, fills = fills
      DispatchQueue.global(qos: .userInitiated).async {
        let placedPictures = pictures.compactMap { slot -> PlacedPicture? in
          switch slot {
          case .ready(let p): p
          case .later(let row): placed(row)
          }
        }
        let placedFills = fills.compactMap { slot -> FillPicture? in
          switch slot {
          case .ready(let f): f
          case .later(let row): FillPicture(row)
          }
        }
        nonisolated(unsafe) let done = (placedPictures, placedFills)
        DispatchQueue.main.async { [weak self] in
          guard let self, self.loadTicket == ticket, let pages = self.pages else { return }
          pages.pages.under.pictures = done.0
          pages.pages.under.fills = done.1
          let fresh = done.0.filter { p in !pictures.contains { $0.ready?.row == p.row } }.map(\.rect)
            + done.1.filter { f in !fills.contains { $0.ready?.row == f.row } }.map { CGRect($0.row.rect) }
          self.redrawPage(fresh.reduce(nil) { joined($0, $1) })
          if !fresh.isEmpty { self.parent.bridge?.strip.redrawAll() }
          self.restack()
        }
      }
    }

    /// What the eraser left of the strokes it cut, waiting to be stored with their own pen.
    var pending: [StrokeKey: InkStroke] = [:]
    /// Strokes that were in the drawing at some point this session, by their key.
    var archive: [StrokeKey: InkStroke] = [:]
    /// The lasso and what it picked up (see Selection.swift).
    var lasso = LassoState()
    /// Hold-to-shape (see HoldToShape.swift).
    var hold = HoldState()
    /// New strokes swapped for the stored form (smoothed, kept to their page), by PencilKit's key:
    /// after an undo or redo PencilKit puts its own form back, and it's swapped again.
    var swappedForm: [StrokeKey: PKStroke] = [:]
    /// PencilKit checks the drawing it made before it undoes: each drawing it handed in that was
    /// swapped, by the drawing it became.
    var pkSwaps: [(ours: PKDrawing, theirs: PKDrawing)] = []
    var swappedNew = false
    /// Page numbers and the pull past the last page (see PageChrome.swift).
    var pageChrome = PageChromeState()
    /// The eraser (see Eraser.swift).
    var erasing = EraserState()
    /// The Shapes tool (see ShapeTool.swift), and the pen last used (shapes take its look).
    var shapeTool = ShapeToolState()
    /// The Fill tool (see FillTool.swift).
    var fillTool = FillToolState()
    /// Typing in a text box (see TextBoxes.swift).
    var textEdit = TextEditState()
    /// The laser and the ink the notebook draws itself (see OwnInk.swift).
    var own = OwnInkState()
    /// Auto arrow: the straight line that may get its head next (see AutoArrow.swift).
    var arrows = AutoArrowState()
    var lastTool: Tool?
    var lastPenId: String?

    /// The settings the canvas was last given, to change only what changed.
    var applied: CanvasSettings?

    func applySettings() {
      guard let canvas, let pages, applied != parent.settings else { return }
      let old = applied
      applied = parent.settings
      let s = parent.settings
      if old?.paper != s.paper {
        pages.pages.paper = s.paper
        pages.pages.picture = s.paper.picture
        redrawWholePage()
        layoutUnderlay()
        canvas.overrideUserInterfaceStyle = s.dark ? .dark : .light
        updateChrome()
        // The strip's pages show the new paper too (not while the screen is being worked out).
        if old != nil { DispatchQueue.main.async { [weak self] in self?.parent.bridge?.strip.redrawAll() } }
      }
      if old?.pageGuides != s.pageGuides { updateChrome() }
      if old?.between != s.between, old != nil {
        // Strokes are hidden past their page or the page column: their masks change.
        saveNow()
        load()
      }
    }

    @objc func twoFingerTap() {
      guard parent.settings.smartUndo, !parent.viewOnly else { return }
      clearSelection()
      undoKeepingSwaps(redo: false)
      reportUndo()
    }

    @objc func threeFingerTap() {
      guard parent.settings.smartUndo, !parent.viewOnly else { return }
      clearSelection()
      undoKeepingSwaps(redo: true)
      reportUndo()
    }

    func applyTool() {
      guard let canvas else { return }
      // Choosing another tool puts down the text box being typed in.
      if let last = lastTool, last != parent.tool, textEdit.view != nil {
        DispatchQueue.main.async { self.finishText() }
      }
      // Another tool, or just looking, puts down what's picked up (after this update: it changes the screen's state).
      if lastTool.map({ $0 != parent.tool }) ?? false || parent.viewOnly, lasso.bounds != nil || !lasso.loop.isEmpty {
        DispatchQueue.main.async { self.clearSelection() }
      }
      if lastTool.map({ $0 != parent.tool }) ?? false || parent.viewOnly { forgetArrowLine() }
      lastTool = parent.tool
      // Draw with finger: Auto lets fingers write only on an iPad without a pen, as Android's Auto
      // (`!deviceHasStylus`). An iPad can't tell a paired Apple Pencil is there until it touches the
      // screen, so fingers write until the first Pencil touch ever seen here (`PencilSeen`), or
      // never when iOS's own "Only Draw with Apple Pencil" is on. (`.default` followed only that
      // setting, which is off unless she turns it on, so with a first-generation Pencil fingers wrote.)
      // Fingers write in UI tests, which have no pencil.
      // This runs on every update of the notebook screen (every frame while the page moves with a
      // menu open), so PencilKit is only told what has changed: set again each time, its tool and
      // drawing gesture were reset every frame.
      var policy: PKCanvasViewDrawingPolicy
      switch parent.settings.fingerDraws {
      case nil:
        let pen = PencilSeen.yes || UIPencilInteraction.prefersPencilOnlyDrawing
        policy = ProcessInfo.processInfo.arguments.contains("-uitest") || !pen ? .anyInput : .pencilOnly
      case true?: policy = .anyInput
      case false?: policy = .pencilOnly
      }
      // Just looking on a phone, nothing is written: one finger scrolls (PencilKit makes it two when fingers write).
      if parent.viewOnly, PhoneWriting.onPhone { policy = .pencilOnly }
      if canvas.drawingPolicy != policy { canvas.drawingPolicy = policy }
      applyFillTool()
      let pans = !parent.viewOnly
      if let pan = lasso.pan, pan.isEnabled != pans {
        pan.isEnabled = pans
        // Switched off in the middle of a touch, it never hears that one end.
        lasso.swallowing = false
        freePage()
      }
      let shapes = !parent.viewOnly && parent.tool == .shape
      if let w = shapeTool.watcher, w.isEnabled != shapes { w.isEnabled = shapes }
      let tool: PKInkingTool
      switch parent.tool {
      case .pen(let id):
        lastPenId = id
        let pen = parent.pens.first { $0.id == id } ?? PenSlot.defaults[0]
        tool = PKInkingTool(pen.type.ink, color: UIColor(argb: pen.inkColor), width: InkWidth.toolWidth(pen.size, pen.type.ink))
      case .eraser, .lasso, .shape, .fill, .laser, .text:
        // Our own eraser, lasso, Shapes, Fill, laser and Text (Android's): the canvas doesn't draw while they're in use.
        tool = PKInkingTool(.monoline, color: .clear, width: 1)
      }
      var toolChanged = false
      if (canvas.tool as? PKInkingTool) != tool {
        canvas.tool = tool
        toolChanged = true
      }
      // PencilKit never draws: every pen is the notebook's own ink (`OwnInk`). Setting a tool switches
      // its drawing back on, so it's switched off again after.
      if toolChanged || canvas.drawingGestureRecognizer.isEnabled { canvas.drawingGestureRecognizer.isEnabled = false }
    }

    func run(_ cmd: CanvasCommand) {
      guard let canvas else { return }
      switch cmd {
      case .undo:
        clearSelection()
        undoKeepingSwaps(redo: false)
      case .redo:
        clearSelection()
        undoKeepingSwaps(redo: true)
      case .addPage:
        pageCount += 1
        updateContent()
        persistPages()
      case .newText: startNewText()
      case .copySelection: copySelection()
      case .cutSelection: cutSelection()
      case .duplicateSelection: duplicateSelection()
      case .deleteSelection: deleteSelection()
      case .boxSelection: boxSelection()
      case .groupSelection: groupSelection()
      case .ungroupSelection: ungroupSelection()
      case .paste: pasteAtOffer()
      case .recolourSelection(let c): recolourSelection(c)
      case .thickenSelection(let v): restyleSelection(size: v, line: nil)
      case .mirrorSelection(let h): mirrorSelection(horizontal: h)
      case .arrangeSelection(let f): arrangeSelection(toFront: f)
      case .previewThickness(let v): previewThickness(v)
      case .lineSelection(let line): restyleSelection(size: nil, line: line)
      case .lockSelection: lockSelection()
      case .unlockAll: unlockAll()
      case .editText(let id): editPickedText(id)
      case .insertFunction(let text, let scale): insertFunction(text, scale: scale)
      case .retypeFunction(let id, let text, let scale): retypeFunction(id, text, scale: scale)
      case .resizeTable(let id, let rows, let cols): resizeTable(id, rows: rows, cols: cols)
      case .deletePage(let i): deletePage(i)
      case .rearrangePages(let order): rearrangePages(order)
      case .setEndless(let on): setEndless(on)
      case .goToPage(let i): goToPage(i)
      case .fitZoom:
        if !paged {
          fitEverything()
          break
        }
        fitWholePage()
      }
      reportUndo()
    }

    func goToPage(_ i: Int) {
      guard let canvas else { return }
      let r = layout.rect(min(max(i, 0), pageCount - 1))
      let y = CGFloat(r.top) * canvas.zoomScale - canvas.contentInset.top
      canvas.setContentOffset(CGPoint(x: canvas.contentOffset.x, y: y), animated: true)
    }

    func reportUndo() {
      // After the current view update: this is also called while the canvas is being made (loading),
      // where a change to the screen's state would be dropped (a 2-page PDF showed "1 / 1").
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        let u = self.canvas?.undoManager
        self.history = u
        self.parent.onUndoState(u?.canUndo ?? false, u?.canRedo ?? false)
        self.parent.onPageCount(self.pageCount)
      }
    }

    // MARK: Size and zoom

    func updateContent() {
      guard let canvas, let pages else { return }
      pages.pages.count = pageCount
      pages.pages.endless = paged ? nil : endlessSize()
      let world = pages.worldSize
      let z = canvas.zoomScale
      pages.layer.anchorPoint = .zero
      // Only a new size redraws the tiles: a zoom is the tiled layer's own (its levels of detail),
      // and redrawing every tile for each step of a pinch made the page visibly load again and again.
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      pages.bounds = CGRect(origin: .zero, size: world)
      pages.transform = CGAffineTransform(scaleX: z, y: z)
      pages.layer.position = .zero
      CATransaction.commit()
      layoutUnderlay()
      canvas.contentSize = CGSize(width: world.width * z, height: world.height * z)
      updateTiles()
      updateChrome()
      // Until she zooms by hand, the page keeps fitting the canvas as its size settles (the screen
      // slides in, the device turns): set once early, the fit was lost.
      if didFit, !zoomedByHand, canvas.bounds.size != fittedSize, canvas.bounds.width > 0 {
        fittedSize = canvas.bounds.size
        DispatchQueue.main.async { [weak self] in self?.fitWidth() }
      }
      if !didFit, canvas.bounds.width > 0 {
        didFit = true
        fittedSize = canvas.bounds.size
        // Hidden until it's where she left off, so it doesn't show at the top first and then jump.
        firstPlacing = true
        canvas.alpha = 0
        // The page's whole width on screen (a slide-shaped PDF page is far wider than A4), once the
        // canvas has its size.
        DispatchQueue.main.async { [weak self] in self?.fitWidth() }
        return
      }
      centre()
    }

    /// The slide strip's room last laid out for.
    var appliedInset: CGFloat = 0

    /// The width there is for pages: the canvas less the slide strip.
    private var room: CGFloat { max((canvas?.bounds.width ?? 0) - parent.leftInset, (canvas?.bounds.width ?? 0) * 0.3) }

    /// The zoom that shows a page across the room, or (just looking at a wide page, a slide) whole.
    private func pageFit(_ worldWidth: CGFloat) -> CGFloat {
      guard let canvas else { return 1 }
      var fit = min((room - 48) / worldWidth, 1.2)
      let r = layout.rect(0)
      if parent.viewOnly && paged && r.width > r.height {
        fit = min(fit, (canvas.bounds.height - parent.topClearance - 72) / CGFloat(r.height))
      }
      return max(fit, canvas.minimumZoomScale)
    }

    /// Whole page: the page in the middle of the screen, top to bottom, centred in the room under the
    /// toolbars, in one smooth glide of zoom and scroll together. (Zooming first and scrolling after,
    /// as before, made it jump and settle in two steps.)
    func fitWholePage() {
      guard let canvas, pages != nil, pageCount > 0 else { return }
      let z0 = max(canvas.zoomScale, 0.01)
      let target = min(max(layout.indexAt(Float((canvas.contentOffset.y + canvas.bounds.height / 2) / z0)), 0), pageCount - 1)
      let r = CGRect(layout.rect(target))
      let tall = canvas.bounds.height - parent.topClearance - 24
      let z = min(max(min((room - 48) / r.width, tall / r.height), canvas.minimumZoomScale), canvas.maximumZoomScale)
      let ins = insets(at: z)
      let top = -ins.top
      let bottom = max(top, (pages?.worldSize.height ?? 0) * z + ins.bottom - canvas.bounds.height)
      let y = r.minY * z - parent.topClearance - max(0, (tall - r.height * z) / 2)
      glideCamera(to: z, offset: CGPoint(x: -ins.left, y: min(max(y, top), bottom)), anchor: r.origin, duration: 0.34, easeInOut: true)
    }

    /// Zoom and scroll moving together, frame by frame: the page's corner [anchor] (world units)
    /// slides on screen from where it is to where [offset] at [zoom] puts it. A UIView animation of
    /// the zoom moved the writing while the page under it jumped to its end at once (the tiles are
    /// placed with actions off), so hiding the toolbars and the slide strip made the page jump (the
    /// owner's video, 8 Dec 2026).
    /// [gentle]: CSS's `ease` (starts moving at once but softly, long settle), for moves she didn't
    /// make with her own hand, like lifting a new text box clear of the keyboard: the strong ease-out
    /// did half the move in one frame there and then crawled (the owner's video, 10 Dec 2026).
    func glideCamera(to zoom: CGFloat, offset: CGPoint, anchor: CGPoint, duration: Double, easeInOut: Bool = false, gentle: Bool = false, done: (() -> Void)? = nil) {
      guard let canvas else { return }
      cameraGlide?.stop()
      let z0 = canvas.zoomScale
      let s0 = CGPoint(x: anchor.x * z0 - canvas.contentOffset.x, y: anchor.y * z0 - canvas.contentOffset.y)
      let s1 = CGPoint(x: anchor.x * zoom - offset.x, y: anchor.y * zoom - offset.y)
      let g = CameraGlide(duration: duration) { [weak self] p in
        guard let self, let canvas = self.canvas else { return }
        let e = CGFloat(easeInOut ? Ease.cubic(0.42, 0, 0.58, 1, p) : gentle ? Ease.cubic(0.25, 0.1, 0.25, 1, p) : Ease.cubic(0.23, 1, 0.32, 1, p))
        let z = z0 + (zoom - z0) * e
        if abs(canvas.zoomScale - z) > 0.00001 { canvas.setZoomScale(z, animated: false) }
        let s = CGPoint(x: s0.x + (s1.x - s0.x) * e, y: s0.y + (s1.y - s0.y) * e)
        canvas.setContentOffset(CGPoint(x: anchor.x * z - s.x, y: anchor.y * z - s.y), animated: false)
        if p >= 1 { done?() }
      }
      cameraGlide = g
      g.start()
    }

    /// The camera glide running now, if any; a finger on the page stops it where it is.
    var cameraGlide: CameraGlide?

    /// The strip opened or closed: pages centre in the new room, and fit it again unless she zoomed by hand.
    func insetChanged() {
      guard let canvas, pages != nil else { return }
      let z0 = max(canvas.zoomScale, 0.01)
      let target = min(max(layout.indexAt(Float((canvas.contentOffset.y + canvas.bounds.height / 2) / z0)), 0), max(pageCount - 1, 0))
      let r = CGRect(layout.rect(target))
      updateContent()
      guard paged, !zoomedByHand else { return }
      let z = pageFit(pages?.worldSize.width ?? 1)
      let ins = insets(at: z)
      glideCamera(to: z, offset: CGPoint(x: -ins.left, y: r.minY * z - ins.top), anchor: r.origin, duration: 0.3)
    }

    /// She pinched: the first fit doesn't come back over it.
    var zoomedByHand = false
    var fittedSize: CGSize = .zero
    /// The first fit is still being made (the canvas is hidden until then).
    var firstPlacing = false

    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
      if scrollView.isTracking || scrollView.pinchGestureRecognizer?.state == .began { cameraGlide?.stop() }
      if scrollView.isTracking || scrollView.isZoomBouncing || scrollView.pinchGestureRecognizer?.state == .began { zoomedByHand = true }
    }

    /// The first page's whole width on screen, from the top of the first page.
    private func fitWidth() {
      guard let canvas, let pages else { return }
      // It opens where she left off (Android keeps the view per notebook); the first time, the page's width.
      let saved = parent.notebook.viewport.flatMap { v -> Viewport? in v.zoom > 0.05 ? v : nil }
      let fit = pageFit(paged ? pages.worldSize.width : CGFloat(layout.width))
      let zoom = saved.map { min(max(CGFloat($0.zoom), canvas.minimumZoomScale), canvas.maximumZoomScale) } ?? fit
      func place() {
        guard let canvas = self.canvas else { return }
        self.updateContent()
        let z = canvas.zoomScale
        let at = saved.map { CGPoint(x: CGFloat($0.x) * z - canvas.contentInset.left, y: CGFloat($0.y) * z - canvas.contentInset.top) }
          ?? CGPoint(x: -canvas.contentInset.left, y: -canvas.contentInset.top)
        canvas.setContentOffset(at, animated: false)
        self.reportView()
        if self.firstPlacing {
          self.firstPlacing = false
          // Shown once the screen's tiles are all drawn, so nothing is seen loading.
          self.updateTiles()
          self.afterRender { UIView.animate(withDuration: 0.12) { canvas.alpha = 1 } }
        }
      }
      canvas.setZoomScale(zoom, animated: false)
      if abs(canvas.zoomScale - zoom) < 0.0005 { return place() }
      // PKCanvasView can ignore a plain zoom change this early (the animated one works); the page
      // stays hidden while it zooms.
      canvas.setZoomScale(zoom, animated: true)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { place() }
    }

    /// The sides of the page voice memos sit on (`MemoRow.left` / `right`).
    var memoSides: Set<Int> = [] {
      didSet { if memoSides != oldValue { centre() } }
    }

    private func centre() {
      guard let canvas else { return }
      let want = insets(at: canvas.zoomScale)
      if canvas.contentInset != want { canvas.contentInset = want }
    }

    /// The canvas's insets at zoom [z]: the page centred in the room beside the slide strip.
    func insets(at z: CGFloat) -> UIEdgeInsets {
      guard let pages else { return canvas?.contentInset ?? .zero }
      let w = pages.worldSize.width * z
      // Centred in the room beside the slide strip (all of it when there's none).
      let side = max((room - w) / 2, 16)
      // A little room is always left under the last page (Android's `REST_DP`); pulling opens more.
      // While a text box is typed in, as much again as the keyboard covers, so a box at the very
      // end of the notebook can still be scrolled up clear of it.
      let typing = textEdit.view != nil && textEdit.typing ? keyboardOverlap : 0
      // Zoomed in, a side with voice memos keeps room for them past the paper's edge, so she can
      // scroll a little sideways to reach one (the owner, 1 Dec 2026: they sit fixed beside the page).
      let memoRoom = paged ? CGFloat(MemoRow.edge) + MemoSize.button / 2 + MemoSize.gap : 0
      let left = memoSides.contains(MemoRow.left) ? max(side, memoRoom) : side
      let right = memoSides.contains(MemoRow.right) ? max(side, memoRoom) : side
      return UIEdgeInsets(top: parent.topClearance, left: left + parent.leftInset, bottom: CGFloat(PagePull.rest) + typing, right: right)
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
      FrameMeter.shared.note(.zoom)
      zoomEndsPull()
      updateContent()
      layoutTextEditor()
      if !lasso.loop.isEmpty { drawLoop() }
      drawChrome()
      reportSelection(moved: true)
      reportView()
    }

    /// Which page is in the middle of the screen, and the zoom.
    private func reportView() {
      guard let canvas else { return }
      let z = max(canvas.zoomScale, 0.01)
      let midY = (canvas.contentOffset.y + canvas.bounds.height / 2) / z
      let p = min(max(layout.indexAt(Float(midY)), 0), max(pageCount - 1, 0))
      parent.onView(p, z)
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
      updateContent()
      makeRoom()
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { makeRoom() }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
      if !decelerate { makeRoom() }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
      FrameMeter.shared.note(.scroll)
      updateTiles()
      growEndless()
      updateChrome()
      reportView()
      // The selection's frame and dots lie on the page and scroll with it: drawn again only for a
      // new zoom (drawn every frame of a scroll, they cost the scroll its smoothness).
      if lasso.bounds != nil, let canvas, canvas.zoomScale != chromeZoom || !lasso.chrome.covers(over: canvas) { drawChrome() }
      reportSelection(moved: true)
      if textEdit.view != nil { reportTextBar() }
    }

    // MARK: Keeping the store in step

    /// While a carried selection is put down: the writing as it was before it was lifted, which the
    /// change is made from, though the canvas still shows it without what was carried.
    var inkBase: PKDrawing?
    /// Runs [f] in the frame the page shows every change made to it so far (at once if it already
    /// does), so a live picture of something just kept goes in the frame the page shows it, and a
    /// copy of something picked up shows in the frame it leaves the page: never in two places or none.
    func afterRender(_ f: @escaping () -> Void) {
      guard let pages else { return f() }
      pages.tiles.whenShown(f)
    }

    /// The page's tiles follow the screen: what it shows, at what zoom.
    func updateTiles() {
      guard let canvas, let pages else { return }
      let z = max(canvas.zoomScale, 0.0001)
      let b = canvas.bounds
      pages.tiles.setView(
        world: pages.worldSize, visible: CGRect(x: b.minX / z, y: b.minY / z, width: b.width / z, height: b.height / z), zoom: z,
        screen: canvas.traitCollection.displayScale)
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
      guard !loading, canvasView.drawing != ownDrawing else { return }
      sync(canvasView.drawing)
      reportUndo()
    }

    /// Matches the drawing's strokes to what's stored: new ones are stored, moved ones rewritten,
    /// missing ones removed. Only ink rows are touched; shapes, pictures and text stay as they are.
    /// Undo or redo with PencilKit's own strokes in place for the moment it looks for them; `sync`
    /// swaps them back straight after.
    func undoKeepingSwaps(redo: Bool) {
      guard let canvas, let undo = canvas.undoManager else { return }
      forgetArrowLine()
      if let swap = pkSwaps.last(where: { $0.ours == canvas.drawing }) {
        loading = true
        undo.disableUndoRegistration()
        setDrawing(swap.theirs)
        undo.enableUndoRegistration()
        loading = false
      }
      if redo { undo.redo() } else { undo.undo() }
      // Nothing changed (the step wasn't PencilKit's): the swapped forms go straight back.
      if canvas.drawing.strokes.contains(where: { pk in swappedForm[StrokeKey(pk)].map { !Self.sameForm($0, pk) } ?? false }) { sync(canvas.drawing) }
    }

    func sync(_ given: PKDrawing) {
      // PencilKit's own form of a swapped stroke (back for an undo) is the swapped one.
      var swappedBack = false
      let drawing = PKDrawing(strokes: given.strokes.map { pk in
        guard let swapped = swappedForm[StrokeKey(pk)], !Self.sameForm(swapped, pk) else { return pk }
        swappedBack = true
        return swapped
      })
      var byKey: [StrokeKey: [Int]] = [:]
      for (i, s) in stored.enumerated() { byKey[s.key, default: []].append(i) }
      var next: [(key: StrokeKey, stroke: InkStroke)] = []
      var used = Set<Int>()
      var changed: [InkStroke] = []
      var rebuilt: [PKStroke] = []
      var needsRebuild = swappedBack
      swappedNew = false
      let pen = currentPen
      var z = max(stored.map(\.stroke.z).max() ?? 0, shapeZ) + 1
      for pk in drawing.strokes {
        let key = StrokeKey(pk)
        if let i = byKey[key]?.first(where: { !used.contains($0) }) {
          used.insert(i)
          var s = stored[i].stroke
          if pk.transform != .identity {
            // Moved or resized with the lasso: store the moved samples, and draw it untransformed.
            // The stored samples are carried (not read back from PencilKit, whose points are the
            // drawn ones, filled in by InkModel), so moving a stroke never smooths it again.
            let t = pk.transform
            let locked = s.locked
            s = s.transformed(Affine(a: Float(t.a), b: Float(t.b), c: Float(t.c), d: Float(t.d), tx: Float(t.tx), ty: Float(t.ty)))
            s.locked = locked
            changed.append(s)
            let fresh = canvasStroke(s)
            rebuilt.append(fresh)
            next.append((StrokeKey(fresh), s))
            needsRebuild = true
          } else {
            rebuilt.append(pk)
            next.append((key, s))
          }
        } else if var s = pending.removeValue(forKey: key) ?? archive[key] {
          // An eraser's piece, or brought back by PencilKit's undo: it keeps its own pen, and its
          // place in the stack when it has one (a new stroke goes on top).
          if s.z == 0 {
            s.z = z
            z += 1
          }
          changed.append(s)
          if let box = s.inputs.bounds { growPages(toHold: box) }
          rebuilt.append(pk)
          next.append((key, s))
        } else if isSnappedStroke(pk) || parent.tool == .lasso || parent.tool == .shape || parent.tool == .fill {
          // The stroke that became a shape (hold-to-shape), or one PencilKit drew while the lasso was
          // on (in clear ink): neither is kept.
          needsRebuild = true
        } else {
          // A new stroke PencilKit drew (pens are drawn by the notebook now; see OwnInk).
          let s = InkStroke.from(pk, pen: pen, id: newId(), z: z)
          z += 1
          changed.append(s)
          if let box = s.inputs.bounds { growPages(toHold: box) }
          if let m = mask(for: s), !m.bounds.contains(CGRect(s.bounds)) {
            // It runs off its page: draw it hidden past the edge, as it will be from now on.
            var masked = pk
            masked.mask = m
            rebuilt.append(masked)
            remember(pk, swappedFor: masked)
            next.append((StrokeKey(masked), s))
            needsRebuild = true
          } else {
            rebuilt.append(pk)
            next.append((key, s))
          }
        }
      }
      // A highlight added late still goes under the writing.
      let order = Self.highlighterFirst(Array(next.indices)) { next[$0].stroke }
      if order != Array(next.indices) {
        next = order.map { next[$0] }
        rebuilt = order.map { rebuilt[$0] }
        needsRebuild = true
      }
      // A stroke replaced under the same id (recoloured, mirrored) isn't removed.
      let keptIds = Set(next.map(\.stroke.id))
      let removed = stored.indices.filter { !used.contains($0) }.map { stored[$0].stroke.id }.filter { !keptIds.contains($0) }
      // Every stroke seen, so one brought back by undo is stored exactly as it was (not with the pen in use).
      for (k, st) in stored { archive[k] = st }
      stored = next
      do {
        for s in changed { try parent.db.put(s.row, in: parent.notebook.id) }
        for id in removed { try parent.db.removeItem(id) }
      } catch {
        CrashNote.log("saving strokes: \(error)")
      }
      if !changed.isEmpty || !removed.isEmpty { touch() }
      if needsRebuild, let canvas {
        // Swap in the stored form (page mask, untransformed) without making an undo step of it.
        loading = true
        canvas.undoManager?.disableUndoRegistration()
        setDrawing(PKDrawing(strokes: rebuilt))
        canvas.undoManager?.enableUndoRegistration()
        loading = false
        if swappedNew {
          pkSwaps.append((ours: canvas.drawing, theirs: given))
          if pkSwaps.count > 200 { pkSwaps.removeFirst(pkSwaps.count - 200) }
        }
      }
      // PencilKit's own undo changes its drawing without it being set from here.
      restack()
    }

    /// Whether two forms of one stroke (same key) are drawn the same: both kept to a page or not,
    /// and the same points where smoothing moves them.
    static func sameForm(_ a: PKStroke, _ b: PKStroke) -> Bool {
      guard (a.mask == nil) == (b.mask == nil), a.path.count == b.path.count, a.path.count > 0 else { return false }
      let mid = a.path.count / 2, end = a.path.count - 1
      return a.path[mid].location == b.path[mid].location && a.path[end].location == b.path[end].location
    }

    private func remember(_ drawn: PKStroke, swappedFor swapped: PKStroke) {
      swappedForm[StrokeKey(drawn)] = swapped
      swappedNew = true
    }

    var currentPen: PenSlot {
      if case .pen(let id) = parent.tool, let p = parent.pens.first(where: { $0.id == id }) { return p }
      return PenSlot.defaults[0]
    }

    func persistPages() {
      try? parent.db.run("UPDATE notebooks SET pages=? WHERE id=?", [.int(Int64(pageCount)), .text(parent.notebook.id)])
    }

    func touch() {
      saveWork?.cancel()
      let id = parent.notebook.id, db = parent.db
      let w = DispatchWorkItem { try? db.run("UPDATE notebooks SET updated=? WHERE id=?", [.int(nowMillis()), .text(id)]) }
      saveWork = w
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
      parent.bridge?.strip.edited(pagesInView)
      // Left open: onto Google Drive once she has stopped writing for a while.
      CloudBackup.wrote()
    }

    func saveNow() {
      saveWork?.perform()
      saveWork = nil
      guard let canvas else { return }
      let vp = Viewport(
        x: Float((canvas.contentOffset.x + canvas.contentInset.left) / canvas.zoomScale),
        y: Float((canvas.contentOffset.y + canvas.contentInset.top) / canvas.zoomScale), zoom: Float(canvas.zoomScale))
      if let json = try? String(data: JSONEncoder().encode(vp), encoding: .utf8) {
        try? parent.db.run("UPDATE notebooks SET viewport=? WHERE id=?", [.text(json), .text(parent.notebook.id)])
      }
      saveThumbnail()
    }

    /// The library card's preview: the top of page 1, or the writing last seen on an endless canvas.
    private func saveThumbnail() {
      // Left before its writing was in: the preview it has is right.
      guard filled, let canvas, let pages else { return }
      let region: CGRect
      if paged {
        region = Thumbnail.previewRegion(CGRect(layout.rect(0)))
      } else {
        let z = max(canvas.zoomScale, 0.01)
        let visible = CGRect(x: canvas.contentOffset.x / z, y: canvas.contentOffset.y / z, width: canvas.bounds.width / z, height: canvas.bounds.height / z)
        let seen = canvas.drawing.bounds.intersection(visible)
        let around = seen.isNull || seen.isEmpty ? visible : seen.insetBy(dx: -48, dy: -48)
        var w = max(around.width, around.height * Thumbnail.cardAspect, 560)
        w = min(w, visible.width * 1.5)
        let h = w / Thumbnail.cardAspect
        region = CGRect(x: around.midX - w / 2, y: around.midY - h / 2, width: w, height: h)
      }
      Thumbnail.save(id: parent.notebook.id, region: region, pages: pages.pages, drawing: PKDrawing(), db: parent.db)
    }
  }
}

enum CanvasCommand: Equatable {
  case undo, redo, addPage, fitZoom, newText
  case copySelection, cutSelection, duplicateSelection, deleteSelection, boxSelection, groupSelection, ungroupSelection, paste
  case recolourSelection(UInt32), thickenSelection(Float), mirrorSelection(Bool), arrangeSelection(Bool)
  /// The thickness slider moving (nothing saved yet), a line style, lock or unlock, and Edit text.
  case previewThickness(Float), lineSelection(String), lockSelection, unlockAll, editText(String)
  /// A function typed in its card: a new one, or one on the page typed again.
  case insertFunction(String, Bool), retypeFunction(String, String, Bool)
  /// A table on the page with this many rows and columns.
  case resizeTable(String, rows: Int, cols: Int)
  case deletePage(Int)
  /// The pages laid out again: old page numbers, top to bottom.
  case rearrangePages([Int])
  case goToPage(Int)
  /// One endless page, or back to A4 pages.
  case setEndless(Bool)
}

/// A plain log of things that went wrong, kept on the device (Android's CrashLog, simplified).
enum CrashNote {
  static func log(_ text: String) {
    let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("crash.log")
    let line = "\(Date()) \(text)\n"
    if let h = try? FileHandle(forWritingTo: url) {
      h.seekToEndOfFile()
      h.write(Data(line.utf8))
      try? h.close()
    } else {
      try? Data(line.utf8).write(to: url)
    }
  }
}

/// Something [load] has already (ready) or will decode in a moment (later).
enum Slot<Ready, Source> {
  case ready(Ready)
  case later(Source)

  var ready: Ready? { if case .ready(let r) = self { r } else { nil } }
}

/// Runs [step] with the time gone, 0 to 1, every frame for [duration] seconds. Its clock starts at
/// the first frame (not when it's asked for) and moves on at most two 120 Hz frames' worth at a time,
/// so a stall as it starts (the bars and strip leaving, the keyboard coming) doesn't make it leap a
/// good part of the way in one frame.
@MainActor
final class CameraGlide {
  private let duration: Double
  private let step: (Double) -> Void
  private var link: CADisplayLink?
  private var last: CFTimeInterval = 0
  private var elapsed: Double = 0
  private var started = false

  init(duration: Double, step: @escaping (Double) -> Void) {
    self.duration = duration
    self.step = step
  }

  func start() {
    last = CACurrentMediaTime()
    elapsed = 0
    started = false
    let l = CADisplayLink(target: GlideTicker(self), selector: #selector(GlideTicker.tick(_:)))
    l.add(to: .main, forMode: .common)
    link = l
  }

  func stop() {
    link?.invalidate()
    link = nil
  }

  /// Still moving the camera.
  var running: Bool { link != nil }

  fileprivate func tick() -> Bool {
    guard link != nil else { return false }
    let now = CACurrentMediaTime()
    if started { elapsed += min(max(now - last, 0), 1.0 / 60) }
    started = true
    last = now
    let p = min(elapsed / max(duration, 0.001), 1)
    // Stopped before the last step, so whatever it does when done sees no glide running.
    if p >= 1 { stop() }
    step(p)
    return link != nil
  }
}

/// CADisplayLink holds its target strongly; this keeps it from holding the glide.
private final class GlideTicker: NSObject {
  weak var glide: CameraGlide?
  init(_ glide: CameraGlide) { self.glide = glide }
  @MainActor @objc func tick(_ link: CADisplayLink) { if glide?.tick() != true { link.invalidate() } }
}
