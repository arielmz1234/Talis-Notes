import SwiftUI
import TaliCore
import XCTest

@testable import TalisNotes

/// The colour picker's code field, typed in faster than the view keeps up.
@MainActor
final class ColourCodeTests: XCTestCase {
  private struct Host: View {
    @State var colour: UInt32 = 0xFF1B_1F2A
    @FocusState var typing: Bool
    var got: (UInt32) -> Void

    var body: some View { ColourCodeField(colour: colour, typing: $typing) { colour = $0; got($0) } }
  }

  private var window: UIWindow!

  override func tearDown() async throws {
    window?.isHidden = true
    window = nil
  }

  private func field(in view: UIView) -> UITextField? { (view as? UITextField) ?? view.subviews.lazy.compactMap { self.field(in: $0) }.first }

  func testNothingTypedQuicklyIsLost() async throws {
    var got: UInt32?
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    window = UIWindow(windowScene: scene)
    window.windowLevel = .alert
    window.rootViewController = UIHostingController(rootView: Host { got = $0 })
    window.makeKeyAndVisible()
    try await Task.sleep(for: .seconds(1))
    let field = try XCTUnwrap(field(in: window))
    for (typed, code) in [("#12zab34", "12AB34"), ("g#2f6fe0", "2F6FE0"), ("#7-A.1 b9C99", "7A1B9C")] {
      field.becomeFirstResponder()
      try await Task.sleep(for: .milliseconds(600))
      field.selectAll(nil)
      // All in one go: the view isn't drawn again between the letters.
      for ch in typed { field.insertText(String(ch)) }
      XCTAssertEqual(field.text, code, "\(typed), as it's typed")
      try await Task.sleep(for: .milliseconds(400))
      XCTAssertEqual(field.text, code, "\(typed), a moment later")
      XCTAssertEqual(got.map(ColourCode.of), code, "\(typed), the colour")
    }
    // A wrong letter in the middle goes, and the cursor stays where she was typing.
    let middle = try XCTUnwrap(field.position(from: field.beginningOfDocument, offset: 2))
    field.selectedTextRange = field.textRange(from: middle, to: middle)
    field.insertText("x")
    XCTAssertEqual(field.text, "7A1B9C")
    XCTAssertEqual(field.selectedTextRange.map { field.offset(from: field.beginningOfDocument, to: $0.start) }, 2)
  }
}
