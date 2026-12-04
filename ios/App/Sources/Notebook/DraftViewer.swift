import SwiftUI
import TaliCore

/// Just looking (Android's `PdfViewerBar`): back, the item's name with what it is and its pages, a
/// big button, and the eye and ⋯ with All pages, Fit to screen and Dark paper. Not saved yet (a PDF or
/// picture opened from another app): "N pages · Not saved" and Save. Saved (anything opened just for
/// looking, every item on a phone): "Notebook · 3 pages" and Write, and ⋯ ends with View only ticked,
/// which does the same as Write.
struct DraftBar: View {
  var title: String
  var pages: Int?
  var kind: DocKind = .pdf
  /// One of hers (Write) rather than a draft (Save).
  var saved = false
  /// Not enough room for the name beside the buttons (a phone held upright): a slim line under them.
  var nameBelow = false
  @Binding var dark: Bool
  var onBack: () -> Void
  var onSave: () -> Void
  var onPages: (() -> Void)?
  var onFit: () -> Void
  /// The eye: hides the bar (and everything else) until the corner button brings it back.
  var onHide: () -> Void = {}
  /// Saved: Write (and unticking View only) brings the toolbars.
  var onWrite: () -> Void = {}
  @Environment(\.tali) private var c
  @State private var shown = false

  /// "Notebook · 3 pages", "7 slides" ("Slides · 7 slides" said it twice), "2 pages · Not saved".
  private var subtitle: String {
    let count = pages.map { kind == .slides ? ($0 == 1 ? L("t_1_slide") : L("n_slides", $0)) : ($0 == 1 ? L("t_1_page") : L("n_pages", $0)) }
    let what: String? = saved && kind != .slides ? Self.kindLabel(kind) : nil
    return [what, count, saved ? nil : L("not_saved")].compactMap { $0 }.joined(separator: " · ")
  }

  /// Android's `kindLabel`.
  static func kindLabel(_ kind: DocKind) -> String {
    switch kind {
    case .notebook: L("notebook")
    case .pdf: "PDF"
    case .picture: L("picture")
    case .scan: L("add_scan")
    case .slides: L("slides")
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 10) {
        FloatingBar(crown: .little) {
          ToolIcon(system: "arrow.backward", label: L("back"), action: onBack).accessibilityIdentifier("back")
        }
        .arrive(0, shown)
        if nameBelow { Spacer(minLength: 0) } else {
          FloatingBar(crown: .none) {
            VStack(alignment: .leading, spacing: 0) {
              Text(title).font(TaliType.titleSmall).foregroundStyle(c.ink).lineLimit(1)
              Text(subtitle)
                .font(TaliType.bodySmall).foregroundStyle(c.inkFaint).lineLimit(1)
            }
            .padding(.horizontal, 10)
          }
          // The name takes the room the buttons leave (at most 380) and shortens with … (Android's
          // `Box(Modifier.weight(1f))`): a long one on a phone never pushes Write and ⋯ off the screen.
          .frame(maxWidth: 380, alignment: .leading)
          .frame(maxWidth: .infinity, alignment: .leading)
          .arrive(1, shown)
        }
        Group {
          if saved {
            Button(action: onWrite) { Label(L("write"), systemImage: "pencil").font(TaliType.labelLarge).fixedSize() }
              .accessibilityIdentifier("write")
          } else {
            Button(action: onSave) { Label(L("save"), systemImage: "square.and.arrow.down").font(TaliType.labelLarge).fixedSize() }
              .accessibilityIdentifier("draft-save")
          }
        }
        .buttonStyle(PrimaryButtonStyle())
        .frame(height: 52)
        .arrive(2, shown)
        FloatingBar(crown: .softEdge) {
          ToolIcon(material: .hide, label: L("hide_toolbars"), action: onHide).accessibilityIdentifier("hide-toolbars")
          Menu {
            if let onPages { Button(L("all_pages"), systemImage: "square.grid.2x2", action: onPages) }
            Button(L("fit_to_screen"), systemImage: "arrow.up.left.and.arrow.down.right", action: onFit)
            Toggle(isOn: $dark) { Label(L("dark_paper"), systemImage: "moon") }
            // On while looking; turning it off is the same as Write.
            if saved {
              Toggle(isOn: Binding(get: { true }, set: { if !$0 { onWrite() } })) { Label(L("view_only"), systemImage: "eye") }
                .accessibilityIdentifier("viewer-view-only")
            }
          } label: {
            Image(systemName: "ellipsis").font(.system(size: 19)).foregroundStyle(c.ink).frame(width: 44, height: 44)
          }
          .accessibilityLabel(L("more"))
          .accessibilityIdentifier("more")
        }
        .arrive(3, shown)
      }
      if nameBelow {
        FloatingBar(crown: .none, height: 38) {
          HStack(spacing: 8) {
            Text(title).font(TaliType.titleSmall).foregroundStyle(c.ink).lineLimit(1)
            Text(subtitle).font(TaliType.bodySmall).foregroundStyle(c.inkFaint).lineLimit(1).fixedSize()
          }
          .padding(.horizontal, 10)
        }
        .arrive(1, shown)
      }
    }
    .onAppear { shown = true }
  }
}

extension View {
  /// The viewer's pieces lift in 40 ms apart, like the toolbars.
  fileprivate func arrive(_ order: Int, _ shown: Bool) -> some View {
    opacity(shown ? 1 : 0)
      .offset(y: shown ? 0 : -10)
      .scaleEffect(shown ? 1 : 0.96, anchor: .top)
      .animation(Ease.outStrong(duration: 0.26).delay(0.04 * Double(order)), value: shown)
  }
}

/// Save (Android's `SavePdfDialog`): the name, ready to change, and which folder it goes into.
struct SaveDraftCard: View {
  var title: String
  var onCancel: () -> Void
  var onSave: (String, String?) -> Void
  @Environment(Library.self) private var lib
  @Environment(\.tali) private var c
  @State private var name = ""
  @State private var folder: String?
  @FocusState private var focused: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(L("save_to_your_notebooks")).font(TaliType.titleLarge).foregroundStyle(c.ink)
      Spacer().frame(height: 6)
      Text(L("it_goes_into_your_notebooks_ready")).font(TaliType.bodySmall).foregroundStyle(c.inkMuted)
      Spacer().frame(height: 16)
      TextField(L("notebook_name"), text: $name)
        .font(TaliType.titleMedium).foregroundStyle(c.ink)
        .focused($focused)
        .submitLabel(.done)
        .onSubmit { onSave(name, folder) }
        .padding(.horizontal, 14).frame(height: 48)
        .background(RoundedRectangle(cornerRadius: 14).fill(c.sunken))
        .accessibilityIdentifier("draft-name")
      if !lib.folders.isEmpty {
        Spacer().frame(height: 14)
        HStack {
          Text(L("folder")).font(TaliType.titleSmall).foregroundStyle(c.inkMuted)
          Spacer()
          Menu {
            Button(L("no_folder")) { folder = nil }
            ForEach(lib.folders) { f in Button(f.name) { folder = f.id } }
          } label: {
            HStack(spacing: 6) {
              Text(lib.folders.first { $0.id == folder }?.name ?? L("no_folder")).font(TaliType.titleSmall).foregroundStyle(c.ink).lineLimit(1)
              Image(systemName: "chevron.up.chevron.down").font(.system(size: 12)).foregroundStyle(c.inkFaint)
            }
          }
        }
      }
      Spacer().frame(height: 24)
      HStack(spacing: 8) {
        Spacer()
        Button(L("cancel"), action: onCancel).buttonStyle(QuietButtonStyle())
        Button(L("save")) { onSave(name, folder) }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("draft-save-confirm")
      }
    }
    .padding(28)
    .frame(maxWidth: 480)
    .cloudSurface(radius: 24, crown: .none, shadowDepth: 12)
    .onAppear {
      name = title
      focused = true
    }
  }
}

/// Leaving unsaved (Android's `LeavePdfDialog`): Keep looking, Leave without saving, or Save.
struct LeaveDraftCard: View {
  var title: String
  var onStay: () -> Void
  var onLeave: () -> Void
  var onSave: () -> Void
  @Environment(\.tali) private var c

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(L("leave_without_saving")).font(TaliType.titleLarge).foregroundStyle(c.ink)
      Spacer().frame(height: 8)
      Text(L("n_isn_t_in_your_notebooks", title)).font(TaliType.bodyMedium).foregroundStyle(c.inkMuted)
      Spacer().frame(height: 24)
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 8) {
          stay
          Spacer()
          leave
          save
        }
        VStack(alignment: .trailing, spacing: 8) {
          HStack(spacing: 8) {
            leave
            save
          }
          stay
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
      }
    }
    .padding(28)
    .frame(maxWidth: 560)
    .cloudSurface(radius: 24, crown: .none, shadowDepth: 12)
  }

  private var stay: some View { Button(action: onStay) { Text(L("keep_looking")).fixedSize() }.buttonStyle(QuietButtonStyle()) }
  private var leave: some View {
    Button(action: onLeave) { Text(L("leave_without_saving_2")).foregroundStyle(c.danger).fixedSize() }.buttonStyle(QuietButtonStyle())
      .accessibilityIdentifier("draft-leave")
  }
  private var save: some View { Button(action: onSave) { Text(L("save")).fixedSize() }.buttonStyle(PrimaryButtonStyle()) }
}
