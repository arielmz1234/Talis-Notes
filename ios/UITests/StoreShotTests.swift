import XCTest

/// The App Store screenshots: the promo video's demo notebooks (handwritten Statics, Calculus,
/// Circuits, Economics…, `store-demo.zip`, a backup restored at launch) rather than the blank sample
/// notebooks the other shot tests use. CI's *App Store screenshots* run takes these on a 13-inch iPad
/// and a 6.9-inch iPhone, light and dark (see appstore/LISTING.md for the order to upload them in).
final class StoreShotTests: ShotCase {

  func testStoreShots() {
    continueAfterFailure = true
    let isPad = UIDevice.current.userInterfaceIdiom == .pad
    XCUIDevice.shared.orientation = isPad ? .landscapeLeft : .portrait
    guard let demo = Bundle(for: Self.self).path(forResource: "store-demo", ofType: "zip") else {
      XCTFail("store-demo.zip isn't in the test bundle")
      return
    }
    let app = launch(["-demo", demo], seed: false)
    XCTAssertTrue(card(app, "Statics").waitForExistence(timeout: 30), "the demo notebooks didn't come in")
    // Their previews are drawn as they come in.
    Thread.sleep(forTimeInterval: 4)
    shot("1-library")

    open(app, "Statics")
    shot("2-statics")
    // Subject shapes: the Shapes tool's panel over the beam.
    tapTool(app, "tool-shapes")
    settle()
    if !app.buttons["more-shapes"].exists {
      tapTool(app, "tool-shapes")
      settle()
    }
    shot("3-shapes")
    app.buttons["pen-p1"].firstMatch.tap()
    settle()
    back(app)

    open(app, "Calculus II")
    // The pen's panel: kinds of pen, colours, thickness.
    app.buttons["pen-p1"].firstMatch.tap()
    settle()
    shot("4-pens")
    app.buttons["pen-p1"].firstMatch.tap()
    settle()
    back(app)

    open(app, "Circuits")
    shot("5-circuits")
    back(app)

    open(app, "Economics")
    shot("6-economics")
    back(app)

    // A PDF, opened just for looking, with Write to write on it.
    open(app, "Cell Biology", write: false)
    shot("7-pdf")
    back(app)

    if isPad {
      app.buttons["backups"].firstMatch.tap()
      settle()
      shot("8-backups")
      app.buttons["backups-done"].firstMatch.tap()
      settle()
      app.buttons["settings"].firstMatch.tap()
      settle()
      shot("9-settings")
    }
  }

  private func card(_ app: XCUIApplication, _ title: String) -> XCUIElement {
    app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "notebook-" + title)).firstMatch
  }

  /// Opens a notebook from the library; on a phone, where it opens just for looking, taps Write.
  private func open(_ app: XCUIApplication, _ title: String, write: Bool = true) {
    let c = card(app, title)
    guard c.waitForExistence(timeout: 8) else {
      XCTFail("no \(title) in the library")
      return
    }
    c.tap()
    settle()
    if write, app.buttons["write"].waitForExistence(timeout: 2) {
      app.buttons["write"].firstMatch.tap()
      settle()
    }
    // The demo notebooks were saved zoomed for a tablet: on a phone, fit the page to the screen (the
    // zoom chip), so the drawings aren't cut off at the side.
    if UIDevice.current.userInterfaceIdiom == .phone, app.buttons["zoom-chip"].waitForExistence(timeout: 2) {
      app.buttons["zoom-chip"].firstMatch.tap()
      settle()
    }
    // Strokes are built once the notebook is on screen.
    Thread.sleep(forTimeInterval: 1.5)
  }

  private func back(_ app: XCUIApplication) {
    app.buttons["back"].firstMatch.tap()
    settle()
  }
}
