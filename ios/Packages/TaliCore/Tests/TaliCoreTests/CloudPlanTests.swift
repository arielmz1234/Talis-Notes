import Foundation
import Testing
@testable import TaliCore

struct CloudPlanTests {
  private func folders() -> BackupArchive.Folders {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("drive-test-\(UUID().uuidString)")
    let f = BackupArchive.Folders(
      images: base.appendingPathComponent("images"), thumbs: base.appendingPathComponent("thumbs"), audio: base.appendingPathComponent("audio"),
      work: base.appendingPathComponent("work"))
    for d in [f.images, f.thumbs, f.audio, f.work] { try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
    return f
  }

  private func notebook(_ id: String, _ title: String, updated: Int64, folder: String? = nil) -> NotebookMeta {
    NotebookMeta(id: id, title: title, created: updated, updated: updated, cover: Covers.soft[0], paper: .GRID, folderId: folder)
  }

  private func picture(_ id: String, _ file: String) -> ItemRow {
    PictureRow(id: id, z: 1, file: file, rect: Rect(0, 0, 10, 10)).itemRow
  }

  /// Android's `NotebookBackupTest`: one notebook's file restores just that notebook, with its own
  /// pictures and preview, into its folder.
  @Test func oneNotebooksFileRestoresJustThatNotebook() throws {
    let here = folders()
    let db = try NotesDb(path: ":memory:")
    try db.insert(Folder(id: "f", name: "Statics", color: 1, position: 0))
    try db.insert(notebook("a", "Beams", updated: 10, folder: "f"))
    try db.insert(notebook("b", "Trusses", updated: 20))
    let pdf = "0123abcd-0000-0000-0000-000000000000"
    try db.put(picture("p1", "mine.jpg"), in: "a")
    try db.put(picture("p2", "pdf-\(pdf)-p0-x.jpg"), in: "a")
    try db.put(picture("p3", "theirs.jpg"), in: "b")
    for n in ["mine.jpg", "pdf-\(pdf)-p0-x.jpg", "pdf-\(pdf).pdf", "theirs.jpg"] { try Data([1]).write(to: here.images.appendingPathComponent(n)) }
    try Data([7]).write(to: here.thumbs.appendingPathComponent("a.png"))
    try Data([8]).write(to: here.thumbs.appendingPathComponent("b.png"))
    let snap = here.work.appendingPathComponent("snap.db")
    try db.snapshot(to: snap.path)
    let zip = try BackupArchive.writeNotebook(snapshot: snap, notebook: "a", folders: here, now: 5)

    let names = Set(try Zip.Reader(zip).entries.map(\.name))
    #expect(names.contains("images/mine.jpg"))
    #expect(names.contains("images/pdf-\(pdf).pdf"))
    #expect(!names.contains("images/theirs.jpg"))
    #expect(names.contains("thumbs/a.png"))
    #expect(!names.contains("thumbs/b.png"))
    #expect(!names.contains("settings.json"))

    let there = folders()
    let other = try NotesDb(path: ":memory:")
    let (r, settings) = try BackupArchive.restore(zip, into: other, folders: there)
    #expect(r.added == 1)
    #expect(settings == nil)
    #expect(try other.notebooks().map(\.title) == ["Beams"])
    #expect(try other.notebooks().first?.folderId == "f")
    #expect(try other.folders().map(\.name) == ["Statics"])
    #expect(try other.items(of: "a").count == 2)
  }

  @Test func theSettingsFileHasFoldersAndNoNotebooks() throws {
    let here = folders()
    let db = try NotesDb(path: ":memory:")
    try db.insert(Folder(id: "f", name: "Statics", color: 1, position: 0))
    try db.insert(notebook("a", "Beams", updated: 10))
    try Data([1]).write(to: here.images.appendingPathComponent("paper-1.jpg"))
    try Data([1]).write(to: here.images.appendingPathComponent("other.jpg"))
    let snap = here.work.appendingPathComponent("snap.db")
    try db.snapshot(to: snap.path)
    let json = #"{"customPapers":[{"id":"x","name":"Mine","image":"paper-1.jpg"}]}"#
    let zip = try BackupArchive.writeSettings(snapshot: snap, settingsJSON: json, folders: here, now: 5)
    let names = Set(try Zip.Reader(zip).entries.map(\.name))
    #expect(names.contains("images/paper-1.jpg"))
    #expect(!names.contains("images/other.jpg"))
    let other = try NotesDb(path: ":memory:")
    let (r, settings) = try BackupArchive.restore(zip, into: other, folders: folders())
    #expect(r.added == 0)
    #expect(settings == json)
    #expect(try other.folders().map(\.name) == ["Statics"])
    #expect(try other.notebooks().isEmpty)
  }

  @Test func aNotebookIsSentAgainOnlyWhenItChanged() {
    let n = notebook("a", "Beams", updated: 10)
    let sent = ["a": CloudPlan.Sent(sig: CloudPlan.signature(n))]
    #expect(!CloudPlan.hasWork(live: [n], everywhere: ["a"], sent: sent, pdfOn: false, settingsChanged: false))
    var renamed = n
    renamed.title = "Beams 2"
    #expect(CloudPlan.hasWork(live: [renamed], everywhere: ["a"], sent: sent, pdfOn: false, settingsChanged: false))
    #expect(CloudPlan.hasWork(live: [n], everywhere: ["a"], sent: sent, pdfOn: true, settingsChanged: false))
    #expect(CloudPlan.hasWork(live: [n], everywhere: ["a"], sent: sent, pdfOn: false, settingsChanged: true))
    // Erased here for good: its file goes to Drive's trash.
    #expect(CloudPlan.hasWork(live: [], everywhere: [], sent: sent, pdfOn: false, settingsChanged: false))
    #expect(CloudPlan.erased(sent: sent, everywhere: []) == ["a"])
    // In Recently deleted: kept.
    #expect(CloudPlan.erased(sent: sent, everywhere: ["a"]).isEmpty)
  }

  @Test func catchingUpBringsOnlyWhatIsNewerFromAnotherDevice() {
    let remote = [
      CloudPlan.Remote(id: "1", name: "A.zip", kind: "notebook", notebook: "a", updated: 50, device: "tablet"),
      CloudPlan.Remote(id: "2", name: "B.zip", kind: "notebook", notebook: "b", updated: 50, device: "tablet"),
      CloudPlan.Remote(id: "3", name: "C.zip", kind: "notebook", notebook: "c", updated: 50, device: "ipad"),
      CloudPlan.Remote(id: "4", name: "D.zip", kind: "notebook", notebook: "d", updated: 50, device: "tablet"),
      CloudPlan.Remote(id: "5", name: "E.zip", kind: "notebook", notebook: "e", updated: 50, device: "tablet"),
      CloudPlan.Remote(id: "6", name: "F.zip", kind: "notebook", notebook: "f", updated: 50, device: "tablet"),
      CloudPlan.Remote(id: "7", name: "F.pdf", kind: "pdf", notebook: "f"),
    ]
    let local: [String: Int64] = ["a": 10, "b": 90, "c": 10, "f": 60]
    let sent = ["e": CloudPlan.Sent(sig: "x")]
    let bring = CloudPlan.toBring(remote: remote, local: local, sent: sent, me: "ipad", looked: ["f": 50]) { id, v in id == "b" && v == 50 }.map(\.notebook)
    // a: not seen here; b: already part of the one here; c: sent from here; d: new here; e: erased here; f: looked at already.
    #expect(bring == ["a", "d"])
    // An older version this device never saw may hold another device's writing: it's looked at too.
    #expect(CloudPlan.toBring(remote: remote, local: local, sent: sent, me: "ipad").map(\.notebook) == ["a", "b", "d", "f"])
  }

  @Test func settingsComeInOnlyFromAnotherDeviceAndOnlyOnce() {
    let s = CloudPlan.Remote(id: "s", name: CloudPlan.settingsName, kind: "settings", updated: 100, device: "tablet")
    #expect(CloudPlan.settingsToBring(remote: [s], me: "ipad", seen: 50)?.id == "s")
    #expect(CloudPlan.settingsToBring(remote: [s], me: "ipad", seen: 100) == nil)
    #expect(CloudPlan.settingsToBring(remote: [s], me: "tablet", seen: 0) == nil)
  }

  @Test func driveListingsAreReadLikeAndroidWritesThem() {
    let o: [String: Any] = ["id": "x", "name": "Beams.zip", "appProperties": ["tali": "notebook", "notebookId": "a", "updated": "123", "device": "d"]]
    #expect(CloudPlan.Remote(json: o) == CloudPlan.Remote(id: "x", name: "Beams.zip", kind: "notebook", notebook: "a", updated: 123, device: "d"))
    #expect(CloudPlan.fileName("Unit 1/2") == "Unit 1-2")
    #expect(CloudPlan.quoted("Tali's Notes") == #"'Tali\'s Notes'"#)
  }
}
