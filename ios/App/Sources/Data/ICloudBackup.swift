import FileProvider
import Foundation
import Network
import TaliCore

/// iCloud as a place for the backup (`CloudBackup.icloud`), beside Google Drive and following the same
/// rules (`CloudBackup`, `CloudPlan`): one file per notebook, one for her settings and folders, a PDF
/// beside each notebook if she wants, catching up with her other iPads and iPhones on the same Apple
/// Account. No sign-in of our own: it uses the iCloud the device is signed in to, with iCloud Drive on.
///
/// The files live in the app's own iCloud space (`container`); what each file is goes in its name
/// (`ICloudNames`), since iCloud keeps no hidden properties the way Drive does. Backups are in iCloud
/// Drive's "Tali's Notes" › "Backup files" (named after each notebook, so she can see what's there; tapping
/// one there does nothing useful), the PDFs in the "Tali's Notes" folder itself (`NSUbiquitousContainers`
/// in the Info.plist), where she can open them on any device.
@MainActor
final class ICloudDestination: CloudDestination {
  let key = "icloud"
  nonisolated static let container = "iCloud.com.tali.notes"

  enum Failure: Error {
    /// Not signed in to iCloud, iCloud Drive off, or this copy of the app has no iCloud (a sideloaded one).
    case unavailable
    /// A file wouldn't come down from iCloud in time.
    case download
    /// iCloud is full: what was backed up stays on the device and goes up once there's room.
    case full
    /// Written, online, but iCloud didn't take it and said nothing about why: in practice a full
    /// iCloud (the owner's, 10 Dec 2026, reported no error at all).
    case probablyFull
    /// Written, but not uploaded and the device is offline: it goes up once it's back online.
    case offline
  }

  func folder(interactive: Bool, create: Bool) async throws -> any CloudFolder {
    guard FileManager.default.ubiquityIdentityToken != nil else { throw Failure.unavailable }
    let id = Self.container
    // Can take a moment the first time: never on the main thread.
    let root = await Task.detached { FileManager.default.url(forUbiquityContainerIdentifier: id) }.value
    guard let root else { throw Failure.unavailable }
    // A restore (she tapped it, nothing to create) waits a little for iCloud to say what's there: on a
    // new device it may not know yet.
    let folder = ICloudFolder(root: root, patient: interactive && !create)
    if create { try await folder.makeFolders() }
    return folder
  }

  func words(for error: Error) -> CloudBackup.Note? {
    switch error {
    case Failure.unavailable: return needsSignIn
    case Failure.full: return .init(key: "icloud_is_full")
    case Failure.probablyFull: return .init(key: "icloud_probably_full")
    case Failure.offline: return unreachable
    default: return nil
    }
  }

  func isTransient(_ error: Error) -> Bool {
    if case Failure.download = error { return true }
    // Offline: tried again later. Full (or probably full) isn't: the backup stops and says so, and
    // later backups only look whether the files went up (`CloudBackup.recheck`).
    if case Failure.offline = error { return true }
    return false
  }

  func isCancel(_ error: Error) -> Bool { false }

  var unreachable: CloudBackup.Note { .init(key: "couldn_t_reach_icloud_will") }
  var needsSignIn: CloudBackup.Note { .init(key: "icloud_is_off") }
  var noBackup: CloudBackup.Note { .init(key: "there_s_no_backup_in_icloud") }
}

/// The app's iCloud space: `Backups/` for the backup files and PDF markers, `Documents/` for the PDFs.
/// A file's id is its path in the space (`Backups/<name>`), or `pdf:<marker>` for a PDF.
struct ICloudFolder: CloudFolder {
  let root: URL
  let patient: Bool

  private var data: URL { root.appendingPathComponent(ICloudNames.dataFolder, isDirectory: true) }
  private var docs: URL { root.appendingPathComponent(ICloudNames.pdfFolder, isDirectory: true) }
  private var shown: URL { root.appendingPathComponent(ICloudNames.backupFolder, isDirectory: true) }

  func makeFolders() async throws {
    let dirs = [data, docs, shown]
    try await Task.detached {
      for d in dirs { try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
    }.value
  }

  func list() async throws -> [CloudPlan.Remote] {
    // The backup files (seen in Files), and the hidden folder's PDF markers and older backup files.
    let places = [(ICloudNames.backupFolder, ICloudNames.backupFolderName, shown), (ICloudNames.dataFolder, ICloudNames.dataFolder, data)]
    let found = await ICloudQuery.names(inFolders: places.map(\.1), patience: patient ? 20 : 0)
    var remotes: [CloudPlan.Remote] = []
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
    guard let updated = props[CloudPlan.Key.updated].flatMap({ Int64($0) }), let device = props[CloudPlan.Key.device],
      let file = ICloudNames.data(kind: kind, notebook: props[CloudPlan.Key.notebookId], updated: updated, device: device, title: name)
    else { throw CocoaError(.fileWriteUnknown) }
    let id = ICloudNames.backupFolder + "/" + file
    let dir = shown
    try await Task.detached { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }.value
    try await Self.write(bytes, to: dir.appendingPathComponent(file))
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
    try await Self.read(root.appendingPathComponent(id))
  }

  func trash(_ id: String) async throws {
    if let marker = ICloudNames.marker(ofId: id) {
      if case .pdf(_, let pdfName) = ICloudNames.parse(marker) { try await Self.remove(docs.appendingPathComponent(pdfName)) }
      try await Self.remove(data.appendingPathComponent(marker))
    } else {
      try await Self.remove(root.appendingPathComponent(id))
    }
  }

  /// Only Android's Google Drive had the old single backup file.
  func oldBackup() async throws -> String? { nil }

  /// Writing into iCloud always works at once: the system uploads afterwards, and a full iCloud only
  /// shows as an error on the files, if at all. Waits up to [wait] seconds for the files to go up:
  /// `full` if iCloud said there's no room; if they still aren't up, `probablyFull` when the device is
  /// online (the owner's full iCloud said nothing and kept the files on the iPhone, 10 Dec 2026: the
  /// app said "Backed up" and his iPad found no backup), else `offline`.
  func confirmUploads(wait: Double) async throws {
    let dirs = [data, docs, shown]
    let deadline = Date().addingTimeInterval(wait)
    while true {
      let state = await Task.detached { Self.uploadState(in: dirs) }.value
      if state.full { throw ICloudDestination.Failure.full }
      if state.done { return }
      if Date() >= deadline { throw await Online.now() ? ICloudDestination.Failure.probablyFull : ICloudDestination.Failure.offline }
      try await Task.sleep(for: .milliseconds(500))
    }
  }

  /// Whether every file is up, and whether iCloud refused one for lack of room.
  private static func uploadState(in dirs: [URL]) -> (done: Bool, full: Bool) {
    let keys: [URLResourceKey] = [.ubiquitousItemIsUploadedKey, .ubiquitousItemUploadingErrorKey]
    var done = true
    for dir in dirs {
      let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys)) ?? []
      for f in files {
        var u = f
        u.removeAllCachedResourceValues()
        guard let v = try? u.resourceValues(forKeys: Set(keys)) else { continue }
        if let e = v.ubiquitousItemUploadingError, isQuota(e) { return (false, true) }
        if v.ubiquitousItemIsUploaded != true { done = false }
      }
    }
    return (done, false)
  }

  /// "No room in iCloud", however it's reported: Foundation's own code, the file provider's (iCloud
  /// Drive runs on it), or either one wrapped inside another error.
  private static func isQuota(_ e: NSError) -> Bool {
    if e.domain == NSCocoaErrorDomain && e.code == CocoaError.ubiquitousFileNotUploadedDueToQuota.rawValue { return true }
    if e.domain == NSFileProviderErrorDomain && e.code == NSFileProviderError.Code.insufficientQuota.rawValue { return true }
    if e.localizedDescription.localizedCaseInsensitiveContains("quota") { return true }
    var inner = [e.userInfo[NSUnderlyingErrorKey] as? NSError].compactMap { $0 }
    inner += (e.userInfo[NSMultipleUnderlyingErrorsKey] as? [NSError]) ?? []
    return inner.contains(where: isQuota)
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

/// Whether the device has a way to the internet right now (asked once, answered at once).
enum Online {
  static func now() async -> Bool {
    await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
      let monitor = NWPathMonitor()
      let once = Once()
      monitor.pathUpdateHandler = { path in
        guard once.first() else { return }
        monitor.cancel()
        c.resume(returning: path.status == .satisfied)
      }
      monitor.start(queue: DispatchQueue(label: "online"))
    }
  }

  /// True the first time only, from any thread.
  private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func first() -> Bool {
      lock.lock()
      defer { lock.unlock() }
      if done { return false }
      done = true
      return true
    }
  }
}
