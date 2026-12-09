import Foundation
import TaliCore

/// Keeps a broken PDF from closing the app again and again (9 Dec 2026: a PDF that crashed iOS's own
/// PDF reader, Apple Notes too, closed the app at every backup with *Also keep a PDF of each notebook*
/// on). A crash inside iOS's reader can't be caught, so:
/// - before the app reads a PDF's pages, it leaves a note saying which PDF (`reading`), taken away
///   once the reading is done;
/// - if the app ends with a crash while a note is there, the next start marks that PDF unreadable
///   (`collectLastRun`, from `CrashLog.install`), before anything reads a PDF again;
/// - an unreadable PDF is never read again: its pages show, export and back up from the pictures made
///   when it was added (`SharpPage.of` gives nil), and the library says which item it was.
/// A PDF that crashed while being added leaves nothing behind (its files are removed).
enum PdfGuard {
  private static let badKey = "unreadablePdfs"
  private static let shownKey = "unreadablePdfShown"
  private static let lock = NSLock()
  nonisolated(unsafe) private static var bad: Set<String> = Set(UserDefaults.standard.stringArray(forKey: badKey) ?? [])

  private static var folder: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("PdfReading", isDirectory: true)
  }

  /// Whether this PDF (its id, as in `pdf-<id>.pdf`) once crashed the app.
  static func isBad(_ pdf: String) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    return bad.contains(pdf)
  }

  /// Runs [body], which reads PDF [pdf]'s pages, with a note left while it runs. [adding]: the file's
  /// name, when it's being added (it isn't in any notebook yet).
  static func reading<T>(_ pdf: String, adding: String? = nil, _ body: () throws -> T) rethrows -> T {
    let fm = FileManager.default
    try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
    let note = folder.appendingPathComponent("\(pdf).\(UUID().uuidString)")
    let text = adding.map { "\(pdf)\nadding\n\($0)" } ?? "\(pdf)\npage"
    fm.createFile(atPath: note.path, contents: Data(text.utf8))
    defer { try? fm.removeItem(at: note) }
    return try body()
  }

  /// What the last start found, for the library to say once: the PDF, and the file's name if it was
  /// being added. Kept until the crash banner goes.
  struct Found: Codable, Equatable {
    var pdf: String
    var adding: String?
  }

  static var found: Found? {
    UserDefaults.standard.data(forKey: shownKey).flatMap { try? JSONDecoder().decode(Found.self, from: $0) }
  }

  static func forget() { UserDefaults.standard.removeObject(forKey: shownKey) }

  /// At start: notes the last run left. [crashed]: it ended inside Apple's PDF code, or closed on
  /// screen with nothing to say why; any other end (another crash, iOS closing it quietly in the
  /// background) doesn't make a PDF unreadable.
  static func collectLastRun(crashed: Bool) {
    let fm = FileManager.default
    let notes = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    for note in notes {
      defer { try? fm.removeItem(at: note) }
      guard crashed, let text = try? String(contentsOf: note, encoding: .utf8) else { continue }
      let lines = text.components(separatedBy: "\n")
      guard let pdf = lines.first, !pdf.isEmpty else { continue }
      let adding = lines.count > 2 && lines[1] == "adding" ? lines[2...].joined(separator: "\n") : nil
      lock.lock()
      bad.insert(pdf)
      UserDefaults.standard.set(Array(bad), forKey: badKey)
      lock.unlock()
      if let data = try? JSONEncoder().encode(Found(pdf: pdf, adding: adding)) { UserDefaults.standard.set(data, forKey: shownKey) }
      if adding != nil { removeFiles(of: pdf) }
      CrashLog.shared.recovered(Unreadable(pdf: pdf, adding: adding))
    }
  }

  /// A PDF that crashed while being added: the copy kept and the pages already drawn.
  private static func removeFiles(of pdf: String) {
    let images = AppFiles.folders.images
    let fm = FileManager.default
    for name in (try? fm.contentsOfDirectory(atPath: images.path)) ?? [] where name == "pdf-\(pdf).pdf" || name.hasPrefix("pdf-\(pdf)-p") {
      try? fm.removeItem(at: images.appendingPathComponent(name))
    }
  }

  /// For the crash report.
  private struct Unreadable: Error, CustomStringConvertible {
    var pdf: String
    var adding: String?
    var description: String { "Unreadable PDF \(pdf)" + (adding.map { " (while adding \"\($0)\")" } ?? "") + ": shown from its pictures from now on" }
  }
}
