import SwiftUI
import TaliCore

/// A name field (Android's `TitleField`): 52 pt, 14 pt corners on the page colour, the placeholder
/// in faint ink. It takes the keyboard when it appears, with what's there already picked. Done on
/// the keyboard only puts the keyboard away: the card's own button makes or saves it.
struct TitleField: View {
  @Binding var text: String
  var placeholder: String
  var autoFocus = true
  @Environment(\.tali) private var c
  @FocusState private var focused: Bool

  var body: some View {
    TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(c.inkFaint))
      .font(TaliType.bodyLarge).foregroundStyle(c.ink).tint(c.accent)
      .focused($focused).submitLabel(.done).onSubmit { focused = false }
      .padding(.horizontal, 16).frame(height: 52)
      .glassField(fill: c.background)
      .onAppear {
        guard autoFocus else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { focused = true }
      }
      .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { note in
        (note.object as? UITextField)?.selectAll(nil)
      }
  }
}

/// Are you sure? (Android's `ConfirmDialog`): a title, a line, Cancel and the action, which is a
/// soft red button when it can't be taken back. It adds no tint behind it.
struct ConfirmCard: View {
  var title: String
  var message: String
  var confirm: String
  var destructive = false
  var onClose: () -> Void
  var onConfirm: () -> Void
  @Environment(\.tali) private var c

  var body: some View {
    DialogCard(width: 460) {
      Text(title).font(TaliType.titleLarge).foregroundStyle(c.ink)
      Spacer().frame(height: 10)
      Text(message).font(TaliType.bodyMedium).foregroundStyle(c.inkMuted).fixedSize(horizontal: false, vertical: true)
      Spacer().frame(height: 24)
      CardButtons {
        Button(L("cancel"), action: onClose).buttonStyle(QuietButtonStyle())
        if destructive {
          Button(confirm, action: onConfirm).buttonStyle(QuietButtonStyle(warning: true)).accessibilityIdentifier("confirm")
        } else {
          Button(confirm, action: onConfirm).buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("confirm")
        }
      }
    }
  }
}

/// Naming a new folder and choosing its colour (Android's `NewFolderDialog`).
struct NewFolderCard: View {
  var title: String
  var placeholder: String
  var initialColor: UInt32
  var onClose: () -> Void
  var onCreate: (String, UInt32) -> Void

  var body: some View {
    NameColourCard(
      title: title, look: .folder, initialName: "", placeholder: placeholder, initialColor: initialColor, confirm: L("create"),
      fieldId: "folder-name", confirmId: "folder-create", onClose: onClose
    ) { name, color in onCreate(name, color ?? initialColor) }
  }
}

/// Editing a notebook (its hold menu's *Edit*, or its name in the notebook): its name, and its cover
/// colour unless it's a PDF, picture or scan, which have no cover (Android's `EditNotebookDialog`).
struct EditNotebookCard: View {
  var notebook: NotebookMeta
  var onClose: () -> Void
  var onSave: (String, UInt32?) -> Void

  var body: some View {
    let document = notebook.kind != .notebook
    NameColourCard(
      title: L(document ? "edit" : "edit_notebook"), look: document ? .document : .notebook, initialName: notebook.title,
      placeholder: L("notebook_name"), initialColor: document ? nil : notebook.cover, confirm: L("save"), onClose: onClose, onSave: onSave)
  }
}

/// What the name-and-colour card shows beside its title.
enum NameCardLook { case folder, notebook, document }

/// The one card for naming something and choosing its colour (Android's `NameColourDialog`): a new
/// folder, and editing a folder or a notebook. The picture beside the title takes the colour as it's
/// chosen. No colours when [initialColor] is nil. A blank name keeps [initialName] ([placeholder] when new).
/// Tighter where the screen is short (a phone on its side), so it fits.
struct NameColourCard: View {
  var title: String
  var look: NameCardLook
  var initialName: String
  var placeholder: String
  var initialColor: UInt32?
  var confirm: String
  var fieldId = "name-field"
  var confirmId = "name-confirm"
  var onClose: () -> Void
  var onSave: (String, UInt32?) -> Void
  @State private var name = ""
  /// The colour picked here; until then, [initialColor].
  @State private var picked: UInt32?
  @Environment(\.tali) private var c
  @Environment(\.verticalSizeClass) private var vertical

  var body: some View {
    let short = vertical == .compact
    let color = picked ?? initialColor
    DialogCard(width: 480) {
      HStack(spacing: 14) {
        NameCardPicture(look: look, color: Color(argb: color ?? 0xFF8E_7CC3))
        Text(title).font(TaliType.titleLarge).foregroundStyle(c.ink).lineLimit(1)
      }
      Spacer().frame(height: short ? 10 : 18)
      TitleField(text: $name, placeholder: placeholder)
        .accessibilityIdentifier(fieldId)
      if let color {
        Spacer().frame(height: short ? 6 : 16)
        if !short {
          SectionLabel(text: L("colour"))
          Spacer().frame(height: 6)
        }
        CoverSwatches(current: color, perRow: 9) { col in withAnimation(.easeOut(duration: 0.2)) { picked = col } }.padding(.vertical, 6)
      }
      Spacer().frame(height: short ? 8 : 22)
      CardButtons {
        Button(L("cancel"), action: onClose).buttonStyle(QuietButtonStyle()).accessibilityIdentifier("name-cancel")
        Button(confirm) { save(color) }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier(confirmId)
      }
    }
    .onAppear { name = initialName }
  }

  private func save(_ color: UInt32?) {
    let typed = name.trimmingCharacters(in: .whitespaces)
    onSave(typed.isEmpty ? (initialName.isEmpty ? placeholder : initialName) : typed, color)
  }
}

/// The small picture beside the name card's title: a folder, a notebook with its spine, or a page.
private struct NameCardPicture: View {
  var look: NameCardLook
  var color: Color
  @Environment(\.tali) private var c

  var body: some View {
    Group {
      switch look {
      case .folder:
        FolderGlyph(open: false).fill(color, style: FillStyle(eoFill: true)).frame(width: 24, height: 24)
      case .notebook:
        HStack(spacing: 0) {
          Rectangle().fill(color).frame(width: 6)
          Rectangle().fill(Color.white)
        }
        .frame(width: 22, height: 28)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .shadow(color: .black.opacity(0.14), radius: 1, y: 0.5)
      case .document:
        Image(systemName: "doc.text").font(.system(size: 20)).foregroundStyle(c.accent)
      }
    }
    .frame(width: 44, height: 44)
    .background {
      if look == .document {
        RoundedRectangle(cornerRadius: 14).fill(c.accentSoft)
      } else {
        RoundedRectangle(cornerRadius: 14).fill(folderWash(color, dark: c.isDark))
      }
    }
  }
}

/// Where a folder goes: the top level or any folder that isn't inside it (Android's `MoveFolderDialog`).
struct MoveFolderCard: View {
  var folder: Folder
  var folders: [Folder]
  var onClose: () -> Void
  var onMove: (String?) -> Void
  @Environment(\.tali) private var c

  var body: some View {
    let blocked = FolderTree.descendants(of: folder.id, in: folders).union([folder.id])
    DialogCard(width: 460) {
      Text(L("move_n", folder.name)).font(TaliType.titleLarge).foregroundStyle(c.ink)
      Spacer().frame(height: 12)
      CardBody(maxHeight: 420) {
        MoveTarget(label: L("top_level"), icon: .book, tint: c.inkMuted, depth: 0, current: folder.parentId == nil) { onMove(nil) }
        ForEach(FolderTree.ordered(folders).filter { !blocked.contains($0.folder.id) }, id: \.folder.id) { target, depth in
          MoveTarget(label: target.name, icon: .folder, tint: Color(argb: target.color), depth: depth + 1, current: target.id == folder.parentId) {
            onMove(target.id)
          }
        }
      }
      Spacer().frame(height: 16)
      CardButtons { Button(L("cancel"), action: onClose).buttonStyle(QuietButtonStyle()) }
    }
  }
}

private struct MoveTarget: View {
  enum Icon { case book, folder }
  var label: String
  var icon: Icon
  var tint: Color
  var depth: Int
  var current: Bool
  var action: () -> Void
  @Environment(\.tali) private var c

  var body: some View {
    Button(action: action) {
      HStack(spacing: 12) {
        switch icon {
        case .book: Image(systemName: "book.pages").font(.system(size: 17)).foregroundStyle(tint).frame(width: 20, height: 20)
        case .folder: FolderGlyph(open: false).fill(tint, style: FillStyle(eoFill: true)).frame(width: 20, height: 20)
        }
        Text(label).font(TaliType.titleSmall).foregroundStyle(current ? c.inkFaint : c.ink).lineLimit(1)
        Spacer(minLength: 0)
        if current { Text(L("here_now")).font(TaliType.labelMedium).foregroundStyle(c.inkFaint) }
      }
      .padding(.horizontal, 12)
      .frame(height: 44)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain).contentShape(Rectangle())
    .disabled(current)
    .padding(.leading, CGFloat(depth) * 18)
  }
}

/// A notebook in Recently deleted, tapped: how long it has left, Delete forever or Restore.
struct TrashCard: View {
  var notebook: NotebookMeta
  var onClose: () -> Void
  var onErase: () -> Void
  var onRestore: () -> Void
  @Environment(\.tali) private var c

  var body: some View {
    let deleted = notebook.deleted ?? 0
    let left = trashDays - Int((nowMillis() - deleted) / 86_400_000)
    let word = relativeTime(deleted)
    let when = word.prefix(1).lowercased() + word.dropFirst()
    DialogCard(width: 480) {
      Text("“\(notebook.title)”").font(TaliType.titleLarge).foregroundStyle(c.ink)
      Spacer().frame(height: 8)
      Text(left <= 1 ? L("deleted_when_for_good_in_one_day", when) : L("deleted_when_for_good_in_days", when, left))
        .font(TaliType.bodyMedium).foregroundStyle(c.inkMuted).fixedSize(horizontal: false, vertical: true)
      Spacer().frame(height: 24)
      CardButtons {
        Button(L("delete_forever"), action: onErase).buttonStyle(QuietButtonStyle(warning: true))
        Button(L("restore"), action: onRestore).buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("restore")
      }
    }
  }
}

/// A name field with Cancel and Done for a system alert (the notebook screen's rename).
struct RenameField: View {
  var initial: String
  var onDone: (String) -> Void
  @State private var text = ""
  var body: some View {
    TextField("", text: $text).onAppear { text = initial }
    Button(L("cancel"), role: .cancel) {}
    Button(L("done")) { onDone(text) }
  }
}
