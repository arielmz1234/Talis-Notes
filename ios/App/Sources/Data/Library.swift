import Foundation
import Observation
import UIKit
import TaliCore

/// What the library shows on the left: every notebook, starred ones, Recently deleted, or a folder.
enum Shelf: Hashable {
  case all, starred, trash
  case folder(String)
  /// Every top-level folder as tiles, as if one folder held them all.
  case allFolders
}

/// The library's state: notebooks and folders from the database, kept in step after every change.
@MainActor @Observable
final class Library {
  let db: NotesDb
  private(set) var notebooks: [NotebookMeta] = []
  private(set) var trash: [NotebookMeta] = []
  private(set) var folders: [Folder] = []
  /// Notebooks and folders another device's changes took out of what's on screen (deleted, moved
  /// away, brought back out of Recently deleted), kept as they were while they puff away (see `reload`).
  @ObservationIgnored var lingering: Set<String> = []
  /// What another device's changes brought into what's on screen, and when: it arrives on mist.
  @ObservationIgnored private var cameIn: Set<String> = []
  @ObservationIgnored private var cameInAt = Date.distantPast

  /// Came into view with the last sync (only just now, not when scrolled back to later).
  func arrivedBySync(_ id: String) -> Bool { cameIn.contains(id) && Date().timeIntervalSince(cameInAt) < 1.5 }

  /// After another device's changes were merged in: what left the shelf on screen lingers to puff
  /// away, what came onto it arrives on mist, all at once (Android's `SeenLists.show`).
  func reloadAfterSync() {
    let before = Set(shown.map(\.id)), beforeFolders = Set(folders.map(\.id))
    reload()
    let after = Set(shown.map(\.id)), afterFolders = Set(folders.map(\.id))
    let gone = before.subtracting(after).union(beforeFolders.subtracting(afterFolders))
    cameIn = after.subtracting(before).union(afterFolders.subtracting(beforeFolders))
    cameInAt = Date()
    if !gone.isEmpty {
      lingering.formUnion(gone)
      reload()
    }
  }

  /// [id] has puffed away: gone from the lists now.
  func letGo(_ id: String) {
    guard lingering.remove(id) != nil else { return }
    reload()
  }
  var shelf: Shelf = .all
  /// The shelves she opened before this one, for going back (the owner, 6 Dec 2026: the edge swipe
  /// goes to where she was, as Android's Back does). Places she was sent out of (a folder deleted,
  /// Recently deleted emptied) are set straight, not remembered.
  private var visited: [Shelf] = []
  private(set) var canGoBack = false

  /// Opens [place], remembering where she was.
  func go(_ place: Shelf) {
    guard place != shelf else { return }
    visited.append(shelf)
    if visited.count > 40 { visited.removeFirst() }
    canGoBack = true
    shelf = place
  }

  /// Back to the last shelf she was on that's still there: true if there was one.
  @discardableResult
  func back() -> Bool {
    while let place = visited.popLast() {
      if place != shelf && exists(place) {
        shelf = place
        canGoBack = !visited.isEmpty
        return true
      }
    }
    canGoBack = false
    return false
  }

  private func exists(_ place: Shelf) -> Bool {
    switch place {
    case .all, .starred, .allFolders: return true
    case .trash: return !trash.isEmpty
    case .folder(let id): return folder(id) != nil
    }
  }
  var search = ""
  var sort: LibrarySort {
    didSet { UserDefaults.standard.set(sort.rawValue, forKey: "librarySort") }
  }
  var sortReversed: Bool {
    didSet { UserDefaults.standard.set(sortReversed, forKey: "librarySortReversed") }
  }
  var starred: Set<String> {
    didSet { UserDefaults.standard.set(Array(starred), forKey: "starredNotebooks") }
  }
  var opened: [String] {
    didSet { UserDefaults.standard.set(opened, forKey: "recentNotebooks") }
  }

  init(db: NotesDb) {
    self.db = db
    let d = UserDefaults.standard
    sort = LibrarySort(rawValue: d.string(forKey: "librarySort") ?? "") ?? .EDITED
    sortReversed = d.bool(forKey: "librarySortReversed")
    starred = Set(d.stringArray(forKey: "starredNotebooks") ?? [])
    opened = d.stringArray(forKey: "recentNotebooks") ?? []
    reload()
    separateNames()
    sweepTrash()
  }

  /// Opens the app's database (a fresh one for UI tests).
  static func open() -> Library {
    let fm = FileManager.default
    let path: String
    if ProcessInfo.processInfo.arguments.contains("-uitest") {
      path = fm.temporaryDirectory.appendingPathComponent("uitest-\(UUID().uuidString).db").path
    } else {
      let dir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
      path = dir.appendingPathComponent("notes.db").path
    }
    // swiftlint:disable:next force_try
    let lib = Library(db: try! NotesDb(path: path))
    let args = ProcessInfo.processInfo.arguments
    if args.contains("-seed") { lib.seed() }
    if args.contains("-conflict") { lib.seedConflict() }
    // The App Store screenshots: the promo video's demo notebooks (a backup the UI test passes in).
    if let i = args.firstIndex(of: "-demo"), i + 1 < args.count {
      let url = URL(fileURLWithPath: args[i + 1])
      Task { @MainActor in _ = await RestoreFiles.restore([url], into: lib) }
    }
    return lib
  }

  func reload() {
    let all = (try? db.notebooks()) ?? []
    var live = all.filter { $0.deleted == nil && !$0.draft }
    var liveFolders = (try? db.folders()) ?? []
    var gone = all.filter { $0.deleted != nil }
    // Taken away by another device, still puffing away here: kept exactly as they were for a moment.
    if !lingering.isEmpty {
      live = live.filter { !lingering.contains($0.id) } + notebooks.filter { lingering.contains($0.id) }
      gone = gone.filter { !lingering.contains($0.id) } + trash.filter { lingering.contains($0.id) }
      liveFolders = liveFolders.filter { !lingering.contains($0.id) } + folders.filter { lingering.contains($0.id) }
    }
    notebooks = live
    trash = gone.sorted { ($0.deleted ?? 0) > ($1.deleted ?? 0) }
    folders = liveFolders
    if shelf == .trash && trash.isEmpty { shelf = .all }
    // Something changed in the library (made, deleted, moved, renamed, a folder): onto Google Drive
    // in a few seconds. Nothing is sent if nothing changed.
    CloudBackup.backupSoon()
  }

  /// What the main area shows for the current shelf, search and sort.
  var shown: [NotebookMeta] {
    let base: [NotebookMeta]
    switch shelf {
    case .all: base = notebooks
    case .starred: base = notebooks.filter { starred.contains($0.id) }
    case .trash: return filtered(trash)
    case .allFolders: return []
    case .folder(let id): base = notebooks.filter { $0.folderId == id }
    }
    return LibraryOrder.sorted(filtered(base), by: sort, reversed: sortReversed, opened: opened)
  }

  private func filtered(_ list: [NotebookMeta]) -> [NotebookMeta] {
    let q = search.trimmingCharacters(in: .whitespaces)
    return q.isEmpty ? list : list.filter { $0.title.localizedCaseInsensitiveContains(q) }
  }


  func folder(_ id: String?) -> Folder? { folders.first { $0.id == id } }

  /// The folder being looked at, if any.
  var openFolder: Folder? {
    if case .folder(let id) = shelf { return folder(id) }
    return nil
  }

  /// Notebooks in [folder], and with [deep] in the folders inside it too (the sidebar's count).
  func count(in folder: String, deep: Bool = false) -> Int {
    let inside = deep ? FolderTree.descendants(of: folder, in: folders) : []
    return notebooks.filter { $0.folderId == folder || $0.folderId.map(inside.contains) == true }.count
  }

  /// What a new notebook is called when she leaves the name empty: "New notebook", or the next
  /// free one among the notebooks in the folder it goes into.
  func freeNotebookName(in folder: String?) -> String { Names.numbered(English.newNotebook, taken: takenTitles(in: folder)) }

  /// The same for a new folder, among the folders beside it.
  func freeFolderName(in parent: String?) -> String {
    Names.numbered(English.newFolder, taken: folders.filter { $0.parentId == parent }.map(\.name))
  }

  /// The cover the next notebook gets unless she picks another.
  var nextCover: UInt32 { Covers.soft[notebooks.count % Covers.soft.count] }

  /// The colour a new folder in [parent] starts with: its parent's, or the next cover colour.
  func nextFolderColor(in parent: String?) -> UInt32 {
    folder(parent)?.color ?? Covers.soft[folders.count % Covers.soft.count]
  }

  /// Names already used beside a notebook going into [folder] (names are kept apart per place).
  private func takenTitles(in folder: String?, except id: String? = nil) -> [String] {
    notebooks.filter { $0.folderId == folder && $0.id != id }.map(\.title)
  }

  @discardableResult
  func create(title: String, paper: PaperChoice, pages: Bool, landscape: Bool, dark: Bool = false, cover: UInt32, folder: String? = nil) -> NotebookMeta {
    let name = Names.numbered(title.isEmpty ? English.newNotebook : title, taken: takenTitles(in: folder))
    let now = nowMillis()
    let n = NotebookMeta(
      id: newId(), title: name, created: now, updated: now, cover: cover, paper: paper.style, customPaper: paper.customId, folderId: folder, pages: pages ? 1 : nil,
      dark: dark, landscape: pages && landscape)
    try? db.insert(n)
    if shelf == .starred { starred.insert(n.id) }
    reload()
    return n
  }

  func rename(_ id: String, to title: String) {
    guard let n = notebooks.first(where: { $0.id == id }) else { return }
    let name = Names.numbered(title.isEmpty ? English.untitled : title, taken: takenTitles(in: n.folderId, except: id))
    try? db.setTitle(id, name, at: nowMillis())
    reload()
  }

  func duplicate(_ id: String) {
    guard var n = notebooks.first(where: { $0.id == id }) else { return }
    let rows = (try? db.items(of: id)) ?? []
    n.id = newId()
    n.title = Names.copy(n.title, taken: takenTitles(in: n.folderId))
    n.created = nowMillis()
    n.updated = n.created
    try? db.insert(n)
    // Ids of their own; a fill still knows the outline copied with it.
    for r in db.copyRows(rows, to: n.id) { try? db.put(r, in: n.id) }
    // The copy shows its preview straight away: the original's picture, under the copy's id.
    let thumbs = AppFiles.folders.thumbs
    try? FileManager.default.copyItem(at: thumbs.appendingPathComponent("\(id).png"), to: thumbs.appendingPathComponent("\(n.id).png"))
    reload()
  }

  func moveToTrash(_ id: String) {
    let now = nowMillis()
    try? db.setDeleted(id, now, at: now)
    reload()
  }

  func restore(_ id: String) {
    guard let n = trash.first(where: { $0.id == id }) else { return }
    // Its time moves on, so other devices bring it back too.
    let now = nowMillis()
    try? db.setDeleted(id, nil, at: now)
    // Back from Recently deleted, a name already taken meanwhile gets a number.
    let name = Names.numbered(n.title, taken: takenTitles(in: n.folderId, except: id))
    if name != n.title { try? db.setTitle(id, name, at: now) }
    reload()
  }

  func eraseForGood(_ id: String) {
    try? db.erase(id)
    starred.remove(id)
    reload()
  }

  func emptyTrash() {
    shelf = .all
    for n in trash { try? db.erase(n.id) }
    reload()
  }

  func move(_ id: String, to folder: String?) {
    guard let n = notebooks.first(where: { $0.id == id }) else { return }
    let now = nowMillis()
    try? db.setFolder(id, folder, at: now)
    let name = Names.numbered(n.title, taken: takenTitles(in: folder, except: id))
    if name != n.title { try? db.setTitle(id, name, at: now) }
    reload()
  }

  /// How many notebooks use her own paper [id], Recently deleted too (Android's `usingCustomPaper`).
  func usingPaper(_ id: String) -> Int {
    Int((try? db.scalarInt("SELECT COUNT(*) FROM notebooks WHERE paper=?", [.text(CustomPaper.prefix + id)])) ?? 0)
  }

  /// Every notebook on her paper [id] (being removed) gets [paper] instead (Android's
  /// `replaceCustomPaper`); their edit time moves on, so other devices take the change too.
  func replacePaper(_ id: String, with paper: PaperChoice) {
    let column = paper.customId.map { CustomPaper.prefix + $0 } ?? paper.style.rawValue
    let moved = ((try? db.notebooks()) ?? []).filter { $0.customPaper == id }
    try? db.run("UPDATE notebooks SET paper=?, updated=? WHERE paper=?", [.text(column), .int(nowMillis()), .text(CustomPaper.prefix + id)])
    // Their library previews still show the removed paper: draw them again on the new one.
    for n in moved {
      var now = n
      now.paper = paper.style
      now.customPaper = paper.customId
      ExportSource.of(now, db: db).savePreview(id: n.id, db: db)
    }
    reload()
  }

  func setCover(_ id: String, _ color: UInt32) {
    try? db.setCover(id, color, at: nowMillis())
    reload()
  }

  func toggleStar(_ id: String) {
    if starred.contains(id) { starred.remove(id) } else { starred.insert(id) }
  }

  /// Makes a folder inside [parent] (or at the top level). A top-level folder opens straight away;
  /// one made inside a folder appears among that folder's folders, so she can make several.
  @discardableResult
  func createFolder(name: String, color: UInt32, parent: String?) -> Folder {
    let f = Folder(
      id: newId(), name: Names.numbered(name.isEmpty ? freeFolderName(in: parent) : name, taken: siblingNames(in: parent)), color: color,
      position: (folders.map(\.position).max() ?? -1) + 1, parentId: parent, created: nowMillis(), updated: nowMillis())
    try? db.insert(f)
    reload()
    if parent == nil { go(.folder(f.id)) }
    return f
  }

  private func siblingNames(in parent: String?, except id: String? = nil) -> [String] {
    folders.filter { $0.parentId == parent && $0.id != id }.map(\.name)
  }

  func renameFolder(_ id: String, to name: String) {
    guard var f = folder(id) else { return }
    f.name = Names.numbered(name.trimmingCharacters(in: .whitespaces).isEmpty ? L("folder") : name, taken: siblingNames(in: f.parentId, except: id))
    f.updated = nowMillis()
    try? db.insert(f)
    reload()
  }

  func recolorFolder(_ id: String, _ color: UInt32) {
    guard var f = folder(id) else { return }
    f.color = color
    f.updated = nowMillis()
    try? db.insert(f)
    reload()
  }

  /// Moves a folder into [parent], or to the top level; never inside itself or its own folders. With
  /// [index] it goes to that place among the folders there (the others renumbered in their order);
  /// moved in from elsewhere without one, after them (Android's `moveFolder`).
  func moveFolder(_ id: String, to parent: String?, at index: Int? = nil) {
    guard var f = folder(id), FolderTree.canMove(id, into: parent, in: folders) else { return }
    let from = f.parentId
    let others = folders.filter { $0.parentId == parent && $0.id != id }
    f.parentId = parent
    f.name = Names.numbered(f.name, taken: siblingNames(in: parent, except: id))
    // Every folder renumbered carries the time too: the order moves to other devices as a whole.
    let now = nowMillis()
    f.updated = now
    if let at = index ?? (from != parent ? others.count : nil) {
      var order = others
      order.insert(f, at: min(max(at, 0), order.count))
      for (i, var g) in order.enumerated() {
        g.position = i
        g.updated = now
        try? db.insert(g)
      }
    } else {
      try? db.insert(f)
    }
    reload()
  }

  /// If [id], or a folder inside it, is open, goes to the folder it's in (or All notebooks).
  func leaveFolder(_ id: String) {
    guard case .folder(let open) = shelf, open == id || FolderTree.descendants(of: id, in: folders).contains(open) else { return }
    shelf = folder(id)?.parentId.map(Shelf.folder) ?? .all
  }

  func deleteFolder(_ id: String) {
    // Everything in it goes too, as on Android; the notebooks to Recently deleted.
    leaveFolder(id)
    let gone = [id] + FolderTree.descendants(of: id, in: folders)
    let now = nowMillis()
    try? db.deleteFolder(id, at: now)
    // Remembered, so a merge (Drive's catch-up, a restore) never brings them back, and sent with the
    // settings backup so other devices delete them too.
    Library.remember(goneFolders: Dictionary(uniqueKeysWithValues: gone.map { ($0, now) }))
    reload()
  }

  /// Folders deleted on this device or taken from another's delete (as Android's `deleted_folders`).
  nonisolated static var deletedFolders: Set<String> { Set(deletedFolderTimes.keys) }

  /// The same, with when each was deleted (folders remembered before times were kept count as 0).
  nonisolated static var deletedFolderTimes: [String: Int64] {
    let d = UserDefaults.standard
    var out: [String: Int64] = [:]
    for id in d.stringArray(forKey: "deletedFolders") ?? [] { out[id] = 0 }
    for (id, v) in d.dictionary(forKey: "deletedFolderTimes") ?? [:] { out[id] = (v as? NSNumber)?.int64Value ?? 0 }
    return out
  }

  nonisolated static func remember(goneFolders: [String: Int64]) {
    guard !goneFolders.isEmpty else { return }
    var all = deletedFolderTimes
    for (id, at) in goneFolders { all[id] = max(at, all[id] ?? 0) }
    UserDefaults.standard.set(all.mapValues { NSNumber(value: $0) }, forKey: "deletedFolderTimes")
    UserDefaults.standard.removeObject(forKey: "deletedFolders")
  }

  /// Numbers any notebooks and folders that share a name with an older one in the same place (at
  /// start-up). The older one keeps the plain name.
  private func separateNames() {
    let byAge: (Int64, String, Int64, String) -> Bool = { a, ida, b, idb in a != b ? a < b : ida < idb }
    let books = notebooks.sorted { byAge($0.created, $0.id, $1.created, $1.id) }
    let changed = Names.apart(books.map { (id: $0.id, name: $0.title, place: $0.folderId) })
    for (id, name) in changed {
      if let n = notebooks.first(where: { $0.id == id }) { try? db.setTitle(id, name, at: n.updated) }
    }
    let shelves = folders.sorted { byAge($0.created, $0.id, $1.created, $1.id) }
    let renamed = Names.apart(shelves.map { (id: $0.id, name: $0.name, place: $0.parentId) })
    for (id, name) in renamed {
      guard var f = folder(id) else { continue }
      f.name = name
      try? db.insert(f)
    }
    if !changed.isEmpty || !renamed.isEmpty { reload() }
  }

  // MARK: Backup conflicts

  /// Notebooks changed on two devices whose other version was kept beside them, until she's been told
  /// (kept even if the app closes first).
  private(set) var conflicts: [KeptCopy] = Library.savedConflicts {
    didSet { UserDefaults.standard.set(conflicts.isEmpty ? nil : (try? JSONEncoder().encode(conflicts)), forKey: "backupConflicts") }
  }

  private static var savedConflicts: [KeptCopy] {
    if ProcessInfo.processInfo.arguments.contains("-uitest") { return [] }
    return UserDefaults.standard.data(forKey: "backupConflicts").flatMap { try? JSONDecoder().decode([KeptCopy].self, from: $0) } ?? []
  }

  func found(conflicts new: [KeptCopy]) {
    let fresh = new.filter { n in !conflicts.contains { $0.id == n.id } }
    if !fresh.isEmpty { conflicts += fresh }
  }

  func conflictsSeen() { conflicts = [] }

  func noteOpened(_ id: String) {
    opened = [id] + opened.filter { $0 != id }.prefix(79)
  }

  /// Notebooks wait in Recently deleted for 30 days.
  private func sweepTrash() {
    let cutoff = nowMillis() - Int64(trashDays) * 24 * 3600 * 1000
    for n in trash where (n.deleted ?? 0) < cutoff { try? db.erase(n.id) }
    reload()
  }

  /// Sample notebooks for screenshots.
  private func seed() {
    let uni = createFolder(name: "Statics", color: Covers.soft[1], parent: nil)
    _ = createFolder(name: "Calculus", color: Covers.soft[4], parent: nil)
    if ProcessInfo.processInfo.arguments.contains("-nestedFolders") { _ = createFolder(name: "Homework", color: Covers.soft[2], parent: uni.id) }
    if ProcessInfo.processInfo.arguments.contains("-manyFolders") {
      for i in 1...12 { _ = createFolder(name: "Unit \(i)", color: Covers.soft[i % Covers.soft.count], parent: nil) }
      let last = folders.first { $0.name == "Unit 12" }
      for i in 1...3 { _ = createFolder(name: "Part \(i)", color: Covers.soft[0], parent: last?.id) }
    }
    let titles = ["Beam deflection", "Week 3 lecture", "Truss problems", "Lab report", "Fluid mechanics", "Exam revision"]
    for (i, t) in titles.enumerated() {
      shelf = i < 2 ? .folder(uni.id) : .all
      let n = create(title: t, paper: .style([.GRID, .LINES, .ENGINEERING, .DOTS][i % 4]), pages: true, landscape: i == 3, cover: Covers.soft[i % Covers.soft.count], folder: openFolder?.id)
      if i == 0 { starred.insert(n.id) }
      // One of her own papers in use (`-customPaper`), for the card that asks what replaces it.
      if i == 1, ProcessInfo.processInfo.arguments.contains("-customPaper") {
        if PaperSettings.shared.custom("seed-paper") == nil {
          PaperSettings.shared.add(CustomPaper(id: "seed-paper", name: "Wide lines", spacingMm: 12, lineColor: Int32(bitPattern: 0xFF9F_C2F0)))
        }
        try? db.run("UPDATE notebooks SET paper=? WHERE id=?", [.text(CustomPaper.prefix + "seed-paper"), .text(n.id)])
      }
    }
    if ProcessInfo.processInfo.arguments.contains("-bigNotebook") { seedBig() }
    shelf = .all
    // A PDF of two slides, imported as she would from her files (shows the PDF item and its badge).
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("Lecture slides.pdf")
    let slide = CGRect(x: 0, y: 0, width: 960, height: 540)
    let data = UIGraphicsPDFRenderer(bounds: slide).pdfData { ctx in
      for i in 1...2 {
        ctx.beginPage()
        UIColor(red: 0.93, green: 0.95, blue: 1, alpha: 1).setFill()
        ctx.fill(CGRect(x: 0, y: 0, width: 960, height: 120))
        ("Moment of inertia, part \(i)" as NSString).draw(
          at: CGPoint(x: 48, y: 40), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 40), .foregroundColor: UIColor.darkGray])
        UIColor.systemBlue.setStroke()
        let beam = UIBezierPath(rect: CGRect(x: 120, y: 260, width: 720, height: 60))
        beam.lineWidth = 4
        beam.stroke()
      }
    }
    try? data.write(to: url)
    Task {
      try? await self.importPDF(url)
      // And a small PowerPoint presentation (testdata/sample-deck, bundled), for the slide viewer.
      if let deck = Self.sampleDeck() { try? await self.importSlides(deck) }
    }
  }

  /// For a UI test: six pages full of writing, 6000 strokes.
  private func seedBig() {
    shelf = .all
    let n = create(title: "Big one", paper: .style(.GRID), pages: true, landscape: false, cover: Covers.soft[0])
    try? db.run("UPDATE notebooks SET pages=6 WHERE id=?", [.text(n.id)])
    let pitch = Pages.portrait.pitch
    try? db.run("BEGIN", [])
    for i in 0..<6000 {
      let page = i / 1000, k = i % 1000
      let x = 60 + Float(k % 25) * 48, y = Float(page) * pitch + 60 + Float(k / 25) * 44
      let points = (0..<60).map { j -> InkInput in
        let t = Float(j) / 59
        let wave: Float = sin(t * 12 + Float(k)), press: Float = abs(sin(t * 5))
        return InkInput(x: x + t * 34, y: y + 12 * wave, t: t * 0.35, pressure: 0.3 + 0.4 * press, tilt: 0.4, orientation: 1)
      }
      let colour: UInt32 = k % 5 == 0 ? 0xFF1F_4FD8 : 0xFF1C_1B22
      let s = InkStroke(id: "big-\(i)", z: Int64(i), pen: k % 2 == 0 ? .FOUNTAIN : .FINELINER, color: Int32(bitPattern: colour), size: 2.5, inputs: InkInputs(points: points, tool: .stylus))
      try? db.put(s.row, in: n.id)
    }
    try? db.run("COMMIT", [])
    reload()
  }

  /// For a UI test: the first notebook changed here and on another device that shares the backup.
  private func seedConflict() {
    guard let n = notebooks.first(where: { $0.title == "Week 3 lecture" }) else { return }
    let f = AppFiles.folders, temp = FileManager.default.temporaryDirectory.appendingPathComponent("other-\(UUID().uuidString)")
    func file(of db: NotesDb) throws -> Data {
      let snap = f.work.appendingPathComponent("\(UUID().uuidString).db")
      try db.snapshot(to: snap.path)
      let (data, version) = try BackupArchive.notebookFile(snapshot: snap, notebook: n.id, folders: f, now: nowMillis())
      if let version { try db.shared(n.id, version.version, version.hash) }
      return data
    }
    func write(_ db: NotesDb, _ id: String, after ms: Int64) throws {
      try db.put(ItemRow(id: id, z: 1, kind: 99, pen: nil, color: 0, size: 0, payload: Data(id.utf8), l: 0, t: 0, r: 1, b: 1), in: n.id)
      try db.setTitle(n.id, n.title, at: n.updated + ms)
    }
    do {
      let other = try NotesDb(path: temp.path + ".db")
      _ = try BackupArchive.restore(try file(of: db), into: other, folders: f)
      try write(db, "here", after: 1000)
      try write(other, "there", after: 2000)
      let zip = temp.appendingPathExtension("zip")
      try file(of: other).write(to: zip)
      Task { @MainActor in _ = await RestoreFiles.restore([zip], into: self) }
    } catch { print("seedConflict: \(error)") }
  }

  /// The bundled sample presentation's parts zipped into a .pptx in the temporary folder.
  static func sampleDeck() -> URL? {
    guard let root = Bundle.main.url(forResource: "sample-deck", withExtension: nil),
      let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey])
    else { return nil }
    var zip = Zip.Writer()
    let base = root.standardizedFileURL.path
    for case let f as URL in files where (try? f.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
      guard let data = try? Data(contentsOf: f) else { continue }
      zip.add(String(f.standardizedFileURL.path.dropFirst(base.count + 1)), data)
    }
    let out = FileManager.default.temporaryDirectory.appendingPathComponent("Statics slides.pptx")
    guard (try? zip.finished().write(to: out)) != nil else { return nil }
    return out
  }
}
