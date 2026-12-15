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

/// A backup file as a document the system's save screen can write.
struct BackupDocument: FileDocument {
  static var readableContentTypes: [UTType] { [.zip] }
  var data: Data
  init(data: Data) { self.data = data }
  init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// Backups: save everything into one file, or bring notebooks back from backup files (merging,
/// never deleting), iCloud and Google Drive (`CloudBackup`).
struct BackupCard: View {
  var onClose: () -> Void = {}
  @Environment(Library.self) private var lib
  @Environment(\.tali) private var c
  @State private var saving: BackupDocument?
  @State private var picking = false
  @State private var status: String?
  @State private var busy = false

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        Text(L("backups")).font(TaliFont.heading(26)).foregroundStyle(c.ink)
        Spacer()
        Button(L("done")) { onClose() }.buttonStyle(QuietButtonStyle()).accessibilityIdentifier("backups-done")
      }
      // The middle scrolls if a phone hasn't room for all of it; the title and Done stay.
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
      CloudSection(backup: CloudBackup.icloud, words: .icloud, describe: describe)
      CloudSection(backup: CloudBackup.drive, words: .drive, describe: describe)
      VStack(alignment: .leading, spacing: 10) {
        Text(L("backup_file")).font(TaliFont.body(17, .semibold)).foregroundStyle(c.ink)
        HowItWorks(texts: [L("everything_in_one_file_notebooks_pictures"), L("restoring_never_deletes_anything_notebooks_from")])
        HStack(spacing: 10) {
          Button(L("save_backup_file")) { save() }.buttonStyle(PrimaryButtonStyle()).disabled(busy)
          Button(L("restore_files")) { picking = true }.buttonStyle(QuietButtonStyle()).disabled(busy)
        }
      }
      .padding(18)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(RoundedRectangle(cornerRadius: 20).fill(c.sunken.opacity(0.6)))
      }
      }
      if let status {
        WorkingText(status, font: TaliFont.body(15, .semibold), color: c.accent).transition(.opacity)
      }
    }
    .padding(28)
    .frame(maxWidth: 600)
    .cloudSurface(radius: 24, crown: .none, shadowDepth: 12, card: true)
    .padding(16)
    .fileExporter(
      isPresented: Binding(get: { saving != nil }, set: { if !$0 { saving = nil } }), document: saving, contentType: .zip,
      defaultFilename: BackupArchive.fileName()
    ) { result in
      switch result {
      case .success:
        // A backup of her own: the library's "not backed up" banner goes for good.
        _ = SeenTips.add(BackupBanner.seenId)
        show(L("backup_saved"))
      case .failure(let e): show(L("couldn_t_save_the_backup") + ": " + e.localizedDescription)
      }
    }
    .fileImporter(isPresented: $picking, allowedContentTypes: [.zip], allowsMultipleSelection: true) { result in
      guard case .success(let urls) = result else { return }
      restore(urls)
    }
  }

  private func show(_ s: String) { withAnimation(.easeOut(duration: 0.2)) { status = s } }

  private func save() {
    busy = true
    show(L("saving_backup"))
    let db = lib.db, settings = AppFiles.settingsJSON(), folders = AppFiles.folders, device = CloudBackup.deviceId
    Task {
      let result = await Task.detached { Result { try BackupArchive.write(db: db, settingsJSON: settings, folders: folders, now: nowMillis(), device: device) } }.value
      busy = false
      switch result {
      case .success(let d): saving = BackupDocument(data: d)
      case .failure(let e): show(L("couldn_t_save_the_backup") + ": " + "\(e)")
      }
    }
  }

  private func restore(_ urls: [URL]) {
    busy = true
    show(L("restoring"))
    Task {
      let (summary, problem) = await RestoreFiles.restore(urls, into: lib)
      busy = false
      show(problem && summary.added + summary.updated == 0 ? L("couldn_t_open_the_file") : describe(summary))
    }
  }

  private func describe(_ summary: MergeResult) -> String { BackupCard.describe(summary) }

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
  var describe: (MergeResult) -> String
  @Environment(\.tali) private var c
  @State private var note: String?
  @State private var busy = false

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
      WorkingText(line, font: TaliFont.body(13), color: note != nil ? c.blue : backup.error != nil && !backup.running ? c.danger : c.inkFaint)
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
        Button(words.restore) {
          run(words.restoring) { describe(try await backup.restore(turnOn: true)) }
        }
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

  /// Shows [working] while [job] runs (a sign-in first, if needed), then what it said.
  private func run(_ working: String, _ job: @escaping @MainActor () async throws -> String) {
    busy = true
    note = working
    Task { @MainActor in
      do {
        note = try await job()
      } catch where backup.isCancel(error) {
        note = nil
      } catch {
        note = backup.describe(error).text
      }
      busy = false
    }
  }
}
