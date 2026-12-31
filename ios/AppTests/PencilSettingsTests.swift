import PencilKit
import SwiftUI
import TaliCore
import XCTest

@testable import TalisNotes

/// Every choice in the system's Apple Pencil settings, for the double-tap and the squeeze (both come
/// to `pencil(_:)`), on a real notebook: from each tool, with a stroke under way, with a menu open and
/// just looking; and the eraser switching back by itself. A simulator has no Pencil, so the tests
/// start where iOS hands the gesture over.
@MainActor
final class PencilSettingsTests: XCTestCase {
  private var window: UIWindow!
  private var c: NoteCanvas.Coordinator!
  private var db: NotesDb!
  private var before: [String: Any?] = [:]
  private let keys = [SwitchBack.key, PencilGestureSeen.key, "pens", "activePen", "viewOnly", "pencilSeen"]

  override func setUp() async throws {
    try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .pad, "an iPhone has no Apple Pencil")
    for k in keys { before[k] = UserDefaults.standard.object(forKey: k) }
    for k in keys { UserDefaults.standard.removeObject(forKey: k) }
  }

  override func tearDown() async throws {
    window?.isHidden = true
    window = nil
    c = nil
    for (k, v) in before { if let v { UserDefaults.standard.set(v, forKey: k) } else { UserDefaults.standard.removeObject(forKey: k) } }
  }

  private static let choices: [(name: String, action: UIPencilPreferredAction)] = {
    var all: [(String, UIPencilPreferredAction)] = [
      ("off", .ignore), ("eraser", .switchEraser), ("previous tool", .switchPrevious), ("colour palette", .showColorPalette), ("ink attributes", .showInkAttributes),
    ]
    if #available(iOS 17.5, *) { all += [("contextual palette", .showContextualPalette), ("shortcut", .runSystemShortcut)] }
    return all
  }()

  private func stroke(_ id: String, y: Float) -> ItemRow {
    let points = (0...80).map { i in InkInput(x: 200 + Float(i) * 8, y: y, t: Float(i) * 0.004, pressure: 0.5) }
    return InkStroke(id: id, z: 1, pen: .FINELINER, color: Int32(bitPattern: 0xFF00_0000), size: 3, inputs: InkInputs(points: points)).row
  }

  /// A notebook as the app shows it, with three lines written in it.
  private func open(viewOnly: Bool = false) async throws {
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    db = try NotesDb(path: FileManager.default.temporaryDirectory.appendingPathComponent("pencil-\(UUID().uuidString).db").path)
    let meta = NotebookMeta(id: "pencil", title: "n", created: 0, updated: 0, cover: 0xFFB0_A0FF, paper: .LINES, pages: 2, dark: false)
    try db.insert(meta)
    for (k, id) in ["a", "b", "c"].enumerated() { try db.put(stroke(id, y: 300 + Float(k) * 150), in: meta.id) }
    ViewOnly.set(meta.id, viewOnly)
    window = UIWindow(windowScene: scene)
    window.windowLevel = .alert
    window.rootViewController = UIHostingController(rootView: NotebookView(notebook: meta, onBack: {}).environment(Library(db: db)))
    window.isHidden = false
    try await Task.sleep(for: .seconds(4))
    let canvas = try XCTUnwrap(find(PKCanvasView.self, in: window))
    c = try XCTUnwrap(canvas.delegate as? NoteCanvas.Coordinator)
    XCTAssertTrue(canvas.interactions.contains { ($0 as? UIPencilInteraction)?.delegate === c }, "the page listens for double-taps and squeezes")
    XCTAssertEqual(c.stored.count, 3, "the writing is in")
  }

  private func find<V: UIView>(_ type: V.Type, in view: UIView) -> V? {
    if let v = view as? V { return v }
    for s in view.subviews { if let v = find(type, in: s) { return v } }
    return nil
  }

  private var tool: Tool { c.parent.tool }

  private func gesture(_ action: UIPencilPreferredAction) async throws {
    c.pencil(action)
    try await Task.sleep(for: .milliseconds(250))
  }

  /// Puts [t] in hand the way a tap in the toolbar does.
  private func pick(_ t: Tool) async throws {
    c.parent.onPick(t)
    try await Task.sleep(for: .milliseconds(250))
    XCTAssertEqual(tool, t)
  }

  private let tools: [Tool] = [.pen("p1"), .pen("p2"), .eraser, .lasso, .shape, .fill, .laser, .text]

  func testEveryChoiceFromEveryTool() async throws {
    try await open()
    for (name, action) in Self.choices {
      for t in tools {
        try await pick(t == .shape ? .laser : .shape)
        let earlier = tool
        try await pick(t)
        try await gesture(action)
        let expected: Tool
        var menu = false
        switch PencilGesture.Preference(action) {
        case .ignore, .systemShortcut: expected = t
        case .switchEraser: expected = t == .eraser ? earlier : .eraser
        case .switchPrevious: expected = earlier
        case .showPalette:
          if case .pen = t { expected = t } else { expected = .pen(PenStore.activePen) }
          menu = true
        }
        XCTAssertEqual(tool, expected, "\(name) from \(t)")
        XCTAssertEqual(c.parent.menuOpen, menu, "\(name) from \(t): the pen's settings")
        if menu {
          try await gesture(action)
          XCTAssertFalse(c.parent.menuOpen, "\(name) again closes them")
        }
        XCTAssertEqual(c.stored.count, 3, "\(name) from \(t) leaves the writing alone")
      }
    }
  }

  func testThereAndBack() async throws {
    try await open()
    for t in tools where t != .eraser {
      try await pick(t)
      for action in [UIPencilPreferredAction.switchEraser, .switchPrevious] {
        try await pick(.eraser)
        try await gesture(action)
        XCTAssertEqual(tool, t, "back from the eraser")
        try await gesture(action)
        XCTAssertEqual(tool, .eraser, "and to it again")
        try await gesture(action)
        XCTAssertEqual(tool, t)
      }
    }
  }

  func testWithAMenuOpen() async throws {
    try await open()
    for (name, action) in Self.choices {
      try await pick(.pen("p1"))
      try await gesture(.showColorPalette)
      XCTAssertTrue(c.parent.menuOpen)
      try await gesture(action)
      let stays = [.ignore, .systemShortcut].contains(PencilGesture.Preference(action))
      XCTAssertEqual(c.parent.menuOpen, stays, "\(name) with the pen's settings open")
      if stays { try await gesture(.showColorPalette) }
    }
  }

  func testJustLookingNothingHappens() async throws {
    try await open(viewOnly: true)
    XCTAssertTrue(c.parent.viewOnly)
    let t = tool
    for (name, action) in Self.choices {
      try await gesture(action)
      XCTAssertEqual(tool, t, name)
      XCTAssertFalse(c.parent.menuOpen, name)
    }
  }

  /// The Pencil on the page at a place in the window.
  private final class Pen: UITouch {
    var place: CGPoint
    let page: UIView
    init(_ place: CGPoint, on page: UIView) {
      self.place = place
      self.page = page
      super.init()
    }
    override var type: UITouch.TouchType { .pencil }
    override var view: UIView? { page }
    override var window: UIWindow? { page.window }
    override var force: CGFloat { 1 }
    override var maximumPossibleForce: CGFloat { 4 }
    override var timestamp: TimeInterval { CACurrentMediaTime() }
    override func location(in view: UIView?) -> CGPoint { page.window!.convert(place, to: view) }
    override func preciseLocation(in view: UIView?) -> CGPoint { location(in: view) }
  }

  private final class PenEvent: UIEvent {
    let pen: Pen
    init(_ pen: Pen) {
      self.pen = pen
      super.init()
    }
    override var allTouches: Set<UITouch>? { [pen] }
    override func coalescedTouches(for touch: UITouch) -> [UITouch]? { [pen] }
    override func predictedTouches(for touch: UITouch) -> [UITouch]? { [] }
  }

  func testNothingHappensMidStroke() async throws {
    try await open()
    let canvas = try XCTUnwrap(c.canvas)
    let watchers: [(Tool, () -> StrokeWatcher?)] = [
      (.pen("p1"), { self.c.own.watcher }), (.shape, { self.c.shapeTool.watcher }), (.eraser, { self.c.erasing.watcher }), (.lasso, { self.c.lasso.pan }),
    ]
    for (t, watcher) in watchers {
      for (name, action) in Self.choices {
        try await pick(t)
        let w = try XCTUnwrap(watcher(), "\(t)")
        let pen = Pen(CGPoint(x: window.bounds.midX, y: window.bounds.height * 0.72), on: canvas), event = PenEvent(pen)
        w.touchesBegan([pen], with: event)
        XCTAssertTrue(w.following, "\(t): the Pencil is on the page")
        pen.place.x += 30
        w.touchesMoved([pen], with: event)
        try await gesture(action)
        XCTAssertEqual(tool, t, "\(name) with \(t) on the page")
        XCTAssertFalse(c.parent.menuOpen, "\(name) with \(t) on the page")
        w.touchesCancelled([pen], with: event)
        XCTAssertFalse(w.following)
        XCTAssertNil(c.shapeTool.preview, "no half drawn shape is left")
        XCTAssertNil(c.erasing.sweep)
        try await gesture(.switchEraser)
        XCTAssertNotEqual(tool, t, "\(name): lifted from \(t), the gesture works again")
      }
    }
    XCTAssertEqual(c.stored.count, 3, "the writing is as it was")
  }

  // MARK: Switch back after erasing

  /// One pass of the eraser over the line [y] down the page, or over nothing.
  private func erase(at y: Float, lift: Bool = true) {
    let from = Pt(400, y - 30), to = Pt(400, y + 30)
    c.parent.onErase(.began)
    c.erasing.sweep = EraserSweep(before: c.pageState, last: from, ink: c.stored.map { EraserSweep.Ink(shown: $0) })
    c.erase(to: to)
    if lift { c.eraseEnded(false) }
  }

  private let wait = EraserReturn.wait

  func testEraserSwitchesBack() async throws {
    UserDefaults.standard.set(true, forKey: SwitchBack.key)
    try await open()
    for (k, t) in [Tool.pen("p2"), .shape, .lasso].enumerated() {
      try await pick(t)
      try await gesture(.switchEraser)
      XCTAssertEqual(tool, .eraser)
      // Nothing under it: it stays.
      erase(at: 1000)
      try await Task.sleep(for: .seconds(wait + 0.5))
      XCTAssertEqual(tool, .eraser, "nothing erased yet")
      erase(at: 300 + Float(k) * 150)
      XCTAssertEqual(c.stored.count, 2 - k, "a line is erased")
      try await Task.sleep(for: .seconds(wait * 0.6))
      XCTAssertEqual(tool, .eraser, "not straight away")
      // Another pass, long on the page: never under the Pencil, and the wait starts again after it.
      erase(at: 1000, lift: false)
      try await Task.sleep(for: .seconds(wait + 0.5))
      XCTAssertEqual(tool, .eraser, "the eraser is still on the page")
      c.eraseEnded(false)
      try await Task.sleep(for: .seconds(wait * 0.6))
      XCTAssertEqual(tool, .eraser)
      try await Task.sleep(for: .seconds(wait * 0.4 + 0.5))
      XCTAssertEqual(tool, t, "done erasing: back to \(t)")
    }
    c.run(.undo)
    try await Task.sleep(for: .seconds(0.4))
    XCTAssertEqual(c.stored.count, 1, "what was erased can still be undone")
    XCTAssertEqual(tool, .lasso)
  }

  func testScrollingPutsItOff() async throws {
    UserDefaults.standard.set(true, forKey: SwitchBack.key)
    try await open()
    let canvas = try XCTUnwrap(c.canvas)
    try await gesture(.switchEraser)
    erase(at: 300)
    for _ in 0..<20 {
      try await Task.sleep(for: .milliseconds(100))
      canvas.contentOffset.y += 6
    }
    XCTAssertEqual(tool, .eraser, "looking for the next thing to erase")
    try await Task.sleep(for: .seconds(wait + 0.6))
    XCTAssertEqual(tool, .pen("p1"))
  }

  func testWhenItStays() async throws {
    try await open()
    // Off, as at first.
    try await gesture(.switchEraser)
    erase(at: 300)
    try await Task.sleep(for: .seconds(wait + 0.5))
    XCTAssertEqual(tool, .eraser, "it's off")
    UserDefaults.standard.set(true, forKey: SwitchBack.key)
    // Picked in the toolbar.
    try await pick(.pen("p1"))
    try await pick(.eraser)
    erase(at: 450)
    try await Task.sleep(for: .seconds(wait + 0.5))
    XCTAssertEqual(tool, .eraser, "picked in the toolbar, it stays")
    // Another tool picked while it waits is kept.
    try await pick(.pen("p1"))
    try await gesture(.switchEraser)
    erase(at: 600)
    try await pick(.lasso)
    try await Task.sleep(for: .seconds(wait + 0.5))
    XCTAssertEqual(tool, .lasso)
  }

  func testARemovedPenIsNeverBroughtBack() {
    let pens = PenSlot.defaults
    XCTAssertEqual(NotebookView.earlier(.pen("p2"), pens: pens, active: "p1"), .pen("p2"))
    XCTAssertEqual(NotebookView.earlier(.pen("gone"), pens: pens, active: "p2"), .pen("p2"))
    XCTAssertEqual(NotebookView.earlier(.pen("gone"), pens: pens, active: "gone too"), .pen(pens[0].id))
    XCTAssertEqual(NotebookView.earlier(nil, pens: pens, active: "p1"), .pen("p1"))
    XCTAssertEqual(NotebookView.earlier(.shape, pens: pens, active: "p1"), .shape)
  }

  func testTheMenuOffersItOnceTheGestureWasUsed() {
    XCTAssertFalse(SwitchBack.offered)
    PencilGestureSeen.note()
    XCTAssertTrue(SwitchBack.offered)
    UserDefaults.standard.removeObject(forKey: PencilGestureSeen.key)
    UserDefaults.standard.set(true, forKey: SwitchBack.key)
    XCTAssertTrue(SwitchBack.offered, "turned on in the what's new card")
    UserDefaults.standard.set(false, forKey: SwitchBack.key)
    XCTAssertTrue(SwitchBack.offered, "turned off, it can be turned on again")
  }
}
