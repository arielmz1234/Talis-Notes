import SwiftUI
import TaliCore

/// Choosing a folder, the one way it's done in the app (Android's `FolderPicker.kt`): *No folder*
/// first, then her folders in their own order, each folder's folders set in under it, with one
/// highlight that glides to the choice. The new-notebook card drops it down from a button
/// (`FolderButton`, `folderDrop`); adding and saving a file show it right in their card (`FolderBox`).
/// A folder with folders in it has an arrow that folds them away, as in the side menu; folding away the
/// chosen one chooses the folder it's in ([onFoldedTo]), so what's lit is always where it goes.
struct FolderList: View {
  var folders: [Folder]
  var chosen: String?
  var maxHeight: CGFloat
  /// Room round the rows inside the list's own edges, so the glass's rim and glow aren't cut off there.
  var room: CGFloat
  var onFoldedTo: ((String?) -> Void)? = nil
  var onChoose: (String?) -> Void
  @Environment(\.tali) private var c
  @Namespace private var glide
  @State private var folded: Set<String> = []

  static let row: CGFloat = 44
  /// Stands for *No folder* among the folders' ids.
  private static let none = "\u{0}none"

  var body: some View {
    let tree = FolderTree.ordered(folders).filter { f, _ in
      !FolderTree.path(to: f.parentId, in: folders).contains { folded.contains($0.id) }
    }
    let picked = tree.contains { $0.folder.id == chosen } ? chosen : nil
    ScrollViewReader { scroll in
      ScrollView {
        VStack(spacing: 0) {
          FolderRow(index: 0, folder: nil, chosen: picked == nil) { onChoose(nil) }
            .slidingOption(Self.none, in: glide)
            .id(Self.none)
          ForEach(Array(tree.enumerated()), id: \.element.folder.id) { i, f in
            FolderRow(index: i + 1, folder: f.folder, chosen: picked == f.folder.id, open: unfolded(f.folder.id), onFold: { fold(f.folder.id) }) { onChoose(f.folder.id) }
              .transition(.opacity)
              .slidingOption(f.folder.id, in: glide)
              .padding(.leading, CGFloat(f.depth) * 18)
              .id(f.folder.id)
          }
        }
        .slidingHighlight(glide, selected: AnyHashable(picked ?? Self.none), fill: .color(c.accentSoft), corner: 13)
        .padding(room)
      }
      .scrollBounceBehavior(.basedOnSize)
      .frame(minHeight: Self.row, maxHeight: min(CGFloat(tree.count + 1) * Self.row, maxHeight) + 2 * room)
      // It opens with the chosen folder in sight.
      .onAppear { if let at = tree.firstIndex(where: { $0.folder.id == picked }), at > 1 { scroll.scrollTo(tree[at].folder.id, anchor: .center) } }
    }
  }

  /// Whether the folders inside [id] show, or nil when it has none.
  private func unfolded(_ id: String) -> Bool? {
    folders.contains { $0.parentId == id } ? !folded.contains(id) : nil
  }

  private func fold(_ id: String) {
    withAnimation(Ease.outStrong(duration: 0.24)) {
      if folded.contains(id) {
        folded.remove(id)
        return
      }
      folded.insert(id)
      if let chosen, FolderTree.descendants(of: id, in: folders).contains(chosen) { (onFoldedTo ?? onChoose)(id) }
    }
  }
}

/// One folder (or *No folder*): it drifts up into place just after the one above it.
private struct FolderRow: View {
  var index: Int
  var folder: Folder?
  var chosen: Bool
  /// Whether its folders show; nil when it has none (no arrow).
  var open: Bool? = nil
  var onFold: () -> Void = {}
  var action: () -> Void
  @Environment(\.tali) private var c
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.layoutDirection) private var direction
  @State private var shown = false

  var body: some View {
    Button(action: action) {
      HStack(spacing: 12) {
        FolderMark(folder: folder)
        Text(folder?.name ?? L("no_folder")).font(TaliType.titleSmall).foregroundStyle(c.ink).lineLimit(1)
        Spacer(minLength: 0)
      }
      .padding(.leading, 12).padding(.trailing, open == nil ? 12 : 44)
      .frame(height: FolderList.row)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(chosen ? .isSelected : [])
    .accessibilityIdentifier("folder-choice-\(folder?.name ?? "none")")
    .overlay(alignment: .trailing) { if let open { arrow(open) } }
    .opacity(shown ? 1 : 0)
    .offset(y: shown || reduceMotion ? 0 : 8)
    .onAppear { withAnimation(Ease.outStrong(duration: 0.24).delay(0.03 + Double(min(index, 7)) * 0.028)) { shown = true } }
  }

  /// Pointing down while its folders show, towards them when folded.
  private func arrow(_ open: Bool) -> some View {
    Button(action: onFold) {
      Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(c.inkMuted)
        .rotationEffect(.degrees(open ? 0 : direction == .rightToLeft ? 90 : -90))
        .frame(width: 44, height: FolderList.row)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(open ? L("fold") : L("unfold"))
    .accessibilityIdentifier("folder-fold-\(folder?.name ?? "")")
  }
}

private struct FolderMark: View {
  var folder: Folder?
  @Environment(\.tali) private var c
  var body: some View {
    if let folder {
      FolderGlyph(open: false).fill(Color(argb: folder.color), style: FillStyle(eoFill: true)).frame(width: 20, height: 20)
    } else {
      Image(systemName: "book.pages").font(.system(size: 17)).foregroundStyle(c.inkMuted).frame(width: 20, height: 20)
    }
  }
}

/// A button naming the chosen folder. Its card comes from `folderDrop`, on the card it sits in.
struct FolderButton: View {
  var folders: [Folder]
  var chosen: String?
  @Binding var open: Bool
  @Environment(\.tali) private var c

  var body: some View {
    let current = folders.first { $0.id == chosen }
    Button {
      withAnimation(Ease.outStrong(duration: 0.22)) { open.toggle() }
    } label: {
      HStack(spacing: 8) {
        FolderMark(folder: current)
        Text(current?.name ?? L("no_folder")).font(TaliType.titleSmall).foregroundStyle(c.ink).lineLimit(1)
        Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(c.inkMuted)
          .rotationEffect(.degrees(open ? 180 : 0))
      }
      .padding(.horizontal, 12)
      .frame(height: 40)
      .background(RoundedRectangle(cornerRadius: 13).fill(c.accentSoft))
      .contentShape(RoundedRectangle(cornerRadius: 13))
    }
    .buttonStyle(PressStyle(scale: 0.97))
    .frame(maxWidth: 260, alignment: .trailing)
    .accessibilityLabel(L("choose_a_folder"))
    .accessibilityValue(current?.name ?? L("no_folder"))
    .accessibilityIdentifier("folder-button")
    .anchorPreference(key: FolderButtonBounds.self, value: .bounds) { $0 }
  }
}

private struct FolderButtonBounds: PreferenceKey {
  static var defaultValue: Anchor<CGRect>? { nil }
  static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = nextValue() ?? value }
}

extension View {
  /// Put on a card with a `FolderButton` in it: the folders drop down under the button, growing out of
  /// its outer corner, over the rest of the card. A tap anywhere else closes them.
  func folderDrop(open: Binding<Bool>, folders: [Folder], chosen: Binding<String?>) -> some View {
    modifier(FolderDrop(open: open, folders: folders, chosen: chosen))
  }
}

private struct FolderDrop: ViewModifier {
  @Binding var open: Bool
  var folders: [Folder]
  @Binding var chosen: String?
  @Environment(\.layoutDirection) private var direction
  @Environment(\.verticalSizeClass) private var heightClass

  func body(content: Content) -> some View {
    content.overlayPreferenceValue(FolderButtonBounds.self) { anchor in
      GeometryReader { g in
        let rtl = direction == .rightToLeft
        let b = anchor.map { g[$0] } ?? .zero
        let width = min(300, g.size.width - 16)
        // Lined up with the button's outer edge (its right in English, its left in Hebrew).
        let x = min(max(rtl ? b.minX : b.maxX - width, 8), max(g.size.width - width - 8, 8))
        let corner: UnitPoint = rtl ? .topLeading : .topTrailing
        ZStack(alignment: .topLeading) {
          if open, anchor != nil {
            // Past the card on every side, so a tap beside it closes the folders, not the card.
            Color.clear.contentShape(Rectangle()).padding(-3000)
              .onTapGesture { close(after: 0) }
              .accessibilityHidden(true)
            FolderList(folders: folders, chosen: chosen, maxHeight: FolderList.row * (heightClass == .compact ? 4.5 : 7.5), room: 10, onFoldedTo: { chosen = $0 }) {
              chosen = $0
              // A moment to see the highlight reach it.
              close(after: 0.17)
            }
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .environment(\.layoutDirection, direction)
            .frame(width: width)
            .cloudSurface(radius: 20, card: true)
            .transition(
              .asymmetric(
                insertion: .scale(scale: 0.92, anchor: corner).combined(with: .opacity),
                removal: .scale(scale: 0.96, anchor: corner).combined(with: .opacity).animation(.easeOut(duration: 0.12))))
            .offset(x: x, y: b.maxY + 6)
          }
        }
        .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
      }
      .environment(\.layoutDirection, .leftToRight)
    }
  }

  private func close(after seconds: Double) {
    Task { @MainActor in
      if seconds > 0 { try? await Task.sleep(for: .seconds(seconds)) }
      withAnimation(Ease.outStrong(duration: 0.18)) { open = false }
    }
  }
}

/// The list right in a card, scrolling when there are many folders.
struct FolderBox: View {
  var folders: [Folder]
  @Binding var chosen: String?
  @Environment(\.tali) private var c
  /// A phone on its side scrolls the whole card: a shorter list there.
  @Environment(\.wholeCard) private var wholeCard

  var body: some View {
    FolderList(folders: folders, chosen: chosen, maxHeight: FolderList.row * (wholeCard ? 3.5 : 6.5), room: 9) { chosen = $0 }
      .background(RoundedRectangle(cornerRadius: 17).fill(c.sunken.opacity(0.55)))
      .clipShape(RoundedRectangle(cornerRadius: 17))
  }
}

/// Anything added to the library (files, pictures, photos just taken, files from other apps): which
/// folder it goes into, starting on [start] (nil for No folder).
struct AddToFolderCard: View {
  var words: String
  var folders: [Folder]
  var onClose: () -> Void
  var onAdd: (String?) -> Void
  @Environment(\.tali) private var c
  @State private var folder: String?

  init(words: String, folders: [Folder], start: String? = nil, onClose: @escaping () -> Void, onAdd: @escaping (String?) -> Void) {
    self.words = words
    self.folders = folders
    self.onClose = onClose
    self.onAdd = onAdd
    _folder = State(initialValue: start)
  }

  var body: some View {
    DialogCard(width: 460) {
      Text(words)
        .font(TaliType.titleLarge).foregroundStyle(c.ink).lineLimit(2)
      Spacer().frame(height: 14)
      FolderBox(folders: folders, chosen: $folder)
      Spacer().frame(height: 18)
      CardButtons {
        Button(L("cancel"), action: onClose).buttonStyle(QuietButtonStyle())
        Button(L("add_here")) { onAdd(folder) }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("add-here")
      }
    }
  }

  static func words(files: [URL]) -> String {
    files.count == 1 ? L("where_should_n_go", files[0].deletingPathExtension().lastPathComponent) : L("where_should_n_files_go", files.count)
  }

  static func words(pictures n: Int) -> String { n == 1 ? L("where_should_picture_go") : L("where_should_n_pictures_go", n) }
}
