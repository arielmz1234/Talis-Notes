import Observation
import SwiftUI
import TaliCore
import UniformTypeIdentifiers

/// PDFs and pictures opened with Tali's Notes from another app (Android's `Incoming` and
/// `MainNavigation`): each opens as itself, a PDF item or a Picture item on its own pages, never into
/// a notebook. Until she saves it it's a draft, just for looking, unless *Add them to my notebooks* is
/// on. A backup (.zip) asks first, then merges like Backups › Restore (`backup`, shown by the root view).
@MainActor @Observable
final class Incoming {
  /// What's happening while the item is made ("Opening the PDF…", "Adding pages… 3 of 12").
  private(set) var opening: String?
  /// A backup opened with the app, waiting for her to say Restore (a copy of it, in the temporary folder).
  private(set) var backup: URL?
  /// Files that go straight into the library, each waiting for her to choose its folder (the first one is asked about).
  private(set) var placing: [Placing] = []

  struct Placing: Identifiable {
    let id = UUID()
    var url: URL
    var add: (String?) -> Void
  }

  /// Settings › PDFs from other apps › Add them to my notebooks (off: they open as drafts).
  static var toLibrary: Bool { UserDefaults.standard.bool(forKey: "pdfsToLibrary") }

  /// PowerPoint's own files: a presentation, a slide show, a template (and the old .ppt, to say it can't).
  static let slideExtensions: Set<String> = ["pptx", "ppsx", "potx", "ppt", "pps"]

  static func isPresentation(_ url: URL) -> Bool { slideExtensions.contains(url.pathExtension.lowercased()) }

  /// The types + › File offers.
  static var pickable: [UTType] {
    [.pdf, .image] + ["org.openxmlformats.presentationml.presentation", "org.openxmlformats.presentationml.slideshow", "com.microsoft.powerpoint.ppt"].compactMap { UTType($0) }
  }

  func open(_ given: URL, into lib: Library, then show: @escaping (NotebookMeta) -> Void) {
    let type = UTType(filenameExtension: given.pathExtension.lowercased())
    let isPDF = type?.conforms(to: .pdf) == true
    let isSlides = Self.isPresentation(given)
    let isBackup = type?.conforms(to: .zip) == true
    guard isPDF || isSlides || isBackup || type?.conforms(to: .image) == true else { return }
    // Opened in place (Files' Open With, iCloud Drive): only readable while it's opened, so it's
    // copied now and the copy is what's read.
    guard let url = Self.copied(given) else { return }
    if isBackup {
      backup = url
      return
    }
    if Self.toLibrary {
      if lib.folders.isEmpty { make(url, draft: false, folder: nil, into: lib, then: show) } else {
        placing.append(Placing(url: url) { [weak self] folder in self?.make(url, draft: false, folder: folder, into: lib, then: show) })
      }
    } else {
      // Just for looking; Save asks where it goes.
      make(url, draft: true, folder: nil, into: lib, then: show)
    }
  }

  func place(_ p: Placing, in folder: String?) {
    placing.removeAll { $0.id == p.id }
    p.add(folder)
  }

  func dropPlacing(_ p: Placing) {
    placing.removeAll { $0.id == p.id }
    try? FileManager.default.removeItem(at: p.url.deletingLastPathComponent())
  }

  private func make(_ url: URL, draft: Bool, folder: String?, into lib: Library, then show: @escaping (NotebookMeta) -> Void) {
    let isSlides = Self.isPresentation(url)
    let isPDF = UTType(filenameExtension: url.pathExtension.lowercased())?.conforms(to: .pdf) == true
    Task {
      defer {
        opening = nil
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
      }
      if isSlides {
        opening = L("opening_presentation")
        do {
          show(try await lib.importSlides(url, folder: folder, draft: draft, progress: { done, total in self.opening = L("adding_slides_n_of_n", done, total) }))
        } catch Library.ImportError.message(let m) {
          // Shown for a moment in the pill, then it goes.
          opening = m
          try? await Task.sleep(for: .seconds(2.6))
        } catch {}
      } else if isPDF {
        opening = L("opening_pdf")
        if let n = try? await lib.importPDF(url, folder: folder, draft: draft, progress: { done, total in self.opening = L("adding_pages_n_of_n", done, total) }) { show(n) }
      } else {
        opening = L("adding_pictures")
        if let n = await lib.importPictures([url], folder: folder, draft: draft) { show(n) }
      }
    }
  }

  /// The backup she opened, merged in (nothing deleted), and what it brought shown for a moment.
  func restoreBackup(into lib: Library) {
    guard let url = backup else { return }
    backup = nil
    opening = L("restoring")
    Task {
      let (summary, failed) = await RestoreFiles.restore([url], into: lib)
      try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
      opening = failed && summary.added + summary.updated == 0 ? L("couldn_t_open_the_file") : BackupCard.describe(summary)
      try? await Task.sleep(for: .seconds(2.6))
      opening = nil
    }
  }

  func dropBackup() {
    if let url = backup { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    backup = nil
  }

  /// A copy of [url] in a folder of its own in the temporary folder (keeping its name), read while the
  /// file is opened for us; the original is left where it is, an Inbox copy the system made removed.
  private static func copied(_ url: URL) -> URL? {
    let open = url.startAccessingSecurityScopedResource()
    defer {
      if open { url.stopAccessingSecurityScopedResource() }
      if url.path.contains("/Inbox/") { try? FileManager.default.removeItem(at: url) }
    }
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("opened-\(UUID().uuidString)", isDirectory: true)
    let out = dir.appendingPathComponent(url.lastPathComponent)
    var copyError: Error?
    var err: NSError?
    // Coordinated: an iCloud file not on the device yet is brought down first.
    NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &err) { u in
      do {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: u, to: out)
      } catch { copyError = error }
    }
    return err == nil && copyError == nil ? out : nil
  }
}

extension Library {
  /// A draft saved as one of hers: named (kept apart from names in that folder) and into the library.
  func saveDraft(_ id: String, title: String, folder: String?) -> String {
    let taken = notebooks.filter { $0.folderId == folder && $0.id != id }.map(\.title)
    let name = Names.numbered(title, taken: taken)
    try? db.run("UPDATE notebooks SET draft=0, title=?, folder_id=?, updated=? WHERE id=?", [.text(name), folder.map(NotesDb.Value.text) ?? .null, .int(nowMillis()), .text(id)])
    reload()
    return name
  }

  /// A draft left without saving goes, with its pictures and its PDF.
  func discardDraft(_ id: String) {
    let rows = (try? db.items(of: id)) ?? []
    let files = rows.compactMap(PictureRow.init).map(\.file)
    let pdfs = Set(files.compactMap { PictureRow.pdfSource(of: $0)?.pdf })
    try? db.erase(id)
    let images = AppFiles.folders.images
    for f in files { try? FileManager.default.removeItem(at: images.appendingPathComponent(f)) }
    for p in pdfs { try? FileManager.default.removeItem(at: images.appendingPathComponent("pdf-\(p).pdf")) }
    try? FileManager.default.removeItem(at: AppFiles.folders.thumbs.appendingPathComponent("\(id).png"))
  }

  /// Drafts left behind (the app closed while she was looking) wait a day, then go (Android's `sweepDrafts`).
  func sweepDrafts() {
    let dayAgo = nowMillis() - 24 * 3600 * 1000
    for n in (try? db.notebooks(where: "draft=1 AND created < ?", [.int(dayAgo)])) ?? [] { discardDraft(n.id) }
  }
}

/// While a PDF or pictures from another app are being made into an item: what's happening.
struct OpeningPill: View {
  var text: String?
  @Environment(\.tali) private var c

  var body: some View {
    ZStack {
      if let text {
        HStack(spacing: 10) {
          ProgressView().controlSize(.small).tint(c.accent)
          Text(text).font(TaliType.labelLarge).foregroundStyle(c.ink)
        }
        .padding(.horizontal, 18).frame(height: 48)
        .cloudSurface(radius: 20)
        .transition(.opacity.combined(with: .offset(y: 16)))
      }
    }
    .animation(Ease.outStrong(duration: 0.26), value: text)
    .padding(.bottom, 24)
  }
}
