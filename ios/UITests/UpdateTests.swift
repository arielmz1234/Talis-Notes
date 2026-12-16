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

  /// A tile in the Shapes panel, scrolled to as she would (on a phone the functions are below the basic shapes).
  private func tile(_ app: XCUIApplication, _ id: String) -> XCUICoordinate? {
    let tile = app.buttons[id].firstMatch, panel = app.descendants(matching: .any)["tool-panel"].firstMatch
    for _ in 0..<5 where !tile.exists || tile.frame.maxY > panel.frame.maxY - 24 {
      panel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
        .press(forDuration: 0.05, thenDragTo: panel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
      settle()
    }
    XCTAssertTrue(tile.exists, "\(id) is in the Shapes panel")
    return tile.exists ? tile.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)) : nil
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

  /// A photo just taken asks where it goes; the arrow folds a folder's folders away, and what's lit is where it goes.
  func testAPhotoAsksForItsFolder() {
    let app = start(["-cameraPicture", "-nestedFolders"])
    app.buttons["add"].firstMatch.tap()
    XCTAssertTrue(app.buttons["add-camera"].waitForExistence(timeout: 8))
    app.buttons["add-camera"].firstMatch.tap()
    settle()
    app.buttons["cam-save"].firstMatch.tap()
    let homework = app.buttons["folder-choice-Homework"].firstMatch, statics = app.buttons["folder-choice-Statics"].firstMatch
    XCTAssertTrue(homework.waitForExistence(timeout: 5), "it asks which folder")
    settle()
    homework.tap()
    settle()
    XCTAssertTrue(homework.isSelected)
    shot("photo-1-folder")
    app.buttons["folder-fold-Statics"].firstMatch.tap()
    settle()
    XCTAssertFalse(homework.exists, "folded away")
    XCTAssertTrue(statics.isSelected, "the folder it was in is chosen now")
    shot("photo-2-folded")
    app.buttons["folder-fold-Statics"].firstMatch.tap()
    XCTAssertTrue(homework.waitForExistence(timeout: 3), "and unfolds")
    settle()
    homework.tap()
    // Beside the card: a photo just taken isn't thrown away.
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).tap()
    settle()
    XCTAssertTrue(homework.exists)
    app.buttons["add-here"].firstMatch.tap()
    XCTAssertTrue(app.buttons["adding-open"].waitForExistence(timeout: 10), "Added, with Open")
    shot("photo-3-added")
  }

  /// Adding from inside a folder starts on that folder, already in sight; and the glass on the chosen
  /// folder keeps its shape at the edges of every list it's in.
  func testAddingStartsOnTheOpenFolder() {
    let app = start(["-cameraPicture", "-manyFolders"])
    if app.buttons["drawer"].exists {
      app.buttons["drawer"].tap()
      settle()
    }
    let row = app.descendants(matching: .any)["sidebar-folder-Unit 5"].firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 4))
    // Into sight, with room under it.
    for _ in 0..<4 where !row.isHittable { slide(app, by: -160) }
    row.tap()
    settle()
    if app.buttons["drawer"].exists, !row.isHittable {
      app.buttons["drawer"].tap()
      settle()
    }
    shot("glass-1-sidebar")
    for i in 2...7 {
      slide(app, by: -44)
      shot("glass-\(i)-sidebar")
    }
    if app.buttons["drawer"].exists {
      app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
      settle()
    }
    newNotebookCard(app)
    app.buttons["folder-button"].firstMatch.tap()
    let chosen = app.buttons["folder-choice-Unit 5"].firstMatch
    XCTAssertTrue(chosen.waitForExistence(timeout: 3))
    settle()
    XCTAssertTrue(chosen.isSelected && chosen.isHittable, "the open folder, in sight")
    shot("glass-8-new-notebook")
    chosen.tap()
    settle()
    app.buttons[app.buttons["Cancel"].exists ? "Cancel" : "cancel"].firstMatch.tap()
    settle()
    app.buttons["add"].firstMatch.tap()
    XCTAssertTrue(app.buttons["add-camera"].waitForExistence(timeout: 8))
    app.buttons["add-camera"].firstMatch.tap()
    settle()
    app.buttons["cam-save"].firstMatch.tap()
    XCTAssertTrue(chosen.waitForExistence(timeout: 5))
    settle()
    XCTAssertTrue(chosen.isSelected && chosen.isHittable, "it starts on the open folder, in sight")
    shot("glass-9-add")
  }

  /// Slides the side menu's folders by [by] points, without a fling.
  private func slide(_ app: XCUIApplication, by: CGFloat) {
    let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.55)).withOffset(CGVector(dx: 110, dy: 0))
    from.press(forDuration: 0.02, thenDragTo: from.withOffset(CGVector(dx: 0, dy: by)), withVelocity: .slow, thenHoldForDuration: 0.3)
    Thread.sleep(forTimeInterval: 0.6)
  }

  /// The new-notebook card's list folds without closing.
  func testFoldingInTheNewNotebookCard() {
    let app = start(["-nestedFolders"])
    newNotebookCard(app)
    let button = app.buttons["folder-button"].firstMatch
    button.tap()
    let homework = app.buttons["folder-choice-Homework"].firstMatch
    XCTAssertTrue(homework.waitForExistence(timeout: 3))
    settle()
    shot("fold-1-list")
    app.buttons["folder-fold-Statics"].firstMatch.tap()
    settle()
    XCTAssertFalse(homework.exists)
    XCTAssertTrue(app.buttons["folder-choice-Statics"].exists, "the list stays open")
    XCTAssertEqual(button.value as? String, "No folder")
  }

  /// A file opened from another app is just for looking until Save, which asks for its folder.
  func testAFileFromAnotherAppAsksForItsFolder() {
    let app = start(["-openURL", "Lecture slides.pdf"])
    let save = app.buttons["draft-save"].firstMatch
    XCTAssertTrue(save.waitForExistence(timeout: 10), "it opens with Save")
    settle()
    shot("file-1-open")
    save.tap()
    XCTAssertTrue(app.textFields["draft-name"].waitForExistence(timeout: 4), "Save asks for its name and folder")
    settle()
    shot("file-2-save")
  }

  func testFunctions() {
    let app = start()
    openNotebook(app)
    shapesPanel(app)
    // Functions are starred from the start.
    guard let sine = tile(app, "pack-fn-sin") else { return }
    shot("function-1-tiles")
    sine.tap()
    settle()
    if app.buttons["more-shapes"].exists { tapTool(app, "tool-shapes") }
    settle()
    drag(app, (0.3, 0.45), (0.6, 0.6))
    shot("function-2-sine")
    shapesPanel(app)
    guard let own = tile(app, "pack-custom") else { return }
    own.tap()
    let draw = app.buttons["function-draw"].firstMatch
    XCTAssertTrue(draw.waitForExistence(timeout: 4), "the function card opens")
    XCTAssertFalse(app.buttons["ABC"].exists, "no letters")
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

  /// A function read from a picture (a drawn page stands in for the camera), put in the card, given a scale and drawn.
  /// A table: drawn, one more of each from its menu, a + tapped, a cell filled.
  func testATable() {
    let app = start()
    openNotebook(app)
    shapesPanel(app)
    guard let table = tile(app, "shape-TABLE") else { return }
    shot("table-1-tile")
    table.tap()
    settle()
    if app.buttons["more-shapes"].exists { tapTool(app, "tool-shapes") }
    settle()
    drag(app, (0.3, 0.45), (0.6, 0.65))
    shot("table-2-drawn")
    // The + in the middle of the right side.
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.55)).tap()
    sleep(1)
    shot("table-3-plus-tapped")
    let menu = app.buttons["selection-table"].firstMatch
    XCTAssertTrue(menu.waitForExistence(timeout: 4), "the table's menu")
    menu.tap()
    settle()
    XCTAssertEqual(app.staticTexts["table-columns"].firstMatch.label, "4", "the + added a column")
    app.buttons["Add a row"].firstMatch.tap()
    settle()
    XCTAssertEqual(app.staticTexts["table-rows"].firstMatch.label, "4")
    shot("table-4-menu")
    tapTool(app, "tool-fill")
    settle()
    if app.descendants(matching: .any)["tool-panel"].exists { tapTool(app, "tool-fill") }
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.48)).tap()
    sleep(1)
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.48)).tap()
    sleep(1)
    shot("table-5-filled")
  }

  /// Export only some pages.
  func testExportingChosenPages() {
    let app = start()
    openNotebook(app)
    drag(app, (0.3, 0.45), (0.5, 0.5))
    for _ in 0..<3 {
      app.buttons["more"].firstMatch.tap()
      settle()
      app.buttons["Pages"].firstMatch.tap()
      settle()
      app.buttons["Add a page"].firstMatch.tap()
      sleep(1)
      app.buttons["Done"].firstMatch.tap()
      settle()
    }
    app.buttons["more"].firstMatch.tap()
    settle()
    app.buttons["Export PDF"].firstMatch.tap()
    XCTAssertTrue(app.buttons["export-share"].firstMatch.waitForExistence(timeout: 8), "the export card")
    shot("pages-1-export")
    app.buttons["Choose pages"].firstMatch.tap()
    let done = app.buttons["choose-pages-done"].firstMatch
    XCTAssertTrue(done.waitForExistence(timeout: 4), "the pages to pick")
    settle()
    app.buttons["Pick page 1"].firstMatch.tap()
    app.buttons["Pick page 3"].firstMatch.tap()
    settle()
    shot("pages-2-picking")
    done.tap()
    settle()
    XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS '1, 3'")).firstMatch.exists, "says which pages")
    sleep(3)
    shot("pages-3-picked")
  }

  func testAFunctionFromAPhoto() {
    let app = start(["-functionPicture"])
    openNotebook(app)
    shapesPanel(app)
    guard let own = tile(app, "pack-custom") else { return }
    own.tap()
    let camera = app.buttons["function-camera"].firstMatch
    XCTAssertTrue(camera.waitForExistence(timeout: 4), "the card offers the camera")
    XCTAssertTrue(app.buttons["function-gallery"].exists, "and the photos")
    settle()
    shot("photo-1-card")
    camera.tap()
    let read = app.descendants(matching: .any)["function-read"].firstMatch
    XCTAssertTrue(read.waitForExistence(timeout: 15), "it's read")
    settle()
    XCTAssertEqual(read.label, "y=x^{2}−3")
    shot("photo-2-read")
    app.buttons["function-photo-use"].firstMatch.tap()
    let field = app.descendants(matching: .any)["function-field"].firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 4), "back in the card")
    settle()
    XCTAssertEqual(field.label, "y=x^{2}−3")
    // The switch itself, at the end of its row: a tap on its words does nothing.
    let scale = app.switches["function-scale"].firstMatch
    scale.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -20, dy: 0)).tap()
    settle()
    XCTAssertEqual(scale.value as? String, "1", "the scale is on")
    shot("photo-3-scale")
    app.buttons["function-draw"].firstMatch.tap()
    settle()
    shot("photo-4-drawn")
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
  func testAPinchIsNotAnUndo() throws {
    // On a phone the simulator's fingers land in the screen's corners, off the page.
    try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .phone)
    let app = start()
    openNotebook(app)
    drag(app, (0.3, 0.5), (0.6, 0.5))
    let undo = app.buttons["undo"].firstMatch
    XCTAssertTrue(undo.waitForExistence(timeout: 3) && undo.isEnabled, "something to undo")
    // The quick little pinch that used to undo: each finger moves less than UIKit lets a tap wander.
    app.pinch(withScale: 0.94, velocity: -2)
    settle()
    XCTAssertTrue(undo.isEnabled, "a quick pinch keeps the stroke")
    app.pinch(withScale: 0.6, velocity: -4)
    settle()
    XCTAssertTrue(undo.isEnabled, "a pinch keeps the stroke")
    // Two fingers down and up, slipping about 4 points each (the simulator can't work out `twoFingerTap` over the canvas).
    app.pinch(withScale: 0.995, velocity: -1)
    settle()
    XCTAssertFalse(undo.isEnabled, "a two-finger tap undoes it")
  }
}
