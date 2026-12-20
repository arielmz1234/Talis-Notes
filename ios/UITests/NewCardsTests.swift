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
  }

  func testRemovingAPaperInUseInEveryLook() {
    for look in looks {
      let app = launch(["-customPaper"] + look.args)
      app.buttons["add"].firstMatch.tap()
      XCTAssertTrue(app.buttons["add-notebook"].waitForExistence(timeout: 4))
      app.buttons["add-notebook"].firstMatch.tap()
      let more = app.buttons["paper-more"].firstMatch
      XCTAssertTrue(more.waitForExistence(timeout: 4))
      let mine = app.descendants(matching: .any)["paper-seed-paper"].firstMatch
      if !mine.exists { more.tap() }
      XCTAssertTrue(mine.waitForExistence(timeout: 3), "\(look.name): her paper")
      mine.press(forDuration: 1.0)
      let remove = app.buttons["replace-paper"].firstMatch
      XCTAssertTrue(remove.waitForExistence(timeout: 4), "\(look.name): the replace card")
      settle()
      assertAllOnScreen(app, "\(look.name) replace")
      shot("replace-paper-\(look.name)")
      app.descendants(matching: .any)["paper-DOTS"].firstMatch.tap()
      remove.tap()
      settle()
      XCTAssertFalse(app.buttons["replace-paper"].exists, "\(look.name): the card went")
      shot("replace-paper-done-\(look.name)")
      app.terminate()
    }
  }
}
