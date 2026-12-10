import SwiftUI

/// Above the notebooks while nothing is backed up (Android's `BackupBanner`): a tap opens Backups
/// ([onOpen]), where she picks iCloud, Google Drive or a file. The × puts it away for good ([onClose]);
/// once any backup is on, the library takes it away by itself.
struct BackupBanner: View {
  var phone: Bool
  var onOpen: () -> Void
  var onClose: () -> Void
  @Environment(\.tali) private var c

  /// The tip id that keeps it away once closed (Android's `BACKUP_NUDGE`).
  static let seenId = "backup-nudge"

  var body: some View {
    HStack(spacing: 0) {
      Image(systemName: "icloud.and.arrow.up").font(.system(size: 17)).foregroundStyle(c.accent)
        .frame(width: 36, height: 36).background(Circle().fill(c.surface.opacity(0.8)))
      Spacer().frame(width: 12)
      VStack(alignment: .leading, spacing: 2) {
        Text(L("your_notebooks_aren_t_backed_up")).font(TaliType.titleSmall).foregroundStyle(c.ink)
        Text(L("back_them_up_to_icloud")).font(TaliType.bodySmall).foregroundStyle(c.inkMuted).fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      // On a phone the whole banner is the button; a tablet has room for one too.
      if !phone {
        Spacer().frame(width: 10)
        Button(L("set_up_backup"), action: onOpen).buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("backup-banner-open")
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
    .onTapGesture(perform: onOpen)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("backup-banner")
  }
}
