import PDFKit
import SwiftUI
import TaliCore
import XCTest

@testable import TalisNotes

/// Export PDF's choices: Best is never smaller than Balanced, nor Balanced than Light (3 Dec 2026: a
/// nearly empty file came out smallest at Best), and all three look alike.
@MainActor
final class ExportSizeTests: XCTestCase {
  private var window: UIWindow!
  private var lib: Library!

  override func setUp() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("export-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    lib = Library(db: try NotesDb(path: dir.appendingPathComponent("a.db").path))
  }

  override func tearDown() async throws {
    window?.isHidden = true
    window = nil
  }

  /// A grainy photo, so it packs as a real one does.
  private func photo(_ w: Int, _ h: Int, seed: Int) throws -> UIImage {
    let cg = try XCTUnwrap(FillPicture.bitmap(w, h))
    let b = try XCTUnwrap(cg.data).bindMemory(to: UInt8.self, capacity: w * h * 4)
    var r = UInt32(truncatingIfNeeded: seed &* 7919 + 1)
    for y in 0..<h {
      for x in 0..<w {
        r = r &* 1_664_525 &+ 1_013_904_223
        let grain = Int(r >> 28)
        let i = (y * w + x) * 4
        b[i] = UInt8(min(x * 200 / w + 30 + grain, 255))
        b[i + 1] = UInt8(min(y * 200 / h + 30 + grain, 255))
        b[i + 2] = UInt8(min((x / 90 + y / 70 + seed) % 2 * 120 + 60 + grain, 255))
        b[i + 3] = 255
      }
    }
    return UIImage(cgImage: try XCTUnwrap(cg.makeImage()))
  }

  private func pdf(pages: Int, _ draw: (Int, CGRect) throws -> Void) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("in-\(UUID().uuidString).pdf")
    let page = CGRect(x: 0, y: 0, width: 595, height: 842)
    var failed: Error?
    try UIGraphicsPDFRenderer(bounds: page).writePDF(to: url) { ctx in
      for i in 0..<pages {
        ctx.beginPage()
        do { try draw(i, page) } catch { failed = error }
      }
    }
    if let failed { throw failed }
    return url
  }

  private func words(_ lines: Int, page: Int) {
    for k in 0..<lines {
      ("\(page + 1).\(k + 1) The moment of inertia of the whole section about its axis" as NSString)
        .draw(at: CGPoint(x: 50, y: 50 + CGFloat(k) * 18), withAttributes: [.font: UIFont.systemFont(ofSize: 13)])
    }
  }

  private func stroke(_ id: String, _ y: Float, _ z: Int64) -> ItemRow {
    let points = (0...80).map { InkInput(x: 100 + Float($0) * 10, y: y + 40 * sin(Float($0) / 5), t: Float($0) * 0.004, pressure: 0.5) }
    return InkStroke(id: id, z: z, pen: .FINELINER, color: Int32(bitPattern: 0xFF20_4080), size: 3, inputs: InkInputs(points: points)).row
  }

  private func note(pages: Int = 1) throws -> NotebookMeta {
    let meta = NotebookMeta(id: newId(), title: "n", created: 0, updated: 0, cover: 0xFFB0_A0FF, paper: .GRID, pages: pages)
    try lib.db.insert(meta)
    return meta
  }

  private func picture(_ rendered: Data) throws -> (image: UIImage, pages: Int) {
    let doc = try XCTUnwrap(PDFDocument(data: rendered))
    return (try XCTUnwrap(doc.page(at: 0)).thumbnail(of: CGSize(width: 300, height: 424), for: .mediaBox), doc.pageCount)
  }

  private func bytes(_ i: UIImage) throws -> [UInt8] {
    let cg = try XCTUnwrap(FillPicture.bitmap(100, 140))
    cg.setFillColor(UIColor.white.cgColor)
    cg.fill(CGRect(x: 0, y: 0, width: 100, height: 140))
    cg.interpolationQuality = .high
    cg.draw(try XCTUnwrap(i.cgImage), in: CGRect(x: 0, y: 0, width: 100, height: 140))
    return Array(UnsafeRawBufferPointer(start: cg.data, count: 100 * 140 * 4))
  }

  @discardableResult
  private func check(_ name: String, _ meta: NotebookMeta, paper: PaperStyle = .BLANK) async throws -> [Int] {
    let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let bridge = CanvasBridge()
    let view = NoteCanvas(
      notebook: meta, db: lib.db, tool: .eraser, pens: [],
      settings: CanvasSettings(paper: PaperSpec(style: paper, dark: false), fingerDraws: nil, smartUndo: true, between: false),
      bridge: bridge, eraser: EraserSettings(), onUndoState: { _, _ in }, onPageCount: { _ in }, command: .constant(nil))
    window = UIWindow(windowScene: scene)
    window.rootViewController = UIHostingController(rootView: view.ignoresSafeArea())
    window.isHidden = false
    try await Task.sleep(for: .seconds(2))
    let source = try XCTUnwrap(bridge.exportSource)
    var sizes: [Int] = [], looks: [[UInt8]] = []
    for q in PdfQuality.allCases {
      let t = CACurrentMediaTime()
      let data = await Task.detached { source.pdf(.a4Pages, q) }.value
      let ms = Int((CACurrentMediaTime() - t) * 1000)
      let (image, pages) = try picture(data)
      XCTAssertEqual(pages, meta.pages, "\(name) \(q): every page is there")
      sizes.append(data.count)
      looks.append(try bytes(image))
      let off = zip(looks[0], looks[looks.count - 1]).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
      let average = Double(off) / Double(looks[0].count)
      XCTAssertLessThan(average, 4, "\(name) \(q): looks like Best")
      print("EXPORT \(name) \(q): \(data.count) bytes, \(ms) ms, differs from Best by \(average)")
      if let dir = ProcessInfo.processInfo.environment["SHOT_DIR"] {
        try image.pngData()?.write(to: URL(fileURLWithPath: dir).appendingPathComponent("export-\(name)-\(q).png"))
      }
    }
    // A few bytes (the file's date and id) may go either way.
    XCTAssertLessThanOrEqual(sizes[1], sizes[0] + 300, "\(name): Balanced is no bigger than Best")
    XCTAssertLessThanOrEqual(sizes[2], sizes[1] + 300, "\(name): Light is no bigger than Balanced")
    return sizes
  }

  func testWritingOnly() async throws {
    let n = try note()
    for k in 0..<3 { try lib.db.put(stroke("w\(k)", 200 + Float(k) * 150, Int64(k)), in: n.id) }
    try await check("writing", n, paper: .GRID)
  }

  /// The owner's: an imported PDF with next to nothing on it.
  func testNearlyEmptyPdf() async throws {
    let n = try await lib.importPDF(pdf(pages: 1) { i, _ in words(2, page: i) })
    try lib.db.put(stroke("w", 600, 50), in: n.id)
    try await check("small", n)
  }

  func testTextPdfWithPhotos() async throws {
    let n = try await lib.importPDF(pdf(pages: 10) { i, _ in words(40, page: i) })
    for k in 0..<3 {
      let data = try XCTUnwrap(photo(2400, 1600, seed: k).jpegData(compressionQuality: 0.95))
      let file = try XCTUnwrap(Library.savePicture(try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil)))).file
      let top = Pages.portrait.rect(k).top + 1100
      try lib.db.put(PictureRow(id: "p\(k)", z: 60 + Int64(k), file: file, rect: Rect(200, top, 1100, top + 600)).itemRow, in: n.id)
    }
    let s = try await check("medium", n)
    XCTAssertLessThan(s[2], s[0] / 2, "photos get much lighter")
  }

  func testScannedPdf() async throws {
    let n = try await lib.importPDF(pdf(pages: 12) { i, page in
      let jpeg = try XCTUnwrap(photo(1650, 2340, seed: i).jpegData(compressionQuality: 0.85))
      try XCTUnwrap(UIImage(data: jpeg)).draw(in: page)
    })
    let s = try await check("large", n)
    XCTAssertLessThan(s[1], s[0] * 3 / 4)
    XCTAssertLessThan(s[2], s[1] * 3 / 4)
  }

  /// A PowerPoint presentation, opened as slides.
  func testSlides() async throws {
    let n = try await lib.importSlides(XCTUnwrap(Library.sampleDeck()))
    try lib.db.put(stroke("w", 300, 50), in: n.id)
    try await check("slides", n)
  }

  /// Pictures of their own: photos, and a see-through PNG.
  func testPictures() async throws {
    let photos = try (0..<3).map { try XCTUnwrap(photo(3000, 2000, seed: $0).jpegData(compressionQuality: 0.95)) }
    let imported = await lib.importPictures(data: photos)
    let s = try await check("pictures", XCTUnwrap(imported))
    XCTAssertLessThan(s[1], s[0] * 3 / 4)
    XCTAssertLessThan(s[2], s[1] * 3 / 4)

    let drawing = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 400)).image { _ in
      UIColor.systemBlue.setFill()
      UIBezierPath(ovalIn: CGRect(x: 60, y: 60, width: 480, height: 280)).fill()
    }
    let file = "\(newId()).png"
    try XCTUnwrap(drawing.pngData()).write(to: AppFiles.folders.images.appendingPathComponent(file))
    let n = try note()
    try lib.db.put(PictureRow(id: "see-through", z: 1, file: file, rect: Rect(200, 300, 1100, 900)).itemRow, in: n.id)
    try await check("png", n, paper: .GRID)
  }

  /// An ordinary notebook: writing, highlighter, a shape, typed text and a filled area (a small picture).
  func testNotebook() async throws {
    let n = try note(pages: 2)
    let side = 500
    let cg = try XCTUnwrap(FillPicture.bitmap(side, side))
    let colour = Int32(bitPattern: 0xB0E0_4040)
    cg.setFillColor(UIColor(argb: colour).cgColor)
    cg.fillEllipse(in: CGRect(x: 0, y: 0, width: side, height: side))
    let file = FillRow.fileName(colour: colour, unique: UUID().uuidString.lowercased())
    XCTAssertTrue(FillPicture.write(try XCTUnwrap(cg.makeImage()), to: file))
    try lib.db.put(FillRow(id: "f", z: 1, file: file, rect: Rect(150, 900, 950, 1700), walls: []).row, in: n.id)
    for k in 0..<12 { try lib.db.put(stroke("w\(k)", 150 + Float(k) * 60, 10 + Int64(k)), in: n.id) }
    let marks = InkInputs(points: (0...40).map { InkInput(x: 100 + Float($0) * 20, y: 300, t: Float($0) * 0.004, pressure: 0.5) })
    try lib.db.put(InkStroke(id: "h", z: 5, pen: .HIGHLIGHTER, color: Int32(bitPattern: 0x66FF_E040), size: 30, inputs: marks).row, in: n.id)
    try lib.db.put(
      ShapeRow(id: "s", geometry: .poly(points: [Pt(300, 1000), Pt(1100, 1000), Pt(1100, 1300), Pt(300, 1300)], closed: true), pen: "FINELINER", color: colour, size: 4, fill: nil).itemRow,
      in: n.id)
    try lib.db.put(TextRow(id: "t", z: 60, text: "Moment of inertia", x: 200, y: 1400, width: 460, fontSize: 34, color: Int32(bitPattern: 0xFF70_2090)).row(textHeight: 50), in: n.id)
    try await check("notebook", n, paper: .GRID)
  }
}
