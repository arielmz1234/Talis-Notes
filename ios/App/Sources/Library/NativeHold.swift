import SwiftUI
import TaliCore

/// Holding a notebook or folder in the library, the iOS way (the owner's Glass experiment, after a
/// friend's video of the iPhone's home screen): the card lifts with the system's own glass menu
/// beside it, a finger can slide along the menu to pick a row, and moving it away from the menu
/// picks the card up instead, to drop on a folder (a tile, or a row in the side menu; *All notebooks*
/// takes it out of its folder). While picking (Select) and in Recently deleted a hold does what it
/// did before (the list's own hold, `holdsCards`).
enum LibraryDrag {
  static let notebookTag = "tali-notebook:"
  static let folderTag = "tali-folder:"

  static func notebook(_ id: String) -> String { notebookTag + id }
  static func folder(_ id: String) -> String { folderTag + id }

  enum Item: Equatable {
    case notebook(String)
    case folder(String)
  }

  static func parse(_ s: String) -> Item? {
    if s.hasPrefix(notebookTag) { return .notebook(String(s.dropFirst(notebookTag.count))) }
    if s.hasPrefix(folderTag) { return .folder(String(s.dropFirst(folderTag.count))) }
    return nil
  }
}

/// The cover or folder colours as one row of swatches in a system menu (iOS's palette picker).
struct ColourPaletteMenu: View {
  var current: UInt32
  var onPick: (UInt32) -> Void

  var body: some View {
    let chosen = Covers.all.first { $0 | 0xFF00_0000 == current | 0xFF00_0000 } ?? current
    Picker(L("colour"), selection: Binding(get: { chosen }, set: { onPick($0) })) {
      ForEach(Covers.all, id: \.self) { col in
        Label(L("colour"), systemImage: "circle.fill").tint(Color(argb: col)).tag(col)
      }
    }
    .pickerStyle(.palette)
  }
}

/// A folder's actions in a system menu (its tile's and its side-menu row's), in the order of the
/// app's own hold card.
struct NativeFolderMenu: View {
  var folder: Folder
  var onSelect: (() -> Void)?
  var onNewFolder: () -> Void
  var onRename: () -> Void
  var onMove: () -> Void
  var onRecolor: (UInt32) -> Void
  var onDelete: () -> Void

  var body: some View {
    if let onSelect { Button(action: onSelect) { Label(L("select"), systemImage: "checkmark.circle") } }
    Button(action: onNewFolder) { Label(L("new_folder_inside"), systemImage: "folder.badge.plus") }
    Button(action: onRename) { Label(L("rename"), systemImage: "pencil") }
    Button(action: onMove) { Label(L("move_to_2"), systemImage: "folder") }.accessibilityIdentifier("menu-move-folder")
    ColourPaletteMenu(current: folder.color, onPick: onRecolor)
    Divider()
    Button(role: .destructive, action: onDelete) { Label(L("delete_folder"), systemImage: "trash") }.accessibilityIdentifier("menu-delete-folder")
  }
}

/// Where a notebook can go, as a submenu: No folder, then every folder in tree order (indented).
struct FolderTargetsMenu: View {
  var folders: [Folder]
  var here: String?
  var onMove: (String?) -> Void

  var body: some View {
    Menu {
      Button { onMove(nil) } label: { Label(L("no_folder"), systemImage: "book.pages") }.disabled(here == nil)
      ForEach(FolderTree.ordered(folders), id: \.folder.id) { f, depth in
        let name = String(repeating: "    ", count: depth) + (f.id == here ? L("n_here", f.name) : f.name)
        Button { onMove(f.id) } label: { Label(name, systemImage: "folder") }.disabled(f.id == here)
      }
    } label: {
      Label(L("move_to_folder"), systemImage: "folder")
    }
  }
}

/// A folder (tile or row) lighting up while something dragged is over it.
struct DropGlow: ViewModifier {
  var targeted: Bool
  var radius: CGFloat = 18
  @Environment(\.tali) private var c

  func body(content: Content) -> some View {
    content
      .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(c.accent, lineWidth: targeted ? 3 : 0))
      .scaleEffect(targeted ? 1.04 : 1)
      .animation(.spring(response: 0.28, dampingFraction: 0.7), value: targeted)
      .sensoryFeedback(.selection, trigger: targeted) { _, now in now }
  }
}

extension View {
  /// Takes notebooks and folders dropped on it into folder [target] (nil: out of any folder).
  func takesLibraryDrops(into target: String?, radius: CGFloat = 18, onDrop: @escaping ([LibraryDrag.Item], String?) -> Bool) -> some View {
    modifier(LibraryDropTarget(target: target, radius: radius, onDrop: onDrop))
  }
}

private struct LibraryDropTarget: ViewModifier {
  var target: String?
  var radius: CGFloat
  var onDrop: ([LibraryDrag.Item], String?) -> Bool
  @State private var targeted = false

  func body(content: Content) -> some View {
    content
      .modifier(DropGlow(targeted: targeted, radius: radius))
      .dropDestination(for: String.self) { items, _ in
        let parsed = items.compactMap(LibraryDrag.parse)
        guard !parsed.isEmpty else { return false }
        return onDrop(parsed, target)
      } isTargeted: { targeted = $0 }
  }
}
