import XCTest

/// The owner's phone list of 4 Dec 2026: picking in the library on one line, folding the open
/// folder away, the hold menu and ⋯ menu whole, one finger scrolling while just looking, and two
/// fingers pulling for a new page while writing with a finger.
@MainActor
final class PhoneFixesTests: ShotCase {
  override func setUp() {
    super.setUp()
    continueAfterFailure = true
    XCUIDevice.shared.orientation = UIDevice.current.userInterfaceIdiom == .pad ? .landscapeLeft : .portrait
  }

  private func at(_ app: XCUIApplication, _ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }

  private func any(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

  private func sidebar(_ app: XCUIApplication) {
    if app.buttons["drawer"].exists && !app.buttons["shelf-all"].isHittable {
      app.buttons["drawer"].tap()
      settle()
    }
  }

  func testPicking() {
    let app = launch()
    XCTAssertTrue(app.buttons["select"].firstMatch.waitForExistence(timeout: 20))
    settle()
    shot("pf-a0-library")
    app.buttons["select"].firstMatch.tap()
    settle()
    any(app, "notebook-Exam revision").tap()
    settle()
    shot("pf-a1-one-picked")
    assertAllOnScreen(app, "pf-a1")
    let done = app.buttons["Done"].firstMatch, delete = any(app, "pick-delete")
    XCTAssertTrue(done.isHittable && delete.isHittable)
    XCTAssertEqual(done.frame.midY, delete.frame.midY, accuracy: 4, "one line")
    let before = delete.frame
    app.buttons["Select all"].firstMatch.tap()
    settle()
    shot("pf-a2-all-picked")
    XCTAssertEqual(delete.frame.minX, before.minX, accuracy: 1, "nothing shifts")
    app.buttons["Select none"].firstMatch.tap()
    settle()
    any(app, "notebook-Exam revision").tap()
    settle()
    any(app, "notebook-Exam revision").tap()
    settle()
    XCTAssertTrue(app.buttons["select"].firstMatch.exists, "unticking the last one stops picking")
    sidebar(app)
    any(app, "sidebar-all-folders").tap()
    settle()
    app.buttons["select"].firstMatch.tap()
    settle()
    any(app, "folder-Statics").tap()
    settle()
    shot("pf-a3-folder-picked")
  }

  func testFoldingTheOpenFolder() {
    let app = launch()
    XCTAssertTrue(app.buttons["select"].firstMatch.waitForExistence(timeout: 20))
    settle()
    sidebar(app)
    shot("pf-b1-sidebar")
    any(app, "sidebar-folder-Statics").tap()
    settle()
    app.buttons["new-folder-tile"].firstMatch.tap()
    settle()
    app.typeText("Beams")
    app.buttons["folder-create"].firstMatch.tap()
    settle()
    any(app, "folder-Beams").tap()
    settle()
    sidebar(app)
    XCTAssertTrue(any(app, "sidebar-folder-Beams").isHittable)
    shot("pf-b2-inside")
    app.buttons["Fold"].firstMatch.tap()
    settle()
    shot("pf-b3-folded")
    XCTAssertFalse(any(app, "sidebar-folder-Beams").exists, "folded away, though it's open")
  }

  /// Opening a folded folder at the bottom of the side menu brings what's in it onto the screen.
  func testOpeningAFolderScrolls() {
    let app = launch(["-manyFolders"])
    XCTAssertTrue(app.buttons["select"].firstMatch.waitForExistence(timeout: 20))
    settle()
    sidebar(app)
    let list = any(app, "sidebar-folder-Unit 3")
    list.swipeUp()
    settle()
    app.buttons["Fold"].firstMatch.tap()
    settle()
    shot("pf-e1-folded")
    app.buttons["Unfold"].firstMatch.tap()
    settle()
    shot("pf-e2-opened")
    XCTAssertTrue(any(app, "sidebar-folder-Part 3").isHittable, "what's inside came onto the screen")
  }

  /// Deleting a folder deletes everything in it.
  func testDeletingAFolder() {
    let app = launch()
    XCTAssertTrue(app.buttons["select"].firstMatch.waitForExistence(timeout: 20))
    settle()
    sidebar(app)
    any(app, "sidebar-all-folders").tap()
    settle()
    any(app, "folder-Statics").press(forDuration: 1)
    settle()
    menuRow(app, "menu-delete-folder").tap()
    settle()
    shot("pf-f1-delete-folder")
    app.buttons["confirm"].firstMatch.tap()
    Thread.sleep(forTimeInterval: 0.2)
    shot("pf-f2-mist")
    settle()
    sidebar(app)
    shot("pf-f3-gone")
    XCTAssertTrue(any(app, "shelf-trash").exists, "its notebooks are in Recently deleted")
    XCTAssertFalse(any(app, "sidebar-folder-Statics").exists)
  }

  func testMenusWhole() {
    let app = launch()
    XCTAssertTrue(app.buttons["select"].firstMatch.waitForExistence(timeout: 20))
    settle()
    any(app, "notebook-Exam revision").press(forDuration: 1)
    settle()
    shot("pf-c1-hold-menu")
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.95)).tap()
    settle()
    sidebar(app)
    any(app, "settings").tap()
    settle()
    shot("pf-c2-settings")
    app.buttons["settings-done"].firstMatch.tap()
    settle()
    // The clouds burst at a quick tap.
    for (x, y) in [(0.15, 0.085), (0.72, 0.1), (0.58, 0.195)] { app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).tap() }
    Thread.sleep(forTimeInterval: 1)
    shot("pf-c3-clouds-gone")
  }

  /// The pages still scroll after one was moved, and the picking buttons are on one line.
  func testPagesScrollAfterAMove() throws {
    guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("phones only") }
    let app = launch()
    XCTAssertTrue(any(app, "notebook-Exam revision").waitForExistence(timeout: 20))
    settle()
    any(app, "notebook-Exam revision").tap()
    settle()
    app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", "/ 1")).firstMatch.tap()
    settle()
    for _ in 0..<7 {
      let add = app.buttons["Add a page"].firstMatch
      if !add.isHittable { app.swipeUp() }
      add.tap()
      settle()
    }
    app.swipeDown(velocity: .fast)
    app.swipeDown(velocity: .fast)
    settle()
    let first = app.buttons["Look at page 1"].firstMatch
    func scrolls(_ when: String) {
      let before = first.frame.minY
      at(app, 0.4, 0.75).press(forDuration: 0.02, thenDragTo: at(app, 0.4, 0.5))
      settle()
      XCTAssertLessThan(first.exists ? first.frame.minY : -1000, before - 60, "the pages scroll \(when)")
      at(app, 0.4, 0.5).press(forDuration: 0.02, thenDragTo: at(app, 0.4, 0.85))
      settle()
    }
    scrolls("to begin with")
    first.press(forDuration: 0.8, thenDragTo: app.buttons["Look at page 4"].firstMatch)
    settle()
    settle()
    shot("pf-g1-moved")
    scrolls("after a move")
    app.buttons["pages-select"].firstMatch.tap()
    settle()
    shot("pf-g2-picking")
    XCTAssertEqual(app.buttons["Select all"].firstMatch.frame.midY, app.buttons["Delete"].firstMatch.frame.midY, accuracy: 4, "one line")
  }

  /// The side menu and the tools' pages moving, slowed down for the video.
  func testSlowMotion() throws {
    guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("phones only") }
    let app = launch(["-slowMotion", "10", "-toolsRoom", "300"])
    let book = any(app, "notebook-Exam revision")
    XCTAssertTrue(book.waitForExistence(timeout: 20))
    settle()
    app.buttons["drawer"].tap()
    Thread.sleep(forTimeInterval: 6)
    XCTAssertTrue(app.buttons["shelf-all"].isHittable, "the side menu is open")
    at(app, 0.93, 0.6).tap()
    Thread.sleep(forTimeInterval: 8)
    XCTAssertFalse(app.buttons["shelf-all"].exists, "the side menu is gone")
    book.tap()
    settle()
    if app.buttons["write"].exists {
      app.buttons["write"].firstMatch.tap()
      settle()
    }
    app.buttons["tools-button"].firstMatch.tap()
    settle()
    for _ in 0..<2 {
      app.buttons["tools-page"].firstMatch.tap()
      Thread.sleep(forTimeInterval: 6)
    }
    app.buttons["more"].firstMatch.tap()
    settle()
  }

  func testMoreMenuAndNewPage() {
    let app = launch(["-scrollerAwake", "6"])
    XCTAssertTrue(any(app, "notebook-Exam revision").waitForExistence(timeout: 20))
    settle()
    any(app, "notebook-Exam revision").tap()
    settle()
    if app.buttons["write"].exists {
      shot("pf-d1-viewer")
      // Just looking, one finger scrolls.
      app.pinch(withScale: 4, velocity: 3)
      settle()
      Thread.sleep(forTimeInterval: 7)
      at(app, 0.5, 0.7).press(forDuration: 0.05, thenDragTo: at(app, 0.5, 0.5))
      XCTAssertTrue(any(app, "side-scroller").isHittable, "one finger moved the page")
      app.buttons["write"].firstMatch.tap()
      settle()
    }
    app.buttons["more"].firstMatch.tap()
    settle()
    shot("pf-d2-more-menu")
    app.buttons["Whole page"].firstMatch.tap()
    settle()
    XCTAssertFalse(app.buttons["view-only"].exists, "the menu closed")
    let one = app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", "/ 1")).firstMatch
    XCTAssertTrue(one.exists)
    // Only a phone's two fingers pull like this.
    guard UIDevice.current.userInterfaceIdiom == .phone else { return }
    let size = app.windows.firstMatch.frame.size
    // Two fingers up from the end, drifting apart a little as they always do.
    let a = CGPoint(x: size.width * 0.35, y: size.height * 0.85), b = CGPoint(x: size.width * 0.6, y: size.height * 0.83)
    Fingers.slide([(a, CGPoint(x: a.x - 14, y: a.y - 430)), (b, CGPoint(x: b.x + 16, y: b.y - 440))])
    settle()
    shot("pf-d4-page-added")
    XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", "/ 2")).firstMatch.exists, "a page was added")
  }
}

/// Several fingers sliding at once, which XCTest can't do itself: the event it makes for a pinch,
/// made by hand.
@MainActor
enum Fingers {
  private typealias Alloc = @convention(c) (AnyClass, Selector) -> Unmanaged<NSObject>
  private typealias InitPath = @convention(c) (NSObject, Selector, CGPoint, Double) -> Unmanaged<NSObject>
  private typealias Move = @convention(c) (NSObject, Selector, CGPoint, Double) -> Void
  private typealias Lift = @convention(c) (NSObject, Selector, Double) -> Void
  private typealias InitRecord = @convention(c) (NSObject, Selector, NSString, Int) -> Unmanaged<NSObject>
  private typealias Synthesize = @convention(c) (NSObject, Selector, AutoreleasingUnsafeMutablePointer<NSError?>?) -> Bool

  private static func call<T>(_ o: AnyObject, _ name: String, as type: T.Type) -> (Selector, T) {
    let s = NSSelectorFromString(name)
    return (s, unsafeBitCast((o as! NSObject).method(for: s), to: type))
  }

  private static func alloc(_ name: String) -> NSObject {
    let k: AnyClass = NSClassFromString(name)!
    let s = NSSelectorFromString("alloc")
    let f = unsafeBitCast(method_getImplementation(class_getClassMethod(k, s)!), to: Alloc.self)
    return f(k, s).takeUnretainedValue()
  }

  static func slide(_ fingers: [(from: CGPoint, to: CGPoint)], seconds: Double = 0.7) {
    let raw = alloc("XCSynthesizedEventRecord")
    let (s0, start) = call(raw, "initWithName:interfaceOrientation:", as: InitRecord.self)
    let record = start(raw, s0, "slide", 1).takeUnretainedValue()
    for f in fingers {
      let rawPath = alloc("XCPointerEventPath")
      let (s1, make) = call(rawPath, "initForTouchAtPoint:offset:", as: InitPath.self)
      let path = make(rawPath, s1, f.from, 0).takeUnretainedValue()
      let (s2, move) = call(path, "moveToPoint:atOffset:", as: Move.self)
      for i in 1...30 {
        let t = CGFloat(i) / 30
        move(path, s2, CGPoint(x: f.from.x + (f.to.x - f.from.x) * t, y: f.from.y + (f.to.y - f.from.y) * t), 0.05 + seconds * Double(t))
      }
      let (s3, lift) = call(path, "liftUpAtOffset:", as: Lift.self)
      lift(path, s3, seconds + 0.4)
      _ = record.perform(NSSelectorFromString("addPointerEventPath:"), with: path)
    }
    let (s4, go) = call(record, "synthesizeWithError:", as: Synthesize.self)
    var error: NSError?
    XCTAssertTrue(go(record, s4, &error), "the slide was made: \(String(describing: error))")
  }
}
