import CryptoKit
import Foundation
import Observation
import TaliCore
import UIKit

/// A folder the backup keeps its files in, wherever it is: Google Drive's "Tali's Notes" folder
/// (`DriveFolder`), and the app's own space in iCloud (`ICloudFolder`). All it has to do is list, read, write and trash files,
/// each with a few properties (`CloudPlan.Key`: what it is, its notebook, when that was edited, which
/// device sent it); everything else (what to send, what to bring back, merging) is `CloudBackup`'s.
protocol CloudFolder: Sendable {
  /// Every file in the folder (none if the folder isn't there yet).
  func list() async throws -> [CloudPlan.Remote]
  /// Replaces [replacing] (renaming it to [name]) or adds a new file; returns its id.
  @discardableResult
  func put(_ data: Data, replacing: String?, name: String, mime: String, props: [String: String]) async throws -> String
  func get(_ id: String) async throws -> Data
  /// The file as it is right now (nil: gone, or this place can't say), read just before replacing it.
  func current(_ id: String) async throws -> CloudPlan.Remote?
  /// Moves a file to the trash (where the place has one); already gone is fine.
  func trash(_ id: String) async throws
  /// A single backup file from before per-notebook backups (only Android's Google Drive had them).
  func oldBackup() async throws -> String?
  /// Starts bringing these files down together, before a restore reads them one by one.
  func prefetch(_ ids: [String]) async
}

extension CloudFolder {
  func prefetch(_ ids: [String]) async {}
  func current(_ id: String) async throws -> CloudPlan.Remote? { nil }
}


/// Where a backup goes: how to reach its folder, and how to word what went wrong there.
@MainActor
protocol CloudDestination: AnyObject {
  /// Starts the names of this destination's saved state ("drive" → "driveEnabled", "driveSent"…).
  var key: String { get }
  /// The backup folder. [interactive]: may show a sign-in (when she taps something); otherwise it
  /// throws `CloudBackup.NeedsUser` rather than show anything. [create]: make the folder if it isn't
  /// there (backing up), or not (restoring, catching up: listing an absent folder gives nothing).
  func folder(interactive: Bool, create: Bool) async throws -> any CloudFolder
  /// Words for an error only this destination knows, or nil for the general ones.
  func words(for error: Error) -> CloudBackup.Note?
  /// Worth trying again later (no network, or the service busy for a moment).
  func isTransient(_ error: Error) -> Bool
  /// She closed the sign-in herself: nothing to say.
  func isCancel(_ error: Error) -> Bool
  /// "Couldn't reach …, will try again".
  var unreachable: CloudBackup.Note { get }
  /// "… needs you to sign in again" (a quiet backup can't ask).
  var needsSignIn: CloudBackup.Note { get }
  /// "There's no backup in this … yet" (a restore found nothing).
  var noBackup: CloudBackup.Note { get }
}

/// Backup to a cloud folder, as the Android app does it for Google Drive (`backup/DriveBackup.kt`),
/// into the same folder and files, so an iPad and an Android tablet read each other's backups.
/// One of these per destination (`CloudBackup.drive`, `CloudBackup.icloud`), each with its own saved state.
///
/// - One file per notebook, one for her settings and folders, and (if she wants) a PDF beside each
///   notebook (`CloudPlan`). Only notebooks that changed since this device last sent them go up again;
///   a notebook erased here for good has its files moved to the trash.
/// - Backs up a second after a notebook is closed, a few seconds after anything changes in the
///   library, half a minute after she stops writing in a notebook left open, and at once when the app
///   is left (iOS gives a backgrounded app a little time to finish it); never on every stroke (`Wait`).
/// - Catches up when the app comes back and every 10 seconds while it's on screen: notebooks another
///   device backed up that are newer there, or new here, are merged in (never the one open on screen),
///   and settings and folders another device changed. Quiet: no sign-in page, nothing shown if it
///   can't be reached.
/// - A notebook changed on two devices keeps both versions, the newer under its name and the other as
///   "Name (conflict)" (TaliCore's `compareVersions`): a version another device sent is always merged
///   in before this device sends its own over it.
/// - Restoring merges, as every restore does: nothing here is deleted or replaced by an older copy.
@MainActor @Observable
final class CloudBackup {
  /// Google Drive.
  static let drive = CloudBackup(GoogleDriveDestination())
  /// iCloud (the Apple Account the device is signed in to).
  static let icloud = CloudBackup(ICloudDestination())
  /// Every destination, for what all of them share (the library, the notebook on screen, "back up soon").
  static var all: [CloudBackup] { [icloud, drive] }
  /// Backing up somewhere by itself (the library's "not backed up" banner goes).
  static var anyOn: Bool { all.contains(where: \.enabled) || FileBackup.shared.enabled }
  /// The first-open card is asking whether to restore: nothing goes up or comes down until she says.
  static var deciding = false

  /// Restores cut short (the app closed, no network) carry on.
  static func resumeRestores() {
    for b in all where b.enabled && b.store.bool(forKey: b.k("RestorePending")) { b.startRestore(byHer: false) }
    FileBackup.shared.resume()
  }

  /// Which card in Backups it is.
  var place: BackupJobs.Place { self === Self.icloud ? .icloud : .drive }

  /// The app's notebooks (set by the root view when the app starts).
  @ObservationIgnored weak var library: Library?

  private(set) var enabled: Bool
  private(set) var lastSuccess: Int64
  /// A problem from a backup that ran by itself, kept as a string's key (and its one value) so it
  /// shows in whatever language the app is in when it's read.
  private(set) var problem: Note?
  private(set) var running = false
  /// Also keep a PDF of each notebook (A4, Balanced), Android's `AppSettings.drivePdf`.
  var pdf: Bool {
    didSet {
      store.set(pdf, forKey: k("Pdf"))
      backupSoon(after: 0)
    }
  }
  /// What the last catch-up changed (the library says so once and puffs away what another device
  /// deleted, then clears it): `updated` counts notebooks brought in or updated.
  var synced: MergeResult?
  /// The notebook open on screen: never replaced from the cloud underneath her.
  @ObservationIgnored var openNotebook: String?

  struct Note: Codable, Equatable {
    var key: String
    var arg: String?
    var text: String { arg.map { L(key, $0) } ?? L(key) }
  }

  var error: String? { problem?.text }

  enum Failure: Error { case noBackup }
  /// Needs her (a sign-in) and wasn't allowed to ask.
  struct NeedsUser: Error {}

  @ObservationIgnored private let destination: any CloudDestination
  @ObservationIgnored private let store = UserDefaults.standard
  /// Everything that talks to the cloud runs one after another.
  @ObservationIgnored private var chain: Task<Void, Never>?
  @ObservationIgnored private var soon: Task<Void, Never>?
  @ObservationIgnored private var soonAt: Date?
  @ObservationIgnored private var idle: Task<Void, Never>?
  @ObservationIgnored private var syncing = false
  @ObservationIgnored private var retryDelay: Double = 60

  private func k(_ name: String) -> String { destination.key + name }


  private init(_ destination: any CloudDestination) {
    self.destination = destination
    // UI tests start with it off, and leave her real settings alone.
    let fresh = ProcessInfo.processInfo.arguments.contains("-uitest")
    let s = UserDefaults.standard, key = destination.key
    enabled = !fresh && s.bool(forKey: key + "Enabled")
    lastSuccess = fresh ? 0 : Int64(s.double(forKey: key + "LastSuccess"))
    problem = fresh ? nil : s.data(forKey: key + "Problem").flatMap { try? JSONDecoder().decode(Note.self, from: $0) }
    pdf = !fresh && s.bool(forKey: key + "Pdf")
  }

  // MARK: For every destination

  static func setLibrary(_ lib: Library) { for b in all { b.library = lib } }
  static func setOpen(_ id: String?) { for b in all { b.openNotebook = id } }
  static func backupSoon(after seconds: Double = Wait.change) { for b in all { b.backupSoon(after: seconds) } }
  static func leaving() {
    for b in all { b.backupLeaving() }
    FileBackup.shared.leaving()
  }
  static func syncSoon() { for b in all { b.syncSoon() } }

  /// How long things wait (the owner, 7 Dec 2026: changes should reach the other device as soon as
  /// she's done, Android has the same numbers).
  enum Wait {
    /// After a change in the library (new, deleted, moved, renamed, a folder): a burst becomes one upload.
    static let change: Double = 3
    /// After closing a notebook.
    static let closed: Double = 1
    /// While writing in a notebook that stays open: once she has stopped for this long.
    static let writing: Double = 30
    /// While the app is on screen: how often it looks for what another device sent.
    static let look: Double = 10
    /// The least time between two looks (coming back to the app looks at once unless it just did).
    static let lookGap: Int64 = 8_000
  }

  /// Something was written in the open notebook: backs up once she has stopped for a while.
  static func wrote() {
    for b in all where b.enabled {
      b.idle?.cancel()
      b.idle = Task { @MainActor in
        try? await Task.sleep(for: .seconds(Wait.writing))
        if Task.isCancelled { return }
        b.backupSoon(after: 0)
      }
    }
  }

  /// While the app is on screen, looks every 10 seconds for what another device sent, so an iPad
  /// left open shows the iPhone's notebook without being closed and opened again.
  static func watching(_ on: Bool) {
    watcher?.cancel()
    watcher = nil
    guard on else { return }
    syncSoon()
    watcher = Task { @MainActor in
      while !Task.isCancelled {
        try? await Task.sleep(for: .seconds(Wait.look))
        if Task.isCancelled { return }
        syncSoon()
      }
    }
  }

  private static var watcher: Task<Void, Never>?

  // MARK: What she does

  /// Signs in (if needed), turns it on and backs up now: the switch in Backups and the library's banner.
  func connect() async throws {
    try await turnOn()
    try await backUpNow()
  }

  /// Signs in (if needed) and turns it on, nothing sent yet: the first-open card, before it asks
  /// about restoring.
  func turnOn() async throws {
    _ = try await destination.folder(interactive: true, create: true)
    setEnabled(true)
  }

  func turnOff() {
    soon?.cancel()
    soonAt = nil
    setEnabled(false)
    note(nil)
  }

  /// Back up now, from Backups.
  func backUpNow() async throws {
    let folder = try await destination.folder(interactive: true, create: true)
    try await serial { try await self.backupNow(folder) }
  }

  /// Brings the backup back (a new device, or after reinstalling): her settings and folders first,
  /// then every notebook, each merged in. Android's older single-file backups still restore.
  /// Backing up there is turned on first, so whatever goes wrong here still comes in with the
  /// catch-up, and it's remembered until it's done (`resumeRestores`).
  private func restore(interactive: Bool) async throws -> MergeResult {
    let folder = try await destination.folder(interactive: interactive, create: false)
    setEnabled(true)
    if !store.bool(forKey: k("RestorePending")) { store.removeObject(forKey: k("RestoreDone")) }
    store.set(true, forKey: k("RestorePending"))
    let r: MergeResult
    do {
      r = try await serial { try await self.restoreNow(folder) }
    } catch {
      if !transient(error) { store.removeObject(forKey: k("RestorePending")) }
      throw error
    }
    store.removeObject(forKey: k("RestorePending"))
    store.removeObject(forKey: k("RestoreDone"))
    // The library says it too, as for the automatic catch-up.
    var counted = r
    counted.updated = r.added + r.updated
    report(counted)
    return r
  }

  /// Restores in the background of the app (`BackupJobs`). [byHer]: she tapped it, so a sign-in may show.
  func startRestore(byHer: Bool = true) {
    let words = self === Self.icloud ? CloudWords.icloud : CloudWords.drive
    BackupJobs.shared.run(place, words.restoring, restoring: true, byHer: byHer) {
      let r = try await self.restore(interactive: byHer)
      return .init(words: BackupCard.describe(r), told: self.synced != nil)
    }
  }

  /// Words for what went wrong.
  func describe(_ error: Error) -> Note {
    if let n = destination.words(for: error) { return n }
    switch error {
    case is NeedsUser: return destination.needsSignIn
    case Failure.noBackup: return destination.noBackup
    case BackupArchive.Failure.tooNew: return Note(key: "this_backup_was_made_by_a")
    case BackupArchive.Failure.notABackup: return Note(key: "this_file_isn_t_a_tali")
    default:
      if transient(error) { return destination.unreachable }
      return Note(key: "backup_failed_n", arg: String(describing: error))
    }
  }

  /// She closed the sign-in herself.
  func isCancel(_ error: Error) -> Bool { destination.isCancel(error) }

  // MARK: By itself

  /// Backs up [seconds] later (a burst of changes becomes one upload), when something changed. A
  /// backup already due sooner keeps its time.
  func backupSoon(after seconds: Double = Wait.change) {
    guard enabled else { return }
    let at = Date().addingTimeInterval(seconds)
    if let due = soonAt, due <= at { return }
    soon?.cancel()
    soonAt = at
    soon = Task { @MainActor in
      try? await Task.sleep(for: .seconds(seconds))
      if Task.isCancelled { return }
      self.soonAt = nil
      await self.runQuietly()
    }
  }

  /// The app was left: backs up now, in the little time iOS gives an app going into the background.
  func backupLeaving() {
    guard enabled, !Self.deciding, let lib = library, hasWork(lib) else { return }
    soon?.cancel()
    soonAt = nil
    idle?.cancel()
    let task = BackgroundTask()
    task.id = UIApplication.shared.beginBackgroundTask(withName: "Backup \(destination.key)") { task.end() }
    Task { @MainActor in
      await self.runQuietly()
      task.end()
    }
  }

  /// Catches up (another device may have backed up since): when the app opens or comes back.
  func syncSoon() {
    guard enabled, !syncing, !Self.deciding, nowMillis() - Int64(store.double(forKey: k("SyncedAt"))) >= Wait.lookGap else { return }
    syncing = true
    Task { @MainActor in
      defer { self.syncing = false }
      do {
        let folder = try await self.destination.folder(interactive: false, create: false)
        let news = try await self.serial { try await self.syncNow(folder) }
        self.store.set(Double(nowMillis()), forKey: self.k("SyncedAt"))
        self.report(news)
      } catch {
        if !self.transient(error), !(error is NeedsUser) { CrashLog.shared.recovered(error) }
      }
      // Anything changed here while away goes up too.
      self.backupSoon(after: 1)
    }
  }

  private func runQuietly() async {
    guard enabled, !Self.deciding, let lib = library else { return }
    guard hasWork(lib) else { return }
    do {
      let folder = try await destination.folder(interactive: false, create: true)
      try await serial { try await self.backupNow(folder) }
      retryDelay = 60
    } catch is NeedsUser {
      note(destination.needsSignIn)
    } catch where transient(error) {
      note(destination.words(for: error) ?? destination.unreachable)
      // As Android's WorkManager retries: later, then less and less often.
      let wait = retryDelay
      retryDelay = min(retryDelay * 2, 1800)
      backupSoon(after: wait)
    } catch {
      if destination.words(for: error) == nil { CrashLog.shared.recovered(error) }
      note(describe(error))
    }
  }


  private func transient(_ error: Error) -> Bool { error is URLError || destination.isTransient(error) }

  // MARK: The backup itself

  private func backupNow(_ cloud: any CloudFolder) async throws {
    guard let lib = library else { return }
    running = true
    defer { running = false }
    let db = lib.db, folders = AppFiles.folders, me = Self.deviceId
    seedHistory(lib)
    let remote = try await cloud.list()
    // A version another device sent that isn't in ours comes in first (changed on both: both are
    // kept), so sending never covers it up.
    var waiting: Set<String> = []
    var news = MergeResult()
    let mine = Dictionary(((try? db.notebooks()) ?? []).filter { !$0.draft }.map { ($0.id, $0.updated) }, uniquingKeysWith: max)
    // Her settings and folders from another device too: a new device's empty ones never replace them.
    var brought = false
    if let r = try await bringSettings(remote, from: cloud, into: lib) {
      news.removedFolders = r.removedFolders
      news.foldersChanged = r.foldersChanged
      brought = true
    }
    for r in toBring(remote, local: mine, db: db) where r.notebook.map({ mine[$0] != nil }) == true {
      if let result = try await bringIn(r, from: cloud, into: lib, waiting: &waiting) {
        news.add(result)
        brought = true
      }
    }
    if brought {
      lib.reloadAfterSync()
      report(news)
    }
    let settingsJSON = AppFiles.settingsJSON(pens: false)
    let gone = Library.deletedFolderTimes
    let settingsSig = Self.settingsSignature(settingsJSON, db: db)
    let all = (try? db.notebooks()) ?? []
    // Notebooks in Recently deleted too, so other devices move them there (and back).
    let live = all.filter { !$0.draft }
    let everywhere = Set(all.filter { !$0.draft }.map(\.id))
    let snap = folders.work.appendingPathComponent("cloud-snapshot-\(UUID().uuidString).db")
    try await Task.detached { try db.snapshot(to: snap.path) }.value
    defer { try? FileManager.default.removeItem(at: snap) }

    var sent = self.sent

    // Her settings and folders, when they changed (or aren't there yet).
    let settingsFile = remote.first { $0.kind == CloudPlan.Kind.settings }
    if settingsFile == nil || settingsSig != store.string(forKey: k("SettingsSig")) {
      let at = nowMillis()
      let data = try await Task.detached { try BackupArchive.writeSettings(snapshot: snap, settingsJSON: settingsJSON, folders: folders, now: at, goneFolders: gone) }.value
      try await cloud.put(
        data, replacing: settingsFile?.id, name: CloudPlan.settingsName, mime: "application/zip",
        props: [CloudPlan.Key.kind: CloudPlan.Kind.settings, CloudPlan.Key.updated: "\(at)", CloudPlan.Key.device: me])
      store.set(Double(at), forKey: k("SettingsSeen"))
      store.set(settingsSig, forKey: k("SettingsSig"))
    }

    let pdfOn = pdf
    for n in live {
      // Open on screen while the backup has another device's change: both are dealt with once it's closed.
      if waiting.contains(n.id) { continue }
      let sig = CloudPlan.signature(n)
      let before = sent[n.id]
      let changed = before?.sig != sig
      let zip = remote.first { $0.kind == CloudPlan.Kind.notebook && $0.notebook == n.id }
      let pdfFile = remote.first { $0.kind == CloudPlan.Kind.pdf && $0.notebook == n.id }
      let name = CloudPlan.fileName(n.title)
      if changed || zip == nil || zip?.updated.map({ $0 != n.updated }) == true {
        let id = n.id, at = nowMillis()
        let (data, version) = try await Task.detached { try BackupArchive.notebookFile(snapshot: snap, notebook: id, folders: folders, now: at) }.value
        // Another device may have sent its own since the list was read: that comes in first, next time round.
        if let zip, let now = try await cloud.current(zip.id), now.updated != zip.updated, now.updated != n.updated {
          waiting.insert(n.id)
          continue
        }
        try await cloud.put(
          data, replacing: zip?.id, name: name + ".zip", mime: "application/zip",
          props: [CloudPlan.Key.kind: CloudPlan.Kind.notebook, CloudPlan.Key.notebookId: n.id, CloudPlan.Key.updated: "\(version?.version ?? n.updated)", CloudPlan.Key.device: me])
        if let version { try? db.shared(id, version.version, version.hash) }
      }
      var pdfSent = false
      if pdfOn {
        pdfSent = before?.pdf == true && !changed && pdfFile != nil
        if !pdfSent, let data = await Self.makePdf(n, db: db) {
          try await cloud.put(
            data, replacing: pdfFile?.id, name: name + ".pdf", mime: "application/pdf",
            props: [CloudPlan.Key.kind: CloudPlan.Kind.pdf, CloudPlan.Key.notebookId: n.id])
          pdfSent = true
        }
      } else if let pdfFile {
        try await cloud.trash(pdfFile.id)
      }
      sent[n.id] = CloudPlan.Sent(sig: sig, pdf: pdfSent)
      // Kept after each notebook, so an interrupted backup carries on where it stopped.
      self.sent = sent
    }
    // Erased here for good: its files go to the trash.
    for id in CloudPlan.erased(sent: sent, everywhere: everywhere) {
      for r in remote where r.notebook == id { try await cloud.trash(r.id) }
      sent[id] = nil
    }
    self.sent = sent
    // Android's old single backup file is replaced by these (it stays in the trash for 30 days).
    for r in remote where r.kind == nil && r.name == CloudPlan.oldFileName { try await cloud.trash(r.id) }
    if waiting.contains(where: { $0 != openNotebook }) { backupSoon(after: 60) }
    lastSuccess = nowMillis()
    store.set(Double(lastSuccess), forKey: k("LastSuccess"))
    note(nil)
  }

  /// A PDF of the notebook (A4 pages, Balanced), as Android's backup makes one; nil if it couldn't be made.
  private static func makePdf(_ n: NotebookMeta, db: NotesDb) async -> Data? {
    let source = ExportSource.of(n, db: db)
    let data = await Task.detached { source.pdf(.a4Pages, .balanced) }.value
    return data.isEmpty ? nil : data
  }

  private func restoreNow(_ cloud: any CloudFolder) async throws -> MergeResult {
    guard let lib = library else { return MergeResult() }
    seedHistory(lib)
    let remote = try await cloud.list()
    var files = CloudPlan.restoreOrder(remote).map { (id: $0.id, notebook: $0.notebook, key: "\($0.id)|\($0.updated ?? 0)") }
    if files.isEmpty, let old = try await cloud.oldBackup() { files = [(old, nil, old)] }
    guard !files.isEmpty else { throw Failure.noBackup }
    // What came in before it was cut short isn't fetched again.
    var done = Set(store.stringArray(forKey: k("RestoreDone")) ?? [])
    let all = files.count
    files.removeAll { done.contains($0.key) }
    // All of them start coming down at once (iCloud), not one after another.
    await cloud.prefetch(files.map(\.id))
    var total = MergeResult()
    var shownAt = Date()
    var restored = 0
    var broken: Error?
    for (i, f) in files.enumerated() {
      BackupJobs.shared.progress(all - files.count + i, of: all)
      do {
        let data = try await cloud.get(f.id)
        // Open on screen: never replaced underneath her. The catch-up brings it once it's closed.
        if let id = f.notebook, id == openNotebook { continue }
        total.add(try await merge(data, into: lib))
        restored += 1
      } catch where transient(error) || error is CancellationError || destination.words(for: error) != nil {
        throw error
      } catch {
        // One file that can't be read doesn't stop the others coming in.
        if !(error is BackupArchive.Failure) { CrashLog.shared.recovered(error) }
        broken = error
      }
      done.insert(f.key)
      store.set(Array(done), forKey: k("RestoreDone"))
      // They show up as they come in, a few at a time.
      if Date().timeIntervalSince(shownAt) > 1.5 {
        lib.reload()
        shownAt = Date()
      }
    }
    if restored == 0, let broken { throw broken }
    if let s = remote.first(where: { $0.kind == CloudPlan.Kind.settings })?.updated { store.set(Double(s), forKey: k("SettingsSeen")) }
    markSent(total, in: lib)
    lib.reloadAfterSync()
    return total
  }

  private func syncNow(_ cloud: any CloudFolder) async throws -> MergeResult {
    var news = MergeResult()
    guard let lib = library else { return news }
    seedHistory(lib)
    let remote = try await cloud.list()
    var changed = false
    if let r = try await bringSettings(remote, from: cloud, into: lib) {
      news.removedFolders = r.removedFolders
      news.foldersChanged = r.foldersChanged
      changed = true
    }
    let all = ((try? lib.db.notebooks()) ?? []).filter { !$0.draft }
    let local = Dictionary(all.map { ($0.id, $0.updated) }, uniquingKeysWith: max)
    var waiting: Set<String> = []
    for r in toBring(remote, local: local, db: lib.db) {
      guard let result = try await bringIn(r, from: cloud, into: lib, waiting: &waiting) else { continue }
      news.add(result)
      changed = true
    }
    // What left the shelf on screen stays until the library has puffed it away; what came in arrives on mist.
    if changed { lib.reloadAfterSync() }
    return news
  }

  /// Settings and folders another device sent since this one last saw them (nil: none).
  private func bringSettings(_ remote: [CloudPlan.Remote], from cloud: any CloudFolder, into lib: Library) async throws -> MergeResult? {
    guard let s = CloudPlan.settingsToBring(remote: remote, me: Self.deviceId, seen: Int64(store.double(forKey: k("SettingsSeen")))) else { return nil }
    let r: MergeResult
    do { r = try await merge(try await cloud.get(s.id), into: lib) } catch BackupArchive.Failure.notABackup { return nil }
    store.set(Double(s.updated ?? 0), forKey: k("SettingsSeen"))
    return r
  }

  private func toBring(_ remote: [CloudPlan.Remote], local: [String: Int64], db: NotesDb) -> [CloudPlan.Remote] {
    CloudPlan.toBring(remote: remote, local: local, sent: sent, me: Self.deviceId, looked: looked) { db.includes($0, $1) }
  }

  /// Merges another device's notebook file in (nil when it couldn't be read, or its notebook is open on
  /// screen, which isn't touched underneath her: that one goes into [waiting]). What's here now is
  /// marked as sent only when the cloud holds just that.
  private func bringIn(_ r: CloudPlan.Remote, from cloud: any CloudFolder, into lib: Library, waiting: inout Set<String>) async throws -> MergeResult? {
    guard let id = r.notebook, let at = r.updated else { return nil }
    if id == openNotebook {
      waiting.insert(id)
      return nil
    }
    let result: MergeResult
    do {
      let data = try await cloud.get(r.id)
      // Opened while it came down.
      if id == openNotebook {
        waiting.insert(id)
        return nil
      }
      result = try await merge(data, into: lib)
    } catch BackupArchive.Failure.notABackup {
      // Broken: there's nothing in it to keep, and nothing worth waiting for.
      looked[id] = at
      return nil
    } catch BackupArchive.Failure.tooNew {
      waiting.insert(id)
      return nil
    } catch where transient(error) || error is CancellationError || destination.words(for: error) != nil {
      throw error
    } catch {
      // One notebook's file failing doesn't stop the others, and it isn't covered up either.
      CrashLog.shared.recovered(error)
      waiting.insert(id)
      return nil
    }
    looked[id] = at
    markSent(result, in: lib)
    var counted = result
    counted.updated = result.added + result.updated
    counted.added = 0
    counted.removedFolders = []
    counted.foldersChanged = []
    return counted
  }

  private func report(_ news: MergeResult) {
    if news.updated + news.trashed.count + news.restored.count + news.removedFolders.count + news.foldersChanged.count > 0 { synced = news }
  }

  /// The first time histories are kept: what this device last sent is the version its notebooks in the
  /// cloud grew out of (see TaliCore's `compareVersions`).
  private func seedHistory(_ lib: Library) {
    guard !store.bool(forKey: k("History")) else { return }
    for (id, s) in sent { if let at = s.sig.split(separator: "|").first.flatMap({ Int64($0) }) { try? lib.db.shared(id, at, nil) } }
    store.set(true, forKey: k("History"))
  }

  /// Merges one backup file into the library (off the main thread), then any settings it carries.
  private func merge(_ data: Data, into lib: Library) async throws -> MergeResult {
    try await RestoreFiles.merge(data, into: lib, showing: false)
  }

  /// Notebooks brought in match the cloud now: nothing to send back for them, unless both devices'
  /// changes are in them now (those go up again, and the versions kept beside them).
  private func markSent(_ result: MergeResult, in lib: Library) {
    let ids = result.changed.subtracting(result.resend)
    guard !ids.isEmpty || !result.resend.isEmpty else { return }
    var sent = self.sent
    for id in result.resend where sent[id] != nil { sent[id] = CloudPlan.Sent(sig: "") }
    for n in (try? lib.db.notebooks()) ?? [] where ids.contains(n.id) {
      sent[n.id] = CloudPlan.Sent(sig: CloudPlan.signature(n), pdf: sent[n.id]?.pdf ?? false)
    }
    self.sent = sent
  }

  // MARK: State

  /// Whether a backup has anything to send (so nothing reaches the network otherwise).
  private func hasWork(_ lib: Library) -> Bool {
    let all = (try? lib.db.notebooks()) ?? []
    let settingsChanged = Self.settingsSignature(AppFiles.settingsJSON(pens: false), db: lib.db) != store.string(forKey: k("SettingsSig"))
    return CloudPlan.hasWork(
      live: all.filter { !$0.draft }, everywhere: Set(all.filter { !$0.draft }.map(\.id)), sent: sent, pdfOn: pdf,
      settingsChanged: settingsChanged)
  }

  /// Everything here, boiled down: a backup file is saved again when this changes.
  static func contents(of lib: Library) -> String {
    let books = ((try? lib.db.notebooks()) ?? []).filter { !$0.draft }.map { $0.id + "|" + CloudPlan.signature($0) }.joined(separator: "\n")
    return settingsSignature(AppFiles.settingsJSON() + "\n" + books, db: lib.db)
  }

  /// Her settings and folders, boiled down: the settings file goes up again when this changes.
  private static func settingsSignature(_ settingsJSON: String, db: NotesDb) -> String {
    let folders = ((try? db.folders()) ?? []).map { "\($0.id)|\($0.name)|\($0.color)|\($0.parentId ?? "-")|\($0.position)" }.joined(separator: "\n")
    return SHA256.hash(data: Data((settingsJSON + "\n" + folders).utf8)).map { String(format: "%02x", $0) }.joined()
  }

  private var sent: [String: CloudPlan.Sent] {
    get { store.data(forKey: k("Sent")).flatMap { try? JSONDecoder().decode([String: CloudPlan.Sent].self, from: $0) } ?? [:] }
    set { store.set(try? JSONEncoder().encode(newValue), forKey: k("Sent")) }
  }

  /// The last version of each notebook another device sent that was merged in, whatever came of it.
  private var looked: [String: Int64] {
    get { store.data(forKey: k("Looked")).flatMap { try? JSONDecoder().decode([String: Int64].self, from: $0) } ?? [:] }
    set { store.set(try? JSONEncoder().encode(newValue), forKey: k("Looked")) }
  }

  /// This install's own id (the same for every destination), so a device never pulls back what it sent itself.
  static var deviceId: String {
    let s = UserDefaults.standard
    if let id = s.string(forKey: "backupDevice") { return id }
    let id = UUID().uuidString.lowercased()
    s.set(id, forKey: "backupDevice")
    return id
  }

  private func setEnabled(_ on: Bool) {
    enabled = on
    store.set(on, forKey: k("Enabled"))
  }

  private func note(_ n: Note?) {
    problem = n
    store.set(n.flatMap { try? JSONEncoder().encode($0) }, forKey: k("Problem"))
  }

  /// Runs [job] after whatever is already talking to the cloud.
  private func serial<T: Sendable>(_ job: @escaping @MainActor () async throws -> T) async throws -> T {
    let before = chain
    let task = Task { @MainActor () async throws -> T in
      _ = await before?.value
      return try await job()
    }
    chain = Task { _ = try? await task.value }
    return try await task.value
  }
}

/// The time iOS gives an app going into the background, ended once (when the backup is done or the time is up).
final class BackgroundTask: @unchecked Sendable {
  var id = UIBackgroundTaskIdentifier.invalid
  @MainActor func end() {
    guard id != .invalid else { return }
    UIApplication.shared.endBackgroundTask(id)
    id = .invalid
  }
}
