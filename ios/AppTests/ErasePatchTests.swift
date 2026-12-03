import PencilKit
import SwiftUI
import TaliCore
import XCTest

@testable import TalisNotes

/// What the eraser takes is covered by a patch in the same frame, until the page's own pictures show
/// it gone (ErasePatch.swift). The patch must look exactly as the page will: whatever crossed what
/// went (fills, highlights, writing, shapes, text) neither gapped nor darker. Each test erases on a
/// real canvas, pictures the screen straight away, then again once the page is drawn, and compares.
@MainActor
final class ErasePatchTests: XCTestCase {
  private var window: UIWindow!
  private var c: NoteCanvas.Coordinator!
  private var db: NotesDb!

  private func argb(_ v: UInt32) -> Int32 { Int32(bitPattern: v) }

  private func ink(_ id: String, _ z: Int64, pen: PenType = .FINELINER, _ color: UInt32, _ size: Float, _ path: (Float) -> Pt) -> InkStroke {
    let n = 160
    let points = (0...n).map { i -> InkInput in
      let p = path(Float(i) / Float(n))
      return InkInput(x: p.x, y: p.y, t: Float(i) * 0.004, pressure: 0.5)
    }
    return InkStroke(id: id, z: z, pen: pen, color: argb(color), size: size, inputs: InkInputs(points: points))
  }

  /// The long line that's erased: across everything.
  private var across: InkStroke {
    ink("across", 100, 0xFF00_0000, 3) { t in Pt(60 + 1150 * t, 250 + 420 * t + 90 * sin(t * 6)) }
  }

  private func open(dark: Bool, eraser: EraserSettings = EraserSettings(), _ items: [ItemRow]) async throws {
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    db = try NotesDb(path: FileManager.default.temporaryDirectory.appendingPathComponent("erase-\(UUID().uuidString).db").path)
    let meta = NotebookMeta(id: "n", title: "n", created: 0, updated: 0, cover: 0xFFB0_A0FF, paper: .LINES, pages: 2, dark: dark)
    try db.insert(meta)
    for i in items { try db.put(i, in: "n") }
    let bridge = CanvasBridge()
    let view = NoteCanvas(
      notebook: meta, db: db, tool: .eraser, pens: [],
      settings: CanvasSettings(paper: PaperSpec(style: .LINES, dark: dark), fingerDraws: nil, smartUndo: true, between: false),
      bridge: bridge, eraser: eraser, onUndoState: { _, _ in }, onPageCount: { _ in }, command: .constant(nil))
    window = UIWindow(windowScene: scene)
    window.windowLevel = .alert
    window.rootViewController = UIHostingController(rootView: view.ignoresSafeArea())
    window.isHidden = false
    try await Task.sleep(for: .seconds(4))
    c = try XCTUnwrap(bridge.coordinator)
    XCTAssertEqual(c.fills.count, items.filter { FillRow($0) != nil }.count, "the fills are in")
  }

  override func tearDown() async throws {
    window?.isHidden = true
    window = nil
    c = nil
  }

  /// A round fill, as the fill tool saves one.
  private func fill(_ id: String, _ z: Int64, _ color: UInt32, _ r: Rect) throws -> ItemRow {
    let side = 500
    let cg = try XCTUnwrap(FillPicture.bitmap(side, side))
    cg.setFillColor(UIColor(argb: argb(color)).cgColor)
    cg.fillEllipse(in: CGRect(x: 0, y: 0, width: side, height: side))
    let file = FillRow.fileName(colour: argb(color), unique: UUID().uuidString.lowercased())
    XCTAssertTrue(FillPicture.write(try XCTUnwrap(cg.makeImage()), to: file))
    return FillRow(id: id, z: z, file: file, rect: r, walls: []).row
  }

  /// The owner's page of 3 Dec 2026: fills, highlights and writing all over each other.
  private func busyPage() throws -> [ItemRow] {
    var out = [try fill("f1", 1, 0xB0E0_4040, Rect(180, 180, 560, 560)), try fill("f2", 2, 0x8040_90E0, Rect(480, 300, 900, 720))]
    for k in 0..<6 {
      let f = Float(k)
      out.append(ink("h\(k)", 10 + Int64(k), pen: .HIGHLIGHTER, 0x66FF_60A0, 24) { t in Pt(140 + 170 * f + 260 * t, 160 + 640 * t) }.row)
    }
    for k in 0..<14 {
      let f = Float(k)
      out.append(ink("w\(k)", 30 + Int64(k), 0xFF20_4080, 3) { t in Pt(100 + 70 * f + 220 * t, 480 + 300 * sin(t * 7 + f)) }.row)
    }
    var box = ShapeRow(id: "s1", geometry: .poly(points: [Pt(300, 300), Pt(700, 300), Pt(700, 620), Pt(300, 620)], closed: true), pen: "FINELINER", color: argb(0xFF20_8040), size: 4, fill: argb(0x4020_C060))
    box.z = 50
    out.append(box.itemRow)
    let text = TextRow(id: "t1", z: 60, text: "Moment of inertia of the whole section", x: 560, y: 400, width: 460, fontSize: 34, color: argb(0xFF70_2090))
    out.append(text.row(textHeight: 50))
    out.append(ink("h9", 70, pen: .HIGHLIGHTER, 0x66FF_E040, 30) { t in Pt(540 + 500 * t, 425) }.row)
    return out
  }

  private func picture(_ name: String) -> UIImage {
    let f = UIGraphicsImageRendererFormat()
    f.scale = 2
    let image = UIGraphicsImageRenderer(bounds: window.bounds, format: f).image { _ in
      window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
    }
    if let dir = ProcessInfo.processInfo.environment["SHOT_DIR"] {
      try? image.pngData()?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("erase-\(name).png"))
    }
    return image
  }

  /// How many pixels differ by more than [by] in some colour.
  private func differing(_ a: UIImage, _ b: UIImage, by: Int = 24) throws -> Int {
    func bytes(_ i: UIImage) throws -> [UInt8] {
      let g = try XCTUnwrap(i.cgImage)
      let cg = try XCTUnwrap(FillPicture.bitmap(g.width, g.height))
      cg.draw(g, in: CGRect(x: 0, y: 0, width: g.width, height: g.height))
      return Array(UnsafeRawBufferPointer(start: cg.data, count: g.width * g.height * 4))
    }
    let x = try bytes(a), y = try bytes(b)
    guard x.count == y.count else { return .max }
    var n = 0
    for i in stride(from: 0, to: x.count, by: 4) where (0..<3).contains(where: { abs(Int(x[i + $0]) - Int(y[i + $0])) > by }) { n += 1 }
    return n
  }

  /// Sweeps the eraser from [a] to [b] and compares the patched screen with the page drawn again.
  private func sweep(_ name: String, from a: Pt, to b: Pt, steps: Int = 1, erases: [String]) async throws {
    let canvas = try XCTUnwrap(c.canvas)
    let before = picture("\(name)-1-before")
    c.pages?.tiles.onScreenOnly = true
    c.erasing.sweep = EraserSweep(
      before: c.pageState, last: a,
      ink: zip(canvas.drawing.strokes, c.stored).map { EraserSweep.Ink(pk: $0, stroke: $1.stroke, box: $1.stroke.bounds) })
    let t0 = CACurrentMediaTime()
    var longest = 0.0
    for k in 1...steps {
      let s0 = CACurrentMediaTime()
      c.erase(to: a + (b - a) * (Float(k) / Float(steps)))
      let s1 = CACurrentMediaTime()
      c.showErased()
      let s2 = CACurrentMediaTime()
      longest = max(longest, s2 - s0)
      if steps == 1 { print("ERASE \(name): erase \(Int((s1 - s0) * 1000)) ms, show \(Int((s2 - s1) * 1000)) ms") }
    }
    let t1 = CACurrentMediaTime()
    let patched = picture("\(name)-2-patched")
    let t2 = CACurrentMediaTime()
    c.eraseEnded(false)
    let t3 = CACurrentMediaTime()
    try await Task.sleep(for: .seconds(4))
    let settled = picture("\(name)-3-settled")
    let left = Set(c.pageItems.map(\.id))
    for id in erases { XCTAssertFalse(left.contains(id), "\(id) is erased") }
    let off = try differing(patched, settled), changed = try differing(before, settled)
    print("ERASE \(name): main thread \(Int((t1 - t0) * 1000)) ms (longest step \(Int(longest * 1000))), first picture \(Int((t2 - t1) * 1000)) ms, lifting \(Int((t3 - t2) * 1000)) ms, patch differs in \(off) pixels of \(changed) changed")
    XCTAssertGreaterThan(changed, 500, "something went")
    // Edges are smoothed a little differently: a few pixels along the lines.
    XCTAssertLessThan(off, max(changed / 10, 3000), "the patch looks as the page does once it's drawn")
  }

  func testLineAcrossFillsAndHighlights() async throws {
    try await open(dark: false, try busyPage() + [across.row])
    let end = across.inputs.points.last!
    try await sweep("line", from: Pt(end.x - 20, end.y - 40), to: Pt(end.x - 20, end.y + 40), erases: ["across"])
  }

  func testLineAcrossOnDarkPaper() async throws {
    try await open(dark: true, try busyPage() + [across.row])
    let end = across.inputs.points.last!
    try await sweep("dark", from: Pt(end.x - 20, end.y - 40), to: Pt(end.x - 20, end.y + 40), erases: ["across"])
  }

  func testHighlightAcrossHighlights() async throws {
    let mark = ink("mark", 5, pen: .HIGHLIGHTER, 0x6640_E0A0, 26) { t in Pt(60 + 1150 * t, 640 - 200 * t) }
    try await open(dark: false, try busyPage() + [mark.row])
    try await sweep("highlight", from: Pt(70, 600), to: Pt(70, 680), erases: ["mark"])
  }

  func testLineOnPlainPaper() async throws {
    try await open(dark: false, [across.row])
    let end = across.inputs.points.last!
    try await sweep("plain", from: Pt(end.x - 20, end.y - 40), to: Pt(end.x - 20, end.y + 40), erases: ["across"])
  }

  /// The precise eraser takes a piece out of a line over a fill; the rest of it stays whole.
  func testPreciseEraser() async throws {
    try await open(dark: false, eraser: EraserSettings(precise: true, affects: PenFilter(), fills: false), try busyPage() + [across.row])
    let mid = across.inputs.points[70]
    try await sweep("precise", from: Pt(mid.x, mid.y - 30), to: Pt(mid.x, mid.y + 30), erases: ["across"])
  }

  /// A see-through fill taken whole, with a highlight and writing over it.
  func testFillUnderAHighlight() async throws {
    let mark = ink("mark", 5, pen: .HIGHLIGHTER, 0x66FF_E040, 26) { t in Pt(200 + 700 * t, 420) }
    let line = ink("line", 6, 0xFF20_4080, 3) { t in Pt(300 + 400 * t, 600 - 300 * t) }
    let under = try fill("f2", 2, 0x8040_90E0, Rect(520, 330, 900, 700))
    try await open(dark: false, [try fill("f1", 1, 0xB0E0_4040, Rect(260, 260, 640, 640)), under, mark.row, line.row])
    try await sweep("fill", from: Pt(400, 320), to: Pt(405, 320), erases: ["f1"])
  }

  /// A line running off the page's side, crossing a highlight that does too: nothing shows on the desk.
  func testLineOffThePage() async throws {
    let mark = ink("mark", 5, pen: .HIGHLIGHTER, 0x66FF_E040, 26) { t in Pt(900 + 600 * t, 500) }
    let off = ink("off", 6, 0xFF00_0000, 4) { t in Pt(800 + 700 * t, 400 + 200 * t) }
    try await open(dark: false, [mark.row, off.row])
    try await sweep("edge", from: Pt(810, 380), to: Pt(810, 430), erases: ["off"])
  }

  /// One quick sweep through many strokes.
  func testSweepThroughMany() async throws {
    try await open(dark: false, try busyPage())
    try await sweep("many", from: Pt(80, 700), to: Pt(1250, 720), steps: 20, erases: ["w3", "w8"])
  }
}
