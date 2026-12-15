import CloudKit
import Foundation
import TaliCore

/// iCloud as a place for the backup (`CloudBackup.icloud`), beside Google Drive and following the same
/// rules (`CloudBackup`, `CloudPlan`): one backup per notebook, one for her settings and folders, a PDF
/// beside each notebook if she wants, catching up with her other iPads and iPhones on the same Apple
/// Account. No sign-in of our own: it uses the iCloud the device is signed in to.
///
/// The backups are CloudKit records (`ICloudRecords`) in the app's private database, sent straight
/// away with a clear answer (saved, offline, iCloud full), as Apple Notes and GoodNotes sync. Until
/// 10 Dec 2026 they were files in the app's iCloud Drive folder, which iOS uploads only when it
/// chooses (the owner saw one wait over ten minutes, and the app could only guess why): those files
/// still restore, and each is removed once its notebook has a record. The PDFs stay files, in iCloud
/// Drive's "Tali's Notes" folder (`NSUbiquitousContainers` in the Info.plist), where she can open them.
@MainActor
final class ICloudDestination: CloudDestination {
  let key = "icloud"
  nonisolated static let container = "iCloud.com.tali.notes"

  enum Failure: Error {
    /// Not signed in to iCloud, iCloud Drive off, or this copy of the app has no iCloud (a sideloaded one).
    case unavailable
    /// A file wouldn't come down from iCloud in time.
    case download
  }

  func folder(interactive: Bool, create: Bool) async throws -> any CloudFolder {
    guard FileManager.default.ubiquityIdentityToken != nil else { throw Failure.unavailable }
    let id = Self.container
    // Can take a moment the first time: never on the main thread.
    let root = await Task.detached { FileManager.default.url(forUbiquityContainerIdentifier: id) }.value
    guard let root else { throw Failure.unavailable }
    let records = ICloudRecords(container: id)
    // A restore (she tapped it, nothing to create) may look a while for old iCloud Drive backups.
    let folder = ICloudFolder(root: root, records: records, patient: interactive && !create)
    if create {
      try await folder.makeFolders()
      try await records.makeZone()
    }
    return folder
  }

  func words(for error: Error) -> CloudBackup.Note? {
    if case Failure.unavailable = error { return needsSignIn }
    switch ICloudRecords.code(error) {
    case .quotaExceeded: return .init(key: "icloud_is_full")
    case .notAuthenticated: return needsSignIn
    default: return nil
    }
  }

  func isTransient(_ error: Error) -> Bool {
    if case Failure.download = error { return true }
    switch ICloudRecords.code(error) {
    case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited, .zoneBusy: return true
    default: return false
    }
  }

  func isCancel(_ error: Error) -> Bool { false }

  var unreachable: CloudBackup.Note { .init(key: "couldn_t_reach_icloud_will") }
  var needsSignIn: CloudBackup.Note { .init(key: "icloud_is_off") }
  var noBackup: CloudBackup.Note { .init(key: "there_s_no_backup_in_icloud") }
}

/// The backups in iCloud: their CloudKit records (ids `ck:<record>`), the PDFs in iCloud Drive's
/// `Documents/` with a small marker each in `Backups/` (`pdf:<marker>`), and backups from before
/// CloudKit, files in `Documents/Backup files/` or `Backups/` (ids are their paths), which still
/// restore and are removed as each notebook is backed up again.
struct ICloudFolder: CloudFolder {
  let root: URL
  let records: ICloudRecords
  let patient: Bool

  private var data: URL { root.appendingPathComponent(ICloudNames.dataFolder, isDirectory: true) }
  private var docs: URL { root.appendingPathComponent(ICloudNames.pdfFolder, isDirectory: true) }
  private var shown: URL { root.appendingPathComponent(ICloudNames.backupFolder, isDirectory: true) }

  func makeFolders() async throws {
    let dirs = [data, docs]
    try await Task.detached {
      for d in dirs { try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
    }.value
  }

  func list() async throws -> [CloudPlan.Remote] {
    var remotes = try await records.list()
    // The PDF markers, and backups from before CloudKit (a new device may need a while to hear of
    // those, so a restore waits for them only when there are no records).
    let places = [(ICloudNames.backupFolder, ICloudNames.backupFolderName, shown), (ICloudNames.dataFolder, ICloudNames.dataFolder, data)]
    let found = await ICloudQuery.names(inFolders: places.map(\.1), patience: patient && remotes.isEmpty ? 20 : 0)
    for (path, folderName, dir) in places {
      var names = Set(found[folderName] ?? [])
      // What the device already holds, too (the query can lag behind a file written a moment ago).
      let local = await Task.detached { (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] }.value
      names.formUnion(local.map(ICloudNames.realName))
      remotes += names.sorted().compactMap { ICloudNames.remote(fileName: $0, in: path) }
    }
    let (keep, stale) = ICloudNames.newestOnly(remotes)
    for s in stale { try? await trash(s.id) }
    return keep
  }

  func put(_ bytes: Data, replacing: String?, name: String, mime: String, props: [String: String]) async throws -> String {
    let kind = props[CloudPlan.Key.kind] ?? ""
    if kind == CloudPlan.Kind.pdf, let notebook = props[CloudPlan.Key.notebookId] {
      return try await putPdf(bytes, replacing: replacing, name: name, notebook: notebook)
    }
    guard let updated = props[CloudPlan.Key.updated].flatMap({ Int64($0) }), let device = props[CloudPlan.Key.device] else {
      throw CocoaError(.fileWriteUnknown)
    }
    let id = try await records.save(
      bytes, kind: kind, notebook: props[CloudPlan.Key.notebookId], updated: updated, device: device, name: name)
    // A backup file from before CloudKit goes once its record is there.
    if let replacing, replacing != id { try? await trash(replacing) }
    return id
  }

  private func putPdf(_ bytes: Data, replacing: String?, name: String, notebook: String) async throws -> String {
    let old: String? = replacing.flatMap(ICloudNames.marker(ofId:)).flatMap {
      if case .pdf(_, let pdfName) = ICloudNames.parse($0) { return pdfName }
      return nil
    }
    var pdfName = ICloudNames.pdfName(name)
    if old?.lowercased() != pdfName.lowercased() {
      let dir = docs
      let taken = await Task.detached { (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] }.value
      pdfName = ICloudNames.unique(pdfName, taken: taken.map(ICloudNames.realName))
    }
    let marker = ICloudNames.marker(notebook: notebook, pdfName: pdfName)
    try await Self.write(bytes, to: docs.appendingPathComponent(pdfName))
    try await Self.write(Data(), to: data.appendingPathComponent(marker))
    let id = ICloudNames.pdfId(marker: marker)
    if let replacing, replacing != id {
      // The old marker goes; its PDF too, unless it's the same file under the same name.
      if let m = ICloudNames.marker(ofId: replacing) { try? await Self.remove(data.appendingPathComponent(m)) }
      if let old, old.lowercased() != pdfName.lowercased() { try? await Self.remove(docs.appendingPathComponent(old)) }
    }
    return id
  }

  func get(_ id: String) async throws -> Data {
    if let record = ICloudRecords.record(ofId: id) { return try await records.get(record) }
    return try await Self.read(root.appendingPathComponent(id))
  }

  func current(_ id: String) async throws -> CloudPlan.Remote? {
    guard let record = ICloudRecords.record(ofId: id) else { return nil }
    return try await records.current(record)
  }

  func trash(_ id: String) async throws {
    if let record = ICloudRecords.record(ofId: id) {
      try await records.delete(record)
    } else if let marker = ICloudNames.marker(ofId: id) {
      if case .pdf(_, let pdfName) = ICloudNames.parse(marker) { try await Self.remove(docs.appendingPathComponent(pdfName)) }
      try await Self.remove(data.appendingPathComponent(marker))
    } else {
      try await Self.remove(root.appendingPathComponent(id))
    }
  }

  /// Only Android's Google Drive had the old single backup file.
  func oldBackup() async throws -> String? { nil }

  func prefetch(_ ids: [String]) async {
    let urls = ids.filter { ICloudRecords.record(ofId: $0) == nil }.map { root.appendingPathComponent($0) }
    await Task.detached { for u in urls { try? FileManager.default.startDownloadingUbiquitousItem(at: u) } }.value
  }

  // MARK: Files, coordinated with iCloud's own syncing

  private static func write(_ bytes: Data, to url: URL) async throws {
    try await Task.detached {
      try coordinate(url, writing: .forReplacing) { u in try bytes.write(to: u, options: .atomic) }
    }.value
  }

  private static func remove(_ url: URL) async throws {
    try await Task.detached {
      try coordinate(url, writing: .forDeleting) { u in
        do {
          try FileManager.default.removeItem(at: u)
        } catch CocoaError.fileNoSuchFile {
          // Already gone: fine.
        }
      }
    }.value
  }

  /// Brings the file down from iCloud if it isn't on the device yet, then reads it.
  private static func read(_ url: URL) async throws -> Data {
    try? FileManager.default.startDownloadingUbiquitousItem(at: url)
    let deadline = Date().addingTimeInterval(180)
    while true {
      var u = url
      u.removeAllCachedResourceValues()
      let v = try? u.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey, .ubiquitousItemDownloadingErrorKey, .isUbiquitousItemKey])
      if let e = v?.ubiquitousItemDownloadingError { throw e }
      if v?.isUbiquitousItem != true || v?.ubiquitousItemDownloadingStatus == .current { break }
      if Date() > deadline { throw ICloudDestination.Failure.download }
      try await Task.sleep(for: .milliseconds(300))
    }
    return try await Task.detached {
      var out = Data()
      try coordinate(url, writing: nil) { u in out = try Data(contentsOf: u) }
      return out
    }.value
  }

  /// Runs [body] while iCloud's syncing keeps its hands off the file ([writing] nil: reading).
  private static func coordinate(_ url: URL, writing: NSFileCoordinator.WritingOptions?, _ body: (URL) throws -> Void) throws {
    var failure: Error?
    var err: NSError?
    let c = NSFileCoordinator(filePresenter: nil)
    if let writing {
      c.coordinate(writingItemAt: url, options: writing, error: &err) { u in
        do { try body(u) } catch { failure = error }
      }
    } else {
      c.coordinate(readingItemAt: url, options: [], error: &err) { u in
        do { try body(u) } catch { failure = error }
      }
    }
    if let err { throw err }
    if let failure { throw failure }
  }
}

/// Asks iCloud which files are in the app's space, downloaded or not (a new device knows of files
/// another device sent before it has any of them).
@MainActor
final class ICloudQuery {
  /// The file names in the folders named [folders] in the app's iCloud space, by folder name (by name:
  /// iCloud's paths may or may not start "/private", whatever the container's URL says). [patience]: when
  /// nothing is found at first, how many seconds to wait for iCloud to tell of some (a new device), else none.
  static func names(inFolders folders: [String], patience: Double) async -> [String: [String]] {
    let all = await ICloudQuery(folders: Set(folders), patience: patience).run()
    var out: [String: [String]] = [:]
    for (folder, name) in all { out[folder, default: []].append(name) }
    return out
  }

  private let query = NSMetadataQuery()
  private let folders: Set<String>
  private let patience: Double
  private var done: CheckedContinuation<[(String, String)], Never>?
  private var observers: [NSObjectProtocol] = []

  private init(folders: Set<String>, patience: Double) {
    self.folders = folders
    self.patience = patience
    // Data: everything outside Documents/; Documents: what the Files app shows.
    query.searchScopes = [NSMetadataQueryUbiquitousDataScope, NSMetadataQueryUbiquitousDocumentsScope]
    query.predicate = NSPredicate(format: "%K LIKE %@", NSMetadataItemFSNameKey, "*")
  }

  private func run() async -> [(String, String)] {
    let result = await withCheckedContinuation { (c: CheckedContinuation<[(String, String)], Never>) in
      done = c
      let center = NotificationCenter.default
      observers.append(
        center.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: query, queue: .main) { [weak self] _ in
          MainActor.assumeIsolated {
            guard let self else { return }
            let names = self.found()
            if !names.isEmpty || self.patience <= 0 { self.finish(names) }
          }
        })
      observers.append(
        center.addObserver(forName: .NSMetadataQueryDidUpdate, object: query, queue: .main) { [weak self] _ in
          MainActor.assumeIsolated {
            guard let self else { return }
            let names = self.found()
            if !names.isEmpty { self.finish(names) }
          }
        })
      // Never waits forever: half a minute to gather, plus the patience.
      let wait = 30 + patience
      Task { @MainActor [weak self] in
        try? await Task.sleep(for: .seconds(wait))
        guard let self else { return }
        self.finish(self.found())
      }
      if !query.start() { finish([]) }
    }
    query.stop()
    for o in observers { NotificationCenter.default.removeObserver(o) }
    observers = []
    return result
  }

  /// (folder name, file name) for each file found in one of the folders, in this app's space only.
  private func found() -> [(String, String)] {
    query.disableUpdates()
    defer { query.enableUpdates() }
    return (0..<query.resultCount).compactMap { i -> (String, String)? in
      guard let item = query.result(at: i) as? NSMetadataItem, let url = item.value(forAttribute: NSMetadataItemURLKey) as? URL else { return nil }
      let folder = url.deletingLastPathComponent().lastPathComponent
      guard folders.contains(folder) else { return nil }
      return (folder, ICloudNames.realName(url.lastPathComponent))
    }
  }

  /// Resumes the wait once, whichever comes first.
  private func finish(_ names: [(String, String)]) {
    done?.resume(returning: names)
    done = nil
  }
}

/// The backups as CloudKit records in the app's private database, in a zone of their own: one record
/// per notebook (`nb-<id>`) and one for her settings and folders (`settings`), each saved over the last
/// with what `CloudPlan` needs to know (kind, notebook, last edit, device, name) and the backup file.
///
/// The record type `Backup` (fields `kind`, `notebook`, `device`, `name` strings, `updated` Int(64),
/// `file` asset) must be in the container's Production schema (CloudKit Console › Schema), since an
/// App Store or TestFlight build can't add a type itself.
struct ICloudRecords: Sendable {
  let container: String

  private static let zone = CKRecordZone.ID(zoneName: "Backups", ownerName: CKCurrentUserDefaultName)
  private static let type = "Backup"
  private static let fields = ["kind", "notebook", "updated", "device", "name"]
  private var db: CKDatabase { CKContainer(identifier: container).privateCloudDatabase }

  /// `ck:<record>` → the record's name.
  static func record(ofId id: String) -> String? { id.hasPrefix("ck:") ? String(id.dropFirst(3)) : nil }

  /// CloudKit's own code for an error (the first inside a partial failure).
  static func code(_ error: Error) -> CKError.Code? {
    guard let e = error as? CKError else { return nil }
    if e.code == .partialFailure, let inner = e.partialErrorsByItemID?.values.first { return code(inner) }
    return e.code
  }

  /// The zone, once per run (saving one that's already there changes nothing).
  func makeZone() async throws {
    guard !Self.zoneMade.value else { return }
    _ = try await db.modifyRecordZones(saving: [CKRecordZone(zoneID: Self.zone)], deleting: [])
    Self.zoneMade.value = true
  }

  private static let zoneMade = Flag()

  /// Every backup's record, without its file.
  func list() async throws -> [CloudPlan.Remote] {
    var out: [CloudPlan.Remote] = []
    var token: CKServerChangeToken?
    do {
      while true {
        let changes = try await db.recordZoneChanges(inZoneWith: Self.zone, since: token, desiredKeys: Self.fields)
        for (_, result) in changes.modificationResultsByID {
          guard let r = try? result.get().record else { continue }
          out.append(Self.remote(r))
        }
        token = changes.changeToken
        if !changes.moreComing { break }
      }
    } catch where Self.code(error) == .zoneNotFound {
      // Nothing backed up with CloudKit yet.
      return []
    }
    return out
  }

  private static func remote(_ r: CKRecord) -> CloudPlan.Remote {
    CloudPlan.Remote(
      id: "ck:" + r.recordID.recordName, name: r["name"] as? String ?? "", kind: r["kind"] as? String,
      notebook: r["notebook"] as? String, updated: (r["updated"] as? NSNumber)?.int64Value, device: r["device"] as? String)
  }

  /// One backup's record as it is now, without its file; nil if it's gone.
  func current(_ recordName: String) async throws -> CloudPlan.Remote? {
    let id = CKRecord.ID(recordName: recordName, zoneID: Self.zone)
    do {
      guard let result = try await db.records(for: [id], desiredKeys: Self.fields)[id] else { return nil }
      return Self.remote(try result.get())
    } catch where Self.code(error) == .unknownItem || Self.code(error) == .zoneNotFound { return nil }
  }

  /// Saves the backup over the last one for the same notebook (or settings); returns its id.
  func save(_ bytes: Data, kind: String, notebook: String?, updated: Int64, device: String, name: String) async throws -> String {
    let recordName = kind == CloudPlan.Kind.settings ? "settings" : "nb-" + (notebook ?? UUID().uuidString)
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("ck-\(UUID().uuidString).zip")
    try bytes.write(to: file)
    defer { try? FileManager.default.removeItem(at: file) }
    let r = CKRecord(recordType: Self.type, recordID: CKRecord.ID(recordName: recordName, zoneID: Self.zone))
    r["kind"] = kind
    r["notebook"] = notebook
    r["updated"] = NSNumber(value: updated)
    r["device"] = device
    r["name"] = name
    r["file"] = CKAsset(fileURL: file)
    try await makeZone()
    let (saved, _) = try await db.modifyRecords(saving: [r], deleting: [], savePolicy: .allKeys, atomically: true)
    for (_, result) in saved { _ = try result.get() }
    return "ck:" + recordName
  }

  func get(_ recordName: String) async throws -> Data {
    let r = try await db.record(for: CKRecord.ID(recordName: recordName, zoneID: Self.zone))
    guard let url = (r["file"] as? CKAsset)?.fileURL else { throw CocoaError(.fileReadCorruptFile) }
    return try Data(contentsOf: url)
  }

  func delete(_ recordName: String) async throws {
    do {
      let (_, deleted) = try await db.modifyRecords(saving: [], deleting: [CKRecord.ID(recordName: recordName, zoneID: Self.zone)])
      for (_, result) in deleted {
        do { try result.get() } catch where Self.code(error) == .unknownItem {}
      }
    } catch where Self.code(error) == .unknownItem || Self.code(error) == .zoneNotFound {}
  }

  /// A yes/no shared across threads.
  private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var on = false
    var value: Bool {
      get { lock.withLock { on } }
      set { lock.withLock { on = newValue } }
    }
  }
}
