import BackgroundTasks
import Observation
import SwiftUI
import TaliCore
import UIKit

/// The backup or restore she started, wherever she is in the app (Android's `BackupJobs`). It belongs
/// to the app, not to the card it was started from: closing the card, or opening a notebook, leaves it
/// running, Backups shows it whenever it's opened, and so do the line at the bottom of the side menu
/// and (on a phone, whose side menu is folded away) the pill at the bottom of the library.
///
/// Leaving the app: iOS gives it a little time to finish (`BackgroundTask`), and from iOS 26 a restore
/// she started may carry on for as long as it needs (`LongTask`). A restore cut short all the same
/// (the app swiped away, no network) is remembered and carries on when the app is next opened
/// (`CloudBackup.resumeRestores`).
@MainActor @Observable
final class BackupJobs {
  static let shared = BackupJobs()

  /// Which card in Backups it belongs to.
  enum Place: Hashable { case icloud, drive, auto, file }

  struct Note: Equatable {
    var words: String
    var failed = false
  }

  /// How a job ended. [told]: the library says it some other way (or nobody needs to hear it).
  struct Finished: Equatable {
    var id: Int
    var place: Place
    var note: Note
    var told: Bool
  }

  /// What a job that went well says ([words] nil: nothing).
  struct Outcome {
    var words: String?
    var told = false
  }

  private(set) var place: Place?
  private(set) var finished: Finished?
  private var working = ""
  private var done = 0
  private var total = 0
  private var notes: [Place: Note] = [:]

  var busy: Bool { place != nil }

  /// What's running now, in words ("Restoring 3 of 12…").
  var line: String? {
    guard place != nil else { return nil }
    return total > 1 ? L("restoring_n_of_n", min(done + 1, total), total) : working
  }

  /// What [p]'s card says: what's running there, or how the last one ended.
  func words(for p: Place) -> String? { place == p ? line : notes[p]?.words }

  func failed(_ p: Place) -> Bool { place != p && notes[p]?.failed == true }

  /// Backups was closed: how the last ones ended has been read, and the cards go back to their usual lines.
  func seen() { notes = [:] }

  /// A restore got this far.
  func progress(_ done: Int, of total: Int) {
    self.done = done
    self.total = total
    LongTask.progress(done, of: total)
  }

  /// Starts [job] (one at a time; false when another is running). [byHer]: she tapped it just now.
  @discardableResult
  func run(_ p: Place, _ working: String, restoring: Bool = false, byHer: Bool = true, _ job: @escaping @MainActor () async throws -> Outcome) -> Bool {
    guard place == nil else { return false }
    self.working = working
    done = 0
    total = 0
    notes[p] = nil
    place = p
    let time = BackgroundTask()
    time.id = UIApplication.shared.beginBackgroundTask(withName: "Backup job") { time.end() }
    if restoring && byHer { LongTask.begin(title: working.trimmingCharacters(in: CharacterSet(charactersIn: "…"))) }
    Task { @MainActor in
      var note: Note?
      var told = !byHer
      do {
        let o = try await job()
        note = o.words.map { Note(words: $0) }
        told = told || o.told
      } catch {
        note = Self.words(p, error).map { Note(words: $0, failed: true) }
      }
      place = nil
      if let note { say(p, note, told: told) }
      LongTask.end(success: note?.failed != true)
      time.end()
    }
    return true
  }

  /// Says how something ended in [p]'s card, and to whoever is listening (the library, the first-open card).
  func say(_ p: Place, _ note: Note, told: Bool = false) {
    notes[p] = note
    finished = Finished(id: (finished?.id ?? 0) + 1, place: p, note: note, told: told)
  }

  /// Words for what went wrong; nil when she closed a sign-in herself.
  private static func words(_ p: Place, _ error: Error) -> String? {
    switch p {
    case .icloud: return CloudBackup.icloud.describe(error).text
    case .drive: return CloudBackup.drive.isCancel(error) ? nil : CloudBackup.drive.describe(error).text
    case .auto, .file:
      switch error {
      case BackupArchive.Failure.tooNew: return L("this_backup_was_made_by_a")
      case BackupArchive.Failure.notABackup: return L("this_file_isn_t_a_tali")
      default:
        CrashLog.shared.recovered(error)
        return L("something_went_wrong_n", error.localizedDescription)
      }
    }
  }

  /// Makes a backup file and asks where to put it. [keep]: the app keeps that file up to date.
  func saveFile(from lib: Library, keep: Bool) {
    run(keep ? .auto : .file, L("saving_backup")) {
      let data = try await FileBackup.make(lib)
      SaveScreen.show(data, name: keep ? "Tali's Notes backup.zip" : BackupArchive.fileName()) { self.saved($0, data, keep: keep) }
      return Outcome()
    }
  }

  /// The save screen closed.
  private func saved(_ result: Result<URL, Error>, _ data: Data, keep: Bool) {
    let p: Place = keep ? .auto : .file
    switch result {
    case .success(let url):
      if keep {
        do {
          try FileBackup.shared.choose(url, wrote: data)
          say(p, Note(words: L("backed_up_from_now_on_it")))
        } catch {
          CrashLog.shared.recovered(error)
          say(p, Note(words: L("that_place_doesn_t_let_apps"), failed: true))
        }
      } else {
        say(p, Note(words: L("backup_saved")))
      }
      // A backup of her own: the library's "not backed up" banner goes for good.
      _ = SeenTips.add(BackupBanner.seenId)
    case .failure(let e):
      if (e as? CocoaError)?.code != .userCancelled { say(p, Note(words: L("couldn_t_save_the_backup") + ": " + e.localizedDescription, failed: true)) }
    }
  }
}

/// iOS 26's way for something she started to carry on after the app is left, with its progress shown
/// by the system. Only an extra: where it isn't there, or iOS says no, the restore gets the usual
/// little while and carries on when the app is next opened.
@MainActor
private enum LongTask {
  /// In the Info.plist's `BGTaskSchedulerPermittedIdentifiers`.
  private static let id = "com.tali.notes.app.restore"
  private static var registered = false
  private static var wanted = false
  private static var task: BGTask?

  static func begin(title: String) {
    guard #available(iOS 26.0, *), !ProcessInfo.processInfo.arguments.contains("-uitest") else { return }
    wanted = true
    if !registered {
      registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { t in
        nonisolated(unsafe) let given = t
        MainActor.assumeIsolated { started(given) }
      }
    }
    guard registered else { return }
    let request = BGContinuedProcessingTaskRequest(identifier: id, title: "Tali's Notes", subtitle: title)
    // Now or not at all: queued, it could start once the restore is long over.
    request.strategy = .fail
    try? BGTaskScheduler.shared.submit(request)
  }

  private static func started(_ t: BGTask) {
    guard wanted, task == nil else { return t.setTaskCompleted(success: true) }
    task = t
    // iOS (or she) stopped it: the restore pauses with the app and carries on next time.
    t.expirationHandler = { Task { @MainActor in finish(success: false) } }
  }

  static func progress(_ done: Int, of total: Int) {
    guard #available(iOS 26.0, *), let t = task as? BGContinuedProcessingTask else { return }
    t.progress.totalUnitCount = Int64(max(total, 1))
    t.progress.completedUnitCount = Int64(done)
  }

  static func end(success: Bool) {
    wanted = false
    finish(success: success)
  }

  private static func finish(success: Bool) {
    task?.setTaskCompleted(success: success)
    task = nil
  }
}
