import XCTest

/// The page strip in every notebook (its hold menu, carrying a page, the page with a plus), pulling
/// for a page with two fingers, and Group in the selection menu.
@MainActor
final class PageStripTests: ShotCase {
  private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

  private func any(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

  private func at(_ app: XCUIApplication, _ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }

  private func pages(_ app: XCUIApplication, _ n: Int) -> Bool {
    app.descendants(matching: .any).matching(NSPredicate(format: "label ENDSWITH %@", "/ \(n)")).firstMatch.waitForExistence(timeout: 4)
  }

  private func open(_ app: XCUIApplication, _ title: String, write: Bool = true) {
    XCTAssertTrue(any(app, "notebook-\(title)").waitForExistence(timeout: 20), "\(title) is in the library")
    any(app, "notebook-\(title)").tap()
    settle()
    if write, app.buttons["write"].exists {
      app.buttons["write"].firstMatch.tap()
      settle()
    }
  }

  /// A phone's strip closes after a page is chosen.
  private func openStrip(_ app: XCUIApplication) {
    if any(app, "strip-tab").isHittable { any(app, "strip-tab").tap() }
    settle()
  }

  private func holdPage(_ app: XCUIApplication, _ i: Int) {
    any(app, "strip-page-\(i)").press(forDuration: 0.8)
    settle()
  }

  private func choose(_ app: XCUIApplication, _ words: String) {
    let b = app.buttons[words].firstMatch
    XCTAssertTrue(b.waitForExistence(timeout: 3), "\(words) is in the menu")
    b.tap()
    settle()
  }

  /// A picture of the screen while [act] holds the main thread.
  private func shot(_ name: String, after s: TimeInterval, _ act: () -> Void) {
    let box = Box()
    DispatchQueue.global().asyncAfter(deadline: .now() + s) { box.image = XCUIScreen.main.screenshot() }
    act()
    guard let taken = box.image else { return XCTFail("no picture \(name)") }
    let a = XCTAttachment(screenshot: taken)
    a.name = "\(tag)-\(name)"
    a.lifetime = .keepAlways
    add(a)
    if let dir = ProcessInfo.processInfo.environment["SHOT_DIR"], !dir.isEmpty {
      try? taken.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(tag)-\(name).png"))
    }
  }

  /// Pictures one straight after another, [n] of them from [s] seconds after [act] starts.
  private func burst(_ name: String, after s: TimeInterval, _ n: Int, _ act: () -> Void) {
    let done = expectation(description: name), box = Boxes()
    DispatchQueue.global().asyncAfter(deadline: .now() + s) {
      for _ in 0..<n { box.images.append(XCUIScreen.main.screenshot()) }
      done.fulfill()
    }
    act()
    wait(for: [done], timeout: 60)
    guard let dir = ProcessInfo.processInfo.environment["SHOT_DIR"], !dir.isEmpty else { return }
    for (i, taken) in box.images.enumerated() {
      try? taken.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(tag)-\(name)-\(String(format: "%02d", i)).png"))
    }
  }

  private final class Box: @unchecked Sendable { var image: XCUIScreenshot? }
  private final class Boxes: @unchecked Sendable { var images: [XCUIScreenshot] = [] }

  /// A page let go in the strip glides into place once; one deleted goes into mist first.
  func testMoveOnceAndDeleteMist() {
    let app = threePages()
    let from = any(app, "strip-page-0"), far = any(app, "strip-page-2").coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.7))
    burst("pd1-moving", after: 2.6, 26) {
      from.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)).press(forDuration: 0.8, thenDragTo: far, withVelocity: 400, thenHoldForDuration: 1)
    }
    settle()
    shot("pd2-moved")
    holdPage(app, 1)
    choose(app, "Delete page")
    let yes = app.buttons["confirm"].firstMatch
    XCTAssertTrue(yes.waitForExistence(timeout: 3), "it asks first")
    burst("pd3-mist", after: 0.1, 14) { yes.tap() }
    XCTAssertTrue(pages(app, 2), "the page is gone")
    settle()
    shot("pd4-deleted")
    app.buttons["undo"].firstMatch.tap()
    settle()
    XCTAssertTrue(pages(app, 3), "undo brings it back")
  }

  func testStripInANotebook() {
    continueAfterFailure = false
    XCUIDevice.shared.orientation = isPad ? .landscapeLeft : .portrait
    let app = launch(["-stripOpenNotebook", "0"])
    open(app, "Exam revision")
    XCTAssertTrue(any(app, "strip-tab").isHittable, "a notebook's strip starts closed")
    shot("ps1-closed")
    at(app, 0.45, 0.5).press(forDuration: 0.05, thenDragTo: at(app, 0.7, 0.6))
    settle()
    openStrip(app)
    settle()
    holdPage(app, 0)
    shot("ps2-hold-menu")
    XCTAssertFalse(app.buttons["Delete page"].exists, "the only page can't be deleted")
    choose(app, "Add a page after")
    XCTAssertTrue(pages(app, 2), "a page was added after it")
    openStrip(app)
    holdPage(app, 0)
    choose(app, "Duplicate")
    XCTAssertTrue(pages(app, 3), "the page was copied")
    openStrip(app)
    // Held and moved down past the last one: the page goes there.
    let from = any(app, "strip-page-0"), to = any(app, "strip-page-2")
    let far = to.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.7))
    shot("ps3-carried", after: 2.4) {
      from.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)).press(forDuration: 0.8, thenDragTo: far, withVelocity: 160, thenHoldForDuration: 2)
    }
    XCTAssertTrue(app.staticTexts["Page 1 moved to 3"].waitForExistence(timeout: 4), "the page moved to the end")
    settle()
    shot("ps4-moved")
    any(app, "strip-add").tap()
    settle()
    XCTAssertTrue(pages(app, 4), "the plus adds a page")
    openStrip(app)
    shot("ps5-plus")
    for _ in 0..<2 {
      app.buttons["undo"].firstMatch.tap()
      settle()
    }
    XCTAssertTrue(pages(app, 3), "undo takes the page away again")
  }

  /// A notebook of three pages, writing on the first, its strip out.
  private func threePages(_ extra: [String] = []) -> XCUIApplication {
    continueAfterFailure = false
    XCUIDevice.shared.orientation = isPad ? .landscapeLeft : .portrait
    let app = launch(["-stripOpenNotebook", "0"] + extra)
    open(app, "Exam revision")
    at(app, 0.45, 0.5).press(forDuration: 0.05, thenDragTo: at(app, 0.7, 0.6))
    settle()
    for n in 2...3 {
      openStrip(app)
      any(app, "strip-add").tap()
      settle()
      XCTAssertTrue(pages(app, n), "the plus adds page \(n)")
    }
    openStrip(app)
    return app
  }

  /// The strip's pages follow the paper, and dark paper makes the notebook dark; in the dark theme only
  /// the page changes.
  func testDarkPaperLightTheme() { darkPaperAndPreviews("light") }
  func testDarkPaperDarkTheme() { darkPaperAndPreviews("dark") }

  private func darkPaperAndPreviews(_ theme: String) {
    do {
      let app = threePages(["-\(theme)"])
      shot("dp1-\(theme)-white-paper")
      func menu(_ act: () -> Void) {
        app.buttons["more"].firstMatch.tap()
        settle()
        act()
        settle()
      }
      menu {
        shot("dp1b-\(theme)-white-paper-menu")
        app.buttons["Dark paper"].firstMatch.tap()
        settle()
        shot("dp2-\(theme)-dark-paper-menu")
        at(app, 0.45, 0.93).tap()
      }
      openStrip(app)
      sleep(1)
      shot("dp3-\(theme)-dark-paper")
      menu {
        if !any(app, "paper-GRID").exists { any(app, "paper-more").tap() }
        settle()
        any(app, "paper-GRID").tap()
        settle()
        app.buttons["Dark paper"].firstMatch.tap()
        settle()
        at(app, 0.45, 0.93).tap()
      }
      openStrip(app)
      sleep(1)
      shot("dp4-\(theme)-white-grid")
      app.terminate()
    }
  }

  func testPreviewAndClear() {
    let app = threePages()
    holdPage(app, 0)
    shot("ps6-menu-several")
    choose(app, "Preview")
    shot("ps7-preview")
    app.buttons["Clear page"].firstMatch.tap()
    settle()
    shot("ps8-clear-asks")
    app.buttons["confirm"].firstMatch.tap()
    settle()
    XCTAssertTrue(pages(app, 3), "clearing keeps the page")
    shot("ps8b-cleared")
    app.buttons["undo"].firstMatch.tap()
    settle()
    shot("ps8c-clear-undone")
  }

  func testOpenInPagesAndDelete() {
    let app = threePages()
    holdPage(app, 0)
    choose(app, "Open in Pages")
    settle()
    shot("ps9-pages-one-picked")
    app.buttons["Pick page 2"].firstMatch.tap()
    settle()
    XCTAssertFalse(app.buttons["Add a page after"].isHittable, "adding after is for one page")
    shot("ps10-pages-two-picked")
    app.buttons["Done"].firstMatch.tap()
    settle()
    app.buttons["Done"].firstMatch.tap()
    settle()
    openStrip(app)
    holdPage(app, 1)
    choose(app, "Delete page")
    shot("ps11-delete-asks")
    app.buttons["confirm"].firstMatch.tap()
    settle()
    XCTAssertTrue(pages(app, 2), "the page is gone")
  }

  func testStripInSlides() {
    continueAfterFailure = true
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = launch()
    open(app, "Lecture slides", write: false)
    openStrip(app)
    if app.buttons["write"].exists {
      holdPage(app, 0)
      shot("pt1-just-looking")
      XCTAssertFalse(app.buttons["Duplicate"].exists, "just looking, nothing changes the pages")
      at(app, 0.75, 0.8).tap()
      settle()
      app.buttons["write"].firstMatch.tap()
      settle()
      openStrip(app)
    }
    holdPage(app, 1)
    shot("pt2-writing")
    choose(app, "Add a page after")
    XCTAssertTrue(pages(app, 3), "a page was added to the PDF")
    shot("pt3-added")
  }

  /// Where a finger writes, two fingers pull for a new page: on an iPad too.
  func testTwoFingersPullForAPage() {
    continueAfterFailure = true
    XCUIDevice.shared.orientation = .portrait
    let app = launch(["-fingerDraws", "1"])
    open(app, "Lecture slides")
    let size = app.windows.firstMatch.frame.size
    func pull(_ far: CGFloat) {
      let a = CGPoint(x: size.width * 0.4, y: size.height * 0.85), b = CGPoint(x: size.width * 0.62, y: size.height * 0.83)
      Fingers.slide([(a, CGPoint(x: a.x - 14, y: a.y - far)), (b, CGPoint(x: b.x + 16, y: b.y - far - 10))])
      settle()
    }
    // Both slides fit on an upright screen, so it's at the end from the start.
    pull(80)
    XCTAssertTrue(pages(app, 2), "a short pull springs back")
    shot("pt4-pulling", after: 0.95) { pull(min(size.height * 0.5, 500)) }
    shot("pt5-pulled")
    XCTAssertTrue(pages(app, 3), "a full pull adds a page")
  }

  /// A notebook with 6000 strokes: on screen at once with its writing soon after, and dark paper takes
  /// the writing with it. How long each took is in the log (FrameMeter).
  func testBigNotebook() {
    continueAfterFailure = true
    XCUIDevice.shared.orientation = isPad ? .landscapeLeft : .portrait
    let app = launch(["-bigNotebook"])
    XCTAssertTrue(any(app, "notebook-Big one").waitForExistence(timeout: 60))
    burst("bg1-open", after: 0.1, 8) { any(app, "notebook-Big one").tap() }
    settle()
    settle()
    if app.buttons["write"].exists { app.buttons["write"].firstMatch.tap() }
    settle()
    shot("bg2-opened")
    app.buttons["more"].firstMatch.tap()
    settle()
    burst("bg3-dark", after: 0.1, 8) { app.buttons["Dark paper"].firstMatch.tap() }
    settle()
    shot("bg4-dark")
    app.buttons["Dark paper"].firstMatch.tap()
    settle()
    settle()
    shot("bg5-light")
    // The menu goes with a tap on the bars' side of the page; then a loop round a good part of it.
    if app.buttons["Dark paper"].exists { at(app, 0.02, 0.5).tap() }
    settle()
    tapTool(app, "tool-lasso")
    settle()
    at(app, 0.36, 0.52).press(forDuration: 0.05, thenDragTo: at(app, 0.62, 0.74), withVelocity: .default, thenHoldForDuration: 0.05)
    settle()
    if !any(app, "selection-frame").exists {
      // A straight drag isn't a loop: free form takes what it goes over.
      tapTool(app, "tool-lasso")
      settle()
      let free = app.buttons["Free form"].firstMatch
      if free.exists { free.tap() } else { app.staticTexts["Free form"].firstMatch.tap() }
      settle()
      at(app, 0.36, 0.52).press(forDuration: 0.05, thenDragTo: at(app, 0.62, 0.74), withVelocity: .default, thenHoldForDuration: 0.05)
      settle()
    }
    shot("bg6-picked")
    let frame = any(app, "selection-frame")
    XCTAssertTrue(frame.exists, "the loop picked some writing up")
    let was = frame.frame
    let middle = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: was.midX, dy: was.midY))
    for i in 0..<3 {
      let by = CGVector(dx: i == 1 ? -50 : 50, dy: i == 1 ? -30 : 30)
      let f = frame.frame
      let from = i == 0 ? middle : app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.midX, dy: f.midY))
      from.press(forDuration: 0.05, thenDragTo: from.withOffset(by), withVelocity: .fast, thenHoldForDuration: 0.02)
      settle()
    }
    shot("bg7-moved")
    XCTAssertGreaterThan(abs(frame.frame.midX - was.midX), 20, "it moved")
    app.buttons["selection-delete"].firstMatch.tap()
    settle()
    shot("bg8-deleted")
    XCTAssertFalse(frame.exists, "it's gone")
    app.buttons["undo"].firstMatch.tap()
    settle()
    shot("bg9-back")
  }

  func testGroup() {
    continueAfterFailure = true
    XCUIDevice.shared.orientation = isPad ? .landscapeLeft : .portrait
    let app = launch(["-fingerDraws", "1"])
    open(app, "Exam revision")
    func line(_ x: CGFloat) { at(app, x, 0.5).press(forDuration: 0.05, thenDragTo: at(app, x + 0.06, 0.56)); settle() }
    func loop(_ x0: CGFloat, _ x1: CGFloat) {
      at(app, x0, 0.53).press(forDuration: 0.05, thenDragTo: at(app, x1, 0.531))
      settle()
    }
    line(0.4)
    line(0.6)
    tapTool(app, "tool-lasso")
    settle()
    // Free form picks what the path goes over.
    tapTool(app, "tool-lasso")
    settle()
    let free = app.buttons["Free form"].firstMatch
    if free.exists { free.tap() } else { app.staticTexts["Free form"].firstMatch.tap() }
    settle()
    if app.buttons["tools-button"].exists, app.buttons["tool-eraser"].exists { app.buttons["tools-button"].firstMatch.tap() } else { tapTool(app, "tool-lasso") }
    settle()
    loop(0.38, 0.72)
    app.buttons["selection-more"].firstMatch.tap()
    settle()
    shot("pg1-group")
    app.buttons["selection-group"].firstMatch.tap()
    settle()
    shot("pg2-grouped")
    XCTAssertTrue(app.buttons["selection-ungroup"].exists, "it can be taken apart")
    at(app, 0.5, 0.8).tap()
    settle()
    // Over one line only: both come.
    loop(0.39, 0.47)
    let both = any(app, "selection-frame").frame.width
    shot("pg3-one-touched")
    XCTAssertGreaterThan(both, app.windows.firstMatch.frame.width * 0.2, "both lines were picked up")
    app.buttons["selection-more"].firstMatch.tap()
    settle()
    app.buttons["selection-ungroup"].firstMatch.tap()
    settle()
    at(app, 0.5, 0.8).tap()
    settle()
    loop(0.39, 0.47)
    XCTAssertLessThan(any(app, "selection-frame").frame.width, both * 0.7, "taken apart, one line comes alone")
  }
}
