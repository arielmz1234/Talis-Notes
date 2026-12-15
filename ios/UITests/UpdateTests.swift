import XCTest

/// The functions among the shapes, the folder list, a backup conflict, and the two-finger tap.
@MainActor
final class UpdateTests: ShotCase {

  private func start(_ extra: [String] = []) -> XCUIApplication {
    continueAfterFailure = true
    XCUIDevice.shared.orientation = UIDevice.current.userInterfaceIdiom == .pad ? .landscapeLeft : .portrait
    let app = launch(extra)
    settle()
    return app
  }

  private func newNotebookCard(_ app: XCUIApplication) {
    app.buttons["add"].firstMatch.tap()
    XCTAssertTrue(app.buttons["add-notebook"].firstMatch.waitForExistence(timeout: 4))
    settle()
    app.buttons["add-notebook"].firstMatch.tap()
    XCTAssertTrue(app.buttons["create"].firstMatch.waitForExistence(timeout: 4))
    settle()
  }

  private func openNotebook(_ app: XCUIApplication) {
    newNotebookCard(app)
    app.buttons["create"].firstMatch.tap()
    settle()
    if app.buttons["write"].exists {
      app.buttons["write"].firstMatch.tap()
      settle()
    }
  }

  private func drag(_ app: XCUIApplication, _ from: (CGFloat, CGFloat), _ to: (CGFloat, CGFloat)) {
    app.coordinate(withNormalizedOffset: CGVector(dx: from.0, dy: from.1))
      .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: to.0, dy: to.1)), withVelocity: .slow, thenHoldForDuration: 0.05)
    settle()
  }

  private func shapesPanel(_ app: XCUIApplication) {
    tapTool(app, "tool-shapes")
    settle()
    if !app.buttons["more-shapes"].exists {
      tapTool(app, "tool-shapes")
      settle()
    }
  }

  func testChoosingAFolder() {
    let app = start()
    newNotebookCard(app)
    let button = app.buttons["folder-button"].firstMatch
    XCTAssertTrue(button.exists, "the new-notebook card says where it goes")
    shot("folder-1-card")
    button.tap()
    XCTAssertTrue(app.buttons["folder-choice-Statics"].firstMatch.waitForExistence(timeout: 3))
    settle()
    shot("folder-2-list")
    app.buttons["folder-choice-Statics"].firstMatch.tap()
    settle()
    XCTAssertFalse(app.buttons["folder-choice-Statics"].exists, "choosing closes the list")
    XCTAssertEqual(button.value as? String, "Statics")
    shot("folder-3-chosen")
  }

  func testFunctions() {
    let app = start()
    openNotebook(app)
    shapesPanel(app)
    let sine = app.buttons["pack-fn-sin"].firstMatch
    XCTAssertTrue(sine.waitForExistence(timeout: 3), "Functions are starred from the start")
    shot("function-1-tiles")
    sine.tap()
    settle()
    if app.buttons["more-shapes"].exists { tapTool(app, "tool-shapes") }
    settle()
    drag(app, (0.3, 0.45), (0.6, 0.6))
    shot("function-2-sine")
    shapesPanel(app)
    let own = app.buttons["pack-custom"].firstMatch
    XCTAssertTrue(own.waitForExistence(timeout: 3))
    own.tap()
    let draw = app.buttons["function-draw"].firstMatch
    XCTAssertTrue(draw.waitForExistence(timeout: 4), "the function card opens")
    settle()
    for key in ["x", "x²", "−", "2"] {
      let k = app.buttons["key-\(key)"].firstMatch
      XCTAssertTrue(k.exists, "key \(key)")
      if k.exists { k.tap() }
    }
    settle()
    shot("function-3-card")
    draw.tap()
    settle()
    shot("function-4-drawn")
  }

  func testABackupConflictKeepsBoth() {
    let app = start(["-conflict"])
    let words = app.staticTexts["adding-words"].firstMatch
    XCTAssertTrue(words.waitForExistence(timeout: 8), "she's told")
    settle()
    shot("conflict-1-told")
    let close = app.buttons["adding-close"].firstMatch
    XCTAssertTrue(close.exists)
    close.tap()
    settle()
    XCTAssertFalse(words.exists)
    shot("conflict-2-both")
  }

  /// A still two-finger tap undoes; a short pinch doesn't.
  func testAPinchIsNotAnUndo() {
    let app = start()
    openNotebook(app)
    drag(app, (0.3, 0.5), (0.6, 0.5))
    let undo = app.buttons["undo"].firstMatch
    XCTAssertTrue(undo.waitForExistence(timeout: 3) && undo.isEnabled, "something to undo")
    let page = app.windows.firstMatch
    page.pinch(withScale: 0.8, velocity: -8)
    settle()
    XCTAssertTrue(undo.isEnabled, "a pinch keeps the stroke")
    page.twoFingerTap()
    settle()
    XCTAssertFalse(undo.isEnabled, "a two-finger tap undoes it")
  }
}
