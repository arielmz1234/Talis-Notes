import SwiftUI

/// Above the notebooks while nothing is backed up (Android's `BackupBanner`): one tap goes to
/// Google's sign-in and turns on Google Drive backup, which then keeps backing up by itself. The ×
/// puts it away for good ([onClose]); Backups still has every way to back up. Once Drive is on it
/// says so for a moment and goes ([onFinished]).
struct BackupBanner: View {
  var phone: Bool
  var onClose: () -> Void
  var onFinished: () -> Void
  @Environment(\.tali) private var c
  @State private var busy: String?
  @State private var result: String?
  private var drive: CloudBackup { CloudBackup.drive }

  /// The tip id that keeps it away once closed (Android's `BACKUP_NUDGE`).
  static let seenId = "backup-nudge"

  var body: some View {
    HStack(spacing: 0) {
      Image(systemName: "icloud.and.arrow.up").font(.system(size: 17)).foregroundStyle(c.accent)
        .frame(width: 36, height: 36).background(Circle().fill(c.surface.opacity(0.8)))
      Spacer().frame(width: 12)
      VStack(alignment: .leading, spacing: 2) {
        Text(L("your_notebooks_aren_t_backed_up")).font(TaliType.titleSmall).foregroundStyle(c.ink)
        Text(busy ?? result ?? L("connect_your_google_drive_to_back")).font(TaliType.bodySmall)
          .foregroundStyle(busy != nil || result != nil ? c.blue : c.inkMuted)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      // On a phone the whole banner is the button; a tablet has room for one too.
      if !phone {
        Spacer().frame(width: 10)
        Button(L("connect_drive")) { connect() }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("backup-banner-connect")
      }
      Spacer().frame(width: 2)
      Button(action: onClose) {
        Image(systemName: "xmark").font(.system(size: 15, weight: .medium)).foregroundStyle(c.inkMuted).frame(width: 40, height: 40).contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(L("close"))
    }
    .padding(.leading, 14).padding(.trailing, 6).padding(.vertical, 10)
    .background(RoundedRectangle(cornerRadius: 16).fill(LinearGradient(colors: [c.accentSoft, c.blueSoft], startPoint: .leading, endPoint: .trailing)))
    .overlay(RoundedRectangle(cornerRadius: 16).stroke(c.lilac, lineWidth: 1))
    .contentShape(Rectangle())
    .onTapGesture { connect() }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("backup-banner")
  }

  private func connect() {
    guard busy == nil else { return }
    busy = L("backing_up_to_drive")
    Task { @MainActor in
      do {
        try await drive.connect()
        result = L("backed_up_to_google_drive")
      } catch where drive.isCancel(error) {
        result = nil
      } catch {
        CrashLog.shared.recovered(error)
        result = drive.describe(error).text
      }
      busy = nil
      // Drive is on: say so for a moment, then step aside.
      if drive.enabled {
        try? await Task.sleep(for: .seconds(2.5))
        onFinished()
      }
    }
  }
}
