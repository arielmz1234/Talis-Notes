import SwiftUI

/// What's new, on an iPad: shown once, the first time the app opens after an update that brought it.
/// Now it's Switch back after erasing, which can be turned on right here.
@MainActor
enum WhatsNew {
  /// A new one for each update that has something to show.
  private static let id = "whats-new-switch-back"

  static var due: Bool { UIDevice.current.userInterfaceIdiom == .pad && !SeenTips.has(id) }

  /// Seen; or someone new, for whom nothing is new (the tour has it).
  static func seen() { _ = SeenTips.add(id) }
}

struct WhatsNewCard: View {
  var onClose: () -> Void
  @AppStorage(SwitchBack.key) private var switchesBack = false
  @Environment(\.tali) private var c
  @State private var width: CGFloat = 700

  var body: some View {
    DialogCard(width: 760) {
      Text(L("whats_new")).font(TaliType.labelMedium).foregroundStyle(c.accent)
      Spacer().frame(height: 12)
      CardBody(fits: true) {
        Group {
          if width > 560 {
            HStack(spacing: 26) {
              PictureFrame(picture: AnyView(SwitchBackPicture()))
              words
            }
          } else {
            VStack(spacing: 16) {
              PictureFrame(picture: AnyView(SwitchBackPicture()))
              words
            }
          }
        }
        .frame(maxWidth: .infinity)
      }
      .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
      Spacer().frame(height: 20)
      CardButtons {
        Button(L("done"), action: onClose).buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("whats-new-done")
      }
    }
  }

  private var words: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(L("switch_back_title")).font(TaliType.headlineSmall).foregroundStyle(c.ink).fixedSize(horizontal: false, vertical: true)
      Text(L("switch_back_body")).font(TaliType.bodyLarge).foregroundStyle(c.inkMuted).fixedSize(horizontal: false, vertical: true)
      // A tap anywhere on the row: in a card that scrolls, the system's own switch missed quick taps.
      Button { withAnimation(.easeOut(duration: 0.2)) { switchesBack.toggle() } } label: {
        ToggleRow(label: L("switch_back_after_erasing"), on: $switchesBack)
          .allowsHitTesting(false)
          .padding(.horizontal, 10)
          .background(RoundedRectangle(cornerRadius: 14).fill(c.accentSoft))
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityRepresentation {
        Toggle(L("switch_back_after_erasing"), isOn: $switchesBack).accessibilityIdentifier("whats-new-switch-back")
      }
      Label {
        Text(L("switch_back_where")).font(TaliType.bodySmall).foregroundStyle(c.inkMuted).fixedSize(horizontal: false, vertical: true)
      } icon: {
        Image(systemName: "ellipsis.circle").font(.system(size: 16)).foregroundStyle(c.accent)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}
