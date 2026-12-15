import Foundation

/// What a merge brought in.
public struct MergeResult: Sendable, Equatable {
  public var added = 0
  public var updated = 0
  public var kept = 0
  /// Notebooks that came from the backup (added or newer there).
  public var changed: Set<String> = []
  /// Folders the backup's device deleted that were deleted here too (id → when): remember them.
  public var goneFolders: [String: Int64] = [:]
  /// Notebooks the backup moved into Recently deleted here, ones it brought back, and folders here it
  /// deleted: the library puffs them away (Android's `MergeResult.trashed` and the rest).
  public var trashed: Set<String> = []
  public var restored: Set<String> = []
  public var removedFolders: Set<String> = []
  /// Folders new here or changed (renamed, recoloured, moved, reordered) from the backup.
  public var foldersChanged: Set<String> = []
  /// Versions kept beside a notebook that was changed on two devices (see `compareVersions`).
  public var copies: [KeptCopy] = []
  /// Notebooks that now hold more than the backup's copy does, so they should be backed up again.
  public var resend: Set<String> = []
  /// The kept versions she's told about.
  public var conflicts: [KeptCopy] { copies.filter { !$0.quiet } }
  public init() {}

  public mutating func add(_ o: MergeResult) {
    added += o.added
    updated += o.updated
    kept += o.kept
    changed.formUnion(o.changed)
    goneFolders.merge(o.goneFolders) { max($0, $1) }
    trashed.formUnion(o.trashed)
    restored.formUnion(o.restored)
    removedFolders.formUnion(o.removedFolders)
    foldersChanged.formUnion(o.foldersChanged)
    copies += o.copies
    resend.formUnion(o.resend)
  }
}

extension NotesDb {
  /// Merges the notebooks database at [path] into this one, as Android's `mergeFrom`: folders are
  /// added if new; a notebook is added if new here, one in both takes the copy that includes the other,
  /// and one changed on two devices keeps both versions (the newer under its name, the other as "Name
  /// (conflict)"); nothing here is deleted or overwritten with an older copy. Backups from older
  /// schemas work (missing columns get their defaults). Folders in [deletedFolders] (deleted on this
  /// device) stay deleted: what was inside them lands outside.
  /// Notebooks in Recently deleted come too (with their delete), so a delete or a bring-back on another
  /// device happens here; folders another device deleted ([goneElsewhere], id → when) go unless changed
  /// here since.
  public func merge(from path: String, deletedFolders: Set<String> = [], goneElsewhere: [String: Int64] = [:]) throws -> MergeResult {
    try exec("ATTACH DATABASE '\(path.replacingOccurrences(of: "'", with: "''"))' AS bk")
    defer { try? exec("DETACH DATABASE bk") }
    let nbCols = Set(try query("PRAGMA bk.table_info(notebooks)", []) { $0.text(1) ?? "" })
    let folderCols = Set(try query("PRAGMA bk.table_info(folders)", []) { $0.text(1) ?? "" })
    func col(_ name: String, _ fallback: String) -> String { nbCols.contains(name) ? name : fallback }
    var result = MergeResult()
    try exec("BEGIN")
    do {
      if !folderCols.isEmpty {
        let parent = folderCols.contains("parent_id") ? "parent_id" : "NULL"
        let updated = folderCols.contains("updated") ? "updated" : "0"
        result.foldersChanged.formUnion(try query("SELECT id FROM bk.folders WHERE id NOT IN (SELECT id FROM main.folders)", []) { $0.text(0) ?? "" })
        try exec("INSERT OR IGNORE INTO folders (id,name,color,created,position,parent_id,updated) SELECT id,name,color,created,position,\(parent),\(updated) FROM bk.folders")
        // A folder both have takes the other device's name, colour, place and order when it changed
        // them more recently (backups from before 10 Dec 2026 have no times and never win; Android's rule).
        if folderCols.contains("updated") {
          func from(_ c: String) -> String { "(SELECT b.\(c) FROM bk.folders b WHERE b.id = main.folders.id)" }
          result.foldersChanged.formUnion(
            try query(
              "SELECT b.id FROM bk.folders b JOIN main.folders m ON m.id = b.id WHERE b.updated > m.updated AND "
                + "(b.name IS NOT m.name OR b.color IS NOT m.color OR b.position IS NOT m.position OR b.\(parent) IS NOT m.parent_id)", []
            ) { $0.text(0) ?? "" })
          try exec(
            "UPDATE main.folders SET name = \(from("name")), color = \(from("color")), position = \(from("position")), parent_id = \(from(parent)), updated = \(from("updated")) "
              + "WHERE id IN (SELECT b.id FROM bk.folders b JOIN main.folders m ON m.id = b.id WHERE b.updated > m.updated)")
          try untangleFolders()
        }
      }
      let notDraft = nbCols.contains("draft") ? " AND b.draft = 0" : ""
      let theirs = try query("SELECT b.id, b.updated, b.deleted IS NOT NULL FROM bk.notebooks b WHERE 1\(notDraft)", []) { r in (r.text(0) ?? "", r.int(1), r.int(2) == 1) }
      let more = "\(col("pages", "NULL")),\(col("dark", "0")),\(col("landscape", "0")),\(col("kind", "NULL")),\(col("page_aspect", "NULL"))"
      func takeBackup(_ id: String) throws {
        try run("DELETE FROM main.items WHERE notebook_id = ?", [.text(id)])
        try run("DELETE FROM main.notebooks WHERE id = ?", [.text(id)])
        try run(
          """
          INSERT INTO main.notebooks (id,title,created,updated,cover,paper,viewport,thumb,folder_id,deleted,pages,dark,landscape,kind,page_aspect)
          SELECT id,title,created,updated,cover,paper,viewport,thumb+1,\(col("folder_id", "NULL")),deleted,\(more)
          FROM bk.notebooks WHERE id = ?
          """, [.text(id)])
        try run(
          "INSERT OR REPLACE INTO main.items (id,notebook_id,z,kind,pen,color,size,payload,l,t,r,b) SELECT id,notebook_id,z,kind,pen,color,size,payload,l,t,r,b FROM bk.items WHERE notebook_id = ?",
          [.text(id)])
        result.changed.insert(id)
      }
      /// Keeps one side's version of a notebook as a notebook of its own.
      func keepCopy(_ id: String, fromBackup: Bool, version: Int64, quiet: Bool) throws {
        let copy = conflictId(id, version)
        // Kept already (here, or it came from the device that kept it).
        if try scalarInt("SELECT 1 FROM main.notebooks WHERE id = ?", [.text(copy)]) != nil { return }
        let from = fromBackup ? "bk" : "main"
        let folder = fromBackup ? col("folder_id", "NULL") : "folder_id"
        guard let (title, place) = try query("SELECT title, \(folder) FROM \(from).notebooks WHERE id = ?", [.text(id)], { ($0.text(0) ?? "", $0.text(1)) }).first else { return }
        let taken = try query("SELECT title FROM main.notebooks WHERE deleted IS NULL AND draft = 0 AND IFNULL(folder_id, '') = ?", [.text(place ?? "")]) { $0.text(0) ?? "" }
        try run(
          """
          INSERT INTO main.notebooks (id,title,created,updated,cover,paper,viewport,thumb,folder_id,deleted,pages,dark,landscape,kind,page_aspect)
          SELECT ?,?,created,?,cover,paper,viewport,1,\(folder),deleted,\(fromBackup ? more : "pages,dark,landscape,kind,page_aspect") FROM \(from).notebooks WHERE id = ?
          """, [.text(copy), .text(ConflictNames.current.name(title, taken: taken)), .int(version), .text(id)])
        for row in copyRows(try items(of: id, in: from), to: copy) { try put(row, in: copy) }
        result.copies.append(KeptCopy(id: copy, of: id, title: title, fromBackup: fromBackup, quiet: quiet))
      }
      for (id, there, trashed) in theirs {
        let known = try history(of: id, in: "bk")
        guard let (here, trashedHere) = try query("SELECT updated, deleted IS NOT NULL FROM main.notebooks WHERE id = ?", [.text(id)], { ($0.int(0), $0.int(1) == 1) }).first else {
          try takeBackup(id)
          try addHistory(id, known.adding(there, try known.hashes[there] ?? contentHash(id, in: "bk")))
          // Notebooks in Recently deleted come and go quietly (not counted as added or updated).
          if !trashed { result.added += 1 }
          continue
        }
        let before = try history(of: id)
        /// The backup's copy is in Recently deleted, or back from it: what the library says about it.
        func tell(_ nowDeleted: Bool) {
          if nowDeleted && !trashedHere { result.trashed.insert(id) }
          else if !nowDeleted && trashedHere { result.restored.insert(id) }
          else if !nowDeleted { result.updated += 1 }
        }
        switch compareVersions(here: here, there: there, mine: before, theirs: known) {
        case .same:
          try addHistory(id, known)
          if !trashed { result.kept += 1 }
        case .keep:
          if !trashed { result.kept += 1 }
        case .take:
          try takeBackup(id)
          try addHistory(id, known.adding(here, before.hashes[here]).adding(there, try known.hashes[there] ?? contentHash(id)))
          tell(trashed)
        case .conflict:
          let ours = try contentHash(id), other = try contentHash(id, in: "bk")
          // What was on the pages when the two last agreed.
          let common = before.versions.intersection(known.versions).max().flatMap { before.hashes[$0] ?? known.hashes[$0] }
          let theirsNewer = there > here
          // The content that stays under the name: the only side that changed it, else the newer (one
          // still in use before one in Recently deleted).
          let takeTheirs: Bool =
            if ours == other { theirsNewer }
            else if ours == common { true }
            else if other == common { false }
            else if trashed != trashedHere { trashedHere }
            else { theirsNewer }
          if ours != other, ours != common, other != common, !(trashed && trashedHere) {
            try keepCopy(id, fromBackup: !takeTheirs, version: takeTheirs ? here : there, quiet: takeTheirs ? trashedHere : trashed)
          }
          // The name, folder, cover and paper are the newer side's; deleting loses to new writing.
          let look = try query(
            "SELECT title, \(theirsNewer ? col("folder_id", "NULL") : "folder_id"), cover, paper, \(theirsNewer ? col("dark", "0") : "dark") FROM \(theirsNewer ? "bk" : "main").notebooks WHERE id = ?",
            [.text(id)]
          ) { r -> [NotesDb.Value] in [.text(r.text(0) ?? ""), r.text(1).map(NotesDb.Value.text) ?? .null, .int(r.int(2)), .text(r.text(3) ?? ""), .int(r.int(4))] }.first ?? []
          if takeTheirs { try takeBackup(id) }
          let sameSide = takeTheirs == theirsNewer
          let gone = ours == other ? (theirsNewer ? trashed : trashedHere) : trashed && trashedHere
          if !sameSide {
            try run("UPDATE main.notebooks SET title = ?, folder_id = ?, cover = ?, paper = ?, dark = ?, updated = ? WHERE id = ?", look + [.int(max(here, there) + 1), .text(id)])
          }
          if !gone { try run("UPDATE main.notebooks SET deleted = NULL WHERE id = ?", [.text(id)]) }
          try addHistory(id, before.adding(known).adding(here, ours).adding(there, other))
          result.resend.insert(id)
          if takeTheirs || !sameSide { tell(gone) } else if !gone { result.kept += 1 }
        }
      }
      // Every notebook file and settings file on Drive carries the folders as they were, and another
      // device may still have them, so a deleted folder kept coming back (Tali, 9 Dec 2026).
      for (id, at) in goneElsewhere {
        let local = try query("SELECT updated FROM main.folders WHERE id = ?", [.text(id)]) { $0.int(0) }.first
        if local == nil || local! <= at { result.goneFolders[id] = at }
        if let local, local <= at { result.removedFolders.insert(id) }
      }
      for id in deletedFolders.union(result.goneFolders.keys) {
        try run("DELETE FROM main.folders WHERE id = ?", [.text(id)])
        try run("UPDATE main.folders SET parent_id = NULL WHERE parent_id = ?", [.text(id)])
        try run("UPDATE main.notebooks SET folder_id = NULL WHERE folder_id = ?", [.text(id)])
      }
      result.foldersChanged.subtract(deletedFolders.union(result.goneFolders.keys))
      try exec("COMMIT")
    } catch {
      try? exec("ROLLBACK")
      throw error
    }
    try separateNames()
    return result
  }

  /// After taking other devices' folder places: a folder whose parent isn't here goes to the top, and
  /// folders that ended up inside each other are untangled, the first found going to the top (Android's
  /// `untangleFolders`).
  func untangleFolders() throws {
    var parent: [String: String?] = [:]
    for (id, p) in try query("SELECT id, parent_id FROM main.folders", [], { ($0.text(0) ?? "", $0.text(1)) }) { parent[id] = p }
    for id in parent.keys.sorted() {
      guard let p = parent[id] ?? nil else { continue }
      var tangled = parent[p] == nil
      var seen: Set<String> = [id]
      var at: String? = p
      while !tangled, let a = at {
        if !seen.insert(a).inserted { tangled = true; break }
        at = parent[a] ?? nil
      }
      if tangled {
        parent[id] = .some(nil)
        try run("UPDATE main.folders SET parent_id = NULL WHERE id = ?", [.text(id)])
      }
    }
  }

  /// No two notebooks in one place share a name, nor two folders side by side (the older keeps the plain name).
  public func separateNames() throws {
    let notebooks = try query("SELECT id, title, IFNULL(folder_id, '') FROM notebooks WHERE deleted IS NULL AND draft = 0 ORDER BY created, id", []) {
      ($0.text(0) ?? "", $0.text(1) ?? "", $0.text(2) ?? "")
    }
    for (_, group) in Dictionary(grouping: notebooks, by: \.2) {
      var seen: [String] = []
      for (id, title, _) in group {
        let name = Names.numbered(title, taken: seen)
        if name != title { try run("UPDATE notebooks SET title=? WHERE id=?", [.text(name), .text(id)]) }
        seen.append(name)
      }
    }
    let folders = try query("SELECT id, name, IFNULL(parent_id, '') FROM folders ORDER BY created, id", []) {
      ($0.text(0) ?? "", $0.text(1) ?? "", $0.text(2) ?? "")
    }
    for (_, group) in Dictionary(grouping: folders, by: \.2) {
      var seen: [String] = []
      for (id, name0, _) in group {
        let name = Names.numbered(name0, taken: seen)
        if name != name0 { try run("UPDATE folders SET name=? WHERE id=?", [.text(name), .text(id)]) }
        seen.append(name)
      }
    }
  }

  /// A consistent copy of the whole database at [path] (for a backup).
  public func snapshot(to path: String) throws {
    try? FileManager.default.removeItem(atPath: path)
    try run("VACUUM INTO ?", [.text(path)])
  }
}

/// The backup .zip, the same as Android's `BackupArchive`: manifest.json, notes.db, settings.json,
/// and images/, thumbs/, audio/ folders.
public enum BackupArchive {
  public static let format = 1

  public enum Failure: Error, Equatable {
    /// Not a backup (no manifest or database).
    case notABackup
    /// Made by a newer version of the app.
    case tooNew
  }

  /// Where the app keeps its files.
  public struct Folders: Sendable {
    public var images: URL
    public var thumbs: URL
    public var audio: URL
    public var work: URL
    public init(images: URL, thumbs: URL, audio: URL, work: URL) {
      self.images = images
      self.thumbs = thumbs
      self.audio = audio
      self.work = work
    }
  }

  public static func fileName(_ now: Date = Date()) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd"
    return "Tali's Notes backup \(f.string(from: now)).zip"
  }

  static func manifest(notebooks: Int, now: Int64, device: String = "") -> Data {
    let by = device.isEmpty ? "" : #","device":"\#(device)""#
    return Data(#"{"format":\#(format),"created":\#(now),"notebooks":\#(notebooks),"app":"Tali's Notes"\#(by)}"#.utf8)
  }

  /// A complete backup: every notebook, picture, preview and recording, and [settingsJSON]; [device]:
  /// this install's id.
  public static func write(db: NotesDb, settingsJSON: String?, folders: Folders, now: Int64, device: String = "") throws -> Data {
    let fm = FileManager.default
    try fm.createDirectory(at: folders.work, withIntermediateDirectories: true)
    let snap = folders.work.appendingPathComponent("backup-snapshot.db")
    try db.snapshot(to: snap.path)
    defer { for s in ["", "-wal", "-shm", "-journal"] { try? fm.removeItem(atPath: snap.path + s) } }
    // Each notebook's version goes into its history, in the copy and (once it's made) here.
    let versions = try stamped(snap)
    let count = try db.scalarInt("SELECT COUNT(*) FROM notebooks WHERE deleted IS NULL AND draft = 0") ?? 0
    var z = Zip.Writer()
    z.add("manifest.json", manifest(notebooks: Int(count), now: now, device: device))
    z.add("notes.db", try Data(contentsOf: snap))
    if let s = settingsJSON { z.add("settings.json", Data(s.utf8)) }
    for (prefix, dir) in [("images/", folders.images), ("thumbs/", folders.thumbs), ("audio/", folders.audio)] {
      let names = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
      for n in names.sorted() where !n.hasPrefix(".") {
        let url = dir.appendingPathComponent(n)
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue, let d = try? Data(contentsOf: url) else { continue }
        // Pictures and recordings are already compressed.
        z.add(prefix + n, d, deflate: prefix == "thumbs/" ? false : !(n.hasSuffix(".jpg") || n.hasSuffix(".m4a")))
      }
    }
    for (id, v) in versions { try db.shared(id, v.version, v.hash) }
    return z.finished()
  }

  private static func stamped(_ snap: URL) throws -> [(String, NotesDb.Version)] {
    let copy = try NotesDb(rawPath: snap.path)
    // One plain file, all written in it once this is closed.
    _ = try copy.query("PRAGMA journal_mode=DELETE", []) { _ in () }
    try copy.exec("CREATE TABLE IF NOT EXISTS \(NotesDb.historyTable)")
    return try copy.query("SELECT id FROM notebooks WHERE draft = 0", []) { $0.text(0) ?? "" }.compactMap { id in try copy.stamp(id).map { (id, $0) } }
  }

  /// A backup of one notebook (for the per-notebook Google Drive backup, Android's `writeNotebook`):
  /// a database holding only that notebook and its items (plus every folder, so it lands back in its
  /// folder), with only its own pictures (and the PDFs or presentations they came from), recordings and
  /// preview. [snapshot] is a copy of the database made for this run. Restoring it is the same merge
  /// as any backup.
  public static func writeNotebook(snapshot: URL, notebook id: String, folders: Folders, now: Int64) throws -> Data {
    try notebookFile(snapshot: snapshot, notebook: id, folders: folders, now: now).data
  }

  /// The same, and the version it holds: once it's where other devices can read it, tell `NotesDb.shared`.
  public static func notebookFile(snapshot: URL, notebook id: String, folders: Folders, now: Int64) throws -> (data: Data, version: NotesDb.Version?) {
    let one = try pruned(snapshot: snapshot, notebook: id, folders: folders)
    let rows = one.rows
    var images = files(in: rows, kind: PictureRow.kind)
    // The kept PDF (or presentation) behind imported pages, so they stay sharp after a restore.
    let sources = Set(images.compactMap { PictureRow.pdfSource(of: $0)?.pdf })
    for s in sources.sorted() { images += ["pdf-\(s).pdf", "pdf-\(s).pptx"] }
    let data = zipUp(
      db: one.bytes, settingsJSON: nil, notebooks: 1, now: now,
      entries: [("images/", folders.images, images), ("audio/", folders.audio, files(in: rows, kind: MemoRow.kind)), ("thumbs/", folders.thumbs, ["\(id).png"])])
    return (data, one.version)
  }

  /// Her settings (pens, colours, shapes, papers and the pictures her papers use) and folders, with
  /// no notebooks (Android's `writeSettings`). Only pictures named in [settingsJSON] go in.
  /// [goneFolders]: folders deleted on this device (id → when), so other devices delete them too
  /// (`deleted-folders.json`, as Android's).
  public static func writeSettings(snapshot: URL, settingsJSON: String, folders: Folders, now: Int64, goneFolders: [String: Int64] = [:]) throws -> Data {
    let one = try pruned(snapshot: snapshot, notebook: nil, folders: folders)
    let names = ((try? FileManager.default.contentsOfDirectory(atPath: folders.images.path)) ?? []).filter { !$0.hasPrefix(".") && settingsJSON.contains($0) }
    let gone = (try? JSONSerialization.data(withJSONObject: goneFolders.mapValues { NSNumber(value: $0) }, options: [.sortedKeys])) ?? Data("{}".utf8)
    return zipUp(
      db: one.bytes, settingsJSON: settingsJSON, notebooks: 0, now: now, entries: [("images/", folders.images, names.sorted())],
      extra: [(goneFoldersEntry, gone)])
  }

  static let goneFoldersEntry = "deleted-folders.json"

  /// The file names [rows] of [kind] keep their media in (their payload's "file").
  static func files(in rows: [ItemRow], kind: Int) -> [String] {
    var seen = Set<String>()
    return rows.filter { $0.kind == kind }.compactMap { row in
      guard let o = try? JSONSerialization.jsonObject(with: row.payload) as? [String: Any], let f = o["file"] as? String, seen.insert(f).inserted else { return nil }
      return f
    }
  }

  /// A fresh database with every folder and only [notebook]'s notebook and items (none for nil),
  /// copied from [snapshot] column by column by name (a database upgraded over time has them in
  /// another order than a new one). Returns its bytes and the notebook's items.
  static func pruned(snapshot: URL, notebook: String?, folders: Folders) throws -> (bytes: Data, rows: [ItemRow], version: NotesDb.Version?) {
    let fm = FileManager.default
    try fm.createDirectory(at: folders.work, withIntermediateDirectories: true)
    let path = folders.work.appendingPathComponent("pruned-\(UUID().uuidString).db").path
    defer { for s in ["", "-wal", "-shm", "-journal"] { try? fm.removeItem(atPath: path + s) } }
    let out = try NotesDb(path: path)
    try out.exec("ATTACH DATABASE '\(snapshot.path.replacingOccurrences(of: "'", with: "''"))' AS src")
    do {
      func copy(_ table: String, _ clause: String, _ args: [NotesDb.Value]) throws {
        let mine = try out.query("PRAGMA main.table_info(\(table))", []) { $0.text(1) ?? "" }
        let theirs = Set(try out.query("PRAGMA src.table_info(\(table))", []) { $0.text(1) ?? "" })
        let cols = mine.filter(theirs.contains).joined(separator: ",")
        // No columns in common means the copy read from is gone or empty: stop rather than back up nothing.
        guard !cols.isEmpty else { throw Failure.notABackup }
        try out.run("INSERT INTO main.\(table) (\(cols)) SELECT \(cols) FROM src.\(table) \(clause)", args)
      }
      try copy("folders", "", [])
      if let notebook {
        try copy("notebooks", "WHERE id = ?", [.text(notebook)])
        try copy("items", "WHERE notebook_id = ?", [.text(notebook)])
        if try out.scalarInt("SELECT COUNT(*) FROM src.sqlite_master WHERE type = 'table' AND name = 'history'") == 1 {
          try copy("history", "WHERE notebook_id = ?", [.text(notebook)])
        }
      }
    } catch {
      try? out.exec("DETACH DATABASE src")
      throw error
    }
    try out.exec("DETACH DATABASE src")
    let version = try notebook.flatMap { try out.stamp($0) }
    return (try out.copyBytes(), try notebook.map { try out.items(of: $0) } ?? [], version)
  }

  private static func zipUp(
    db: Data, settingsJSON: String?, notebooks: Int, now: Int64, entries: [(String, URL, [String])], extra: [(String, Data)] = []
  ) -> Data {
    let fm = FileManager.default
    var z = Zip.Writer()
    z.add("manifest.json", manifest(notebooks: notebooks, now: now))
    z.add("notes.db", db)
    if let s = settingsJSON { z.add("settings.json", Data(s.utf8)) }
    for (name, data) in extra { z.add(name, data) }
    for (prefix, dir, names) in entries {
      for n in names where !n.isEmpty && !n.hasPrefix(".") && !n.contains("/") {
        let url = dir.appendingPathComponent(n)
        guard fm.fileExists(atPath: url.path), let d = try? Data(contentsOf: url) else { continue }
        z.add(prefix + n, d, deflate: prefix == "thumbs/" ? false : !(n.hasSuffix(".jpg") || n.hasSuffix(".m4a") || n.hasSuffix(".png")))
      }
    }
    return z.finished()
  }

  /// Restores [zip] by merging into [db]. Returns the merge and the backup's settings.json, if any.
  public static func restore(_ zip: Data, into db: NotesDb, folders: Folders, deletedFolders: Set<String> = []) throws -> (MergeResult, String?) {
    let fm = FileManager.default
    let z: Zip.Reader
    do { z = try Zip.Reader(zip) } catch { throw Failure.notABackup }
    guard let m = try? z.read("manifest.json"), let obj = try? JSONSerialization.jsonObject(with: m) as? [String: Any] else { throw Failure.notABackup }
    if let f = obj["format"] as? Int, f > format { throw Failure.tooNew }
    guard let dbData = try? z.read("notes.db") else { throw Failure.notABackup }
    let work = folders.work.appendingPathComponent("restore-\(UUID().uuidString)")
    try fm.createDirectory(at: work, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: work) }
    for dir in [folders.images, folders.thumbs, folders.audio] { try fm.createDirectory(at: dir, withIntermediateDirectories: true) }
    let dbURL = work.appendingPathComponent("notes.db")
    try dbData.write(to: dbURL)
    // Bring an older backup's tables up to date first (a newer schema can't be read).
    do {
      let old = try NotesDb(path: dbURL.path)
      if (try old.scalarInt("PRAGMA user_version") ?? 0) > Int64(NotesDb.version) { throw Failure.tooNew }
    } catch let e as Failure {
      throw e
    } catch {
      throw Failure.notABackup
    }
    var thumbs: [String: Zip.Entry] = [:]
    for e in z.entries where !e.isDirectory {
      // Only ever write plain file names into our own folders.
      let base = (e.name as NSString).lastPathComponent
      if base.isEmpty || base.hasPrefix(".") || e.name.contains("..") { continue }
      if e.name.hasPrefix("images/") || e.name.hasPrefix("audio/") {
        let target = (e.name.hasPrefix("images/") ? folders.images : folders.audio).appendingPathComponent(base)
        if !fm.fileExists(atPath: target.path) { try z.read(e).write(to: target) }
      } else if e.name.hasPrefix("thumbs/") {
        thumbs[base] = e
      }
    }
    var gone: [String: Int64] = [:]
    if let d = try? z.read(goneFoldersEntry), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
      for (k, v) in o { if let n = v as? NSNumber { gone[k] = n.int64Value } }
    }
    let result = try db.merge(from: dbURL.path, deletedFolders: deletedFolders, goneElsewhere: gone)
    // A version kept beside its notebook has its own preview: the one shown here until now, or the backup's.
    for c in result.copies {
      let own = folders.thumbs.appendingPathComponent("\(c.id).png")
      try? fm.removeItem(at: own)
      if c.fromBackup {
        if let e = thumbs["\(c.of).png"] { try? z.read(e).write(to: own) }
      } else {
        try? fm.copyItem(at: folders.thumbs.appendingPathComponent("\(c.of).png"), to: own)
      }
    }
    for (name, e) in thumbs where result.changed.contains((name as NSString).deletingPathExtension) {
      try? z.read(e).write(to: folders.thumbs.appendingPathComponent(name))
    }
    let settings = (try? z.read("settings.json")).map { String(decoding: $0, as: UTF8.self) }
    return (result, settings)
  }
}
