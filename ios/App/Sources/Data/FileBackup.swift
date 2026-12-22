import CryptoKit
import Foundation
import Observation
import TaliCore
import UIKit

/// One backup file kept up to date by itself, wherever she put it in Files: on the device, in
/// OneDrive, Dropbox… (Android's `AutoBackup`). She picks the place once; the app keeps its permission
/// to that one file (a bookmark) and saves a fresh backup into it each time the app is left, when
/// something changed.
///
/// What the file holds is looked at first: if it isn't what this device last wrote there (another
/// device saves into it too, or it's an old backup she picked and its restore was cut short), it's
/// merged in before it's replaced, so nothing in it is ever lost.
@MainActor @Observable
final class FileBackup {
  static let shared = FileBackup()

  /// The file's name, or nil while it's off.
  private(set) var name: String?
  private(set) var lastSuccess: Int64
  private(set) var problem: String?
  private(set) var running = false
  var enabled: Bool { name != nil }
  /// Words for [problem], in the language the app is in now.
  var error: String? { problem.map { L($0) } }

  @ObservationIgnored private let store = UserDefaults.standard

  private init() {
    let fresh = ProcessInfo.processInfo.arguments.contains("-uitest"), s = UserDefaults.standard
    name = fresh ? nil : s.string(forKey: "fileBackupName")
    lastSuccess = fresh ? 0 : Int64(s.double(forKey: "fileBackupLast"))
    problem = fresh ? nil : s.string(forKey: "fileBackupProblem")
  }

  /// Everything in one backup file.
  static func make(_ lib: Library) async throws -> Data {
    let db = lib.db, settings = AppFiles.settingsJSON(), folders = AppFiles.folders, device = CloudBackup.deviceId
    return try await Task.detached { try BackupArchive.write(db: db, settingsJSON: settings, folders: folders, now: nowMillis(), device: device) }.value
  }

  /// She saved [data] at [url] with the system's save screen: that file is kept up to date from now on.
  func choose(_ url: URL, wrote data: Data) throws {
    try keep(url)
    written(data)
    // What was written is what's here now, near enough: a change since then has its own edit time.
    if let lib = CloudBackup.icloud.library { store.set(CloudBackup.contents(of: lib), forKey: "fileBackupSig") }
  }

  /// Her old backup file, picked to restore from: it's kept up to date from now on (when the place
  /// lets apps write to it), then everything in it comes back. Cut short, the next save into it
  /// brings the rest back first.
  func startRestore(_ url: URL, into lib: Library) {
    BackupJobs.shared.run(.auto, L("restoring"), restoring: true) {
      let open = url.startAccessingSecurityScopedResource()
      defer { if open { url.stopAccessingSecurityScopedResource() } }
      let before = self.enabled
      var kept = before
      if !before { kept = (try? self.keep(url)) != nil }
      let data: Data, result: MergeResult
      do {
        data = try await Self.read(url)
        result = try await RestoreFiles.merge(data, into: lib)
      } catch {
        // Not a backup of ours: nothing to keep up to date there. Any other trouble is tried again later.
        if !before, error is BackupArchive.Failure { self.turnOff() }
        throw error
      }
      if kept && !before { self.written(data) }
      _ = SeenTips.add(BackupBanner.seenId)
      return .init(words: BackupCard.describe(result) + (kept ? L("it_ll_keep_backing_up_into") : L("backup_file_read_only")))
    }
  }

  func turnOff() {
    name = nil
    problem = nil
    lastSuccess = 0
    for k in ["Name", "Bookmark", "Hash", "Sig", "Last", "Problem"] { store.removeObject(forKey: "fileBackup" + k) }
  }

  /// The app was left: saves into the file now if something changed, in the time iOS gives.
  func leaving() {
    guard enabled, !running, !BackupJobs.shared.busy, let lib = CloudBackup.icloud.library, store.string(forKey: "fileBackupSig") != CloudBackup.contents(of: lib) else { return }
    let time = BackgroundTask()
    time.id = UIApplication.shared.beginBackgroundTask(withName: "Backup file") { time.end() }
    Task { @MainActor in
      try? await backupNow(lib)
      time.end()
    }
  }

  /// A restore from the file that was cut short (nothing of ours written there yet) carries on.
  func resume() {
    guard enabled, !running, !BackupJobs.shared.busy, store.string(forKey: "fileBackupHash") == nil, let lib = CloudBackup.icloud.library else { return }
    Task { @MainActor in try? await backupNow(lib) }
  }

  enum Failure: Error { case gone, notOurs, open }

  /// Saves a fresh backup into the file, after bringing in anything there that isn't here.
  func backupNow(_ lib: Library) async throws {
    guard let bookmark = store.data(forKey: "fileBackupBookmark"), !running else { return }
    running = true
    defer { running = false }
    do {
      var stale = false
      guard let url = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale) else { throw Failure.gone }
      let open = url.startAccessingSecurityScopedResource()
      defer { if open { url.stopAccessingSecurityScopedResource() } }
      if stale, let again = try? url.bookmarkData() { store.set(again, forKey: "fileBackupBookmark") }
      let last = store.string(forKey: "fileBackupHash")
      let there: Data
      do { there = try await Self.read(url) } catch { throw (error as? CocoaError)?.code == .fileReadNoSuchFile ? Failure.gone as Error : error }
      if !there.isEmpty, Self.hash(there) != last {
        // A notebook open on screen isn't changed underneath her: this waits until it's closed.
        guard CloudBackup.icloud.openNotebook == nil else { throw Failure.open }
        do {
          _ = try await RestoreFiles.merge(there, into: lib)
        } catch BackupArchive.Failure.notABackup {
          // A save of ours that was cut short is written over; any other file isn't ours to replace.
          if last == nil { throw Failure.notOurs }
        }
      }
      let sig = CloudBackup.contents(of: lib)
      let data = try await Self.make(lib)
      try await Self.write(data, to: url)
      written(data)
      store.set(sig, forKey: "fileBackupSig")
    } catch Failure.open {
      return
    } catch {
      switch error {
      case Failure.gone: note("the_backup_file_was_moved_or")
      case Failure.notOurs: note("that_file_isn_t_a_tali")
      case BackupArchive.Failure.tooNew: note("this_backup_was_made_by_a")
      default:
        CrashLog.shared.recovered(error)
        note("couldn_t_save_the_backup_will")
      }
      throw error
    }
  }

  // MARK: The file

  private func keep(_ url: URL) throws {
    let open = url.startAccessingSecurityScopedResource()
    defer { if open { url.stopAccessingSecurityScopedResource() } }
    let bookmark = try url.bookmarkData()
    turnOff()
    store.set(bookmark, forKey: "fileBackupBookmark")
    store.set(url.lastPathComponent, forKey: "fileBackupName")
    name = url.lastPathComponent
  }

  private func written(_ data: Data) {
    store.set(Self.hash(data), forKey: "fileBackupHash")
    lastSuccess = nowMillis()
    store.set(Double(lastSuccess), forKey: "fileBackupLast")
    note(nil)
  }

  private func note(_ key: String?) {
    problem = key
    store.set(key, forKey: "fileBackupProblem")
  }

  nonisolated private static func hash(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }

  /// Reads the file through the storage app it's in (which downloads it if it has to).
  private static func read(_ url: URL) async throws -> Data {
    try await Task.detached {
      var trouble: NSError?
      var got: Result<Data, Error> = .failure(CocoaError(.fileReadUnknown))
      NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &trouble) { u in got = Result { try Data(contentsOf: u) } }
      if let trouble { throw trouble }
      return try got.get()
    }.value
  }

  private static func write(_ data: Data, to url: URL) async throws {
    try await Task.detached {
      var trouble: NSError?
      var did: Result<Void, Error> = .failure(CocoaError(.fileWriteUnknown))
      NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &trouble) { u in did = Result { try data.write(to: u) } }
      if let trouble { throw trouble }
      try did.get()
    }.value
  }
}
