import PencilKit
import TaliCore
import UIKit

/// Typed text (Android's `TextItem`, `startText`, `finishText`, `ui/notebook/TextEditor.kt`): the
/// keyboard button opens a new box where typing would go on a page (at the left margin, just below
/// what's already written, as wide as the page between its margins); a finger tap on a box opens it to
/// type in; a tap anywhere else finishes it. Boxes are stored as Android stores them and drawn by the
/// page layer as real text.
struct TextEditState {
  var view: UITextView?
  /// The box being edited (its place, width and size), and how it was before (nil for a new one).
  var editing: TextRow?
  /// Only touched so far: the page still draws the words (the editor's copy is hidden), so they
  /// don't move by a hair until she types, moves, sizes or recolours the box (Android, 2 Dec 2026).
  var pageShows = false
  var original: TextRow?
  var tap: UITapGestureRecognizer?
  /// A new box opens for typing; one opened from the page is first just picked up (to move or size
  /// it), and a tap on it brings the keyboard.
  var typing = true
  /// The dots on its sides and the chips at its corners (see TextBoxHandles.swift), and its dashed frame.
  var handles: [TextBoxHandle] = []
  let frame = CAShapeLayer()
  /// The box hugs its text (the owner, 1 Dec 2026): it grows as she types, wrapping at [wrapAt]
  /// (world units), and is fitted to the text when she's done, unless she sized it by hand (then it
  /// keeps the size she gave it, from then on too).
  var hugs = false
  var wrapAt: Float = 0
  /// Where the on-screen keyboard is (screen coordinates), while it's up.
  var keyboard: CGRect?
  /// The Text tool being dragged: the box it will make, dashed.
  let placing = CAShapeLayer()
  /// Whether the Text tool's touch has slid far enough to be a drag (a box of that width).
  var placeDragged = false
  /// When the box being typed in opened, and whether it's being put down (it may give up the keyboard).
  var openedAt: Date?
  var lettingGo = false

  /// The editor's own views: a touch on one of them is the editor's, not "done".
  var ownViews: [UIView] { [view].compactMap { $0 } + handles }
}

/// The text box being typed in, for the small bar above it: where its frame's top-left corner is on
/// screen (window coordinates), and the text's colour.
struct TextBarInfo: Equatable {
  var corner: CGPoint
  var color: UInt32
}

extension NoteCanvas.Coordinator: UITextViewDelegate {
  var texts: [TextRow] { pages?.pages.under.texts ?? [] }

  func installTextBoxes(on v: PKCanvasView) {
    let tap = UITapGestureRecognizer(target: self, action: #selector(textTap(_:)))
    tap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
    tap.cancelsTouchesInView = false
    tap.delegate = self
    v.addGestureRecognizer(tap)
    textEdit.tap = tap
    let placing = textEdit.placing
    placing.fillColor = UIColor.clear.cgColor
    placing.lineWidth = 1.5
    placing.lineDashPattern = [6, 5]
    placing.zPosition = 12
    v.layer.addSublayer(placing)
    // The keyboard's place, so a box being typed in is kept above it.
    for name in [UIResponder.keyboardWillChangeFrameNotification, UIResponder.keyboardWillHideNotification] {
      NotificationCenter.default.addObserver(self, selector: #selector(keyboardMoved(_:)), name: name, object: nil)
    }
  }

  @objc func keyboardMoved(_ note: Notification) {
    let hiding = note.name == UIResponder.keyboardWillHideNotification
    textEdit.keyboard = hiding ? nil : (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
    // The next box is lifted for this keyboard at once, so the page doesn't move a second time.
    if !hiding, keyboardOverlap > 0 { Self.lastKeyboard = keyboardOverlap }
    keyboardRoomChanged()
  }

  /// How much of the canvas's lower part the keyboard covers (none for a floating or hardware keyboard).
  var keyboardOverlap: CGFloat {
    guard let canvas, let window = canvas.window, let keyboard = textEdit.keyboard else { return 0 }
    let frame = window.convert(keyboard, from: window.screen.coordinateSpace)
    // Only one docked along the bottom covers the page; a small floating one is moved out of the way by hand.
    guard frame.maxY >= window.bounds.maxY - 1, frame.width >= window.bounds.width * 0.6 else { return 0 }
    return min(max(0, canvas.convert(canvas.bounds, to: nil).maxY - frame.minY), canvas.bounds.height * 0.8)
  }

  /// The keyboard came, went or changed height: while a box is typed in there's room for the
  /// keyboard under the page (so the page can scroll that far) and the box is kept clear of it;
  /// once it's gone the page settles back.
  private func keyboardRoomChanged() {
    guard let canvas else { return }
    updateContent()
    if textEdit.view != nil, textEdit.typing {
      showForTyping(opening: true)
      return
    }
    let most = max(canvas.contentSize.height - canvas.bounds.height + canvas.contentInset.bottom, -canvas.contentInset.top)
    if canvas.contentOffset.y > most, !canvas.isDragging, !canvas.isDecelerating {
      canvas.setContentOffset(CGPoint(x: canvas.contentOffset.x, y: most), animated: true)
    }
  }

  /// How much of the canvas the keyboard covers: its real height once it's up, otherwise a docked
  /// keyboard's usual share of the screen (as on Android, `KEYBOARD_SHARE`).
  var expectedKeyboard: CGFloat {
    guard let canvas else { return 0 }
    if textEdit.keyboard == nil { return Self.lastKeyboard > 0 ? Self.lastKeyboard : canvas.bounds.height * 0.45 }
    return keyboardOverlap
  }

  /// Keeps the box being typed in where she can see it (Android's `showForTyping`): the keyboard
  /// opens where she is, and the page only moves when the line she's on would be under the keyboard
  /// (just enough to lift it above) or the box's top is under the toolbars (just enough to bring it
  /// down). While typing, only the line with the cursor is kept in view.
  func showForTyping(opening: Bool) {
    guard let canvas, let v = textEdit.view, textEdit.typing else { return }
    // A new box's own glide (placeText) already takes it clear; it checks again when it's done.
    if cameraGlide?.running == true { return }
    let clearance = parent.topClearance
    let overlap = keyboardOverlap
    let at = canvas.contentOffset.y
    let top = at + clearance + 36, bottom = at + canvas.bounds.height - overlap - 24
    // The line with the cursor, in the canvas's coordinates (the box's first line when it has none yet).
    var line = CGRect(x: v.frame.minX, y: v.frame.minY, width: 1, height: min(v.frame.height, 44))
    if let end = v.selectedTextRange?.end {
      let caret = v.caretRect(for: end)
      if !caret.isNull, !caret.isInfinite, caret.height > 0 { line = v.convert(caret, to: canvas) }
    }
    var y = at
    if opening {
      // Without a keyboard on screen yet, it's taken to cover its usual share: the line must clear that.
      let clear = at + canvas.bounds.height - (overlap > 0 ? overlap : expectedKeyboard) - 24
      // Two lines' room, so the next line typed is seen too.
      let want = line.maxY + line.height
      if want > clear {
        y = at + want - clear
      } else if v.frame.minY < top - 20 {
        y = at - (top - 20 - v.frame.minY)
      }
    } else if line.maxY > bottom {
      y = at + line.maxY - bottom
    } else if line.minY < top {
      y = at - (top - line.minY)
    }
    // Our own glide, not UIKit's animated scroll (whose page tiles jump to the end at once); it
    // checks again when done, in case the line moved on meanwhile.
    if abs(y - at) > 0.5 {
      glideCamera(to: canvas.zoomScale, offset: CGPoint(x: canvas.contentOffset.x, y: y), anchor: .zero, duration: 0.28, gentle: true) { [weak self] in
        self?.showForTyping(opening: false)
      }
    }
  }

  @objc func textTap(_ g: UITapGestureRecognizer) {
    guard let canvas else { return }
    if textEdit.view != nil {
      finishText()
      // Tapping another text box goes straight on to that one.
      let q = g.location(in: canvas)
      let at = CGPoint(x: q.x / canvas.zoomScale, y: q.y / canvas.zoomScale)
      if !parent.viewOnly, let other = texts.last(where: { !$0.locked && TextLook.frame($0).contains(at) }) { editText(other) }
      return
    }
    // The finger that just unlocked something by holding isn't tapping as it lifts.
    if let unlocked = lasso.lock.unlockedAt, Date().timeIntervalSince(unlocked) < 0.5 { return }
    guard !parent.viewOnly, parent.tool != .fill else { return }
    let q = g.location(in: canvas)
    let p = CGPoint(x: q.x / canvas.zoomScale, y: q.y / canvas.zoomScale)
    if parent.tool != .lasso, let t = texts.last(where: { !$0.locked && TextLook.frame($0).insetBy(dx: -6, dy: -6).contains(p) }) {
      // A finger that writes left a dot as it tapped (its ink began with this tap, just now): the tap
      // opened the box instead, so the dot goes.
      if fingersDraw, ownInk != nil, Date().timeIntervalSince(own.began) < 0.6 { dropInk(since: own.began.addingTimeInterval(-0.01)) }
      clearSelection()
      editText(t)
      return
    }
    // A finger that writes taps as the pen does (the lasso's own touch picks up).
    if fingersDraw { return }
    // The Text tool: a finger tap puts a new box there.
    if parent.tool == .text {
      placeText(at: Pt(p))
      return
    }
    // A finger tap only picks something up with the lasso (taps picking things up by accident were
    // a nuisance); elsewhere it just lets go of what's picked up.
    if parent.tool == .lasso, !LassoSettings.shot, let item = item(at: Pt(p), anyLock: LassoSettings.pickLocked, filter: LassoSettings.hits) {
      selectGroup(item)
    } else if lasso.bounds != nil {
      clearSelection()
    }
  }

  /// Edit text, from the selection menu of a text box picked up.
  func editPickedText(_ id: String) {
    guard let t = texts.first(where: { $0.id == id }) else { return }
    clearSelection()
    editText(t)
  }

  /// A new box at the top-left of the screen, just below the toolbars and the box's own bar, at the
  /// zoom she's at: nothing scrolls or jumps, and she moves it where she wants (Android's
  /// `startText`, the owner, 2 Dec 2026; before, it went to a free spot lower on the page). On A4
  /// pages it's kept on the page when the page's edge is in view (text is hidden off its page).
  func startNewText() {
    guard let canvas else { return }
    finishText()
    clearSelection()
    let z = Float(max(canvas.zoomScale, 0.01))
    let pen = shapePen
    let color = pen.color | Int32(bitPattern: 0xFF00_0000)
    let viewLeft = Float(canvas.contentOffset.x) / z, viewRight = Float(canvas.contentOffset.x + canvas.bounds.width) / z
    var left = viewLeft + Self.startLeft / z
    var right = viewRight - Self.startLeft / z
    var top = Float(canvas.contentOffset.y + parent.topClearance + CGFloat(Self.startBelow)) / z
    if paged {
      let r = layout.rect(min(max(layout.indexAt(top), 0), pageCount - 1))
      let inset: Float = 8
      left = min(max(left, r.left + inset), max(r.left + inset, r.right - inset - 40))
      right = min(right, r.right - inset)
      top = min(max(top, r.top + inset), max(r.top + inset, r.bottom - TextRow.defaultSize * TextRow.line - inset))
    }
    top = clearOfText(left: left, top: top, fontSize: TextRow.defaultSize, barRoom: Self.startBelow / z)
    var t = TextRow(text: "", x: left, y: top, width: min(max(right - left, 200), 1100), fontSize: TextRow.defaultSize, color: color)
    t.id = newId()
    textEdit.original = nil
    textEdit.hugs = true
    textEdit.wrapAt = t.width
    beginEditing(t, typing: true)
  }

  /// A box is open with the keyboard.
  var typingInBox: Bool { textEdit.view != nil && textEdit.typing }

  /// Apple Pencil writing words into the box being typed in (Scribble): over the box or near it, the
  /// page leaves the touch alone so the system turns the handwriting into text (the owner, 10 Dec
  /// 2026: it was taken as a stroke). The box's whole line counts, as far as it may grow.
  func scribbles(_ t: UITouch) -> Bool {
    guard t.type == .pencil, typingInBox, let canvas, let v = textEdit.view else { return false }
    let z = canvas.zoomScale
    var area = v.frame
    area.size.width = max(area.width, CGFloat(textEdit.wrapAt) * z)
    return area.insetBy(dx: -40, dy: -50).contains(t.location(in: canvas))
  }

  var textPlaceDragged: Bool {
    get { textEdit.placeDragged }
    set { textEdit.placeDragged = newValue }
  }

  /// The Text tool being dragged from [a] to [b] (world units): the box it will make, dashed in the accent.
  func showTextPlace(from a: Pt, to b: Pt) {
    guard let canvas, !typingInBox else { return }
    let z = canvas.zoomScale
    if !textEdit.placeDragged, CGFloat(hypot(b.x - a.x, b.y - a.y)) * z < 16 { return }
    textEdit.placeDragged = true
    let r = CGRect(x: CGFloat(min(a.x, b.x)) * z, y: CGFloat(min(a.y, b.y)) * z, width: CGFloat(abs(b.x - a.x)) * z, height: CGFloat(abs(b.y - a.y)) * z)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    textEdit.placing.strokeColor = SelectionChromeView.accent.cgColor
    textEdit.placing.path = UIBezierPath(roundedRect: r, cornerRadius: 8).cgPath
    CATransaction.commit()
  }

  /// The Text tool lifted: a tap opens the box there or puts a new one there; a drag makes a box that wide.
  func textPlaceEnded(from a: Pt, to b: Pt, cancelled: Bool) {
    let dragged = textEdit.placeDragged
    textEdit.placeDragged = false
    textEdit.placing.path = nil
    guard !cancelled, !parent.viewOnly else { return }
    // While a box is open for typing, a pen stroke is her writing words for it (Scribble), never a new box.
    if dragged, typingInBox { return }
    if dragged {
      placeText(at: Pt(min(a.x, b.x), min(a.y, b.y)), box: CGSize(width: CGFloat(abs(b.x - a.x)), height: CGFloat(abs(b.y - a.y))))
      return
    }
    let p = CGPoint(x: CGFloat(a.x), y: CGFloat(a.y))
    if let t = texts.last(where: { !$0.locked && TextLook.frame($0).insetBy(dx: -6, dy: -6).contains(p) }) {
      if textEdit.editing?.id == t.id { return }
      finishText()
      clearSelection()
      editText(t)
      return
    }
    placeText(at: a)
  }

  /// The Text tool put down at [p] (the middle of the first line there), or a box dragged out from
  /// [p] (its top-left) of size [box] (Android's `placeText`). It opens for typing straight away. If
  /// the letters would show smaller than `typeMin` points, the page first zooms in round the spot
  /// (it stays under the pen); then, as for any box, the page moves only as much as keeps its first
  /// lines clear of the keyboard and the toolbars.
  func placeText(at p: Pt, box: CGSize? = nil) {
    guard let canvas, !parent.viewOnly else { return }
    let size = TextRow.defaultSize
    let lineH = size * TextRow.line
    // Off the paper (the grey round the pages) nothing opens (the owner, 10 Dec 2026).
    var page: TaliCore.Rect?
    if paged {
      let i = layout.indexAt(p.y)
      guard i >= 0, i < pageCount else { return }
      let r = layout.rect(i)
      guard p.x >= r.left, p.x <= r.right, p.y >= r.top, p.y <= r.bottom else { return }
      page = r
    }
    clearSelection()
    let z0 = Float(max(canvas.zoomScale, 0.01))
    let pen = shapePen
    let color = pen.color | Int32(bitPattern: 0xFF00_0000)
    let inset: Float = 8
    let line = size * Self.lineLetters
    let boxW = box.map { max(Float($0.width), Self.minBox) }
    var left = box != nil ? p.x : p.x - size * 0.1
    var top = box != nil ? p.y : p.y - lineH / 2
    // Where a line may reach: the page's right edge, or (endless) the right of the screen.
    let edge = page.map { $0.right - inset } ?? Float(canvas.contentOffset.x + canvas.bounds.width) / z0 - Self.startLeft / z0
    if let r = page {
      left = max(left, r.left + inset)
      top = min(max(top, r.top + inset), max(r.top + inset, r.bottom - lineH - inset))
    }
    let w: Float
    if let boxW {
      w = max(min(left + boxW, edge) - left, Self.minBox)
    } else {
      // A tap near the right edge: the usual line, ending at the edge instead of running past it.
      if left + line > edge { left = max(edge - line, page.map { $0.left + inset } ?? left - line) }
      w = min(max(edge - left, line), 1100)
    }
    let h = box.map { Float($0.height) > lineH ? Float($0.height) : 0 } ?? 0
    var t = TextRow(text: "", x: left, y: top, width: w, height: h, fontSize: size, color: color, sized: box != nil)
    t.id = newId()
    // One glide: zoom in (if the letters would be too small) round the spot and lift the line clear
    // of the keyboard and toolbars, all at once, ending inside the page so nothing snaps back after;
    // the box and the keyboard come at the same moment (the owner, 10 Dec 2026).
    let z = CGFloat(max(z0, min(Self.typeMin / size, Float(canvas.maximumZoomScale))))
    let anchor = CGPoint(x: CGFloat(p.x), y: CGFloat(p.y))
    let onScreen = CGPoint(x: anchor.x * CGFloat(z0) - canvas.contentOffset.x, y: anchor.y * CGFloat(z0) - canvas.contentOffset.y)
    var offset = CGPoint(x: anchor.x * z - onScreen.x, y: anchor.y * z - onScreen.y)
    // The box's line on screen at the new zoom: wholly in view, sideways too.
    let boxRight = CGFloat(left + min(w, line)) * z - offset.x
    if boxRight > canvas.bounds.width - 16 { offset.x += boxRight - (canvas.bounds.width - 16) }
    let boxLeft = CGFloat(left) * z - offset.x
    if boxLeft < 16 + parent.leftInset { offset.x -= 16 + parent.leftInset - boxLeft }
    let boxTop = CGFloat(top) * z - offset.y
    let boxBottom = CGFloat(top + lineH * 2) * z - offset.y
    let keyboard = expectedKeyboard
    let maxBottom = canvas.bounds.height - keyboard - 24
    let minTop = parent.topClearance + 36
    if boxBottom > maxBottom {
      offset.y += boxBottom - maxBottom
    } else if boxTop < minTop {
      offset.y -= minTop - boxTop
    }
    // Kept within the pages at that zoom (with room under the last one for the keyboard).
    let ins = insets(at: z)
    let world = pages?.worldSize ?? .zero
    let maxX = max(world.width * z - canvas.bounds.width + ins.right, -ins.left)
    offset.x = min(max(offset.x, -ins.left), maxX)
    let maxY = max(world.height * z - canvas.bounds.height + ins.bottom + keyboard, -ins.top)
    offset.y = min(max(offset.y, -ins.top), maxY)
    let target = offset
    let moves = abs(z - CGFloat(z0)) > 0.001 || abs(offset.y - canvas.contentOffset.y) > 0.5 || abs(offset.x - canvas.contentOffset.x) > 0.5
    // Once the touch that placed it is over (focused in the middle of it, the keyboard came and
    // went); the box she was typing in is put down in the same moment.
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      // Asked for before the box opens, so the keyboard's arrival (which comes while it opens)
      // leaves the page to it; its clock only starts at the next frame, after the box and keyboard
      // are set up, so that stall doesn't make it leap (the owner's video, 10 Dec 2026).
      if moves {
        self.glideCamera(to: z, offset: target, anchor: anchor, duration: 0.36, gentle: true) { [weak self] in self?.showForTyping(opening: false) }
      }
      self.finishText()
      self.textEdit.original = nil
      self.textEdit.hugs = box == nil
      self.textEdit.wrapAt = t.width
      self.beginEditing(t, typing: true)
    }
  }

  /// How much of the canvas the keyboard covered last time it was up (0 until it has been).
  @MainActor static var lastKeyboard: CGFloat = 0

  /// How long a new box is while it's open, in letters of its size.
  static let lineLetters: Float = 12

  /// The smallest the letters of a new box show while she types (points): smaller, the page zooms in.
  static let typeMin: Float = 20
  /// The narrowest box the Text tool makes when dragged (world units).
  static let minBox: Float = 80

  /// Where a new box can start at [left], from [top] down, without landing on a box already there, or
  /// its bar (the [barRoom] above it) covering one (the owner, 2 Dec 2026; Android's `clearOfText`):
  /// it steps down below each one it would meet. Checked over the first line and a few letters' width,
  /// the part of the box that's there at once.
  private func clearOfText(left: Float, top: Float, fontSize: Float, barRoom: Float) -> Float {
    let lineH = fontSize * TextRow.line
    let gap = fontSize * 0.5
    var y = top
    for _ in 0...texts.count {
      let probe = CGRect(x: CGFloat(left - gap), y: CGFloat(y - barRoom), width: CGFloat(fontSize * 6 + gap), height: CGFloat(barRoom + lineH + gap))
      guard let bottom = texts.map({ TextLook.frame($0) }).filter({ $0.intersects(probe) }).map({ $0.maxY }).max() else { return y }
      y = Float(bottom) + barRoom
    }
    return y
  }

  /// A new box's place on screen (points): in from the left, and below the toolbars by its bar's room.
  static let startLeft: Float = 28
  static let startBelow: Float = 64

  /// How wide a box at [t]'s place may grow as she types: to the page's right margin (as wide as a
  /// new box there would be), or 70% of the screen on an endless canvas.
  private func widestText(at t: TextRow) -> Float {
    guard let canvas else { return t.width }
    if paged {
      let mm: Float = 160 / 25.4
      let r = layout.rect(min(max(layout.indexAt(t.y), 0), max(pageCount - 1, 0)))
      return max(r.right - 20 * mm - t.x, TextRow.minWidth)
    }
    return min(Float(canvas.bounds.width / max(canvas.zoomScale, 0.01)) * 0.7, 1100)
  }

  /// Opens an existing box to type in.
  func editText(_ t: TextRow) {
    textEdit.original = t
    // Sized by hand, it keeps its size: a box narrowed to wrap used to look as if it hugged its
    // text (its width is its longest line) and opened at full width on one line (2 Dec 2026).
    textEdit.hugs = !t.sized && TextLook.hugs(t)
    textEdit.wrapAt = max(t.width, widestText(at: t))
    // The page goes on drawing it until something changes (takeOverText); the editor's copy waits hidden.
    textEdit.pageShows = true
    beginEditing(t, typing: false)
  }

  /// The editor takes the box over from the page: it's about to change (typed in, moved, sized,
  /// recoloured), so from here the editor draws it.
  func takeOverText() {
    guard textEdit.pageShows, let t = textEdit.original else { return }
    textEdit.pageShows = false
    pages?.pages.under.texts.removeAll { $0.id == t.id }
    redrawPage(TextLook.frame(t), writingOnly: true)
    if let v = textEdit.view, let e = textEdit.editing {
      v.textStorage.setAttributes(editorAttributes(e), range: NSRange(location: 0, length: v.textStorage.length))
      TextLook.setDirections(v.textStorage)
      v.typingAttributes = editorAttributes(e)
    }
  }

  private func beginEditing(_ t: TextRow, typing: Bool) {
    guard let canvas else { return }
    textEdit.editing = t
    textEdit.typing = typing
    let v = UITextView()
    v.backgroundColor = .clear
    v.textContainerInset = .zero
    v.textContainer.lineFragmentPadding = 0
    v.isScrollEnabled = false
    v.delegate = self
    v.accessibilityIdentifier = "text-editor"
    canvas.addSubview(v)
    textEdit.view = v
    installTextBoxHandles(on: canvas, around: v)
    (canvas as? NoteCanvasView)?.typing = textEdit.ownViews
    v.attributedText = NSAttributedString(string: t.text, attributes: editorAttributes(t))
    TextLook.setDirections(v.textStorage)
    // Measured with its text in: laid out before, a box of several lines opened one line tall,
    // showing only its first line.
    layoutTextEditor()
    guard typing else {
      // Picked up, not yet typing: the whole box moves when dragged, and a tap starts typing.
      v.isEditable = false
      v.isSelectable = false
      return
    }
    textEdit.openedAt = Date()
    textEdit.lettingGo = false
    v.becomeFirstResponder()
    // Comfortably below the toolbars and above the keyboard (Android's `showForTyping`).
    showForTyping(opening: true)
    // Once it's on screen: a text view added and focused in the same moment can miss the keyboard.
    // Tried again a little later as well: a panel or menu closing in the same moment can keep the
    // keyboard from coming the first two times.
    for wait in [0.25, 0.6] {
      DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self, weak v] in
        guard let self, let v, v.superview != nil, self.textEdit.view === v, self.textEdit.typing, !v.isFirstResponder else { return }
        v.becomeFirstResponder()
      }
    }
  }

  /// On dark paper the text shows in the colour it's drawn in there, as on the page.
  private func editorAttributes(_ t: TextRow) -> [NSAttributedString.Key: Any] {
    let z = canvas?.zoomScale ?? 1
    // While the page still draws it (only touched), the editor's copy is there but clear: still
    // taking taps, which a hidden view wouldn't.
    let ink: Int32 = textEdit.pageShows ? 0 : (parent.settings.dark ? DarkInk.onDarkPaper(t.color) : t.color)
    var a = TextLook.attributes(size: CGFloat(t.fontSize) * z, color: ink)
    a[.kern] = Self.spacingToMatch(size: CGFloat(t.fontSize), zoom: z)
    return a
  }

  /// The letter spacing that makes text typed at [size]×[zoom] as wide as the page's text at [size]
  /// zoomed: the system font spaces its letters by their size, so the editor's line was shorter
  /// than the page's and the text jumped each time the box was touched (the owner, 2 Dec 2026).
  static func spacingToMatch(size: CGFloat, zoom: CGFloat) -> CGFloat {
    guard abs(zoom - 1) > 0.001, size > 0 else { return 0 }
    let key = "\(size)|\(zoom)"
    if let k = spacingCache[key] { return k }
    let sample = "abcdefghijklmnopqrstuvwxyz ABCDEFGHIJKLMNOPQRSTUVWXYZ 0123456789"
    func width(_ s: CGFloat) -> CGFloat { (sample as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: s)]).width }
    let k = (width(size) * zoom - width(size * zoom)) / CGFloat(sample.count)
    if spacingCache.count > 64 { spacingCache = [:] }
    spacingCache[key] = k
    return k
  }
  private static var spacingCache: [String: CGFloat] = [:]

  /// Keeps the editor over its box as the zoom changes.
  func layoutTextEditor() {
    guard let canvas, let v = textEdit.view, let t = textEdit.editing else { return }
    let z = canvas.zoomScale
    var shown = t
    if textEdit.hugs {
      // As wide as what's typed, up to where it wraps.
      shown.text = v.text ?? ""
      shown.width = TextLook.fittedWidth(shown, wrapAt: textEdit.wrapAt)
      // A new box stays a line to write on while it's open, typed in or not (the owner, 10 Dec
      // 2026: room for Apple Pencil's handwriting to carry on); it hugs its words once put down.
      if textEdit.original == nil { shown.width = max(shown.width, min(textEdit.wrapAt, shown.fontSize * Self.lineLetters)) }
      shown.height = 0
    }
    // The text at the new zoom's size first, then measured: measured first, at the old size, the
    // box showed the wrong height for a moment on every zoom (the owner, 2 Dec 2026).
    let attrs = editorAttributes(t)
    v.typingAttributes = attrs
    if let text = v.attributedText, text.length > 0, (text.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)?.pointSize != (attrs[.font] as? UIFont)?.pointSize {
      v.attributedText = NSAttributedString(string: text.string, attributes: attrs)
      TextLook.setDirections(v.textStorage)
    }
    let w = CGFloat(shown.width) * z
    let fit = v.sizeThatFits(CGSize(width: w, height: .greatestFiniteMagnitude)).height
    let h = max(fit, CGFloat(max(shown.fontSize * TextRow.line, shown.height)) * z)
    v.frame = CGRect(x: CGFloat(t.x) * z, y: CGFloat(t.y) * z, width: w, height: h)
    layoutTextBoxHandles(around: v.frame)
    reportTextBar()
  }

  /// Tells the screen where the box being typed in is, for its bar (nil when none is).
  func reportTextBar() {
    guard let canvas, let v = textEdit.view, let t = textEdit.editing else { return parent.onTextBar(nil) }
    let box = v.frame.insetBy(dx: -Self.textPad, dy: -Self.textPad)
    parent.onTextBar(TextBarInfo(corner: canvas.convert(box.origin, to: nil), color: UInt32(bitPattern: t.color)))
  }

  /// The keyboard is only taken away by putting the box down: in the moment the box opens, something
  /// else asking for the keyboard took it away and it came back (the owner, 10 Dec 2026: it opened,
  /// closed and opened again). Anything later (another field, leaving the app) may still take it.
  func textViewShouldEndEditing(_ textView: UITextView) -> Bool {
    guard textView === textEdit.view, !textEdit.lettingGo, let at = textEdit.openedAt else { return true }
    return Date().timeIntervalSince(at) > 1.2
  }

  func textViewDidChange(_ textView: UITextView) {
    if textView.markedTextRange == nil { TextLook.setDirections(textView.textStorage) }
    layoutTextEditor()
    // A new line may have grown the box down under the keyboard.
    showForTyping(opening: false)
  }

  /// A− / A+: the text 15% smaller or bigger, between 10 and 160 (Android's limits).
  func resizeText(_ grow: Bool) {
    takeOverText()
    guard var t = textEdit.editing else { return }
    t.fontSize = min(max(grow ? t.fontSize * 1.15 : t.fontSize / 1.15, 10), 160)
    restyleEditor(t)
  }

  func recolourText(_ color: UInt32) {
    takeOverText()
    guard var t = textEdit.editing else { return }
    t.color = Int32(bitPattern: color | 0xFF00_0000)
    restyleEditor(t)
  }

  /// The bar's bin: the box goes, whatever was typed in it.
  func deleteText() {
    textEdit.view?.text = ""
    finishText()
  }

  /// Shows the box as [t] now is, keeping the cursor where it was.
  private func restyleEditor(_ t: TextRow) {
    guard let v = textEdit.view else { return }
    textEdit.editing = t
    v.textStorage.setAttributes(editorAttributes(t), range: NSRange(location: 0, length: v.textStorage.length))
    TextLook.setDirections(v.textStorage)
    layoutTextEditor()
  }

  /// Keeps what was typed: a new box with text is added, an emptied one removed, a changed one
  /// replaced; one undo step.
  func finishText() {
    guard let v = textEdit.view, var t = textEdit.editing else { return }
    if textEdit.pageShows {
      if t == textEdit.original, v.text == textEdit.original?.text {
        // Only touched: the page has shown it all along, so there's nothing to save or redraw.
        textEdit.pageShows = false
        textEdit.lettingGo = true
        textEdit.view = nil
        textEdit.editing = nil
        textEdit.original = nil
        v.resignFirstResponder()
        removeTextBoxHandles()
        parent.onTextBar(nil)
        (canvas as? NoteCanvasView)?.typing = []
        v.removeFromSuperview()
        return
      }
      takeOverText()
    }
    if textEdit.hugs {
      // Fitted to its text: a box with one letter in it is one letter wide.
      var fitted = t
      fitted.text = v.text.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
      t.width = TextLook.fittedWidth(fitted, wrapAt: textEdit.wrapAt)
      t.height = 0
    } else if let canvas, canvas.zoomScale > 0, v.text != textEdit.original?.text {
      // The box keeps the height it grew to while typing (it showed that tall), not only its text's.
      t.height = min(max(t.height, Float((v.frame.height / canvas.zoomScale).rounded(.up))), TextRow.maxHeight)
    }
    textEdit.lettingGo = true
    textEdit.view = nil
    textEdit.editing = nil
    v.resignFirstResponder()
    // The editor stays until the page shows the text in its place (end of this), so it doesn't blink.
    v.isUserInteractionEnabled = false
    v.isEditable = false
    removeTextBoxHandles()
    parent.onTextBar(nil)
    (canvas as? NoteCanvasView)?.typing = []
    let text = v.text.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
    t.text = text
    let original = textEdit.original
    textEdit.original = nil
    var before = texts
    if let original { before.append(original) }
    var after = texts
    if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      if t.z == 0 { t.z = max(stored.map(\.stroke.z).max() ?? 0, shapeZ) + 1 }
      after.append(t)
    }
    // The original was only off the page while editing: put the list back as it was before saving.
    pages?.pages.under.texts = before
    if before != after {
      setTexts(after)
      registerTextsChange(from: before, to: after)
    } else if let original {
      redrawPage(TextLook.frame(original), writingOnly: true)
    }
    afterRender { v.removeFromSuperview() }
  }

  /// Makes [new] the notebook's text boxes: what changed is saved, what's gone is removed.
  func setTexts(_ new: [TextRow]) {
    guard let pages else { return }
    let old = pages.pages.under.texts
    let keep = Set(new.map(\.id))
    var before: [String: TextRow] = [:]
    for t in old { before[t.id] = t }
    do {
      for t in old where !keep.contains(t.id) { try parent.db.removeItem(t.id) }
      for t in new where before[t.id] != t { try parent.db.put(t.row(textHeight: TextLook.textHeight(t)), in: parent.notebook.id) }
    } catch {
      CrashNote.log("saving text: \(error)")
    }
    pages.pages.under.texts = new
    let after = Dictionary(new.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    var area: CGRect?
    for t in old.filter({ after[$0.id] != $0 }) + new.filter({ before[$0.id] != $0 }) { area = joined(area, TextLook.frame(t)) }
    redrawPage(area, writingOnly: true)
    touch()
  }

  func registerTextsChange(from before: [TextRow], to after: [TextRow]) {
    canvas?.undoManager?.registerUndo(withTarget: self) { c in
      MainActor.assumeIsolated {
        c.finishText()
        c.setTexts(before)
        c.registerTextsChange(from: after, to: before)
        c.reportUndo()
      }
    }
    reportUndo()
  }
}
