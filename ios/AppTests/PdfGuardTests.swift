import TaliCore
import XCTest

@testable import TalisNotes

/// A PDF that crashes iOS's PDF reader is read only once (9 Dec 2026: one closed the app at every
/// backup). The crash itself can't be made in a test, so these leave the note a crash would leave.
final class PdfGuardTests: XCTestCase {
  private let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("PdfReading", isDirectory: true)

  override func setUp() {
    PdfGuard.collectLastRun(crashed: false)
    PdfGuard.forget()
  }

  private func notes() -> [URL] { (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] }

  func testTheNoteIsThereOnlyWhileReading() {
    let pdf = UUID().uuidString.lowercased()
    var during = 0
    PdfGuard.reading(pdf) { during = notes().count }
    XCTAssertEqual(during, 1)
    XCTAssertEqual(notes().count, 0)
    XCTAssertFalse(PdfGuard.isBad(pdf))
  }

  func testAPdfReadWhenTheAppCrashedIsNeverReadAgain() throws {
    let pdf = UUID().uuidString.lowercased()
    // What a crash in the middle leaves: the note, never taken away.
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data("\(pdf)\npage".utf8).write(to: folder.appendingPathComponent("\(pdf).x"))
    PdfGuard.collectLastRun(crashed: true)
    XCTAssertTrue(PdfGuard.isBad(pdf))
    XCTAssertEqual(PdfGuard.found, PdfGuard.Found(pdf: pdf, adding: nil))
    XCTAssertEqual(notes().count, 0)
    // Its page is shown from its picture: no page from the PDF.
    let row = PictureRow(id: "p", z: 0, file: PictureRow.pdfPageFile(pdf: pdf, page: 0, unique: UUID().uuidString.lowercased()), rect: Rect(0, 0, 100, 140)).itemRow
    XCTAssertNil(SharpPage.of(row))
  }

  func testAQuietEndBlamesNoPdf() throws {
    let pdf = UUID().uuidString.lowercased()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data("\(pdf)\nadding\nSlides.pdf".utf8).write(to: folder.appendingPathComponent("\(pdf).x"))
    PdfGuard.collectLastRun(crashed: false)
    XCTAssertFalse(PdfGuard.isBad(pdf))
    XCTAssertNil(PdfGuard.found)
    XCTAssertEqual(notes().count, 0)
  }

  func testAPdfThatCrashedWhileBeingAddedIsNamed() throws {
    let pdf = UUID().uuidString.lowercased()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data("\(pdf)\nadding\nLecture 3.pdf".utf8).write(to: folder.appendingPathComponent("\(pdf).x"))
    PdfGuard.collectLastRun(crashed: true)
    XCTAssertEqual(PdfGuard.found, PdfGuard.Found(pdf: pdf, adding: "Lecture 3.pdf"))
  }
}
