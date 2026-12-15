import Foundation
import Testing
@testable import TaliCore

/// A notebook changed on two devices that share a backup keeps both versions: the newer under its
/// name, the other as "Name (conflict)". One device simply being behind is never a conflict.
/// (The same cases as Android's `ConflictTest`.)
struct ConflictTests {
  private func folders() -> BackupArchive.Folders {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("conflict-test-\(UUID().uuidString)")
    let f = BackupArchive.Folders(
      images: base.appendingPathComponent("images"), thumbs: base.appendingPathComponent("thumbs"), audio: base.appendingPathComponent("audio"),
      work: base.appendingPathComponent("work"))
    for d in [f.images, f.thumbs, f.audio, f.work] { try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
    return f
  }

  private func write(_ db: NotesDb, _ text: String, at: Int64, in notebook: String = "nb") throws {
    try db.put(ItemRow(id: "item-\(text)", z: 1, kind: 3, pen: nil, color: 0, size: 0, payload: Data(text.utf8), l: 0, t: 0, r: 1, b: 1), in: notebook)
    try db.run("UPDATE notebooks SET updated = ? WHERE id = ?", [.int(at), .text(notebook)])
  }

  private func words(_ db: NotesDb, _ id: String = "nb") throws -> Set<String> { Set(try db.items(of: id).map { String(decoding: $0.payload, as: UTF8.self) }) }

  /// The notebook's file as a backup holds it, known there as sent.
  private func send(_ db: NotesDb, _ f: BackupArchive.Folders, _ id: String = "nb") throws -> Data {
    let snap = f.work.appendingPathComponent("snap-\(UUID().uuidString).db")
    try db.snapshot(to: snap.path)
    let (data, version) = try BackupArchive.notebookFile(snapshot: snap, notebook: id, folders: f, now: 1)
    if let version { try db.shared(id, version.version, version.hash) }
    return data
  }

  private struct Devices {
    var here: NotesDb, there: NotesDb
    var hereFiles: BackupArchive.Folders, thereFiles: BackupArchive.Folders
    var base: Data
  }

  /// Two devices with the same notebook, written once at 1000 and sent from here to there.
  private func start() throws -> Devices {
    let here = try NotesDb(path: ":memory:"), there = try NotesDb(path: ":memory:")
    let a = folders(), b = folders()
    try here.insert(NotebookMeta(id: "nb", title: "Statics", created: 500, updated: 500, cover: Covers.soft[0], paper: .GRID))
    try write(here, "first", at: 1000)
    let base = try send(here, a)
    let (r, _) = try BackupArchive.restore(base, into: there, folders: b)
    #expect(r.added == 1)
    return Devices(here: here, there: there, hereFiles: a, thereFiles: b, base: base)
  }

  @Test func changedOnBothKeepsBoth() throws {
    let d = try start()
    try Data("here".utf8).write(to: d.hereFiles.thumbs.appendingPathComponent("nb.png"))
    try Data("there".utf8).write(to: d.thereFiles.thumbs.appendingPathComponent("nb.png"))
    try write(d.here, "here", at: 2000)
    try write(d.there, "there", at: 3000)
    let (r, _) = try BackupArchive.restore(try send(d.there, d.thereFiles), into: d.here, folders: d.hereFiles)
    #expect(r.conflicts.map(\.title) == ["Statics"])
    #expect(try words(d.here) == ["first", "there"], "the newer one keeps the name")
    let copy = try #require(try d.here.notebooks().first { $0.id != "nb" })
    #expect(copy.title == "Statics (conflict)")
    #expect(try words(d.here, copy.id) == ["first", "here"])
    #expect(r.resend == ["nb"], "what both hold goes back to the backup")
    // Each keeps its own preview.
    #expect(try Data(contentsOf: d.hereFiles.thumbs.appendingPathComponent("\(copy.id).png")) == Data("here".utf8))
    #expect(try Data(contentsOf: d.hereFiles.thumbs.appendingPathComponent("nb.png")) == Data("there".utf8))
  }

  @Test func theOlderVersionFromTheBackupIsKeptToo() throws {
    let d = try start()
    try write(d.there, "there", at: 2000)
    try write(d.here, "here", at: 3000)
    let (r, _) = try BackupArchive.restore(try send(d.there, d.thereFiles), into: d.here, folders: d.hereFiles)
    #expect(r.conflicts.count == 1 && r.conflicts[0].fromBackup)
    #expect(try words(d.here) == ["first", "here"])
    #expect(try words(d.here, try #require(r.conflicts.first).id) == ["first", "there"])
  }

  @Test func theSameConflictIsMetOnlyOnceAndBothDevicesEndAlike() throws {
    let d = try start()
    try write(d.here, "here", at: 2000)
    try write(d.there, "there", at: 3000)
    let theirs = try send(d.there, d.thereFiles)
    let (first, _) = try BackupArchive.restore(theirs, into: d.here, folders: d.hereFiles)
    let (again, _) = try BackupArchive.restore(theirs, into: d.here, folders: d.hereFiles)
    #expect(again.copies.isEmpty)
    #expect(try d.here.notebooks().count == 2)
    // The other device takes what comes back, and the copy, with no second conflict.
    let copy = try #require(first.copies.first).id
    for id in ["nb", copy] {
      let (r, _) = try BackupArchive.restore(try send(d.here, d.hereFiles, id), into: d.there, folders: d.thereFiles)
      #expect(r.copies.isEmpty)
    }
    #expect(try Set(d.there.notebooks().map(\.title)) == ["Statics", "Statics (conflict)"])
    #expect(try words(d.there) == words(d.here))
    #expect(try words(d.there, copy) == ["first", "here"])
  }

  /// Both notice at once: the same copy, not one each.
  @Test func bothDevicesMeetingItMakeTheSameCopy() throws {
    let d = try start()
    try write(d.here, "here", at: 2000)
    try write(d.there, "there", at: 3000)
    let mine = try send(d.here, d.hereFiles), theirs = try send(d.there, d.thereFiles)
    let (a, _) = try BackupArchive.restore(theirs, into: d.here, folders: d.hereFiles)
    let (b, _) = try BackupArchive.restore(mine, into: d.there, folders: d.thereFiles)
    #expect(a.copies.map(\.id) == b.copies.map(\.id))
    let copy = try #require(a.copies.first).id
    #expect(try words(d.here, copy) == words(d.there, copy))
    #expect(try words(d.here) == words(d.there))
  }

  @Test func oneDeviceBeingBehindIsNoConflict() throws {
    let d = try start()
    try write(d.there, "there", at: 2000)
    let (r, _) = try BackupArchive.restore(try send(d.there, d.thereFiles), into: d.here, folders: d.hereFiles)
    #expect(r.copies.isEmpty && r.updated == 1)
    #expect(try words(d.here) == ["first", "there"])
    try write(d.here, "here", at: 3000)
    let (older, _) = try BackupArchive.restore(d.base, into: d.here, folders: d.hereFiles)
    #expect(older.copies.isEmpty && older.kept == 1)
    #expect(try words(d.here) == ["first", "there", "here"])
  }

  @Test func aDeviceWithASlowClockStillCounts() throws {
    let d = try start()
    // It had our version and wrote on, but its clock says earlier.
    try write(d.there, "there", at: 900)
    let (r, _) = try BackupArchive.restore(try send(d.there, d.thereFiles), into: d.here, folders: d.hereFiles)
    #expect(r.copies.isEmpty)
    #expect(try words(d.here) == ["first", "there"])
  }

  @Test func renamedThereAndWrittenHereIsNoConflict() throws {
    let d = try start()
    try write(d.here, "here", at: 2000)
    try d.there.setTitle("nb", "Statics 2", at: 3000)
    let (r, _) = try BackupArchive.restore(try send(d.there, d.thereFiles), into: d.here, folders: d.hereFiles)
    #expect(r.copies.isEmpty)
    let all = try d.here.notebooks()
    #expect(all.map(\.title) == ["Statics 2"])
    #expect(all.first?.updated == 3001)
    #expect(try words(d.here) == ["first", "here"])
    #expect(r.resend == ["nb"])
  }

  @Test func writingThereSurvivesADeleteHere() throws {
    let d = try start()
    try write(d.there, "there", at: 2000)
    try d.here.setDeleted("nb", 3000, at: 3000)
    let (r, _) = try BackupArchive.restore(try send(d.there, d.thereFiles), into: d.here, folders: d.hereFiles)
    #expect(r.copies.isEmpty)
    #expect(r.restored == ["nb"])
    #expect(try d.here.notebooks().first?.deleted == nil)
    #expect(try words(d.here) == ["first", "there"])
  }

  @Test func aDeleteThereStillDeletesHere() throws {
    let d = try start()
    try d.there.setDeleted("nb", 2000, at: 2000)
    let (r, _) = try BackupArchive.restore(try send(d.there, d.thereFiles), into: d.here, folders: d.hereFiles)
    #expect(r.trashed == ["nb"] && r.copies.isEmpty)
  }

  /// A fill kept with the other version still knows its own outline.
  @Test func aKeptFillKnowsItsOutline() throws {
    let db = try NotesDb(path: ":memory:")
    let stroke = ItemRow(id: "s1", z: 1, kind: 0, pen: nil, color: 0, size: 1, payload: Data(), l: 0, t: 0, r: 1, b: 1)
    let fill = ItemRow(id: "f1", z: 0, kind: PictureRow.kind, pen: nil, color: 0, size: 0, payload: Data(#"{"file":"fill.png","walls":["s1","gone"]}"#.utf8), l: 0, t: 0, r: 1, b: 1)
    let rows = db.copyRows([stroke, fill], to: "copy")
    #expect(rows[0].id == copiedItemId("copy", "s1"))
    #expect(String(decoding: rows[1].payload, as: UTF8.self) == #"{"file":"fill.png","walls":["\#(rows[0].id)","gone"]}"#)
  }

  /// The Android app works these out too (its `ConflictTest` has the same values): the two share backups.
  @Test func theSameValuesAsAndroid() throws {
    #expect(conflictId("nb", 42) == "652738f4-a76c-3832-b617-a50a4c0d2b3b")
    let db = try NotesDb(path: ":memory:")
    try db.insert(NotebookMeta(id: "nb", title: "x", created: 1, updated: 1, cover: 0, paper: .GRID))
    try db.put(ItemRow(id: "b", z: -2, kind: 4, pen: nil, color: 7, size: 0, payload: Data("{}".utf8), l: 0, t: 0, r: 1, b: 1), in: "nb")
    try db.put(ItemRow(id: "a", z: 1, kind: 0, pen: "BALLPOINT", color: -16_777_216, size: 2.5, payload: Data([1, 2, 3]), l: 0, t: 0, r: 1, b: 1), in: "nb")
    #expect(try db.contentHash("nb") == "e6826f2ee647a864d942272212c7ff75")
  }

  @Test func onlyTheNewestVersionsAreKeptAndGoWithTheNotebook() throws {
    let db = try NotesDb(path: ":memory:")
    try db.insert(NotebookMeta(id: "nb", title: "x", created: 1, updated: 1, cover: 0, paper: .GRID))
    for v in 1...130 { try db.shared("nb", Int64(v), nil) }
    #expect(try db.history(of: "nb").versions.count == 120)
    #expect(!db.includes("nb", 10) && db.includes("nb", 11))
    try db.erase("nb")
    #expect(try db.history(of: "nb").versions.isEmpty)
  }

  @Test func namesInTheAppsLanguage() {
    let names = ConflictNames(one: "%@ (conflict)", more: "%@ (conflict %#)", words: ["conflict", "התנגשות"])
    #expect(names.name("Statics", taken: []) == "Statics (conflict)")
    #expect(names.name("Statics", taken: ["statics (conflict)"]) == "Statics (conflict 2)")
    #expect(names.name("Statics (התנגשות)", taken: ["Statics (conflict)"]) == "Statics (conflict 2)", "a conflict of a conflict, in any language")
    #expect(names.stem("Statics (conflict 12)") == "Statics")
    #expect(names.stem("Statics (week 2)") == nil)
    let hebrew = ConflictNames(one: "%@ (התנגשות)", more: "%@ (התנגשות %#)", words: ["conflict", "התנגשות"])
    #expect(hebrew.name("סטטיקה", taken: []) == "סטטיקה (התנגשות)")
  }
}
