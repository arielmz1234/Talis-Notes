import ImageIO
import PencilKit
import SwiftUI
import TaliCore
import UniformTypeIdentifiers

/// PDF quality (Android's `PdfQuality`): how sharp pictures and slides are kept.
enum PdfQuality: CaseIterable {
  case best, balanced, light

  var name: String {
    switch self {
    case .best: L("pdf_quality_best")
    case .balanced: L("pdf_quality_balanced")
    case .light: L("pdf_quality_light")
    }
  }
  var detail: String {
    switch self {
    case .best: L("pdf_quality_best_detail")
    case .balanced: L("pdf_quality_balanced_detail")
    case .light: L("pdf_quality_light_detail")
    }
  }
  /// Pixels per world unit (1/160 inch) pictures are reduced to: 150 or 75 dpi; nil keeps them whole.
  var picturePixelsPerUnit: CGFloat? {
    switch self {
    case .best: nil
    case .balanced: 150 / 160
    case .light: 75 / 160
    }
  }
  /// How hard pictures are packed (JPEG).
  var packing: CGFloat {
    switch self {
    case .best: 0.92
    case .balanced: 0.8
    case .light: 0.6
    }
  }
}

/// Pictures as an exported PDF holds them: packed as JPEG, which the PDF keeps as they are. A plain
/// picture goes in unpacked, many times bigger. See-through ones stay as they are (JPEG can't be).
enum ExportPicture {
  static func of(_ p: PictureRow, _ quality: PdfQuality) -> CGImage? {
    let file = p.file.contains("/") ? nil : try? Data(contentsOf: AppFiles.folders.images.appendingPathComponent(p.file))
    let original = p.crop == nil && !p.flipX && !p.flipY ? file.flatMap(untouched) : nil
    if quality == .best, let original { return original }
    guard let image = pictureImage(p, pixelsPerUnit: quality.picturePixelsPerUnit) else { return nil }
    guard let data = packed(image, quality) else { return image }
    // Never bigger than the picture it was made from.
    if p.crop == nil, !p.flipX, !p.flipY, let file, data.count >= file.count { return original ?? pictureImage(p, pixelsPerUnit: nil) }
    return jpeg(data) ?? image
  }

  /// A picture paper's picture, its middle cut to a page of [size].
  static func paper(_ picture: CGImage, size: CGSize, _ quality: PdfQuality) -> CGImage {
    guard var image = PaperPicture.cropped(picture, to: size, dim: false) else { return picture }
    if let limit = quality.picturePixelsPerUnit, CGFloat(image.width) > size.width * limit {
      let w = (size.width * limit).rounded(), h = (size.height * limit).rounded()
      if let cg = SharpPage.bitmap(Int(w), Int(h)) {
        cg.interpolationQuality = .high
        cg.setFillColor(UIColor.white.cgColor)
        cg.fill(CGRect(x: 0, y: 0, width: w, height: h))
        cg.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        image = cg.makeImage() ?? image
      }
    }
    return UIImage(cgImage: image).jpegData(compressionQuality: quality.packing).flatMap(jpeg) ?? image
  }

  private static func packed(_ image: CGImage, _ quality: PdfQuality) -> Data? {
    switch image.alphaInfo {
    case .none, .noneSkipFirst, .noneSkipLast: UIImage(cgImage: image).jpegData(compressionQuality: quality.packing)
    default: nil
    }
  }

  private static func jpeg(_ data: Data) -> CGImage? {
    CGDataProvider(data: data as CFData).flatMap { CGImage(jpegDataProviderSource: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent) }
  }

  /// The picture's own file, if it's an ordinary upright JPEG.
  private static func untouched(_ data: Data) -> CGImage? {
    guard data.starts(with: [0xFF, 0xD8]), let src = CGImageSourceCreateWithData(data as CFData, nil),
      let about = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
      (about[kCGImagePropertyOrientation] as? Int ?? 1) == 1, about[kCGImagePropertyColorModel] as? String == kCGImagePropertyColorModelRGB as String
    else { return nil }
    return jpeg(data)
  }
}

/// The export dialog's main choice (Android's `ExportChoice`): a quality, or one long page.
enum ExportChoice: CaseIterable {
  case best, balanced, light, long

  var quality: PdfQuality {
    switch self {
    case .best, .long: .best
    case .balanced: .balanced
    case .light: .light
    }
  }
  var label: String { self == .long ? L("one_long_page") : quality.name }
  var detail: String { self == .long ? L("everything_on_one_long_page_sized") : quality.detail }
}

/// Everything an export needs, read from the canvas on the main thread so the PDF can be made off it.
struct ExportSource: @unchecked Sendable {
  var rows: [ItemRow]
  /// The writing, as the page draws it.
  var ink: [PageInk]
  var layout: Pages
  /// Set for a paged notebook.
  var pageCount: Int?
  var paper: PaperSpec

  /// Whether imported slides sit on it (they can come back as their own pages).
  var hasPdfPages: Bool { rows.contains { PictureRow($0)?.pdfPage == true } }

  /// The PDF (Android's `Exporter.pdf`): pages cut by [layout], each exactly its size in points (A4 is
  /// 595 × 842), the paper, pictures at [quality]'s resolution, shapes, typed text as real text and the
  /// writing as lines. Best draws an imported PDF's pages from the PDF itself. Balanced and Light put in
  /// pictures of them only when that makes a smaller file: a page of text is far smaller as it is.
  /// [only]: just those pages of a paged notebook (counted from 0), in its order.
  func pdf(_ layout: PdfLayout, _ quality: PdfQuality, only: Set<Int>? = nil) -> Data {
    if quality != .best, rows.contains(where: { SharpPage.of($0) != nil }), let pictures = make(layout, quality, only, pagesAsPictures: true) {
      return make(layout, quality, only, pagesAsPictures: false, under: pictures.count) ?? pictures
    }
    return make(layout, quality, only, pagesAsPictures: false) ?? Data()
  }

  /// [limit]: gives up (nil) once the file is this big.
  private func make(_ layout: PdfLayout, _ quality: PdfQuality, _ only: Set<Int>?, pagesAsPictures: Bool, under limit: Int = .max) -> Data? {
    let drawn = rows.filter { $0.kind != MemoRow.kind }
    let items = drawn.map { ExportPages.Item(Rect($0.l, $0.t, $0.r, $0.b), pdfPage: PictureRow($0)?.pdfPage ?? false) }
    let sheets = ExportPages.sheets(layout, items: items, pages: self.layout, pageCount: pageCount, fixedGrid: UserDefaults.standard.bool(forKey: "pageGuides"), only: only)
    let layer = PagesLayer()
    layer.layout = self.layout
    layer.count = pageCount ?? 1
    layer.paper = paper
    // Dark paper dims its picture as it's drawn, which unpacks it: left as it is.
    let page = CGSize(width: CGFloat(self.layout.width), height: CGFloat(self.layout.height))
    layer.picture = paper.dark ? paper.picture : paper.picture.map { ExportPicture.paper($0, size: page, quality) }
    // A paged notebook's own pages carry their paper; anything else is painted as one sheet.
    let ownPages = pageCount != nil && (layout == .a4Pages || only?.isEmpty == false)
    layer.drawsPaper = ownPages
    var under = UnderItems()
    for row in drawn {
      if let t = TextRow(row) {
        under.texts.append(t)
      } else if let s = ShapeRow(row) {
        under.shapes.append(s)
      } else if FillRow(row) != nil {
        if let f = FillPicture(row) { under.fills.append(f) }
      } else if !pagesAsPictures, let sharp = SharpPage.of(row) {
        under.pdfPages.append(sharp)
      } else if let p = PictureRow(row), let image = ExportPicture.of(p, quality) {
        under.pictures.append(PlacedPicture(row: p, image: image))
      }
    }
    under.ink = ink
    layer.under = under
    let data = NSMutableData()
    UIGraphicsBeginPDFContextToData(data, .zero, nil)
    for sheet in sheets where data.length < limit {
      guard let first = sheet.first else { continue }
      let height = sheet.reduce(0) { $0 + $1.height }
      let pts = ExportPages.points(Rect(first.left, first.top, first.right, first.top + height))
      let size = CGSize(width: pts.width, height: pts.height)
      UIGraphicsBeginPDFPageWithInfo(CGRect(origin: .zero, size: size), nil)
      guard let cg = UIGraphicsGetCurrentContext() else { continue }
      let scale = size.width / CGFloat(first.width)
      var top: CGFloat = 0
      for r in sheet {
        let world = CGRect(r)
        cg.saveGState()
        cg.scaleBy(x: scale, y: size.height / CGFloat(height))
        cg.translateBy(x: -world.minX, y: top - world.minY)
        cg.clip(to: world)
        if !ownPages { PaperPainter.draw(paper, area: world, endless: pageCount == nil, in: cg, scale: scale, print: true, picture: layer.picture) }
        layer.paint(in: cg, scale: scale, print: true)
        cg.restoreGState()
        top += world.height
      }
    }
    UIGraphicsEndPDFContext()
    return data.length < limit ? data as Data : nil
  }
}

extension NoteCanvas.Coordinator {
  var exportSource: ExportSource? {
    guard canvas != nil else { return nil }
    let rows = (try? parent.db.items(of: parent.notebook.id)) ?? []
    let ink = rows.compactMap { InkStroke(row: $0) }.map { PageInk($0, mask: mask(for: $0)) }
    return ExportSource(rows: rows, ink: ink, layout: layout, pageCount: paged ? pageCount : nil, paper: parent.settings.paper)
  }
}

extension ExportSource {
  /// A notebook as its export would draw it, without opening it (the Google Drive backup's PDFs):
  /// each stroke kept to its page as the canvas keeps it.
  @MainActor static func of(_ n: NotebookMeta, db: NotesDb) -> ExportSource {
    let rows = (try? db.items(of: n.id)) ?? []
    let layout = n.pageLayout
    let count = n.pages.map { max($0, 1) }
    let between = UserDefaults.standard.bool(forKey: "inkBetweenPages")
    let ink = rows.compactMap { InkStroke(row: $0) }.map { s -> PageInk in
      guard let count, let first = s.inputs.points.first, let r = layout.clip(anchorY: first.y, count: count, between: between) else {
        return PageInk(s, mask: nil)
      }
      return PageInk(s, mask: UIBezierPath(rect: CGRect(r)))
    }
    let paper = PaperSettings.shared.spec(n.paper, custom: PaperSettings.shared.custom(n.customPaper), dark: n.dark)
    return ExportSource(rows: rows, ink: ink, layout: layout, pageCount: count, paper: paper)
  }
}

extension ExportSource {
  /// Draws the library preview again from what's stored, as the canvas would save it (after its paper
  /// changed without it being open): the top of page 1, or an endless canvas's writing.
  @MainActor func savePreview(id: String, db: NotesDb) {
    let layer = PagesLayer()
    layer.layout = layout
    layer.count = pageCount ?? 1
    layer.paper = paper
    layer.picture = paper.picture
    var under = UnderItems()
    for row in rows where row.kind != MemoRow.kind {
      if let t = TextRow(row) {
        under.texts.append(t)
      } else if let s = ShapeRow(row) {
        under.shapes.append(s)
      } else if FillRow(row) != nil {
        if let f = FillPicture(row) { under.fills.append(f) }
      } else if let p = PictureRow(row), let image = ExportPicture.of(p, .light) {
        under.pictures.append(PlacedPicture(row: p, image: image))
      }
    }
    under.ink = ink
    layer.under = under
    let region: CGRect
    if pageCount != nil {
      region = Thumbnail.previewRegion(CGRect(layout.rect(0)))
    } else {
      let boxes = rows.filter { $0.kind != MemoRow.kind }.map { CGRect(x: CGFloat($0.l), y: CGFloat($0.t), width: CGFloat($0.r - $0.l), height: CGFloat($0.b - $0.t)) }
      let all = boxes.reduce(CGRect.null) { $0.union($1) }
      let around = all.isNull ? CGRect(x: 0, y: 0, width: 800, height: 600) : all.insetBy(dx: -48, dy: -48)
      let w = max(around.width, around.height * Thumbnail.cardAspect, 560)
      let h = w / Thumbnail.cardAspect
      region = CGRect(x: around.midX - w / 2, y: around.midY - h / 2, width: w, height: h)
      layer.endless = CGSize(width: max(region.maxX, 1), height: max(region.maxY, 1))
    }
    Thumbnail.save(id: id, region: region, pages: layer, drawing: PKDrawing(), db: db)
  }
}

extension CanvasBridge {
  var exportSource: ExportSource? { coordinator?.exportSource }
  var title: String { coordinator?.parent.notebook.title ?? English.untitled }
}

/// A PDF for the system's save screen.
struct ExportedPDF: FileDocument {
  static var readableContentTypes: [UTType] { [.pdf] }
  var data: Data
  init(data: Data) { self.data = data }
  init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// Export PDF (Android's `ExportDialog`): Best, Balanced, Light or One long page (and, with slides
/// on an endless canvas, the slides' own pages or A4 pages), with the real size of the file that
/// choice makes, then Cancel, Save or Share.
struct ExportCard: View {
  var bridge: CanvasBridge
  var paged: Bool
  var pageCount = 1
  /// The pages picked to export, or nil for all of them; [onChoosePages] opens the card to pick them.
  @Binding var only: Set<Int>?
  var onChoosePages: () -> Void
  var onClose: () -> Void
  @Environment(\.tali) private var c
  @State private var source: ExportSource?
  @State private var pagesLayout = PdfLayout.a4Pages
  @State private var choice = ExportChoice.best
  @State private var made: [String: Data] = [:]
  @State private var saving: ExportedPDF?
  @State private var sharing: URL?

  private var pageLayouts: [PdfLayout] { source?.hasPdfPages == true && !paged ? [.pdfPages, .a4Pages] : [.a4Pages] }
  private var layout: PdfLayout { choice == .long ? .onePage : pagesLayout }
  private var key: String { "\(layout)-\(choice.quality)" + (only.map { "-" + $0.sorted().map(String.init).joined(separator: ".") } ?? "") }

  /// All pages, or some: picking some opens the pages, again too, to change what was picked.
  private var somePages: Binding<Bool> {
    Binding(get: { only != nil }, set: { if $0 { onChoosePages() } else { only = nil } })
  }

  private var pickedLabel: String {
    guard let only else { return L("choose_pages") }
    if only.count == 1, let one = only.first { return L("page_n", one + 1) }
    // The numbers run left to right in Hebrew and Arabic too.
    return ExportPages.list(only).map { L("pages_n", "\u{2066}\($0)\u{2069}") } ?? L("n_pages", only.count)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(L("export_pdf")).font(TaliType.titleLarge).foregroundStyle(c.ink)
      Spacer().frame(height: 16)
      if pageLayouts.count > 1 && choice != .long {
        Segmented(options: pageLayouts, selected: $pagesLayout) { $0 == .pdfPages ? L("slides_own_pages") : L("a4_pages") }
        Spacer().frame(height: 14)
      }
      if paged, pageCount > 1 {
        Segmented(options: [false, true], selected: somePages) { $0 ? pickedLabel : L("export_all_pages") }
        Spacer().frame(height: 14)
      }
      Segmented(options: ExportChoice.allCases, selected: $choice) { $0.label }
      Spacer().frame(height: 12)
      Text(made[key].map { sizeLabel($0.count) } ?? L("making_the_pdf_to_measure_it"))
        .font(TaliType.titleSmall).foregroundStyle(made[key] != nil ? c.ink : c.inkFaint)
        .accessibilityIdentifier("export-size")
      Spacer().frame(height: 2)
      Text(detail).font(TaliType.bodyMedium).foregroundStyle(c.inkMuted).lineLimit(3, reservesSpace: true)
      Spacer().frame(height: 24)
      ButtonRow(spacing: 10) {
        Button(L("cancel"), action: onClose).buttonStyle(QuietButtonStyle())
        Button(L("save")) { if let d = made[key] { saving = ExportedPDF(data: d) } }.buttonStyle(QuietButtonStyle())
        Button(L("share")) { if let d = made[key] { sharing = write(d) } }.buttonStyle(PrimaryButtonStyle())
          .accessibilityIdentifier("export-share")
      }
    }
    .padding(28)
    .frame(maxWidth: 560)
    .cloudSurface(radius: 24, crown: .none, shadowDepth: 12, card: true)
    .onAppear {
      source = bridge.exportSource
      if let first = pageLayouts.first { pagesLayout = first }
    }
    .task(id: key) {
      guard made[key] == nil, let source else { return }
      let (k, l, q, some) = (key, layout, choice.quality, only)
      let d = await Task.detached(priority: .userInitiated) { source.pdf(l, q, only: some) }.value
      made[k] = d
      if ProcessInfo.processInfo.arguments.contains("-uitest") { try? d.write(to: FileManager.default.temporaryDirectory.appendingPathComponent("export-\(k).pdf")) }
    }
    .fileExporter(
      isPresented: Binding(get: { saving != nil }, set: { if !$0 { saving = nil } }), document: saving, contentType: .pdf,
      defaultFilename: bridge.title
    ) { _ in onClose() }
    .sheet(isPresented: Binding(get: { sharing != nil }, set: { if !$0 { sharing = nil } })) {
      if let url = sharing { ShareSheet(items: [url]) }
    }
  }

  private var detail: String {
    if only != nil { return L("only_the_pages_you_chose") + choice.quality.detail }
    if choice == .long { return choice.detail }
    if layout == .pdfPages { return L("each_slide_you_imported_comes_back") + choice.detail }
    return (paged ? L("every_page_of_the_notebook_as") : L("the_canvas_cut_into_a4_pages")) + choice.detail
  }

  private func write(_ d: Data) -> URL? {
    let name = bridge.title.replacingOccurrences(of: "/", with: "-")
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).pdf")
    return (try? d.write(to: url)) != nil ? url : nil
  }

  private func sizeLabel(_ bytes: Int) -> String {
    if bytes >= 1_000_000 { return String(format: L("file_size_1f_mb"), Double(bytes) / 1_000_000) }
    if bytes >= 1_000 { return L("file_size_n_kb", Int((Double(bytes) / 1_000).rounded())) }
    return L("file_size_under_1_kb")
  }
}

/// The system's share sheet.
struct ShareSheet: UIViewControllerRepresentable {
  var items: [Any]
  func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
  func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
