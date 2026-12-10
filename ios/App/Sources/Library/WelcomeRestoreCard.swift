import SwiftUI
import UniformTypeIdentifiers
import TaliCore

/// The first time the app opens with nothing in it (a new iPad, or the app installed again), as
/// Android's `WelcomeRestoreCard`: offers to bring every notebook back, from iCloud or Google Drive
/// (which then keep backing up there; both recommended), from backup files (several at once: the
/// Drive folder holds one per notebook), or from a whole folder.
struct WelcomeRestoreCard: View {
  var onDismiss: () -> Void
  @Environment(Library.self) private var lib
  @Environment(\.tali) private var c
  @Environment(\.horizontalSizeClass) private var sizeClass
  @State private var busy: String?
  @State private var result: String?
  @State private var restored = false
  @State private var pickingFiles = false
  @State private var pickingFolder = false

  var body: some View {
    DialogCard(width: 640) {
      Text(restored ? L("welcome_back") : L("welcome_to_tali_s_notes")).font(TaliType.titleLarge).foregroundStyle(c.ink)
      Spacer().frame(height: 10)
      WorkingText(busy ?? result ?? L("new_tablet_or_the_app_installed"), font: TaliType.bodyMedium, color: busy != nil || result != nil ? c.blue : c.inkMuted)
      if !restored {
        Spacer().frame(height: 18)
        // Two by two on a tablet (the clouds first); on a phone, one under the other.
        Group {
          if sizeClass == .compact {
            VStack(spacing: 10) {
              clouds
              files
            }
          } else {
            VStack(spacing: 10) {
              HStack(alignment: .top, spacing: 10) { clouds }.fixedSize(horizontal: false, vertical: true)
              HStack(alignment: .top, spacing: 10) { files }.fixedSize(horizontal: false, vertical: true)
            }
          }
        }
        .fixedSize(horizontal: false, vertical: true)
        .opacity(busy != nil ? 0.5 : 1)
        .disabled(busy != nil)
      }
      Spacer().frame(height: 20)
      CardButtons {
        if restored {
          Button(L("done"), action: onDismiss).buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("welcome-done")
        } else {
          Button(L("start_fresh")) { if busy == nil { onDismiss() } }.buttonStyle(QuietButtonStyle()).accessibilityIdentifier("welcome-start-fresh")
        }
      }
    }
    .fileImporter(isPresented: $pickingFiles, allowedContentTypes: [.zip], allowsMultipleSelection: true) { r in
      guard case .success(let urls) = r, !urls.isEmpty else { return }
      run(L("restoring")) { finished(await RestoreFiles.restore(urls, into: lib)) }
    }
    .fileImporter(isPresented: $pickingFolder, allowedContentTypes: [.folder], allowsMultipleSelection: false) { r in
      guard case .success(let urls) = r, let folder = urls.first else { return }
      run(L("restoring")) { finished(await RestoreFiles.restore(folder: folder, into: lib)) }
    }
  }

  @ViewBuilder private var clouds: some View {
    RestoreChoice(icon: "icloud", title: "iCloud", detail: L("icloud_every_notebook"), recommended: true) {
      restore(from: CloudBackup.icloud, working: L("restoring_from_icloud"), keepsOn: L("icloud_will_keep_backing_up"))
    }
    .accessibilityIdentifier("welcome-icloud")
    RestoreChoice(icon: "icloud.and.arrow.down", title: L("google_drive"), detail: L("every_notebook_the_app_backed_up"), recommended: true) {
      restore(from: CloudBackup.drive, working: L("restoring_from_drive"), keepsOn: L("google_drive_will_keep_backing_up"))
    }
    .accessibilityIdentifier("welcome-drive")
  }

  private func restore(from backup: CloudBackup, working: String, keepsOn: String) {
    run(working) {
      do {
        let r = try await backup.restore(turnOn: true)
        restored = true
        return BackupCard.describe(r) + keepsOn
      } catch where backup.isCancel(error) {
        return nil
      } catch {
        return backup.describe(error).text
      }
    }
  }

  @ViewBuilder private var files: some View {
    RestoreChoice(icon: "doc", title: L("backup_files"), detail: L("pick_one_or_select_several_to")) { pickingFiles = true }
      .accessibilityIdentifier("welcome-files")
    RestoreChoice(icon: "folder", title: L("a_folder"), detail: L("every_backup_in_a_folder_on")) { pickingFolder = true }
      .accessibilityIdentifier("welcome-folder")
  }

  private func finished(_ r: (result: MergeResult, failed: Bool)) -> String {
    if r.failed && r.result.added + r.result.updated == 0 { return L("couldn_t_open_the_file") }
    restored = true
    return BackupCard.describe(r.result)
  }

  /// Shows [working] while [job] runs, then what it said (nil: back to the card's own words).
  private func run(_ working: String, _ job: @escaping @MainActor () async -> String?) {
    guard busy == nil else { return }
    busy = working
    Task { @MainActor in
      result = await job()
      busy = nil
    }
  }
}

/// One way to restore (Android's `RestoreChoice`): an icon, a name and a line about it. Pressed, it
/// washes lilac and sinks in a little. The [recommended] one wears an accent outline and a small tag.
private struct RestoreChoice: View {
  var icon: String
  var title: String
  var detail: String
  var recommended = false
  var action: () -> Void
  @Environment(\.tali) private var c

  var body: some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: 0) {
        HStack {
          Image(systemName: icon).font(.system(size: 21)).foregroundStyle(Color(argb: c.isDark ? 0xFF6F_D3B5 : 0xFF1C_8466))
          if recommended {
            Spacer()
            Text(L("recommended")).font(TaliType.labelSmall).foregroundStyle(c.onAccent)
              .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(c.accentGradient))
          }
        }
        Spacer().frame(height: 8)
        Text(title).font(TaliType.titleSmall).foregroundStyle(c.ink)
        Spacer().frame(height: 2)
        Text(detail).font(TaliType.bodySmall).foregroundStyle(c.inkMuted).fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
      }
      .padding(14)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    .buttonStyle(ChoiceStyle(recommended: recommended))
  }

  private struct ChoiceStyle: ButtonStyle {
    var recommended: Bool
    @Environment(\.tali) private var c
    func makeBody(configuration: Configuration) -> some View {
      let pressed = configuration.isPressed
      configuration.label
        .background(RoundedRectangle(cornerRadius: 18).fill(pressed ? c.accentSoft : c.surface.opacity(0.7)))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(recommended ? c.accent : c.line, lineWidth: recommended ? 1.5 : 1))
        .scaleEffect(pressed ? 0.97 : 1)
        .animation(.easeOut(duration: pressed ? 0.09 : 0.22), value: pressed)
        .contentShape(Rectangle())
    }
  }
}
