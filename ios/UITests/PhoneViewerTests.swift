import XCTest

/// On a phone everything opens just for looking (Android's item 73): the viewer's bar names the item
/// ("Notebook · 1 page"), Write brings the toolbars and is remembered for that item on the phone, and
/// ⋯ › View only takes it back (remembered too). Then the side scroller (Android's item 69b).
@MainActor
final class PhoneViewerTests: ShotCase {
  private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
  private var english: Bool { (ProcessInfo.processInfo.environment["SHOT_LANG"] ?? "").isEmpty }

  private func card(_ app: XCUIApplication, _ title: String) -> XCUIElement {
    app.descendants(matching: .any)["notebook-\(title)"].firstMatch
  }

  private func reopen(_ app: XCUIApplication, _ title: String) {
    app.buttons["back"].firstMatch.tap()
    settle()
    XCTAssertTrue(card(app, title).waitForExistence(timeout: 6))
    card(app, title).tap()
    settle()
  }

  func testViewerBarAndViewOnly() throws {
    if isPad { throw XCTSkip("phones only") }
    continueAfterFailure = true
    XCUIDevice.shared.orientation = .portrait
    let app = launch()
    let title = "Exam revision"
    XCTAssertTrue(card(app, title).waitForExistence(timeout: 20))
    card(app, title).tap()
    settle()
    // Just looking: the name, what it is and its pages, Write; no toolbars.
    XCTAssertTrue(app.buttons["write"].waitForExistence(timeout: 5), "a phone opens it just for looking")
    XCTAssertTrue(app.staticTexts[title].exists, "the viewer names it")
    XCTAssertFalse(app.buttons["pen-p1"].exists, "no toolbars while looking")
    shot("pv-a1-viewer")
    assertAllOnScreen(app, "pv-a1-viewer")
    // ⋯: the viewer's short menu, View only ticked; unticking it is Write.
    app.buttons["more"].firstMatch.tap()
    settle()
    shot("pv-a2-viewer-menu")
    if english {
      XCTAssertTrue(app.buttons["Fit to screen"].exists || app.switches["Fit to screen"].exists || app.staticTexts["Fit to screen"].exists, "the short menu")
      XCTAssertFalse(app.staticTexts["Draw with finger"].exists, "not the writing menu")
    }
    let viewOnly = app.descendants(matching: .any)["viewer-view-only"].firstMatch
    XCTAssertTrue(viewOnly.exists, "View only in the menu")
    viewOnly.tap()
    settle()
    XCTAssertTrue(app.buttons["pen-p1"].waitForExistence(timeout: 4), "unticking View only brings the toolbars")
    XCTAssertFalse(app.buttons["write"].exists)
    // Remembered: it opens ready to write.
    reopen(app, title)
    XCTAssertTrue(app.buttons["pen-p1"].waitForExistence(timeout: 4), "opens ready to write once she chose Write")
    XCTAssertFalse(app.buttons["write"].exists)
    // ⋯ › View only while writing, and that's remembered too.
    app.buttons["more"].firstMatch.tap()
    settle()
    shot("pv-a3-writing-menu")
    let row = app.buttons["view-only"].firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 3))
    row.tap()
    settle()
    XCTAssertTrue(app.buttons["write"].waitForExistence(timeout: 4), "View only goes back to looking")
    reopen(app, title)
    XCTAssertTrue(app.buttons["write"].waitForExistence(timeout: 4), "View only is remembered on the phone")
    XCTAssertFalse(app.buttons["pen-p1"].exists)
    shot("pv-a4-view-only-kept")
  }

  /// Zoomed in, the page moving wakes the thumb on the right; dragging it travels through the
  /// notebook with a bubble naming the page, and it sleeps again 1.2 s after.
  func testSideScroller() {
    continueAfterFailure = true
    XCUIDevice.shared.orientation = isPad ? .landscapeLeft : .portrait
    // A finger writes on a phone (no pen): here it scrolls, as two fingers would.
    let app = launch(["-fingerDraws", "0", "-scrollerAwake", "6"])
    let title = "Exam revision"
    XCTAssertTrue(card(app, title).waitForExistence(timeout: 20))
    card(app, title).tap()
    settle()
    if app.buttons["write"].exists {
      app.buttons["write"].firstMatch.tap()
      settle()
    }
    // Room to travel: zoomed in, the page is several screens tall.
    app.pinch(withScale: 4, velocity: 3)
    settle()
    let thumb = app.descendants(matching: .any)["side-scroller"].firstMatch
    let screen = app.windows.firstMatch.frame
    // A finger scroll in the page's middle wakes it.
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
    XCTAssertTrue(thumb.waitForExistence(timeout: 2), "the side scroller")
    XCTAssertTrue(thumb.isHittable, "awake while the page moves")
    XCTAssertGreaterThan(thumb.frame.minX, screen.width - 60, "along the right edge")
    shot("pv-b1-scroller-awake")
    // Dragged: the page travels and the bubble names it.
    let from = thumb.frame
    let start = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: from.midX, dy: from.midY))
    // The scroll before may have reached the notebook's end: then it goes back up.
    let way: CGFloat = from.midY > screen.midY ? -1 : 1
    start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: way * 160)), withVelocity: .slow, thenHoldForDuration: 0.6)
    shot("pv-b2-scroller-dragged")
    Thread.sleep(forTimeInterval: 0.2)
    XCTAssertGreaterThan((thumb.frame.minY - from.minY) * way, 40, "the thumb went with the finger")
    // Asleep again after a while (1.2 s, 6 here): it takes no touches, so writing at the edge stays writing.
    Thread.sleep(forTimeInterval: 8)
    XCTAssertFalse(thumb.isHittable, "asleep it takes no touches")
  }

  /// A phone on its side is as wide as an upright tablet (Android lays it out by width): the full
  /// toolbar with its colours and the notebook's name; upright again, the phone's folded tools.
  func testPhoneOnItsSide() throws {
    if isPad { throw XCTSkip("phones only") }
    continueAfterFailure = true
    XCUIDevice.shared.orientation = .portrait
    let app = launch()
    let title = "Exam revision"
    XCTAssertTrue(card(app, title).waitForExistence(timeout: 20))
    card(app, title).tap()
    settle()
    if app.buttons["write"].exists {
      app.buttons["write"].firstMatch.tap()
      settle()
    }
    XCTAssertTrue(app.buttons["tools-button"].waitForExistence(timeout: 4), "upright: the phone's folded tools")
    XCUIDevice.shared.orientation = .landscapeLeft
    settle()
    settle()
    shot("pv-c1-on-its-side")
    XCTAssertFalse(app.buttons["tools-button"].exists, "on its side: the tools in the toolbar")
    XCTAssertTrue(app.buttons["tool-lasso"].exists, "the tools show")
    XCTAssertTrue(app.descendants(matching: .any)["notebook-title"].exists, "and the notebook's name")
    // (The library behind the notebook stays in the tree turned sideways, so check the notebook's own.)
    let screen = app.windows.firstMatch.frame
    for id in ["back", "more", "tool-lasso", "notebook-title", "pen-p1"] {
      let e = app.descendants(matching: .any)[id].firstMatch
      XCTAssertTrue(e.exists && screen.contains(e.frame), "\(id) on screen")
    }
    XCUIDevice.shared.orientation = .portrait
    settle()
    settle()
    XCTAssertTrue(app.buttons["tools-button"].waitForExistence(timeout: 4), "upright again: folded")
    XCTAssertFalse(app.buttons["tool-lasso"].exists)
    shot("pv-c2-upright-again")
  }
}
