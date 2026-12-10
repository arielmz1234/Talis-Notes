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
  /// Moves a file to the trash (where the place has one); already gone is fine.
  func trash(_ id: String) async throws
  /// A single backup file from before per-notebook backups (only Android's Google Drive had them).
  func oldBackup() async throws -> String?
  /// How far what was written has got (iCloud uploads by itself, after the backup). Places that
  /// upload straight away are always `.done`.
  func uploadState() async -> CloudUpload
  /// Starts bringing these files down together, before a restore reads them one by one.
  func prefetch(_ ids: [String]) async
}

extension CloudFolder {
  func uploadState() async -> CloudUpload { .done }
  func prefetch(_ ids: [String]) async {}
}

/// Where the files of the last backup are on their way up.
enum CloudUpload {
  /// All up.
  case done
  /// Some are going up now.
  case uploading
  /// Some aren't up and nothing is going up.
  case waiting
  /// The place said it has no room.
  case full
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
/// - Catches up when the app comes back and every half minute while it's on screen: notebooks another
///   device backed up that are newer there, or new here, are merged in (never the one open on screen),
///   and settings and folders another device changed. Quiet: no sign-in page, nothing shown if it
///   can't be reached.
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
  static var anyOn: Bool { all.contains(where: \.enabled) }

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
  /// How many notebooks the last catch-up brought in (the library says so once, then clears it).
  var synced = 0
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

  /// A backup was written but the place hadn't confirmed it had it (iCloud still uploading, or full).
  private var unconfirmed: Bool {
    get { store.bool(forKey: k("Unconfirmed")) }
    set { store.set(newValue, forKey: k("Unconfirmed")) }
  }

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
  static func leaving() { for b in all { b.backupLeaving() } }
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
    static let look: Double = 30
    /// The least time between two looks (coming back to the app looks at once unless it just did).
    static let lookGap: Int64 = 10_000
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

  /// While the app is on screen, looks every half minute for what another device sent, so an iPad
  /// left open shows the iPhone's notebook without being closed and opened again.
  static func watching(_ on: Bool) {
    watcher?.cancel()
    watcher = nil
    // iCloud also tells the app the moment another device's file arrives (a live search keeps it
    // fetching changes), so it doesn't wait for the next half-minute look.
    ICloudLive.shared.run(on && icloud.enabled) { icloud.syncSoon() }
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
    let folder = try await destination.folder(interactive: true, create: true)
    setEnabled(true)
    try await serial { try await self.backupNow(folder) }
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
  /// [turnOn]: keep backing up there afterwards (the welcome card).
  func restore(turnOn: Bool = false) async throws -> MergeResult {
    let folder = try await destination.folder(interactive: true, create: false)
    let r = try await serial { try await self.restoreNow(folder) }
    if turnOn { setEnabled(true) }
    return r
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
    guard enabled, let lib = library, hasWork(lib) else { return }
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
    guard enabled, !syncing, nowMillis() - Int64(store.double(forKey: k("SyncedAt"))) >= Wait.lookGap else { return }
    syncing = true
    Task { @MainActor in
      defer { self.syncing = false }
      do {
        let folder = try await self.destination.folder(interactive: false, create: false)
        let brought = try await self.serial { try await self.syncNow(folder) }
        self.store.set(Double(nowMillis()), forKey: self.k("SyncedAt"))
        if brought > 0 { self.synced = brought }
      } catch {
        if !self.transient(error), !(error is NeedsUser) { CrashLog.shared.recovered(error) }
      }
      // Anything changed here while away goes up too.
      self.backupSoon(after: 1)
    }
  }

  private func runQuietly() async {
    guard enabled, let lib = library else { return }
    guard hasWork(lib) else {
      if unconfirmed { watchUploads() }
      return
    }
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

  /// The last backup is written but iCloud is still taking it up: Backups says so (not an error).
  var uploading: Bool { unconfirmed && !stuck }

  /// The place won't take backups until she does something (iCloud full): Backups shows that, not
  /// "Backing up now", while later backups are written for when there's room.
  var stuck: Bool { ["icloud_is_full", "icloud_probably_full"].contains(problem?.key ?? "") }

  /// iCloud uploads in its own time (a minute or more is normal): looks every few seconds, quietly,
  /// until the files are up, then says Backed up. Files that sit unsent with nothing going up for
  /// `stallLimit` while the device is online mean a full iCloud (a full iCloud often reports no
  /// error at all, the owner's 10 Dec 2026); once they move again the warning goes.
  private func watchUploads() {
    guard uploadWatch == nil, unconfirmed else { return }
    uploadWatch = Task { @MainActor in
      defer { self.uploadWatch = nil }
      var stalledSince: Date?
      while self.enabled && self.unconfirmed && !Task.isCancelled {
        guard let folder = try? await self.destination.folder(interactive: false, create: false) else { return }
        switch await folder.uploadState() {
        case .done:
          self.unconfirmed = false
          self.lastSuccess = nowMillis()
          self.store.set(Double(self.lastSuccess), forKey: self.k("LastSuccess"))
          self.note(nil)
          return
        case .full:
          self.note(Note(key: "icloud_is_full"))
        case .uploading:
          stalledSince = nil
          if self.stuck { self.note(nil) }
        case .waiting:
          let since = stalledSince ?? Date()
          stalledSince = since
          if Date().timeIntervalSince(since) > Self.stallLimit, await Online.now() { self.note(Note(key: "icloud_probably_full")) }
        }
        try? await Task.sleep(for: .seconds(self.stuck ? 20 : 3))
      }
    }
  }

  @ObservationIgnored private var uploadWatch: Task<Void, Never>?
  private static let stallLimit: Double = 150

  private func transient(_ error: Error) -> Bool { error is URLError || destination.isTransient(error) }

  // MARK: The backup itself

  private func backupNow(_ cloud: any CloudFolder) async throws {
    guard let lib = library else { return }
    running = true
    defer { running = false }
    let db = lib.db, folders = AppFiles.folders, me = Self.deviceId
    let settingsJSON = AppFiles.settingsJSON(pens: false)
    let settingsSig = Self.settingsSignature(settingsJSON, db: db)
    let all = (try? db.notebooks()) ?? []
    let live = all.filter { $0.deleted == nil && !$0.draft }
    let everywhere = Set(all.filter { !$0.draft }.map(\.id))
    let snap = folders.work.appendingPathComponent("cloud-snapshot-\(UUID().uuidString).db")
    try await Task.detached { try db.snapshot(to: snap.path) }.value
    defer { try? FileManager.default.removeItem(at: snap) }

    let remote = try await cloud.list()
    var sent = self.sent

    // Her settings and folders, when they changed (or aren't there yet).
    let settingsFile = remote.first { $0.kind == CloudPlan.Kind.settings }
    if settingsFile == nil || settingsSig != store.string(forKey: k("SettingsSig")) {
      let at = nowMillis()
      let data = try await Task.detached { try BackupArchive.writeSettings(snapshot: snap, settingsJSON: settingsJSON, folders: folders, now: at) }.value
      try await cloud.put(
        data, replacing: settingsFile?.id, name: CloudPlan.settingsName, mime: "application/zip",
        props: [CloudPlan.Key.kind: CloudPlan.Kind.settings, CloudPlan.Key.updated: "\(at)", CloudPlan.Key.device: me])
      store.set(Double(at), forKey: k("SettingsSeen"))
      store.set(settingsSig, forKey: k("SettingsSig"))
    }

    let pdfOn = pdf
    for n in live {
      let sig = CloudPlan.signature(n)
      let before = sent[n.id]
      let changed = before?.sig != sig
      let zip = remote.first { $0.kind == CloudPlan.Kind.notebook && $0.notebook == n.id }
      let pdfFile = remote.first { $0.kind == CloudPlan.Kind.pdf && $0.notebook == n.id }
      let name = CloudPlan.fileName(n.title)
      if changed || zip == nil {
        let id = n.id, at = nowMillis()
        let data = try await Task.detached { try BackupArchive.writeNotebook(snapshot: snap, notebook: id, folders: folders, now: at) }.value
        try await cloud.put(
          data, replacing: zip?.id, name: name + ".zip", mime: "application/zip",
          props: [CloudPlan.Key.kind: CloudPlan.Kind.notebook, CloudPlan.Key.notebookId: n.id, CloudPlan.Key.updated: "\(n.updated)", CloudPlan.Key.device: me])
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
    // iCloud takes the files up afterwards: watched quietly until they're there (Google Drive's are
    // already up).
    if await cloud.uploadState() == .done {
      unconfirmed = false
      lastSuccess = nowMillis()
      store.set(Double(lastSuccess), forKey: k("LastSuccess"))
      note(nil)
    } else {
      unconfirmed = true
      if !stuck { note(nil) }
      watchUploads()
    }
  }

  /// A PDF of the notebook (A4 pages, Balanced), as Android's backup makes one; nil if it couldn't be made.
  private static func makePdf(_ n: NotebookMeta, db: NotesDb) async -> Data? {
    let source = ExportSource.of(n, db: db)
    let data = await Task.detached { source.pdf(.a4Pages, .balanced) }.value
    return data.isEmpty ? nil : data
  }

  private func restoreNow(_ cloud: any CloudFolder) async throws -> MergeResult {
    guard let lib = library else { return MergeResult() }
    let remote = try await cloud.list()
    var ids = CloudPlan.restoreOrder(remote).map(\.id)
    if ids.isEmpty, let old = try await cloud.oldBackup() { ids = [old] }
    guard !ids.isEmpty else { throw Failure.noBackup }
    // All of them start coming down at once (iCloud), not one after another.
    await cloud.prefetch(ids)
    var total = MergeResult()
    for id in ids {
      let r = try await merge(try await cloud.get(id), into: lib)
      total.added += r.added
      total.updated += r.updated
      total.kept += r.kept
      total.changed.formUnion(r.changed)
    }
    if let s = remote.first(where: { $0.kind == CloudPlan.Kind.settings })?.updated { store.set(Double(s), forKey: k("SettingsSeen")) }
    markSent(total.changed, in: lib)
    lib.reload()
    return total
  }

  private func syncNow(_ cloud: any CloudFolder) async throws -> Int {
    guard let lib = library else { return 0 }
    let remote = try await cloud.list()
    let me = Self.deviceId
    var changed = false
    // Settings and folders another device sent since this one last saw them.
    if let s = CloudPlan.settingsToBring(remote: remote, me: me, seen: Int64(store.double(forKey: k("SettingsSeen")))) {
      _ = try await merge(try await cloud.get(s.id), into: lib)
      store.set(Double(s.updated ?? 0), forKey: k("SettingsSeen"))
      changed = true
    }
    let all = ((try? lib.db.notebooks()) ?? []).filter { !$0.draft }
    let local = Dictionary(all.map { ($0.id, $0.updated) }, uniquingKeysWith: max)
    var brought = 0
    for r in CloudPlan.toBring(remote: remote, local: local, sent: sent, me: me, open: openNotebook) {
      // Opened meanwhile: left alone.
      if r.notebook == openNotebook { continue }
      let result = try await merge(try await cloud.get(r.id), into: lib)
      if result.added + result.updated > 0 { brought += 1 }
      // It now matches the cloud: nothing to send back for it.
      markSent(result.changed, in: lib)
      changed = true
    }
    if changed { lib.reload() }
    return brought
  }

  /// Merges one backup file into the library (off the main thread), then any settings it carries.
  private func merge(_ data: Data, into lib: Library) async throws -> MergeResult {
    let db = lib.db, folders = AppFiles.folders, gone = Library.deletedFolders
    let (result, settings) = try await Task.detached { try BackupArchive.restore(data, into: db, folders: folders, deletedFolders: gone) }.value
    if let settings { AppFiles.mergeSettings(settings) }
    return result
  }

  /// Notebooks brought in match the cloud now: nothing to send back for them.
  private func markSent(_ ids: Set<String>, in lib: Library) {
    guard !ids.isEmpty else { return }
    var sent = self.sent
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
      live: all.filter { $0.deleted == nil && !$0.draft }, everywhere: Set(all.filter { !$0.draft }.map(\.id)), sent: sent, pdfOn: pdf,
      settingsChanged: settingsChanged)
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
    if self === CloudBackup.icloud { ICloudLive.shared.run(on) { CloudBackup.icloud.syncSoon() } }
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
private final class BackgroundTask: @unchecked Sendable {
  var id = UIBackgroundTaskIdentifier.invalid
  @MainActor func end() {
    guard id != .invalid else { return }
    UIApplication.shared.endBackgroundTask(id)
    id = .invalid
  }
}
