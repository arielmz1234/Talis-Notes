import SwiftUI
import TaliCore

/// The first time the app opens with nothing in it (a new iPad, or the app installed again), as
/// Android's `WelcomeRestoreCard`: first it asks where to back up (iCloud or Google Drive, or no
/// backup for now); whichever she picks, a second card asks whether she used the app before. If so,
/// everything comes back from that same backup; otherwise she starts fresh. Either way that backup
/// is turned on, and the card goes by itself once it's done (the library shows the rest).
struct WelcomeRestoreCard: View {
  var onDismiss: () -> Void
  @Environment(\.tali) private var c
  @Environment(\.horizontalSizeClass) private var sizeClass
  /// The backup she picked on the first card (nil: still the first card).
  @State private var picked: Picked?
  @State private var busy: String?
  @State private var result: String?

  private enum Picked { case icloud, drive }

  var body: some View {
    Group {
      if let picked {
        restoreCard(picked).id("restore")
      } else {
        whereCard.id("where")
      }
    }
    .transition(.opacity)
  }

  // MARK: Where to back up

  private var whereCard: some View {
    DialogCard(width: 640) {
      Text(L("where_should_notes_be_backed_up")).font(TaliType.titleLarge).foregroundStyle(c.ink)
      Spacer().frame(height: 10)
      Text(L("welcome_backup_body")).font(TaliType.bodyMedium).foregroundStyle(c.inkMuted).fixedSize(horizontal: false, vertical: true)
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
    RestoreChoice(icon: "arrow.triangle.2.circlepath.icloud", title: L("google_drive"), detail: L("welcome_drive_body")) { go(.drive) }
      .accessibilityIdentifier("welcome-drive")
  }

  private func go(_ p: Picked) { withAnimation(.easeOut(duration: 0.2)) { picked = p } }

  // MARK: Used the app before?

  private func restoreCard(_ p: Picked) -> some View {
    let backup = p == .icloud ? CloudBackup.icloud : CloudBackup.drive
    return DialogCard(width: 520) {
      Text(L("used_the_app_before")).font(TaliType.titleLarge).foregroundStyle(c.ink)
      Spacer().frame(height: 10)
      WorkingText(busy ?? result ?? L(p == .icloud ? "welcome_restore_icloud_body" : "welcome_restore_drive_body"),
                  font: TaliType.bodyMedium, color: busy != nil || result != nil ? c.blue : c.inkMuted)
      Spacer().frame(height: 20)
      CardButtons {
        Button(L("start_fresh")) {
          run(L(p == .icloud ? "backing_up_to_icloud" : "backing_up_to_drive")) { try await backup.connect() }
        }
        .buttonStyle(QuietButtonStyle()).accessibilityIdentifier("welcome-start-fresh")
        Button(L(p == .icloud ? "restore_from_icloud" : "restore_from_drive")) {
          run(L(p == .icloud ? "restoring_from_icloud" : "restoring_from_drive")) { _ = try await backup.restore(turnOn: true) }
        }
        .buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("welcome-restore")
      }
      .opacity(busy != nil ? 0.5 : 1)
      .disabled(busy != nil)
    }
  }

  /// Shows [working] while [job] runs; once it's done the card goes (the library says what came
  /// back). Closed sign-in: back to the card's own words. Anything else: what went wrong, to try again.
  private func run(_ working: String, _ job: @escaping @MainActor () async throws -> Void) {
    guard busy == nil, let p = picked else { return }
    let backup = p == .icloud ? CloudBackup.icloud : CloudBackup.drive
    busy = working
    result = nil
    Task { @MainActor in
      do {
        try await job()
        busy = nil
        onDismiss()
      } catch where backup.isCancel(error) {
        busy = nil
      } catch {
        result = backup.describe(error).text
        busy = nil
      }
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
