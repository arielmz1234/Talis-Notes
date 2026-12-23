import Foundation
import Testing
@testable import TaliCore

struct BackupTests {
  private func folders() -> BackupArchive.Folders {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("backup-test-\(UUID().uuidString)")
    let f = BackupArchive.Folders(
      images: base.appendingPathComponent("images"), thumbs: base.appendingPathComponent("thumbs"), audio: base.appendingPathComponent("audio"),
      work: base.appendingPathComponent("work"))
    for d in [f.images, f.thumbs, f.audio, f.work] { try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
    return f
  }

  private func notebook(_ id: String, _ title: String, updated: Int64, folder: String? = nil) -> NotebookMeta {
    NotebookMeta(id: id, title: title, created: updated, updated: updated, cover: Covers.soft[0], paper: .GRID, folderId: folder)
  }

  private func row(_ id: String) -> ItemRow {
    ItemRow(id: id, z: 1, kind: 0, pen: "FINELINER", color: -1, size: 2.4, payload: InkCodecTests.androidStroke, l: 0, t: 0, r: 1, b: 1)
  }

  /// Several items changed at once, in the background: what's read next sees it done, and a change
  /// that can't be saved leaves nothing half done.
  @Test func aChangeIsSavedInOneGo() throws {
    let db = try NotesDb(path: ":memory:")
    try db.insert(notebook("a", "Beams", updated: 10))
    for id in ["1", "2", "3"] { try db.put(row(id), in: "a") }
    var moved = row("2")
    moved.l = 40
    let rows = [moved, row("4")]
    db.change(remove: ["1", "3"], put: { rows }, in: "a") { error in Issue.record("\(error)") }
    let now = try db.items(of: "a")
    #expect(Set(now.map(\.id)) == ["2", "4"])
    #expect(now.first { $0.id == "2" }?.l == 40)
    // A notebook that isn't there: the removal in the same change is taken back too.
    db.change(remove: ["2"], put: { rows }, in: "nowhere") { _ in }
    #expect(Set(try db.items(of: "a").map(\.id)) == ["2", "4"])
    // And the next one still works.
    db.change(remove: ["2"], put: { [] }, in: "a") { error in Issue.record("\(error)") }
    #expect(try db.items(of: "a").map(\.id) == ["4"])
  }

  /// A folder deleted here stays deleted when a backup that still has it is merged (Tali, 9 Dec 2026).
  @Test func aDeletedFolderIsNotBroughtBack() throws {
    let here = folders()
    let db = try NotesDb(path: ":memory:")
    try db.insert(Folder(id: "f", name: "Statics", color: 1, position: 0))
    try db.insert(Folder(id: "g", name: "Week 1", color: 1, position: 0, parentId: "f"))
    try db.insert(Folder(id: "k", name: "Dynamics", color: 1, position: 1))
    try db.insert(notebook("a", "Beams", updated: 10, folder: "g"))
    let zip = try BackupArchive.write(db: db, settingsJSON: nil, folders: here, now: 1)

    let other = try NotesDb(path: ":memory:")
    try other.insert(Folder(id: "k", name: "Dynamics", color: 1, position: 1))
    _ = try BackupArchive.restore(zip, into: other, folders: folders(), deletedFolders: ["f", "g"])
    #expect(try other.folders().map(\.id) == ["k"])
    #expect(try other.notebooks().first?.folderId == nil)
  }

  /// Deletes follow across devices (10 Dec 2026, as Android's `DeleteSyncTest`): a notebook put in
  /// Recently deleted there goes there here, brought back there it comes back, and one changed here
  /// after the delete stays.
  @Test func deletesAndBringBacksFollow() throws {
    let here = try NotesDb(path: ":memory:")
    try here.insert(notebook("a", "Beams", updated: 10))
    try here.insert(notebook("b", "Trusses", updated: 10))
    try here.insert(notebook("c", "Fluids", updated: 50))
    try here.setDeleted("b", 5, at: 10)
    let there = try NotesDb(path: ":memory:")
    try there.insert(notebook("a", "Beams", updated: 10))
    try there.insert(notebook("b", "Trusses", updated: 10))
    try there.insert(notebook("c", "Fluids", updated: 10))
    try there.setDeleted("a", 20, at: 20)
    try there.setDeleted("b", nil, at: 30)
    try there.setDeleted("c", 20, at: 20)
    let zip = try BackupArchive.write(db: there, settingsJSON: nil, folders: folders(), now: 1)
    let (r, _) = try BackupArchive.restore(zip, into: here, folders: folders())
    #expect(r.trashed == ["a"], "reported, so the library puffs it away")
    #expect(r.restored == ["b"])
    let got = Dictionary(uniqueKeysWithValues: try here.notebooks().map { ($0.id, $0) })
    #expect(got["a"]?.deleted == 20, "deleted there: in Recently deleted here")
    #expect(got["b"]?.deleted == nil, "brought back there: back here")
    #expect(got["c"]?.deleted == nil, "changed here after the delete: stays")
  }

  /// A folder deleted on another device goes here too, unless changed here since.
  @Test func aFolderDeletedElsewhereGoesHere() throws {
    let fs = folders()
    let there = try NotesDb(path: ":memory:")
    let snap = fs.work.appendingPathComponent("snap.db")
    try there.insert(Folder(id: "k", name: "Dynamics", color: 1, position: 1, updated: 100))
    try there.snapshot(to: snap.path)
    let zip = try BackupArchive.writeSettings(snapshot: snap, settingsJSON: "{}", folders: fs, now: 1, goneFolders: ["f": 200, "k": 50])
    let here = try NotesDb(path: ":memory:")
    try here.insert(Folder(id: "f", name: "Statics", color: 1, position: 0, updated: 100))
    try here.insert(Folder(id: "k", name: "Dynamics", color: 1, position: 1, updated: 100))
    let (r, _) = try BackupArchive.restore(zip, into: here, folders: folders())
    #expect(try here.folders().map(\.id) == ["k"])
    #expect(r.goneFolders == ["f": 200])
    #expect(r.removedFolders == ["f"])
  }

  /// Folders follow the newest change across devices (10 Dec 2026): a newer copy brings its order,
  /// name and colour; an older one changes nothing; folders left inside each other are untangled.
  @Test func foldersFollowTheNewestChange() throws {
    let db = try NotesDb(path: ":memory:")
    try db.insert(Folder(id: "a", name: "Statics", color: 1, position: 0, updated: 100))
    try db.insert(Folder(id: "b", name: "Dynamics", color: 1, position: 1, updated: 100))
    try db.insert(Folder(id: "c", name: "Fluids", color: 1, position: 2, updated: 300))
    try db.insert(notebook("n", "Beams", updated: 10))
    let other = try NotesDb(path: ":memory:")
    // There: Fluids first (but changed before here did), Statics renamed and recoloured later.
    try other.insert(Folder(id: "a", name: "Statics I", color: 7, position: 2, updated: 200))
    try other.insert(Folder(id: "b", name: "Dynamics", color: 1, position: 1, updated: 100))
    try other.insert(Folder(id: "c", name: "Fluids", color: 1, position: 0, updated: 250))
    try other.insert(notebook("n", "Beams", updated: 10))
    let zip = try BackupArchive.write(db: other, settingsJSON: nil, folders: folders(), now: 1)
    let (r, _) = try BackupArchive.restore(zip, into: db, folders: folders())
    #expect(r.foldersChanged == ["a"], "only the folder that really changed is reported")
    let got = Dictionary(uniqueKeysWithValues: try db.folders().map { ($0.id, $0) })
    #expect(got["a"]?.name == "Statics I")
    #expect(got["a"]?.color == 7)
    #expect(got["a"]?.position == 2)
    #expect(got["c"]?.position == 2, "an older copy changes nothing")

    // Here A inside B; there, later, B inside A: untangled, one at the top.
    let x = try NotesDb(path: ":memory:")
    try x.insert(Folder(id: "a", name: "A", color: 1, position: 0, parentId: "b", updated: 100))
    try x.insert(Folder(id: "b", name: "B", color: 1, position: 1, updated: 100))
    try x.insert(notebook("n", "Beams", updated: 10))
    let y = try NotesDb(path: ":memory:")
    try y.insert(Folder(id: "a", name: "A", color: 1, position: 0, parentId: "b", updated: 100))
    try y.insert(Folder(id: "b", name: "B", color: 1, position: 1, parentId: "a", updated: 200))
    try y.insert(notebook("n", "Beams", updated: 10))
    _ = try BackupArchive.restore(try BackupArchive.write(db: y, settingsJSON: nil, folders: folders(), now: 1), into: x, folders: folders())
    let parents = try x.folders().map(\.parentId)
    #expect(parents.contains(nil))
    #expect(parents.compactMap { $0 }.count <= 1)
  }

  @Test func aBackupRestoresIntoAnotherDevice() throws {
    let here = folders()
    let db = try NotesDb(path: ":memory:")
    try db.insert(Folder(id: "f", name: "Statics", color: 1, position: 0))
    try db.insert(notebook("a", "Beams", updated: 10, folder: "f"))
    try db.put(row("i1"), in: "a")
    try Data([9, 9]).write(to: here.images.appendingPathComponent("pic.jpg"))
    try Data([7]).write(to: here.thumbs.appendingPathComponent("a.png"))
    let zip = try BackupArchive.write(db: db, settingsJSON: #"{"pens":[]}"#, folders: here, now: 123)

    let there = folders()
    let other = try NotesDb(path: ":memory:")
    let (result, settings) = try BackupArchive.restore(zip, into: other, folders: there)
    #expect(result.added == 1)
    #expect(settings == #"{"pens":[]}"#)
    #expect(try other.notebooks().map(\.title) == ["Beams"])
    #expect(try other.folders().map(\.name) == ["Statics"])
    #expect(try other.items(of: "a").first?.payload == InkCodecTests.androidStroke)
    #expect(FileManager.default.contents(atPath: there.images.appendingPathComponent("pic.jpg").path) == Data([9, 9]))
    #expect(FileManager.default.contents(atPath: there.thumbs.appendingPathComponent("a.png").path) == Data([7]))
  }

  @Test func mergingKeepsTheNewerCopyAndNeverDeletes() throws {
    let f = folders()
    let backup = try NotesDb(path: ":memory:")
    try backup.insert(notebook("a", "Old here, newer in backup", updated: 50))
    try backup.insert(notebook("b", "Newer here", updated: 5))
    let zip = try BackupArchive.write(db: backup, settingsJSON: nil, folders: f, now: 1)

    let db = try NotesDb(path: ":memory:")
    try db.insert(notebook("a", "Old here, newer in backup", updated: 10))
    try db.insert(notebook("b", "Newer here", updated: 99))
    try db.insert(notebook("c", "Only here", updated: 1))
    let (r, _) = try BackupArchive.restore(zip, into: db, folders: folders())
    #expect(r.updated == 1)
    #expect(r.kept == 1)
    #expect(r.changed == ["a"])
    let byId = Dictionary(uniqueKeysWithValues: try db.notebooks().map { ($0.id, $0) })
    #expect(byId["a"]?.updated == 50)
    #expect(byId["b"]?.updated == 99)
    #expect(byId["c"] != nil)
  }

  @Test func namesFromABackupAreKeptApart() throws {
    let f = folders()
    let backup = try NotesDb(path: ":memory:")
    try backup.insert(notebook("x", "Statics", updated: 5))
    let zip = try BackupArchive.write(db: backup, settingsJSON: nil, folders: f, now: 1)
    let db = try NotesDb(path: ":memory:")
    try db.insert(NotebookMeta(id: "y", title: "Statics", created: 1, updated: 1, cover: 0, paper: .DOTS))
    _ = try BackupArchive.restore(zip, into: db, folders: folders())
    #expect(Set(try db.notebooks().map(\.title)) == ["Statics", "Statics (1)"])
  }

  /// A backup from an Android version with schema 7 (no page_aspect column).
  @Test func anOlderSchemaRestores() throws {
    let f = folders()
    let path = f.work.appendingPathComponent("v7.db").path
    let old = try NotesDb(rawPath: path)
    try old.exec(
      "CREATE TABLE notebooks (id TEXT PRIMARY KEY, title TEXT NOT NULL, created INTEGER NOT NULL, updated INTEGER NOT NULL, cover INTEGER NOT NULL, paper TEXT NOT NULL, viewport TEXT, thumb INTEGER NOT NULL DEFAULT 0, folder_id TEXT, deleted INTEGER, pages INTEGER, dark INTEGER NOT NULL DEFAULT 0, landscape INTEGER NOT NULL DEFAULT 0, draft INTEGER NOT NULL DEFAULT 0, kind TEXT)"
    )
    try old.exec("CREATE TABLE folders (id TEXT PRIMARY KEY, name TEXT NOT NULL, color INTEGER NOT NULL, created INTEGER NOT NULL, position INTEGER NOT NULL, parent_id TEXT)")
    try old.exec(
      "CREATE TABLE items (id TEXT PRIMARY KEY, notebook_id TEXT NOT NULL, z INTEGER NOT NULL, kind INTEGER NOT NULL, pen TEXT, color INTEGER NOT NULL, size REAL NOT NULL, payload BLOB NOT NULL, l REAL NOT NULL, t REAL NOT NULL, r REAL NOT NULL, b REAL NOT NULL)"
    )
    try old.exec("INSERT INTO notebooks (id,title,created,updated,cover,paper,pages) VALUES ('n','History essay',1,2,-1729608,'LINES',1)")
    try old.exec("PRAGMA user_version = 7")
    var z = Zip.Writer()
    z.add("manifest.json", Data(#"{"format":1,"created":1791837393452,"notebooks":1}"#.utf8))
    z.add("notes.db", try old.copyBytes())
    let db = try NotesDb(path: ":memory:")
    let (r, _) = try BackupArchive.restore(z.finished(), into: db, folders: f)
    #expect(r.added == 1)
    let n = try db.notebooks().first
    #expect(n?.title == "History essay")
    #expect(n?.paper == .LINES)
    #expect(n?.pageAspect == nil)
    #expect(n?.cover == UInt32(bitPattern: -1_729_608))
  }

  @Test func refusesWhatIsntABackup() throws {
    var z = Zip.Writer()
    z.add("hello.txt", Data("hi".utf8))
    #expect(throws: BackupArchive.Failure.notABackup) { try BackupArchive.restore(z.finished(), into: try NotesDb(path: ":memory:"), folders: folders()) }
    var newer = Zip.Writer()
    newer.add("manifest.json", Data(#"{"format":2,"created":1,"notebooks":0}"#.utf8))
    #expect(throws: BackupArchive.Failure.tooNew) { try BackupArchive.restore(newer.finished(), into: try NotesDb(path: ":memory:"), folders: folders()) }
  }

  @Test func fileNameIsAndroids() {
    #expect(BackupArchive.fileName(Date(timeIntervalSince1970: 1_791_837_393)).hasPrefix("Tali's Notes backup 2026-"))
  }
}
