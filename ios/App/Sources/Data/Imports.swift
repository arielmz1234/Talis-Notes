import PDFKit
import PencilKit
import TaliCore
import UIKit

/// PDFs and pictures added from the library's + (Android's `Imports` and `NotesRepository.importPdf`):
/// each becomes an item of its own straight away, its pages the shape of its first page or picture,
/// each page a picture filling it (a PDF page's picture named `pdf-<pdf>-p<page>-<uuid>.jpg`, the PDF
/// kept beside them as `pdf-<pdf>.pdf`, so it can be drawn sharp later and backups keep the link),
/// with its library preview drawn.
@MainActor
extension Library {
  /// About 190 dpi for an A4 page; long sides capped so each page stays light (Android's numbers).
  nonisolated static let pdfRenderWidth: CGFloat = 1600
  nonisolated static let pdfRenderMaxSide: CGFloat = 2400
  static let maxPdfPages = 300

  struct ImportedPage {
    var file: String
    var width: CGFloat
    var height: CGFloat
  }

  enum ImportError: Error {
    case message(String)
  }

  /// A PDF from her files, named after the file. Throws with a message she can read.
  @discardableResult
  func importPDF(_ url: URL, folder: String? = nil, draft: Bool = false, progress: (Int, Int) -> Void = { _, _ in }) async throws -> NotebookMeta {
    let pages = try await renderPDF(url, progress: progress)
    let title = url.deletingPathExtension().lastPathComponent
    return build(kind: .pdf, title: title.isEmpty ? "PDF" : title, pages: pages, folder: folder, draft: draft)
  }

  /// A PDF's pages as pictures in the images folder, the PDF kept beside them so they draw sharp;
  /// [progress] hears (pages done, pages in all). Throws with a message she can read.
  func renderPDF(_ url: URL, progress: (Int, Int) -> Void = { _, _ in }) async throws -> [ImportedPage] {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    guard let doc = PDFDocument(url: url) else { throw ImportError.message(L("that_file_isn_t_a_pdf")) }
    if doc.isLocked { throw ImportError.message(L("this_pdf_is_password_protected_remove")) }
    let count = min(doc.pageCount, Self.maxPdfPages)
    if count == 0 { throw ImportError.message(L("that_pdf_has_no_pages")) }
    let images = AppFiles.folders.images
    let pdfId = newId()
    let kept = (try? FileManager.default.copyItem(at: url, to: images.appendingPathComponent("pdf-\(pdfId).pdf"))) != nil
    var pages: [ImportedPage] = []
    for i in 0..<count {
      guard let page = doc.page(at: i) else { continue }
      let box = page.bounds(for: .mediaBox)
      let turned = page.rotation % 180 != 0
      let w = turned ? box.height : box.width, h = turned ? box.width : box.height
      guard w > 0, h > 0 else { continue }
      let scale = min(Self.pdfRenderWidth / w, Self.pdfRenderMaxSide / max(w, h))
      let size = CGSize(width: max((w * scale).rounded(), 1), height: max((h * scale).rounded(), 1))
      let picture = PdfGuard.reading(pdfId, adding: url.lastPathComponent) { page.thumbnail(of: size, for: .mediaBox) }
      let name = kept ? PictureRow.pdfPageFile(pdf: pdfId, page: i, unique: newId()) : "\(newId()).jpg"
      guard let jpeg = Self.onWhite(picture).jpegData(compressionQuality: 0.88) else { continue }
      try? jpeg.write(to: images.appendingPathComponent(name))
      pages.append(ImportedPage(file: name, width: w, height: h))
      progress(i + 1, count)
      await Task.yield()
    }
    if pages.isEmpty { throw ImportError.message(L("that_pdf_has_no_pages")) }
    return pages
  }

  /// A PowerPoint presentation (Android's `Imports.slides`): each slide drawn by the app's own slide
  /// renderer (Slides/, the same rules as Android) into a page of a PDF, as vectors, then made into
  /// an item like an imported PDF (pictures of its pages, the PDF kept beside them for sharp zooming).
  @discardableResult
  func importSlides(_ url: URL, folder: String? = nil, draft: Bool = false, progress: @escaping (Int, Int) -> Void = { _, _ in }) async throws -> NotebookMeta {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    guard let data = try? Data(contentsOf: url) else { throw ImportError.message(L("couldn_t_open_that_file")) }
    // An old PowerPoint file (.ppt) or a password-protected one is not a zip at all.
    if data.count >= 2 && data[data.startIndex] == 0xD0 && data[data.startIndex + 1] == 0xCF { throw ImportError.message(L("old_or_locked_presentation")) }
    let pdf = FileManager.default.temporaryDirectory.appendingPathComponent("slides-\(newId()).pdf")
    defer { try? FileManager.default.removeItem(at: pdf) }
    let limit = Self.maxPdfPages
    let made: Int = try await Task.detached(priority: .userInitiated) {
      let deck: PPT.Deck
      do { deck = try PPT.read(data) } catch { return -1 }
      let slides = Array(deck.slides.prefix(limit))
      if slides.isEmpty { return 0 }
      let painter = SlidePainter(deck, pixelsPerPoint: 2.5)
      try UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: deck.width, height: deck.height)).writePDF(to: pdf) { ctx in
        for slide in slides {
          ctx.beginPage()
          painter.draw(ctx.cgContext, slide)
        }
      }
      return slides.count
    }.value
    if made < 0 { throw ImportError.message(L("that_file_isn_t_a_presentation")) }
    if made == 0 { throw ImportError.message(L("that_presentation_has_no_slides")) }
    let pages = try await renderPDF(pdf, progress: progress)
    let title = url.deletingPathExtension().lastPathComponent
    return build(kind: .slides, title: title.isEmpty ? English.slides : title, pages: pages, folder: folder, draft: draft)
  }

  /// Pictures picked together: one item, a picture on each page (Android's `Imports.pictures`).
  @discardableResult
  func importPictures(_ urls: [URL], folder: String? = nil, draft: Bool = false) async -> NotebookMeta? {
    var sources: [CGImageSource] = []
    for url in urls {
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      if let src = CGImageSourceCreateWithURL(url as CFURL, nil) { sources.append(src) }
    }
    return await importPictures(sources, folder: folder, draft: draft)
  }

  /// Photos from the photo picker (their data), as one Picture item.
  @discardableResult
  func importPictures(data: [Data], folder: String? = nil) async -> NotebookMeta? {
    await importPictures(data.compactMap { CGImageSourceCreateWithData($0 as CFData, nil) }, folder: folder)
  }

  private func importPictures(_ sources: [CGImageSource], folder: String?, draft: Bool = false) async -> NotebookMeta? {
    var pages: [ImportedPage] = []
    for src in sources {
      if let p = Self.savePicture(src) { pages.append(p) }
      await Task.yield()
    }
    guard !pages.isEmpty else { return nil }
    return build(kind: .picture, title: pages.count > 1 ? English.nPictures(pages.count) : English.picture, pages: pages, folder: folder, draft: draft)
  }

  /// A picture kept in the images folder as an upright JPEG, at most 2400 pixels on its long side.
  static func savePicture(_ src: CGImageSource) -> ImportedPage? {
    let opts: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: pdfRenderMaxSide,
      kCGImageSourceCreateThumbnailWithTransform: true,
    ]
    guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary), let jpeg = UIImage(cgImage: cg).jpegData(compressionQuality: 0.9) else { return nil }
    let name = "\(newId()).jpg"
    guard (try? jpeg.write(to: AppFiles.folders.images.appendingPathComponent(name))) != nil else { return nil }
    return ImportedPage(file: name, width: CGFloat(cg.width), height: CGFloat(cg.height))
  }

  /// A transparent PDF page on white, as Android renders it.
  private static func onWhite(_ image: UIImage) -> UIImage {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    return UIGraphicsImageRenderer(size: image.size, format: format).image { ctx in
      UIColor.white.setFill()
      ctx.fill(CGRect(origin: .zero, size: image.size))
      image.draw(at: .zero)
    }
  }

  /// The item itself: pages the shape of the first one, each picture filling its page (one of another
  /// shape sits in the middle), every picture a page of its own (`pdfPage`: the lasso never takes it).
  /// [draft]: opened from another app, just for looking until she saves it (kept out of the library;
  /// its name is only made unique when it's saved).
  private func build(kind: DocKind, title: String, pages: [ImportedPage], folder: String?, draft: Bool = false) -> NotebookMeta {
    let first = pages[0]
    let aspect = Float(first.width / first.height)
    let layout = Pages.of(landscape: aspect > 1, aspect: aspect)
    let now = nowMillis()
    let taken = notebooks.filter { $0.folderId == folder }.map(\.title)
    let meta = NotebookMeta(
      id: newId(), title: draft ? title : Names.numbered(title, taken: taken), created: now, updated: now, cover: 0xFF7A_4ED6, paper: .BLANK,
      folderId: draft ? nil : folder, pages: pages.count, landscape: layout.isLandscape, draft: draft, kind: kind, pageAspect: aspect)
    try? db.insert(meta)
    var placed: [PictureRow] = []
    for (i, p) in pages.enumerated() {
      let r = layout.rect(i)
      let s = min(CGFloat(r.width) / p.width, CGFloat(r.height) / p.height)
      let w = Float(p.width * s), h = Float(p.height * s)
      let c = r.center
      let rect = Rect(c.x - w / 2, c.y - h / 2, c.x + w / 2, c.y + h / 2)
      let row = PictureRow(id: newId(), z: Int64(i), file: p.file, rect: rect, pdfPage: true)
      try? db.put(row.itemRow, in: meta.id)
      placed.append(row)
    }
    // Its preview: the top of the first page, as the library shows notebooks.
    let layer = PagesLayer()
    layer.layout = layout
    layer.count = pages.count
    layer.paper = PaperSpec(style: .BLANK)
    layer.under.pictures = placed.prefix(1).compactMap(TalisNotes.placed)
    Thumbnail.save(id: meta.id, region: Thumbnail.previewRegion(CGRect(layout.rect(0))), pages: layer, drawing: PKDrawing(), db: db)
    reload()
    // Something added (a photo, a file): onto Google Drive within seconds, as Android does.
    if !draft { CloudBackup.backupSoon() }
    return meta
  }
}
