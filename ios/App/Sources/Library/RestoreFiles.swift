import Foundation
import TaliCore

/// Restores several backup files at once, or every backup in a folder and the folders inside it
/// (Android's `backup/RestoreFiles.kt`): settings files first, files that aren't backups skipped,
/// one bad file not stopping the rest. Each is merged in; nothing here is deleted.
enum RestoreFiles {
  /// [urls]: picked files (security-scoped). [failed]: some file couldn't be read as a backup.
  @MainActor static func restore(_ urls: [URL], into lib: Library) async -> (result: MergeResult, failed: Bool) {
    let db = lib.db, folders = AppFiles.folders, gone = Library.deletedFolders
    let (total, failed, settings) = await Task.detached { () -> (MergeResult, Bool, [String]) in
      var total = MergeResult()
      var failed = false
      var settings: [String] = []
      // Settings files first, as Android does (their folders, then the notebooks in them).
      let ordered = urls.filter { $0.lastPathComponent == CloudPlan.settingsName } + urls.filter { $0.lastPathComponent != CloudPlan.settingsName }
      for url in ordered {
        let open = url.startAccessingSecurityScopedResource()
        defer { if open { url.stopAccessingSecurityScopedResource() } }
        do {
          let (r, s) = try BackupArchive.restore(try Data(contentsOf: url), into: db, folders: folders, deletedFolders: gone)
          total.add(r)
          if let s { settings.append(s) }
        } catch {
          failed = true
        }
      }
      return (total, failed, settings)
    }.value
    for s in settings { AppFiles.mergeSettings(s) }
    Library.remember(goneFolders: total.goneFolders)
    lib.found(conflicts: total.conflicts)
    lib.reload()
    return (total, failed)
  }

  /// Merges one backup file into the library (off the main thread), then any settings it carries.
  @MainActor static func merge(_ data: Data, into lib: Library, showing: Bool = true) async throws -> MergeResult {
    let db = lib.db, folders = AppFiles.folders, gone = Library.deletedFolders
    let (result, settings) = try await Task.detached { try BackupArchive.restore(data, into: db, folders: folders, deletedFolders: gone) }.value
    Library.remember(goneFolders: result.goneFolders)
    lib.found(conflicts: result.conflicts)
    if let settings { AppFiles.mergeSettings(settings) }
    if showing { lib.reload() }
    return result
  }

  /// Every backup (.zip) in a picked folder and the folders inside it; PDFs and other files are skipped.
  @MainActor static func restore(folder: URL, into lib: Library) async -> (result: MergeResult, failed: Bool) {
    let open = folder.startAccessingSecurityScopedResource()
    defer { if open { folder.stopAccessingSecurityScopedResource() } }
    let found = await Task.detached { Self.zips(in: folder) }.value
    return await restore(found, into: lib)
  }

  /// Not async: a directory walk can't be iterated in an async context.
  nonisolated private static func zips(in folder: URL) -> [URL] {
    guard let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) else { return [] }
    var out: [URL] = []
    while let u = walk.nextObject() as? URL { if u.pathExtension.lowercased() == "zip" { out.append(u) } }
    return out
  }
}
