import Foundation

/// The rules of a backup kept in a cloud folder, one file per notebook, as Android's `DriveBackup`
/// has them for Google Drive, kept apart from the network so they can be tested. Any destination
/// (Google Drive now, iCloud Drive later) follows the same rules; it only has to list, read, write and
/// trash files in its folder, each with a few properties (`CloudPlan.Key`).
///
/// A "Tali's Notes" folder holds one backup file per notebook ("Statics.zip"), one for
/// her settings and folders ("Tali's Notes settings.zip") and, when she wants, a PDF beside each
/// notebook. Each file carries properties naming what it is (`tali` = notebook, pdf or
/// settings; `notebookId`), when its notebook was last edited (`updated`) and which device sent it
/// (`device`), so a renamed notebook renames its file, and a device never pulls back what it sent
/// itself. On Google Drive these are the file's hidden app properties, the same as the Android app
/// writes, so the two read each other's backups.
public enum CloudPlan {
  public static let folderName = "Tali's Notes"
  public static let settingsName = "Tali's Notes settings.zip"
  /// The single backup file older Android versions kept (it still restores, and goes once replaced).
  public static let oldFileName = "Tali's Notes backup.zip"

  public enum Key {
    public static let kind = "tali"
    public static let notebookId = "notebookId"
    public static let updated = "updated"
    public static let device = "device"
  }

  public enum Kind {
    public static let notebook = "notebook"
    public static let pdf = "pdf"
    public static let settings = "settings"
  }

  /// A file in the backup folder, and what it holds (nil kind: not one of ours, like the old single backup).
  public struct Remote: Sendable, Equatable {
    public var id: String
    public var name: String
    public var kind: String?
    public var notebook: String?
    public var updated: Int64?
    public var device: String?

    public init(id: String, name: String, kind: String? = nil, notebook: String? = nil, updated: Int64? = nil, device: String? = nil) {
      self.id = id
      self.name = name
      self.kind = kind
      self.notebook = notebook
      self.updated = updated
      self.device = device
    }

    /// Read from Drive's file listing (`id`, `name`, `appProperties`).
    public init?(json o: [String: Any]) {
      guard let id = o["id"] as? String else { return nil }
      let p = o["appProperties"] as? [String: Any] ?? [:]
      self.init(
        id: id, name: o["name"] as? String ?? "", kind: p[Key.kind] as? String, notebook: p[Key.notebookId] as? String,
        updated: (p[Key.updated] as? String).flatMap { Int64($0) }, device: p[Key.device] as? String)
    }
  }

  /// What this device last sent for a notebook: its signature, and whether a PDF went with it.
  public struct Sent: Codable, Sendable, Equatable {
    public var sig: String
    public var pdf: Bool
    public init(sig: String, pdf: Bool = false) {
      self.sig = sig
      self.pdf = pdf
    }
  }

  /// What changes a notebook's backup: an edit, a rename, a move to another folder, a new cover or paper.
  public static func signature(_ n: NotebookMeta) -> String {
    [
      "\(n.updated)", n.title, n.folderId ?? "-", "\(n.cover)", n.paper.rawValue, n.customPaper ?? "-", n.pages.map { "\($0)" } ?? "-", "\(n.dark)",
      "\(n.landscape)", n.deleted.map { "\($0)" } ?? "-",
    ].joined(separator: "|")
  }

  /// The file's name in Drive: the notebook's title, with no slashes.
  public static func fileName(_ title: String) -> String {
    (title.isEmpty ? "Untitled" : title).replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: "\\", with: "-")
  }

  /// Whether a backup has anything to send: a notebook changed or new since it was last sent, one
  /// sent and since erased, a PDF wanted or no longer wanted, or the settings changed.
  public static func hasWork(live: [NotebookMeta], everywhere: Set<String>, sent: [String: Sent], pdfOn: Bool, settingsChanged: Bool) -> Bool {
    if settingsChanged { return true }
    for n in live {
      guard let s = sent[n.id] else { return true }
      if s.sig != signature(n) || s.pdf != pdfOn { return true }
    }
    return !Set(sent.keys).subtracting(everywhere).isEmpty
  }

  /// Notebooks this device sent and has since erased for good (not just put in Recently deleted):
  /// their files go to Drive's trash. Only ones this device sent: a new or cleared device has sent
  /// nothing, so it never removes anything.
  public static func erased(sent: [String: Sent], everywhere: Set<String>) -> [String] {
    sent.keys.filter { !everywhere.contains($0) }.sorted()
  }

  /// The notebook files to bring in: ones another device sent that hold a version this device's copy
  /// doesn't include, or that are new here. Never one this device sent itself, and never one it sent
  /// and has since erased (its file goes on the next backup).
  /// [local]: every notebook here (Recently deleted too) by id, with its last edit; [includes]: whether
  /// the notebook here grew out of a version (`NotesDb.includes`); [looked]: the last version of each
  /// that was merged in already, whatever came of it.
  public static func toBring(
    remote: [Remote], local: [String: Int64], sent: [String: Sent], me: String, looked: [String: Int64] = [:], includes: (String, Int64) -> Bool = { _, _ in false }
  ) -> [Remote] {
    remote.filter { r in
      guard r.kind == Kind.notebook, let id = r.notebook, let updated = r.updated, r.device != me else { return false }
      guard let here = local[id] else { return sent[id] == nil }
      return here != updated && looked[id] != updated && !includes(id, updated)
    }
  }

  /// Her settings and folders file, if another device sent it after this one last saw them.
  public static func settingsToBring(remote: [Remote], me: String, seen: Int64) -> Remote? {
    guard let s = remote.first(where: { $0.kind == Kind.settings }), let at = s.updated, let device = s.device, device != me, at > seen else { return nil }
    return s
  }

  /// What to restore from Drive, in order: the settings file first, then every notebook (or, from a
  /// Drive the per-notebook backup never reached, the old single file).
  public static func restoreOrder(_ remote: [Remote]) -> [Remote] {
    remote.filter { $0.kind == Kind.settings } + remote.filter { $0.kind == Kind.notebook }
  }

  /// Escapes a name for a Drive search (`name='…'`).
  public static func quoted(_ name: String) -> String {
    "'" + name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'") + "'"
  }
}
