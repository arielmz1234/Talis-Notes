import SwiftUI
import TaliCore
import UniformTypeIdentifiers

/// The first time the app opens with nothing in it (a new iPad, or the app installed again), as
/// Android's `WelcomeRestoreCard`: first it asks where to back up (iCloud, Google Drive or a backup
/// file, or no backup for now). Whichever she picks is turned on there and then, before a second card
/// asks whether she used the app before. If so, everything comes back from that same backup (she can
/// close the card meanwhile: `BackupJobs`); otherwise she starts fresh. (A file is turned on by picking
/// it, on the second card.) The card goes by itself once it's done.
struct WelcomeRestoreCard: View {
  var onDismiss: () -> Void
  @Environment(\.tali) private var c
  @Environment(Library.self) private var lib
  @Environment(\.horizontalSizeClass) private var sizeClass
  /// The backup she picked on the first card (nil: still the first card).
  @State private var picked: Picked?
  /// Turning the backup on (a sign-in, perhaps), and what went wrong with it.
  @State private var turningOn = false
  @State private var trouble: String?
  @State private var picking = false
  /// The file she restored from can't be written to: she still has to choose where to back up.
  @State private var needsPlace = false
  private var jobs: BackupJobs { .shared }

  private enum Picked {
    case icloud, drive, file
    var place: BackupJobs.Place {
      switch self {
      case .icloud: .icloud
      case .drive: .drive
      case .file: .auto
      }
    }
    @MainActor var backup: CloudBackup? {
      switch self {
      case .icloud: CloudBackup.icloud
      case .drive: CloudBackup.drive
      case .file: nil
      }
    }
  }

  var body: some View {
    Group {
      if let picked {
        restoreCard(picked).id("restore")
      } else {
        whereCard.id("where")
      }
    }
    .transition(.opacity)
    // Once the backup is set up (and anything restored), the card simply goes.
    .onChange(of: jobs.finished) { _, f in
      guard let f, f.place == picked?.place, !f.note.failed else { return }
      if picked == .file && !FileBackup.shared.enabled { needsPlace = true } else { onDismiss() }
    }
    .onDisappear { decided() }
    .fileImporter(isPresented: $picking, allowedContentTypes: [.zip]) { r in
      if case .success(let url) = r { FileBackup.shared.startRestore(url, into: lib) }
    }
  }

  /// She has said whether to restore (or closed the card): the backup starts working.
  private func decided() {
    guard CloudBackup.deciding else { return }
    CloudBackup.deciding = false
    CloudBackup.syncSoon()
    CloudBackup.backupSoon(after: 1)
  }

  // MARK: Where to back up

  private var whereCard: some View {
    DialogCard(width: 640) {
      Text(L("where_should_notes_be_backed_up")).font(TaliType.titleLarge).foregroundStyle(c.ink)
      Spacer().frame(height: 10)
      WorkingText(turningOn ? L("turning_on_backup") : trouble ?? L("welcome_backup_body"), font: TaliType.bodyMedium, color: turningOn || trouble != nil ? c.blue : c.inkMuted)
      Spacer().frame(height: 18)
      // Side by side on a tablet; on a phone, one under the other.
      Group {
        if sizeClass == .compact {
          VStack(spacing: 10) { choices }
        } else {
          HStack(alignment: .top, spacing: 10) { choices }.fixedSize(horizontal: false, vertical: true)
        }
      }
      .fixedSize(horizontal: false, vertical: true)
      .opacity(turningOn ? 0.5 : 1)
      .disabled(turningOn)
      Spacer().frame(height: 18)
      Text(L("you_can_back_up_later")).font(TaliType.bodySmall).foregroundStyle(c.inkFaint).fixedSize(horizontal: false, vertical: true)
      Spacer().frame(height: 14)
      CardButtons {
        Button(L("no_backup_for_now"), action: onDismiss).buttonStyle(QuietButtonStyle()).accessibilityIdentifier("welcome-no-backup")
      }
    }
  }

  @ViewBuilder private var choices: some View {
    RestoreChoice(icon: "icloud.and.arrow.up", title: "iCloud", detail: L("welcome_icloud_body"), recommended: true) { go(.icloud) }
      .accessibilityIdentifier("welcome-icloud")
    RestoreChoice(icon: "arrow.triangle.2.circlepath.icloud", title: L("google_drive"), detail: L("welcome_drive_body"), recommended: true) { go(.drive) }
      .accessibilityIdentifier("welcome-drive")
    RestoreChoice(icon: "doc.zipper", title: L("a_backup_file"), detail: L("welcome_file_body")) { go(.file) }
      .accessibilityIdentifier("welcome-file")
  }

  /// Turns the backup on, then asks about restoring.
  private func go(_ p: Picked) {
    // UI tests have no accounts to sign in to.
    guard let backup = p.backup, !ProcessInfo.processInfo.arguments.contains("-uitest") else { return open(p) }
    turningOn = true
    trouble = nil
    // Nothing goes up or comes down until she has said whether to restore.
    CloudBackup.deciding = true
    Task { @MainActor in
      do {
        try await backup.turnOn()
        open(p)
      } catch {
        CloudBackup.deciding = false
        if !backup.isCancel(error) { trouble = backup.describe(error).text }
      }
      turningOn = false
    }
  }

  private func open(_ p: Picked) { withAnimation(.easeOut(duration: 0.2)) { picked = p } }

  // MARK: Used the app before?

  private func restoreCard(_ p: Picked) -> some View {
    let busy = jobs.place == p.place
    let said = jobs.words(for: p.place)
    return DialogCard(width: 520) {
      Text(L("used_the_app_before")).font(TaliType.titleLarge).foregroundStyle(c.ink)
      Spacer().frame(height: 10)
      WorkingText(said ?? L(ask(p)), font: TaliType.bodyMedium, color: said != nil ? c.blue : c.inkMuted)
      if busy {
        Spacer().frame(height: 8)
        Text(L("restore_carries_on")).font(TaliType.bodySmall).foregroundStyle(c.inkMuted).fixedSize(horizontal: false, vertical: true)
      }
      Spacer().frame(height: 20)
      CardButtons {
        if busy {
          Button(L("close"), action: onDismiss).buttonStyle(QuietButtonStyle()).accessibilityIdentifier("welcome-close")
        } else if needsPlace {
          Button(L("choose_a_place")) { jobs.saveFile(from: lib, keep: true) }.buttonStyle(PrimaryButtonStyle())
        } else {
          Button(L("start_fresh")) { if p == .file { jobs.saveFile(from: lib, keep: true) } else { onDismiss() } }
            .buttonStyle(QuietButtonStyle()).accessibilityIdentifier("welcome-start-fresh")
          Button(L(p == .icloud ? "restore_from_icloud" : p == .drive ? "restore_from_drive" : "pick_backup_file")) {
            if let backup = p.backup {
              backup.startRestore()
              CloudBackup.deciding = false
            } else {
              picking = true
            }
          }
          .buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("welcome-restore")
        }
      }
    }
  }

  private func ask(_ p: Picked) -> String {
    switch p {
    case .icloud: "welcome_restore_icloud_body"
    case .drive: "welcome_restore_drive_body"
    case .file: "welcome_restore_file_body"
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
