import ImageIO
import PDFKit
import TaliCore
import UIKit

/// An imported PDF's page, drawn from the PDF kept beside its picture (Android's `SharpPdf`). The
/// picture's name says which PDF and page it is: `pdf-<pdf>-p<page>-<uuid>.jpg`.
///
/// On screen nothing ever waits for the PDF (3 Dec 2026): reading a page takes up to a second, one page
/// at a time, and zoomed in past 110% every tile read the whole page again, so scrolling showed white.
/// Tiles draw the best picture of the page there is now, at first the one made on import; sharper ones
/// follow in the background (`PdfSharpener`).
final class SharpPage: @unchecked Sendable {
  enum Way: Sendable {
    /// Its own lines, every time: PDF export, page pictures, the part of it on screen zoomed in.
    case lines
    /// The best picture of the page at hand, at once (tiles).
    case picture
  }

  private let page: PDFPage
  /// The PDF's id (`pdf-<id>.pdf`).
  private let pdf: String
  /// Which PDF and page it is, for the pictures kept of it.
  let name: String
  /// The page's picture made on import, in the images folder.
  private let file: String

  /// PDFKit isn't safe to draw from several threads at once.
  private static let lock = NSLock()
  private static let pagesLock = NSLock()
  nonisolated(unsafe) private static var docs: [String: PDFDocument] = [:]
  nonisolated(unsafe) private static var known: [String: SharpPage] = [:]
  /// Pages drawn from the PDF as pictures, by page and size; and each page's latest one. The least
  /// recently used go first, and all of them when memory runs short.
  nonisolated(unsafe) private static let pictures = cache(megabytes: 176)
  /// The pictures made on import, unpacked.
  nonisolated(unsafe) private static let imported = cache(megabytes: 96)
  private static let importedLock = NSLock()
  private static let latestLock = NSLock()
  nonisolated(unsafe) private static var latest: [String: NSString] = [:]
  /// A page's picture is never bigger than this many pixels (an A4 page at twice the screen's sharpness).
  private static let mostPixels: CGFloat = 12_000_000

  private static func cache(megabytes: Int) -> NSCache<NSString, CGImage> {
    let c = NSCache<NSString, CGImage>()
    c.totalCostLimit = megabytes << 20
    return c
  }

  private init(_ page: PDFPage, pdf: String, name: String, file: String) {
    self.page = page
    self.pdf = pdf
    self.name = name
    self.file = file
  }

  /// The page a picture item shows, when it's an imported PDF page whose PDF is here and can be read
  /// (one that crashed iOS's PDF reader is shown from its pictures only, see `PdfGuard`).
  static func of(_ row: ItemRow) -> (id: String, rect: CGRect, page: SharpPage)? {
    guard let p = PictureRow(row), p.crop == nil, let (id, index) = p.pdfSource, p.rect.width > 0, p.rect.height > 0 else { return nil }
    if PdfGuard.isBad(id) { return nil }
    pagesLock.lock()
    defer { pagesLock.unlock() }
    if let had = known[p.file] { return (row.id, CGRect(p.rect), had) }
    lock.lock()
    defer { lock.unlock() }
    let doc: PDFDocument
    if let d = docs[id] {
      doc = d
    } else {
      guard let d = PDFDocument(url: AppFiles.folders.images.appendingPathComponent("pdf-\(id).pdf")) else { return nil }
      docs[id] = d
      doc = d
    }
    guard let page = doc.page(at: index) else { return nil }
    let sharp = SharpPage(page, pdf: id, name: "\(id)#\(index)", file: p.file)
    known[p.file] = sharp
    return (row.id, CGRect(p.rect), sharp)
  }

  // MARK: Pictures of it

  /// How many pixels a unit of the page has in the picture made on import (see `Library.renderPDF`).
  static func importedScale(_ rect: CGRect) -> CGFloat {
    min(Library.pdfRenderWidth / rect.width, Library.pdfRenderMaxSide / max(rect.width, rect.height))
  }

  /// The sharpest the whole page is drawn for tiles of [scale] (pixels a unit).
  static func pictureScale(_ rect: CGRect, for scale: CGFloat) -> CGFloat {
    var s = scale
    while rect.width * s * rect.height * s > mostPixels { s /= 2.squareRoot() }
    return s
  }

  private func key(_ rect: CGRect, _ scale: CGFloat) -> NSString {
    let s = Self.pictureScale(rect, for: scale)
    return "\(name)@\(Int((rect.width * s).rounded()))" as NSString
  }

  /// Whether tiles of [scale] would be sharper with a picture drawn from the PDF, and there's none yet.
  func wantsPicture(_ rect: CGRect, for scale: CGFloat) -> Bool {
    Self.pictureScale(rect, for: scale) > Self.importedScale(rect) * 1.1 && Self.pictures.object(forKey: key(rect, scale)) == nil
  }

  /// Draws the whole page as a picture for tiles of [scale], and keeps it. Takes a while.
  func makePicture(_ rect: CGRect, for scale: CGFloat) {
    let key = key(rect, scale)
    let s = Self.pictureScale(rect, for: scale)
    let w = (rect.width * s).rounded(), h = (rect.height * s).rounded()
    guard w >= 1, h >= 1, let cg = Self.bitmap(Int(w), Int(h)) else { return }
    cg.translateBy(x: 0, y: h)
    cg.scaleBy(x: w / rect.width, y: -h / rect.height)
    draw(in: CGRect(origin: .zero, size: rect.size), cg)
    guard let image = cg.makeImage() else { return }
    Self.pictures.setObject(image, forKey: key, cost: Int(w * h) * 4)
    Self.latestLock.lock()
    Self.latest[name] = key
    Self.latestLock.unlock()
  }

  static func bitmap(_ w: Int, _ h: Int) -> CGContext? {
    // The screen's own order of colours, so putting it up needs no converting.
    CGContext(
      data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
  }

  private func importedPicture() -> CGImage? {
    let key = file as NSString
    if let hit = Self.imported.object(forKey: key) { return hit }
    Self.importedLock.lock()
    defer { Self.importedLock.unlock() }
    // Another tile of this page may have unpacked it while this one waited.
    if let hit = Self.imported.object(forKey: key) { return hit }
    guard let src = CGImageSourceCreateWithURL(AppFiles.folders.images.appendingPathComponent(file) as CFURL, nil),
      let packed = CGImageSourceCreateImageAtIndex(src, 0, nil), let cg = Self.bitmap(packed.width, packed.height)
    else { return nil }
    cg.draw(packed, in: CGRect(x: 0, y: 0, width: packed.width, height: packed.height))
    guard let image = cg.makeImage() else { return nil }
    Self.imported.setObject(image, forKey: key, cost: image.width * image.height * 4)
    return image
  }

  /// A small copy of the page, quick to unpack: what shows before its tiles do (`PdfUnderlay`).
  func small() -> CGImage? {
    guard let src = CGImageSourceCreateWithURL(AppFiles.folders.images.appendingPathComponent(file) as CFURL, nil) else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(src, 0, [
      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 600,
      kCGImageSourceShouldCacheImmediately: true,
    ] as CFDictionary)
  }

  /// The best picture of the page there is now for drawing at [scale] pixels a unit.
  private func atHand(_ rect: CGRect, _ scale: CGFloat) -> CGImage? {
    if scale > Self.importedScale(rect) * 1.1 {
      if let exact = Self.pictures.object(forKey: key(rect, scale)) { return exact }
      Self.latestLock.lock()
      let last = Self.latest[name]
      Self.latestLock.unlock()
      if let image = last.flatMap({ Self.pictures.object(forKey: $0) }), CGFloat(image.width) > rect.width * Self.importedScale(rect) { return image }
    }
    return importedPicture()
  }

  /// Draws the page filling [rect] (world units, y down) on white.
  func draw(in rect: CGRect, _ cg: CGContext, _ way: Way = .lines) {
    let t = cg.ctm
    if way == .picture, let image = atHand(rect, (t.a * t.a + t.b * t.b).squareRoot()) {
      cg.saveGState()
      cg.translateBy(x: rect.minX, y: rect.maxY)
      cg.scaleBy(x: 1, y: -1)
      cg.interpolationQuality = .high
      cg.draw(image, in: CGRect(origin: .zero, size: rect.size))
      cg.restoreGState()
      return
    }
    Self.lock.lock()
    defer { Self.lock.unlock() }
    let box = page.bounds(for: .mediaBox)
    let turned = page.rotation % 180 != 0
    let w = turned ? box.height : box.width
    guard w > 0 else { return }
    cg.saveGState()
    cg.setFillColor(UIColor.white.cgColor)
    cg.fill(rect)
    cg.clip(to: rect)
    let s = rect.width / w
    cg.translateBy(x: rect.minX, y: rect.maxY)
    cg.scaleBy(x: s, y: -s)
    PdfGuard.reading(pdf) { page.draw(with: .mediaBox, to: cg) }
    cg.restoreGState()
  }
}
