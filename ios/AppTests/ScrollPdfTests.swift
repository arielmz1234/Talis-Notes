import PencilKit
import SwiftUI
import TaliCore
import XCTest

@testable import TalisNotes

/// Moving about an imported PDF zoomed in: it's never white while the PDF is being read (the owner's
/// video, 3 Dec 2026), and it's sharp soon after the view rests.
@MainActor
final class ScrollPdfTests: XCTestCase {
  private var window: UIWindow!

  override func tearDown() async throws {
    window?.isHidden = true
    window = nil
  }

  /// A heavy PDF, as notes apps export them: every letter a path of many points.
  private func heavyPdf(pages: Int) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("heavy-\(UUID().uuidString).pdf")
    let page = CGRect(x: 0, y: 0, width: 595, height: 842)
    try UIGraphicsPDFRenderer(bounds: page).writePDF(to: url) { ctx in
      for p in 0..<pages {
        ctx.beginPage()
        let cg = ctx.cgContext
        cg.setStrokeColor(UIColor.darkGray.cgColor)
        cg.setLineWidth(1)
        for k in 0..<40 {
          cg.stroke(CGRect(x: CGFloat(k) * 15, y: -5, width: 15, height: 900))
          cg.stroke(CGRect(x: -5, y: CGFloat(k) * 22, width: 700, height: 22))
        }
        cg.setStrokeColor(UIColor.black.cgColor)
        for row in 0..<60 {
          for col in 0..<60 {
            cg.setLineWidth(0.8)
            cg.move(to: CGPoint(x: CGFloat(col) * 9 + 20, y: CGFloat(row) * 13 + 20))
            for i in 1...60 {
              let t = CGFloat(i) / 5 + CGFloat(p)
              cg.addLine(to: CGPoint(x: CGFloat(col) * 9 + 20 + 3 * sin(t * 1.3) + CGFloat(i) / 12, y: CGFloat(row) * 13 + 20 + 4 * cos(t)))
            }
            cg.strokePath()
          }
        }
      }
    }
    return url
  }

  private func picture(_ name: String) throws -> UIImage {
    let f = UIGraphicsImageRendererFormat()
    f.scale = 1
    let image = UIGraphicsImageRenderer(bounds: window.bounds, format: f).image { _ in
      window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
    }
    if let dir = ProcessInfo.processInfo.environment["SHOT_DIR"] {
      try image.pngData()?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("pdf-\(name).png"))
    }
    return image
  }

  /// How much of the screen has something drawn on it, in hundredths.
  private func drawn(_ i: UIImage) throws -> Int {
    let g = try XCTUnwrap(i.cgImage)
    let cg = try XCTUnwrap(FillPicture.bitmap(g.width, g.height))
    cg.draw(g, in: CGRect(x: 0, y: 0, width: g.width, height: g.height))
    let b = UnsafeRawBufferPointer(start: cg.data, count: g.width * g.height * 4)
    let cell = 64
    var cells = 0, inked = 0
    for y in stride(from: 0, to: g.height - cell, by: cell) {
      for x in stride(from: 0, to: g.width - cell, by: cell) {
        cells += 1
        var dark = false
        for dy in stride(from: 0, to: cell, by: 2) where !dark {
          for dx in stride(from: 0, to: cell, by: 2) where b[((y + dy) * g.width + x + dx) * 4] < 215 {
            dark = true
            break
          }
        }
        if dark { inked += 1 }
      }
    }
    return inked * 100 / max(cells, 1)
  }

  func testScrollingZoomedIn() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pdf-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let lib = Library(db: try NotesDb(path: dir.appendingPathComponent("a.db").path))
    let meta = try await lib.importPDF(heavyPdf(pages: 8))
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let bridge = CanvasBridge()
    let view = NoteCanvas(
      notebook: meta, db: lib.db, tool: .eraser, pens: [],
      settings: CanvasSettings(paper: PaperSpec(style: .BLANK, dark: false), fingerDraws: nil, smartUndo: true, between: false),
      bridge: bridge, eraser: EraserSettings(), onUndoState: { _, _ in }, onPageCount: { _ in }, command: .constant(nil))
    window = UIWindow(windowScene: scene)
    window.windowLevel = .alert
    window.rootViewController = UIHostingController(rootView: view.ignoresSafeArea())
    window.isHidden = false
    try await Task.sleep(for: .seconds(4))
    let c = try XCTUnwrap(bridge.coordinator)
    let canvas = try XCTUnwrap(c.canvas)
    _ = try picture("0-open")
    for zoom in [1.0, 3.0] as [CGFloat] {
      canvas.zoomScale = zoom
      canvas.contentOffset = CGPoint(x: 200 * zoom, y: 300 * zoom)
      try await Task.sleep(for: .seconds(4))
      let rest = try drawn(picture("\(Int(zoom))x-rest"))
      // Flicked through the pages: a screen every frame or two, pictured now and then.
      var least = 100
      let step = canvas.bounds.height * 0.25
      var slowest = 0.0
      for k in 1...40 {
        let t0 = CACurrentMediaTime()
        canvas.contentOffset.y += step
        slowest = max(slowest, CACurrentMediaTime() - t0)
        try await Task.sleep(for: .milliseconds(25))
        if k % 8 == 0 { least = min(least, try drawn(picture("\(Int(zoom))x-flick\(k)"))) }
      }
      for ms in [100, 400, 1000, 2500] {
        try await Task.sleep(for: .milliseconds(ms == 100 ? 100 : ms / 2))
        _ = try picture("\(Int(zoom))x-after\(ms)")
      }
      print("PDF \(Int(zoom))x: drawn at rest \(rest)%, least while flicking \(least)%, slowest step \(Int(slowest * 1000)) ms")
      XCTAssertGreaterThan(least, rest * 3 / 4, "never white while moving")
    }
  }
}
