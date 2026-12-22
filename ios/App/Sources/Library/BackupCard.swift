import SwiftUI
import TaliCore
import UniformTypeIdentifiers

/// Where the app keeps its files, as on Android: images/, thumbs/ and audio/ next to the database.
enum AppFiles {
  static var root: URL {
    let fm = FileManager.default
    let base = ProcessInfo.processInfo.arguments.contains("-uitest")
      ? fm.temporaryDirectory.appendingPathComponent("uitest-files")
      : fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    try? fm.createDirectory(at: base, withIntermediateDirectories: true)
    return base
  }

  static var folders: BackupArchive.Folders {
    let r = root
    let f = BackupArchive.Folders(
      images: r.appendingPathComponent("images"), thumbs: r.appendingPathComponent("thumbs"), audio: r.appendingPathComponent("audio"),
      work: FileManager.default.temporaryDirectory.appendingPathComponent("work"))
    for d in [f.images, f.thumbs, f.audio, f.work] { try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
    return f
  }

  /// The settings a backup carries, in the Android app's `AppSettings` shape (keys it doesn't know
  /// are ignored there, and missing ones take their defaults).
  /// Her saved colours, own shapes and own papers go along (what a restore adds to hers, as Android's
  /// `mergeSettings`). [pens]: false for Google Drive, whose settings file another device reads whole
  /// (keys in a stable order, so it only changes when something in it does).
  @MainActor static func settingsJSON(pens: Bool = true) -> String {
    var out: [String: Any] = [
      "defaultPaper": UserDefaults.standard.string(forKey: "defaultPaper") ?? "GRID",
      // Android keeps colours as signed ARGB numbers.
      "savedColors": Palettes.shared.saved.map { Int(Int32(bitPattern: $0)) },
      "highlighterColors": Palettes.shared.highlighter.map { Int(Int32(bitPattern: $0)) },
      "customShapes": ShapeSettings.customShapes.map(\.json),
    ]
    if let d = try? JSONEncoder().encode(PaperSettings.shared.customPapers), let papers = try? JSONSerialization.jsonObject(with: d) {
      out["customPapers"] = papers
    }
    if pens, let d = try? JSONEncoder().encode(PenStore.load()), let list = try? JSONSerialization.jsonObject(with: d) { out["pens"] = list }
    guard let data = try? JSONSerialization.data(withJSONObject: out, options: [.sortedKeys]) else { return "{}" }
    return String(decoding: data, as: UTF8.self)
  }

  /// Adds a backup's saved colours, own shapes and own papers to hers; everything else stays as she
  /// has it (Android's `BackupArchive.mergeSettings`).
  @MainActor static func mergeSettings(_ json: String) {
    guard let o = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] else { return }
    func colors(_ key: String) -> [UInt32] { ((o[key] as? [Any]) ?? []).compactMap { ($0 as? NSNumber).map { UInt32(truncatingIfNeeded: $0.int64Value) } } }
    Palettes.shared.merge(saved: colors("savedColors"), highlighter: colors("highlighterColors"))
    let shapes = ((o["customShapes"] as? [[String: Any]]) ?? []).compactMap(CustomShape.init(json:))
    let mine = ShapeSettings.customShapes
    let newShapes = shapes.filter { s in !mine.contains { $0.id == s.id } }
    if !newShapes.isEmpty { ShapeSettings.customShapes = mine + newShapes }
    if let list = o["customPapers"], let d = try? JSONSerialization.data(withJSONObject: list),
      let papers = try? JSONDecoder().decode([Lenient<CustomPaper>].self, from: d)
    {
      let have = PaperSettings.shared.customPapers
      let new = papers.compactMap(\.value).filter { p in !have.contains { $0.id == p.id } }
      if !new.isEmpty { PaperSettings.shared.customPapers = have + new }
    }
  }
}

/// Decodes one entry of a list, or nothing if it can't, so one odd entry doesn't lose the rest.
private struct Lenient<T: Decodable>: Decodable {
  var value: T?
  init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

/// Backups: save everything into one file, or bring notebooks back from backup files (merging,
/// never deleting), iCloud and Google Drive (`CloudBackup`).
struct BackupCard: View {
  var onClose: () -> Void = {}
  @Environment(Library.self) private var lib
  @Environment(\.tali) private var c
  @State private var picking = false
  private var jobs: BackupJobs { .shared }
  private var busy: Bool { jobs.busy }

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        Text(L("backups")).font(TaliFont.heading(26)).foregroundStyle(c.ink)
        Spacer()
        Button(L("done")) { onClose() }.buttonStyle(QuietButtonStyle()).accessibilityIdentifier("backups-done")
      }
      // The middle scrolls if a phone hasn't room for all of it; the title and Done stay.
      ScrollViewReader { scroller in
      CardBody(fits: true) {
      VStack(alignment: .leading, spacing: 18) {
      // On this device (Android's first card): everything is saved here as it's written.
      HStack(alignment: .top, spacing: 8) {
        Image(systemName: UIDevice.current.userInterfaceIdiom == .phone ? "iphone" : "ipad").font(.system(size: 17)).foregroundStyle(c.blue)
        VStack(alignment: .leading, spacing: 4) {
          Text(L("on_this_tablet")).font(TaliFont.body(17, .semibold)).foregroundStyle(c.ink)
          Text(L("every_stroke_is_saved_the_moment")).font(TaliFont.body(14)).foregroundStyle(c.inkMuted).fixedSize(horizontal: false, vertical: true)
        }
      }
      .padding(18)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: 20).fill(c.sunken.opacity(0.6)))
      CloudSection(backup: CloudBackup.icloud, words: .icloud).id(BackupJobs.Place.icloud)
      CloudSection(backup: CloudBackup.drive, words: .drive).id(BackupJobs.Place.drive)
      FileSection().id(BackupJobs.Place.auto)
      VStack(alignment: .leading, spacing: 10) {
        Text(L("backup_file")).font(TaliFont.body(17, .semibold)).foregroundStyle(c.ink)
        HowItWorks(texts: [L("everything_in_one_file_notebooks_pictures"), L("restoring_never_deletes_anything_notebooks_from")])
        // What saving or restoring a file is doing, or how it went.
        if let words = jobs.words(for: .file) {
          WorkingText(words, font: TaliFont.body(13), color: jobs.failed(.file) ? c.danger : c.blue)
        }
        HStack(spacing: 10) {
          Button(L("save_backup_file")) { jobs.saveFile(from: lib, keep: false) }.buttonStyle(PrimaryButtonStyle()).disabled(busy)
          Button(L("restore_files")) { picking = true }.buttonStyle(QuietButtonStyle()).disabled(busy)
        }
      }
      .padding(18)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: 20).fill(c.sunken.opacity(0.6)))
      .id(BackupJobs.Place.file)
      }
      }
      // The card whose backup or restore is running comes into view, also when Backups is opened again meanwhile.
      .task(id: jobs.place) {
        guard let place = jobs.place else { return }
        try? await Task.sleep(for: .milliseconds(80))
        withAnimation(Ease.outStrong(duration: 0.24)) { scroller.scrollTo(place) }
      }
      }
    }
    .onDisappear { jobs.seen() }
    .padding(28)
    .frame(maxWidth: 600)
    .cloudSurface(radius: 24, crown: .none, shadowDepth: 12, card: true)
    .padding(16)
    .fileImporter(isPresented: $picking, allowedContentTypes: [.zip], allowsMultipleSelection: true) { result in
      guard case .success(let urls) = result, !urls.isEmpty else { return }
      let lib = lib
      jobs.run(.file, L("restoring"), restoring: true) {
        let (summary, problem) = await RestoreFiles.restore(urls, into: lib)
        if problem && summary.added + summary.updated == 0 { throw BackupArchive.Failure.notABackup }
        return .init(words: Self.describe(summary))
      }
    }
  }

  /// What a restore brought, in her words.
  static func describe(_ summary: MergeResult) -> String {
    var parts: [String] = []
    if summary.added > 0 { parts.append(summary.added == 1 ? L("t_1_notebook_added") : L("n_notebooks_added", summary.added)) }
    if summary.updated > 0 { parts.append(summary.updated == 1 ? L("t_1_notebook_updated") : L("n_notebooks_updated", summary.updated)) }
    // What another device deleted, brought back or changed in the folders (a restore that only did
    // that used to say everything was already here).
    let deleted = summary.trashed.count + summary.removedFolders.count
    if deleted > 0 { parts.append(L("sync_n_deleted", deleted)) }
    if !summary.restored.isEmpty { parts.append(L("sync_n_brought_back", summary.restored.count)) }
    if !summary.foldersChanged.isEmpty { parts.append(L("sync_n_folders_changed", summary.foldersChanged.count)) }
    if parts.isEmpty { parts.append(L("everything_in_the_backup_was_already")) }
    let words = parts.joined(separator: ", ")
    guard let conflicts = conflictWords(summary.conflicts) else { return words }
    return words + (words.hasSuffix(".") ? " " : ". ") + conflicts
  }

  /// "Backup conflict found. “Statics” was changed on two devices, so both versions were kept." (nil for none.)
  static func conflictWords(_ kept: [KeptCopy]) -> String? {
    switch kept.count {
    case 0: nil
    case 1: L("conflict_found_in_n", kept[0].title)
    default: L("conflicts_found_n", kept.count)
    }
  }
}

/// *How it works* and a small arrow (Android's `HowItWorks`): a tap unfolds the explanation under
/// it and turns the arrow over, so the cards stay short.
private struct HowItWorks: View {
  var texts: [String]
  @Environment(\.tali) private var c
  @State private var open = false

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Button {
        withAnimation(.timingCurve(0.23, 1, 0.32, 1, duration: open ? 0.18 : 0.24)) { open.toggle() }
      } label: {
        HStack(spacing: 3) {
          Text(L("how_it_works")).font(TaliFont.body(14))
          Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).rotationEffect(.degrees(open ? 180 : 0))
        }
        .foregroundStyle(c.accent)
        .padding(.vertical, 2)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("how-it-works")
      if open {
        VStack(alignment: .leading, spacing: 6) {
          ForEach(texts, id: \.self) { t in
            Text(t).font(TaliFont.body(14)).foregroundStyle(c.inkMuted).fixedSize(horizontal: false, vertical: true)
          }
        }
        .transition(.opacity.combined(with: .move(edge: .top)))
      }
    }
  }
}

/// The words a cloud section uses, for iCloud or Google Drive.
struct CloudWords {
  var title: String
  var icon: String
  var how: String
  var backingUp: String
  var backedUp: String
  var restore: String
  var restoring: String
  var switchId: String

  @MainActor static var icloud: CloudWords {
    CloudWords(
      title: "iCloud", icon: "icloud", how: L("icloud_how_it_works"), backingUp: L("backing_up_to_icloud"), backedUp: L("backed_up_to_icloud"),
      restore: L("restore_from_icloud"), restoring: L("restoring_from_icloud"), switchId: "icloud-switch")
  }

  @MainActor static var drive: CloudWords {
    CloudWords(
      title: L("google_drive"), icon: "icloud.and.arrow.up", how: L("backs_up_by_itself_a_couple"), backingUp: L("backing_up_to_drive"),
      backedUp: L("backed_up_to_google_drive"), restore: L("restore_from_drive"), restoring: L("restoring_from_drive"), switchId: "drive-switch")
  }
}

/// iCloud or Google Drive in Backups (Android's `DriveCard`): the switch that signs in and backs up by
/// itself, a PDF beside each notebook, how it went, Back up now and Restore.
private struct CloudSection: View {
  var backup: CloudBackup
  var words: CloudWords
  @Environment(\.tali) private var c
  private var jobs: BackupJobs { .shared }
  private var note: String? { jobs.words(for: backup.place) }
  private var busy: Bool { jobs.busy }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        Image(systemName: backup.enabled ? "checkmark.icloud" : words.icon).font(.system(size: 17)).foregroundStyle(c.blue)
        Text(verbatim: words.title).font(TaliFont.body(17, .semibold)).foregroundStyle(c.ink)
      }
      HowItWorks(texts: [words.how])
      ToggleRow(
        label: L("back_up_automatically"),
        on: Binding(
          get: { backup.enabled },
          set: { on in
            if on {
              run(words.backingUp) {
                try await backup.connect()
                return words.backedUp
              }
            } else {
              backup.turnOff()
            }
          })
      )
      .disabled(busy)
      .accessibilityIdentifier(words.switchId)
      if backup.enabled {
        ToggleRow(label: L("also_keep_a_pdf_of_each"), on: Binding(get: { backup.pdf }, set: { backup.pdf = $0 }), detail: L("opens_on_any_computer_or_phone"))
      }
      WorkingText(line, font: TaliFont.body(13), color: jobs.failed(backup.place) ? c.danger : note != nil ? c.blue : backup.error != nil && !backup.running ? c.danger : c.inkFaint)
      HStack(spacing: 10) {
        if backup.enabled {
          Button(L("back_up_now")) {
            run(words.backingUp) {
              try await backup.backUpNow()
              return words.backedUp
            }
          }
          .buttonStyle(QuietButtonStyle()).disabled(busy)
        }
        Button(words.restore) { backup.startRestore() }
        .buttonStyle(QuietButtonStyle()).disabled(busy)
      }
    }
    .padding(18)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: 20).fill(c.sunken.opacity(0.6)))
  }

  private var line: String {
    if let note { return note }
    if backup.running { return L("backing_up_now") }
    if let e = backup.error { return e }
    if backup.lastSuccess > 0 { return L("last_backup_n", relativeTime(backup.lastSuccess)) }
    return L("no_backup_yet")
  }

  /// [job] (a sign-in first, if needed), then what it said, even if Backups is closed meanwhile.
  private func run(_ working: String, _ job: @escaping @MainActor () async throws -> String) {
    jobs.run(backup.place, working) { .init(words: try await job()) }
  }
}

/// The backup file kept up to date by itself (Android's `AutoCard`): choosing the place, how it went,
/// Back up now, Change place and Turn off.
private struct FileSection: View {
  @Environment(Library.self) private var lib
  @Environment(\.tali) private var c
  private var file: FileBackup { .shared }
  private var jobs: BackupJobs { .shared }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        Image(systemName: file.enabled ? "checkmark.icloud" : "arrow.triangle.2.circlepath").font(.system(size: 17)).foregroundStyle(c.blue)
        Text(L(file.enabled ? "back_up_by_itself" : "or_back_up_by_itself_into")).font(TaliFont.body(17, .semibold)).foregroundStyle(c.ink)
      }
      Text(file.name.map { L("ios_auto_file_body", $0) } ?? L("ios_choose_a_place_once"))
        .font(TaliFont.body(14)).foregroundStyle(c.inkMuted).fixedSize(horizontal: false, vertical: true)
      let note = jobs.words(for: .auto)
      if file.enabled || note != nil {
        WorkingText(note ?? line, font: TaliFont.body(13), color: jobs.failed(.auto) ? c.danger : note != nil ? c.blue : file.error != nil && !file.running ? c.danger : c.inkFaint)
      }
      ButtonRow(spacing: 10) {
        if file.enabled {
          Button(L("back_up_now")) {
            let lib = lib
            jobs.run(.auto, L("backing_up")) {
              do { try await file.backupNow(lib) } catch { return .init(words: nil) }
              return .init(words: L("backed_up"))
            }
          }
          .buttonStyle(QuietButtonStyle())
          Button(L("change_place")) { jobs.saveFile(from: lib, keep: true) }.buttonStyle(QuietButtonStyle())
          Button(L("turn_off")) { file.turnOff() }.buttonStyle(QuietButtonStyle())
        } else {
          Button(L("choose_where_to_save")) { jobs.saveFile(from: lib, keep: true) }.buttonStyle(QuietButtonStyle()).accessibilityIdentifier("auto-file-choose")
        }
      }
      .disabled(jobs.busy)
    }
    .padding(18)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(RoundedRectangle(cornerRadius: 20).fill(c.sunken.opacity(0.6)))
  }

  private var line: String {
    if file.running { return L("backing_up_now") }
    if let e = file.error { return e }
    if file.lastSuccess > 0 { return L("last_backup_n", relativeTime(file.lastSuccess)) }
    return L("no_backup_yet")
  }
}
