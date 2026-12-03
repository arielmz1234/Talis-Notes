import SwiftUI
import XCTest

@testable import TalisNotes

/// A notebook arriving in the folder it was moved to: the mist first, then the card out of it.
@MainActor
final class ArrivalTests: XCTestCase {
  func testMistThenCard() async throws {
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let window = UIWindow(windowScene: scene)
    window.windowLevel = .alert
    let card = RoundedRectangle(cornerRadius: 18).fill(.white).overlay(Text("Statics").font(.title)).frame(width: 220, height: 260).shadow(radius: 6)
      .puffBox(leaving: false, arriving: true).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(white: 0.96)).puffLayerHost()
    window.rootViewController = UIHostingController(rootView: card)
    window.isHidden = false
    let t0 = CACurrentMediaTime()
    for k in 0..<12 {
      try await Task.sleep(for: .milliseconds(50))
      let f = UIGraphicsImageRendererFormat()
      f.scale = 1
      let image = UIGraphicsImageRenderer(bounds: window.bounds, format: f).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: false) }
      if let dir = ProcessInfo.processInfo.environment["SHOT_DIR"] {
        try image.pngData()?.write(to: URL(fileURLWithPath: dir).appendingPathComponent(String(format: "arrive-%02d-%04d.png", k, Int((CACurrentMediaTime() - t0) * 1000))))
      }
    }
    window.isHidden = true
  }
}
