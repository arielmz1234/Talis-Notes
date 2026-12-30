import XCTest

/// The first-open backup cards and the card that asks what replaces a removed paper, in each look
/// (Glass, Cloudy, Minimal), saved as screenshots to look at.
final class NewCardsTests: ShotCase {
  private let looks: [(name: String, args: [String])] = [
    ("glass", ["-glass", "YES", "-minimal", "NO"]),
    ("cloudy", ["-glass", "NO", "-minimal", "NO"]),
    ("minimal", ["-glass", "NO", "-minimal", "YES"]),
  ]

  func testWelcomeCardsInEveryLook() {
    for look in looks {
      let app = launch(["-welcome"] + look.args, seed: false)
      let icloud = app.buttons["welcome-icloud"].firstMatch
      XCTAssertTrue(icloud.waitForExistence(timeout: 8), "\(look.name): where to back up")
      XCTAssertTrue(app.buttons["welcome-no-backup"].exists, "\(look.name): No backup for now")
      settle()
      assertAllOnScreen(app, "\(look.name) where")
      shot("welcome-where-\(look.name)")
      icloud.tap()
      XCTAssertTrue(app.buttons["welcome-restore"].waitForExistence(timeout: 4), "\(look.name): restore card")
      XCTAssertTrue(app.buttons["welcome-start-fresh"].exists)
      settle()
      assertAllOnScreen(app, "\(look.name) restore")
      shot("welcome-restore-icloud-\(look.name)")
      app.terminate()
    }
    // Google Drive's restore card, once.
    let app = launch(["-welcome"] + looks[0].args, seed: false)
    XCTAssertTrue(app.buttons["welcome-drive"].waitForExistence(timeout: 8))
    app.buttons["welcome-drive"].firstMatch.tap()
    XCTAssertTrue(app.buttons["welcome-restore"].waitForExistence(timeout: 4))
    settle()
    shot("welcome-restore-drive")
    app.terminate()
    // A backup file: starting fresh asks where to keep it.
    let file = launch(["-welcome"] + looks[0].args, seed: false)
    XCTAssertTrue(file.buttons["welcome-file"].waitForExistence(timeout: 8))
    file.buttons["welcome-file"].firstMatch.tap()
    XCTAssertTrue(file.buttons["welcome-start-fresh"].waitForExistence(timeout: 4))
    settle()
    shot("welcome-restore-file")
    file.buttons["welcome-start-fresh"].firstMatch.tap()
    XCTAssertTrue(saveScreen(file), "starting fresh opens the save screen")
    shot("welcome-file-save-screen")
  }

  /// What's new on an iPad, in every look, both ways round.
  func testWhatsNew() {
    guard UIDevice.current.userInterfaceIdiom == .pad else { return }
    for look in looks {
      for way in [UIDeviceOrientation.landscapeLeft, .portrait] {
        XCUIDevice.shared.orientation = way
        let app = launch(["-whatsNew"] + look.args)
        let done = app.buttons["whats-new-done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 8), "\(look.name): what's new")
        Thread.sleep(forTimeInterval: 3)
        assertAllOnScreen(app, "\(look.name) what's new")
        shot("whats-new-\(look.name)-\(way == .portrait ? "upright" : "wide")")
        app.terminate()
      }
    }
  }

  /// Its switch: turned on there, it's on in a notebook's ⋯ menu; off again, the menu goes back to
  /// offering it only once the Pencil was double-tapped or squeezed.
  func testWhatsNewSwitch() {
    guard UIDevice.current.userInterfaceIdiom == .pad else { return }
    XCUIDevice.shared.orientation = .landscapeLeft
    let app = launch(["-whatsNew"] + looks[0].args)
    let toggle = app.switches["whats-new-switch-back"].firstMatch
    XCTAssertTrue(toggle.waitForExistence(timeout: 8))
    XCTAssertEqual(toggle.value as? String, "0", "off at first")
    toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
    settle()
    XCTAssertEqual(toggle.value as? String, "1", "a tap turns it on")
    shot("whats-new-on")
    // TEMP: what each kind of tap does.
    if toggle.value as? String != "1" {
      print("WNDIAG row", toggle.frame, "inside", toggle.switches.allElementsBoundByIndex.map(\.frame), "hittable", toggle.isHittable)
      print("WNDIAG later", toggle.value as? String ?? "nil")
      let ways: [(String, () -> Void)] = [
        ("tap", { toggle.tap() }),
        ("inner", { let i = toggle.switches.firstMatch; if i.exists { i.tap() } }),
        ("press", { toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).press(forDuration: 0.25) }),
        ("slide", {
          let a = toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5)), b = toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5))
          a.press(forDuration: 0.1, thenDragTo: b)
        }),
      ]
      for (name, act) in ways {
        let before = toggle.value as? String ?? "nil"
        act()
        Thread.sleep(forTimeInterval: 2)
        print("WNDIAG", name, before, "->", toggle.value as? String ?? "nil")
        shot("whats-new-diag-\(name)")
        if toggle.value as? String == "1" { break }
      }
    }
    app.buttons["whats-new-done"].firstMatch.tap()
    settle()
    app.buttons["add"].firstMatch.tap()
    settle()
    app.buttons["add-notebook"].firstMatch.tap()
    settle()
    app.buttons["create"].firstMatch.tap()
    settle()
    app.buttons["more"].firstMatch.tap()
    settle()
    let row = app.buttons["switch-back"].firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 3), "the ⋯ menu has it")
    shot("whats-new-in-the-menu")
    row.tap()
    settle()
    shot("whats-new-menu-off")
  }

  /// The system's save screen, which can take a while to come up on CI's machines.
  private func saveScreen(_ app: XCUIApplication) -> Bool {
    let words = NSPredicate(format: "label IN %@", ["Save", "Move", "Export"])
    return app.buttons.matching(words).firstMatch.waitForExistence(timeout: 90)
  }

  private func openBackups(_ app: XCUIApplication) {
    if app.buttons["drawer"].exists {
      app.buttons["drawer"].firstMatch.tap()
      settle()
    }
    XCTAssertTrue(app.buttons["backups"].waitForExistence(timeout: 8))
    app.buttons["backups"].firstMatch.tap()
    settle()
  }

  /// Save backup file, in Backups: the save screen comes up there too.
  func testSavingABackupFile() {
    let app = launch(looks[0].args)
    settle()
    openBackups(app)
    let save = app.buttons["Save backup file"].firstMatch
    XCTAssertTrue(save.waitForExistence(timeout: 4))
    save.tap()
    XCTAssertTrue(saveScreen(app), "Backups opens the save screen")
    shot("backups-save-screen")
  }

  /// A restore under way shows in the library, in Backups, and in the library again after Backups is closed.
  func testARestoreShowsEverywhere() {
    let app = launch(["-slowRestore"] + looks[0].args)
    settle()
    shot("restoring-library")
    openBackups(app)
    let counting = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'of 15'")).firstMatch
    XCTAssertTrue(counting.waitForExistence(timeout: 5), "Backups shows it")
    shot("restoring-backups")
    app.buttons["backups-done"].firstMatch.tap()
    settle()
    XCTAssertTrue(counting.waitForExistence(timeout: 5), "and the library, once it's closed")
    shot("restoring-library-after")
  }

  func testHelloAndBackupsInEveryLook() {
    for look in looks {
      let app = launch(["-hello"] + look.args)
      XCTAssertTrue(app.buttons["hello-contact"].waitForExistence(timeout: 8), "\(look.name): hello")
      settle()
      assertAllOnScreen(app, "\(look.name) hello")
      shot("hello-\(look.name)")
      app.buttons["hello-later"].firstMatch.tap()
      settle()
      XCTAssertFalse(app.buttons["hello-contact"].exists)
      app.terminate()
    }
  }

  func testRemovingAPaperInUseInEveryLook() {
    for look in looks {
      let app = launch(["-customPaper"] + look.args)
      // In a notebook on that paper: its ⋯ menu, where the paper in use wears the pencil.
      let card = app.descendants(matching: .any)["notebook-Week 3 lecture"].firstMatch
      for _ in 0..<4 where !(card.exists && card.isHittable) { app.swipeUp() }
      XCTAssertTrue(card.waitForExistence(timeout: 6))
      card.tap()
      settle()
      if app.buttons["write"].exists {
        app.buttons["write"].firstMatch.tap()
        settle()
      }
      app.buttons["more"].firstMatch.tap()
      settle()
      let mine = app.descendants(matching: .any)["paper-seed-paper"].firstMatch
      XCTAssertTrue(mine.waitForExistence(timeout: 4), "\(look.name): her paper, in use")
      shot("paper-menu-\(look.name)")
      // Held, then tapped: the same card, with Delete.
      mine.press(forDuration: 1.0)
      let delete = app.buttons["delete-paper"].firstMatch
      XCTAssertTrue(delete.waitForExistence(timeout: 4), "\(look.name): held, its card")
      app.buttons["Cancel"].firstMatch.tap()
      settle()
      XCTAssertFalse(delete.exists, "\(look.name): Cancel closes it")
      mine.tap()
      XCTAssertTrue(delete.waitForExistence(timeout: 4), "\(look.name): tapped, the same card")
      settle()
      shot("paper-card-\(look.name)")
      delete.tap()
      let remove = app.buttons["replace-paper"].firstMatch
      XCTAssertTrue(remove.waitForExistence(timeout: 4), "\(look.name): the replace card")
      settle()
      assertAllOnScreen(app, "\(look.name) replace")
      shot("replace-paper-\(look.name)")
      // Cancel comes back to the paper's own card.
      app.buttons["replace-cancel"].firstMatch.tap()
      settle()
      XCTAssertFalse(remove.exists, "\(look.name): Cancel takes the top card away")
      shot("replace-paper-cancelled-\(look.name)")
      XCTAssertTrue(delete.exists, "\(look.name): and its card is there again")
      delete.tap()
      XCTAssertTrue(remove.waitForExistence(timeout: 4), "\(look.name): and works")
      settle()
      // The top card's papers are the last ones on screen. Picking one moves nothing.
      let dots = app.descendants(matching: .any).matching(identifier: "paper-ISOMETRIC")
      let dot = dots.element(boundBy: dots.count - 1)
      let was = dot.frame
      dot.tap()
      settle()
      XCTAssertEqual(dot.frame.minX, was.minX, accuracy: 2, "\(look.name): the papers stay in place")
      XCTAssertEqual(dot.frame.minY, was.minY, accuracy: 2)
      shot("replace-paper-picked-\(look.name)")
      remove.tap()
      settle()
      XCTAssertFalse(app.buttons["replace-paper"].exists, "\(look.name): the card went")
      XCTAssertFalse(delete.exists, "\(look.name): and the one under it")
      shot("replace-paper-done-\(look.name)")
      app.terminate()
    }
  }
}
