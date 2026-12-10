import Foundation

/// How the iCloud backup names its files. Google Drive keeps each file's properties (`CloudPlan.Key`)
/// beside it, hidden; iCloud has no such thing that syncs, so they go into the file's name, which
/// another device sees before anything is downloaded. Kept apart from the files so it can be tested.
///
/// In the app's iCloud space:
/// - `Documents/Backup files/` (iCloud Drive › Tali's Notes › Backup files, so she can see what's
///   backed up): `Statics [n~<notebook>~<updated>~<device>].zip` for each notebook, by its name, and
///   `Tali's Notes settings [s~<updated>~<device>].zip` for her settings and folders;
/// - `Backups/` (not shown in the Files app): an empty marker `p~<notebook>~<pdf name>` for each
///   notebook's PDF, and backup files from before 10 Dec 2026 (`n~…~….zip`, no name), still read and
///   replaced by a named one the next time that notebook goes up;
/// - `Documents/` itself: the PDFs, by the notebook's name.
public enum ICloudNames {
  public static let dataFolder = "Backups"
  public static let pdfFolder = "Documents"
  /// Where backup files go, seen in the Files app.
  public static let backupFolderName = "Backup files"
  public static let backupFolder = pdfFolder + "/" + backupFolderName

  /// A notebook's or the settings' backup file name, or nil for anything else. [title]: the name it
  /// shows under in the Files app (nil: the old hidden form).
  public static func data(kind: String, notebook: String?, updated: Int64, device: String, title: String? = nil) -> String? {
    let token: String
    switch kind {
    case CloudPlan.Kind.notebook:
      guard let notebook, !notebook.isEmpty else { return nil }
      token = "n~\(esc(notebook))~\(updated)~\(esc(device))"
    case CloudPlan.Kind.settings:
      token = "s~\(updated)~\(esc(device))"
    default:
      return nil
    }
    guard let title else { return token + ".zip" }
    return "\(shownName(title)) [\(token)].zip"
  }

  /// A name the Files app can show: no slashes, colons or brackets, not hidden, not too long.
  static func shownName(_ wanted: String) -> String {
    var base = wanted.hasSuffix(".zip") ? String(wanted.dropLast(4)) : wanted
    for ch in ["/", ":", "[", "]"] { base = base.replacingOccurrences(of: ch, with: "-") }
    base = base.trimmingCharacters(in: .whitespaces)
    while base.hasPrefix(".") { base.removeFirst() }
    if base.isEmpty { base = "Untitled" }
    if base.count > 80 { base = String(base.prefix(80)).trimmingCharacters(in: .whitespaces) }
    return base
  }

  /// The empty file in `Backups/` naming a notebook's PDF in `Documents/`.
  public static func marker(notebook: String, pdfName: String) -> String { "p~\(esc(notebook))~\(esc(pdfName))" }

  public enum Parsed: Equatable {
    case data(kind: String, notebook: String?, updated: Int64, device: String)
    case pdf(notebook: String, pdfName: String)
  }

  /// What a backup file or marker is (nil: not one of ours).
  public static func parse(_ name: String) -> Parsed? {
    // "Statics [n~…].zip": what's in the brackets is the old hidden name.
    if name.hasSuffix("].zip"), let open = name.lastIndex(of: "[") {
      let token = String(name[name.index(after: open)..<name.index(name.endIndex, offsetBy: -5)])
      let inner = parse(token + ".zip")
      guard case .data? = inner else { return nil }
      return inner
    }
    let parts = name.split(separator: "~", omittingEmptySubsequences: false).map(String.init)
    switch parts.first {
    case "n":
      guard parts.count == 4, parts[3].hasSuffix(".zip"), let at = Int64(parts[2]) else { return nil }
      return .data(kind: CloudPlan.Kind.notebook, notebook: unesc(parts[1]), updated: at, device: unesc(String(parts[3].dropLast(4))))
    case "s":
      guard parts.count == 3, parts[2].hasSuffix(".zip"), let at = Int64(parts[1]) else { return nil }
      return .data(kind: CloudPlan.Kind.settings, notebook: nil, updated: at, device: unesc(String(parts[2].dropLast(4))))
    case "p":
      guard parts.count == 3, !parts[1].isEmpty, !parts[2].isEmpty else { return nil }
      return .pdf(notebook: unesc(parts[1]), pdfName: unesc(parts[2]))
    default:
      return nil
    }
  }

  /// The file in the app's iCloud space a listing's id stands for: `<folder>/<name>` for a backup
  /// file ([folder]: where it was found), and for a PDF (id `pdf:<marker>`) its marker; nil for anything else.
  public static func remote(fileName name: String, in folder: String = dataFolder) -> CloudPlan.Remote? {
    switch parse(name) {
    case .data(let kind, let notebook, let updated, let device):
      return CloudPlan.Remote(id: folder + "/" + name, name: name, kind: kind, notebook: notebook, updated: updated, device: device)
    case .pdf(let notebook, let pdfName):
      return CloudPlan.Remote(id: pdfId(marker: name), name: pdfName, kind: CloudPlan.Kind.pdf, notebook: notebook)
    case nil:
      return nil
    }
  }

  public static func pdfId(marker: String) -> String { "pdf:" + marker }
  /// The marker's name in a PDF's id, or nil if the id isn't a PDF's.
  public static func marker(ofId id: String) -> String? { id.hasPrefix("pdf:") ? String(id.dropFirst(4)) : nil }

  /// One file per notebook and kind, and one settings file: when two devices each wrote one (both
  /// backed up before either saw the other's), the newest is kept and the rest are left to remove.
  public static func newestOnly(_ remotes: [CloudPlan.Remote]) -> (keep: [CloudPlan.Remote], stale: [CloudPlan.Remote]) {
    var best: [String: CloudPlan.Remote] = [:]
    var stale: [CloudPlan.Remote] = []
    for r in remotes {
      let group = (r.kind ?? "-") + "|" + (r.notebook ?? "-")
      guard let other = best[group] else {
        best[group] = r
        continue
      }
      if newer(r, than: other) {
        stale.append(other)
        best[group] = r
      } else {
        stale.append(r)
      }
    }
    let keep = remotes.filter { r in best.values.contains { $0.id == r.id } }
    return (keep, stale)
  }

  private static func newer(_ a: CloudPlan.Remote, than b: CloudPlan.Remote) -> Bool {
    let ua = a.updated ?? 0, ub = b.updated ?? 0
    if ua != ub { return ua > ub }
    return a.id > b.id
  }

  /// A PDF's name in the Files app: the notebook's name, cut to a length any file name can take.
  public static func pdfName(_ wanted: String) -> String {
    var base = wanted.hasSuffix(".pdf") ? String(wanted.dropLast(4)) : wanted
    base = base.replacingOccurrences(of: ":", with: "-").trimmingCharacters(in: .whitespaces)
    if base.isEmpty || base.hasPrefix(".") { base = "Untitled" + base }
    if base.count > 80 { base = String(base.prefix(80)).trimmingCharacters(in: .whitespaces) }
    return base + ".pdf"
  }

  /// [name], or "Name (2).pdf", "(3)"… when another notebook's PDF already has it (case doesn't count:
  /// iCloud Drive's names don't tell case apart).
  public static func unique(_ name: String, taken: [String]) -> String {
    let used = Set(taken.map { $0.lowercased() })
    guard used.contains(name.lowercased()) else { return name }
    let base = name.hasSuffix(".pdf") ? String(name.dropLast(4)) : name
    var n = 2
    while used.contains("\(base) (\(n)).pdf".lowercased()) { n += 1 }
    return "\(base) (\(n)).pdf"
  }

  /// A not-yet-downloaded file can show as ".Name.icloud" on older iPadOS: its real name.
  public static func realName(_ listed: String) -> String {
    guard listed.hasPrefix("."), listed.hasSuffix(".icloud"), listed.count > 8 else { return listed }
    return String(listed.dropFirst().dropLast(7))
  }

  private static func esc(_ s: String) -> String {
    s.replacingOccurrences(of: "%", with: "%25").replacingOccurrences(of: "~", with: "%7E").replacingOccurrences(of: "/", with: "%2F")
      .replacingOccurrences(of: ":", with: "%3A")
  }

  private static func unesc(_ s: String) -> String { s.removingPercentEncoding ?? s }
}
