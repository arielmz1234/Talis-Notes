import SwiftUI
import TaliCore

let starGold = Color(argb: 0xFFF5_B83D)

/// The library's left side, as Android's `Sidebar`: no panel of its own (it shares the sky and page),
/// the wordmark, All notebooks and Starred, then the folder tree, Recently deleted (only when
/// something's in it), Settings and the backup status. One highlight glides between the rows,
/// taking on each folder's own colour.
struct Sidebar: View {
  @Environment(Library.self) private var lib
  @Environment(\.tali) private var c
  var onNewFolder: (String?) -> Void
  var onEditFolder: (Folder) -> Void
  var onMoveFolder: (Folder) -> Void
  var onDeleteFolder: (Folder) -> Void
  var onPicked: () -> Void
  var onBackups: () -> Void = {}
  var onSettings: () -> Void = {}
  var vanishing: Set<String> = []
  var fresh: Set<String> = []
  @AppStorage("minimal") private var minimal = false
  /// The folders folded away (the library keeps it: a phone's side menu comes and goes).
  @Binding var collapsed: Set<String>
  /// The folder whose hold menu is open.
  @State private var holdingFolder: String?
  /// Where the folder rows are, for the list's hold and for dropping carried cards on.
  @State private var holdSpots = HoldSpots()
  @Environment(\.libraryCarry) private var carry
  @Namespace private var nav

  @Environment(\.verticalSizeClass) private var heightClass

  var body: some View {
    // A phone on its side has little height: the whole menu scrolls as one (a list of its own
    // between the rows above and Settings below had room for one folder).
    if heightClass == .compact {
      ScrollView { column(short: true) }.scrollIndicators(.hidden)
    } else {
      column(short: false)
    }
  }

  private var folderStack: some View {
    VStack(alignment: .leading, spacing: 0) {
      if lib.folders.isEmpty {
        Text(L("make_a_folder_for_each_course")).font(TaliType.bodySmall).foregroundStyle(c.inkFaint)
          .padding(.horizontal, 10).padding(.vertical, 6)
        Button(L("new_folder")) { onNewFolder(nil) }.font(TaliType.labelLarge).foregroundStyle(c.accent)
          .padding(.horizontal, 10).padding(.vertical, 6)
      }
      ForEach(tree, id: \.folder.id) { f, depth in folderRow(f).padding(.leading, CGFloat(depth) * 16) }
    }
    .animation(.spring(response: 0.3, dampingFraction: 0.85), value: carry?.shuffle)
    .holdsCards(
      holdSpots, allowed: { key in lib.folders.contains { $0.id == (key.base as? String) } },
      carry: carry, fromSidebar: true,
      carries: { key in (key.base as? String).map { LibraryDrag.Item.folder($0) } },
      drops: { key in (key.base as? String).map { DropTarget.folder($0) } },
      // A folder carried to a row's top or bottom goes beside it; a row with its folders unfolded
      // under it has no bottom edge (that's where they start).
      edges: .row,
      afterOK: { key in
        guard let id = key.base as? String else { return true }
        return !(lib.folders.contains { $0.parentId == id } && !collapsed.contains(id))
      },
      onCarry: { holdingFolder = nil }
    ) { key in
      guard let id = key.base as? String else { return }
      holdingFolder = id
    }
  }

  private func column(short: Bool) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Spacer().frame(height: short ? 16 : minimal ? 44 : 120)
      Wordmark().padding(.leading, 8)
      Spacer().frame(height: 30)
      NavRow(label: L("all_notebooks"), count: lib.notebooks.count, selected: lib.shelf == .all, nav: nav, key: Shelf.all) {
        Image(systemName: "book.pages").font(.system(size: 17)).foregroundStyle(lib.shelf == .all ? c.blue : c.inkMuted)
      } action: { pick(.all) }
      // A card carried here leaves its folder.
      .modifier(HeldLook(held: false, target: carry?.over == .all, radius: 14))
      .carryDropSpot(.all)
      .accessibilityIdentifier("shelf-all")
      Spacer().frame(height: 4)
      NavRow(
        label: L("starred_notebooks"), count: lib.notebooks.filter { lib.starred.contains($0.id) }.count, selected: lib.shelf == .starred, nav: nav,
        key: Shelf.starred
      ) {
        Image(systemName: lib.shelf == .starred ? "star.fill" : "star").font(.system(size: 17)).foregroundStyle(lib.shelf == .starred ? starGold : c.inkMuted)
      } action: { pick(.starred) }
      .accessibilityIdentifier("shelf-starred")
      Spacer().frame(height: 22)
      // Folders: a row like All notebooks that opens All folders (every top-level folder as tiles),
      // with the + to make one where a count would be (the owner, 2 Dec 2026).
      NavRow(label: L("folders"), count: nil, selected: lib.shelf == .allFolders, nav: nav, key: Shelf.allFolders, trailing: true) {
        MaterialIconView(icon: .folderCopy, color: lib.shelf == .allFolders ? c.blue : c.inkMuted, size: 19)
      } action: {
        pick(.allFolders)
      } more: {
        Button { onNewFolder(nil) } label: {
          Image(systemName: "plus").font(.system(size: 15)).foregroundStyle(c.inkMuted).frame(width: 30, height: 30).contentShape(Circle())
        }
        .buttonStyle(.plain).contentShape(Rectangle())
        .accessibilityLabel(L("new_folder"))
        .accessibilityIdentifier("sidebar-new-folder")
      }
      .accessibilityIdentifier("sidebar-all-folders")
      Spacer().frame(height: 6)
      if short {
        folderStack
        Spacer().frame(height: 12)
      } else {
        ScrollViewReader { scroller in
          // Room round the rows inside the list's own edges (taken back outside, so nothing moves): a
          // folder lit under a carried card grows a little, and the list cut its sides off.
          ScrollView { folderStack.padding(.horizontal, 10).padding(.vertical, 6) }
            .scrollIndicators(.hidden)
            // The list's own edges, where its rows are cut too.
            .slidingClip(in: nav)
            .padding(.horizontal, -10).padding(.vertical, -6)
            // Opening a folded folder brings what's in it onto the screen; a new folder comes into view too.
            .onChange(of: collapsed) { old, now in
              if let f = tree.last(where: { old.subtracting(now).contains($0.folder.id) })?.folder { reveal(f.id, scroller) }
            }
            .onChange(of: fresh) { _, now in
              if let f = tree.last(where: { now.contains($0.folder.id) })?.folder { reveal(f.id, scroller) }
            }
        }
      }
      if !lib.trash.isEmpty {
        NavRow(label: L("recently_deleted"), count: lib.trash.count, selected: lib.shelf == .trash, nav: nav, key: Shelf.trash) {
          Image(systemName: "trash").font(.system(size: 16)).foregroundStyle(lib.shelf == .trash ? c.blue : c.inkMuted)
        } action: { pick(.trash) }
        .accessibilityIdentifier("shelf-trash")
        Spacer().frame(height: 4)
      }
      Button {
        onPicked()
        onSettings()
      } label: {
        HStack(spacing: 10) {
          Image(systemName: "gearshape").font(.system(size: 16)).foregroundStyle(c.inkMuted).frame(width: 18)
          Text(L("settings")).font(TaliType.labelLarge).foregroundStyle(c.inkMuted)
          Spacer()
        }
        .padding(10).contentShape(Rectangle())
      }
      .buttonStyle(.plain).contentShape(Rectangle())
      .accessibilityIdentifier("settings")
      Button {
        onPicked()
        onBackups()
      } label: {
        BackupFooter()
        .padding(10).contentShape(Rectangle())
      }
      .buttonStyle(.plain).contentShape(Rectangle())
      .accessibilityIdentifier("backups")
      .padding(.bottom, 10)
    }
    .padding(.horizontal, 18)
    .slidingHighlight(nav, selected: lit, fill: .across([c.lilac, c.sky]), corner: 14)
    .onChange(of: holdingFolder) { _, now in HoldTracker.menu("sidebar", open: now != nil) }
  }

  private func folderRow(_ f: Folder) -> some View {
    let selected = lit == .folder(f.id)
    let tint = Color(argb: f.color)
    let hasChildren = lib.folders.contains { $0.parentId == f.id }
    let expanded = !collapsed.contains(f.id)
    return NavRow(
      label: f.name, count: lib.count(in: f.id, deep: true), selected: selected, nav: nav, key: Shelf.folder(f.id),
      fill: .across(folderWashColors(tint, dark: c.isDark)), clipped: true, trailing: hasChildren
    ) {
      FolderGlyph(open: selected).fill(tint, style: FillStyle(eoFill: true)).frame(width: 20, height: 20)
    } action: {
      // The finger lifting after a hold isn't a tap.
      if HoldTracker.takeHold() { return }
      pick(.folder(f.id))
    } more: {
      Button {
        withAnimation(Ease.outStrong(duration: 0.24)) {
          if collapsed.contains(f.id) { collapsed.remove(f.id) } else { collapsed.insert(f.id) }
        }
      } label: {
        Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(c.inkFaint)
          .rotationEffect(.degrees(expanded ? 0 : -90))
          .environment(\.layoutDirection, .leftToRight)
          .scaleEffect(x: rtl && !expanded ? -1 : 1)
          .frame(width: 28, height: 28).contentShape(Circle())
      }
      .buttonStyle(.plain).contentShape(Rectangle())
      .accessibilityLabel(expanded ? L("fold") : L("unfold"))
    }
    // The app's own hold menu, as on the folder tiles: the row is marked as picked where it is
    // while its menu is open (no lift, no dimming), and moved on it's carried (`Carry.swift`).
    .modifier(HeldLook(held: holdingFolder == f.id, carried: carry?.item == .folder(f.id), target: carry?.over == .folder(f.id), radius: 14))
    .holdSpot(f.id, in: holdSpots)
    .popover(isPresented: Binding(get: { holdingFolder == f.id }, set: { if !$0, holdingFolder == f.id { holdingFolder = nil } })) {
      HoldMenu { folderMenu(f, .actions) } side: { folderMenu(f, .side) }
      .environment(\.tali, c)
    }
    .puffBox(leaving: vanishing.contains(f.id), appearing: fresh.contains(f.id) || lib.arrivedBySync(f.id))
    .accessibilityIdentifier("sidebar-folder-\(f.name)")
  }

  @Environment(\.layoutDirection) private var direction
  private var rtl: Bool { direction == .rightToLeft }

  private func folderMenu(_ f: Folder, _ part: FolderHoldMenu.Part) -> FolderHoldMenu {
    FolderHoldMenu(
      part: part,
      folder: f, onNewFolder: { fromMenu { onNewFolder(f.id) } }, onEdit: { fromMenu { onEditFolder(f) } },
      onMove: { fromMenu { onMoveFolder(f) } }, onDelete: { fromMenu { onDeleteFolder(f) } })
  }

  /// Closes the hold menu, then does [action] once it has gone.
  private func fromMenu(_ action: @escaping () -> Void) {
    holdingFolder = nil
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: action)
  }

  /// Scrolls just enough to show the last of what's in [id], once it's laid out; never past the folder itself.
  private func reveal(_ id: String, _ scroller: ScrollViewProxy) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
      let inside = FolderTree.descendants(of: id, in: lib.folders)
      let rows = tree.map(\.folder.id)
      let last = rows.last { inside.contains($0) }
      withAnimation(Ease.outStrong(duration: 0.26)) {
        scroller.scrollTo(last ?? id)
        // More than fits: from the folder down.
        if let last, let a = rows.firstIndex(of: id), let b = rows.firstIndex(of: last), b - a >= 5 { scroller.scrollTo(id, anchor: .top) }
      }
    }
  }

  private func pick(_ s: Shelf) {
    lib.go(s)
    onPicked()
  }

  /// The row lit up: the open shelf, or, with the open folder folded away, the folder it's folded into.
  private var lit: Shelf {
    guard case .folder(let id) = lib.shelf, let f = FolderTree.path(to: id, in: lib.folders).first(where: { collapsed.contains($0.id) }) else { return lib.shelf }
    return .folder(f.id)
  }

  /// Folders in tree order; ones inside a folded folder are hidden.
  private var tree: [(folder: Folder, depth: Int)] {
    // A folder carried along others takes its new place live (`LibraryCarry.shown`).
    let folders = carry?.shown(lib.folders) ?? lib.folders
    return FolderTree.ordered(folders).filter { f, _ in
      !FolderTree.path(to: f.parentId, in: folders).contains { collapsed.contains($0.id) }
    }
  }
}

/// Mixes two colours ([t] of the way from [a] to [b]).
func mix(_ a: Color, _ b: Color, _ t: CGFloat) -> Color {
  let x = UIColor(a), y = UIColor(b)
  var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
  var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
  x.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
  y.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
  let r: CGFloat = r1 + (r2 - r1) * t
  let g: CGFloat = g1 + (g2 - g1) * t
  let bl: CGFloat = b1 + (b2 - b1) * t
  let al: CGFloat = a1 + (a2 - a1) * t
  return Color(red: r, green: g, blue: bl, opacity: al)
}

/// "Tali's Notes" with a lilac highlighter swipe behind "Notes".
struct Wordmark: View {
  @Environment(\.tali) private var c
  var body: some View {
    Text(L("tali_s_notes")).font(TaliType.headlineMedium).tracking(-0.28).foregroundStyle(c.ink)
      .background {
        GeometryReader { g in
          let w = g.size.width
          let h = g.size.height * 0.42
          let top = g.size.height * 0.52
          let left = g.size.width * 0.44
          Path { p in
            p.move(to: CGPoint(x: left, y: top + h * 0.15))
            p.addLine(to: CGPoint(x: w + 6, y: top))
            p.addLine(to: CGPoint(x: w + 4, y: top + h))
            p.addLine(to: CGPoint(x: left - 2, y: top + h * 1.05))
            p.closeSubpath()
          }
          .fill(LinearGradient(colors: [c.lilac, c.sky], startPoint: .leading, endPoint: .trailing))
        }
      }
  }
}

/// A sidebar row (Android's `NavRow`): icon, label, count, and a fold arrow for a folder with
/// folders inside. It has no background of its own: the sidebar's gliding highlight sits under the
/// one picked.
struct NavRow<Icon: View, More: View>: View {
  var label: String
  /// Nil shows none (the Folders row has its + there).
  var count: Int?
  var selected: Bool
  var nav: Namespace.ID
  var key: Shelf
  var fill: SlideFill? = nil
  var clipped = false
  var trailing = false
  @ViewBuilder var icon: Icon
  var action: () -> Void
  @ViewBuilder var more: More
  @Environment(\.tali) private var c

  var body: some View {
    HStack(spacing: 0) {
      icon.frame(width: 20, height: 20)
      Spacer().frame(width: 12)
      Text(label).font(TaliType.titleSmall).foregroundStyle(selected ? c.ink : c.inkMuted).lineLimit(1)
        .animation(.easeOut(duration: 0.22), value: selected)
      Spacer(minLength: 4)
      if let count { Text("\(count)").font(TaliType.labelMedium).foregroundStyle(c.inkFaint) }
      if trailing {
        Spacer().frame(width: 2)
        more
      }
    }
    .padding(.leading, 12).padding(.trailing, trailing ? 4 : 12)
    .frame(height: 44)
    .contentShape(Rectangle())
    // The tap that closes a hold menu only closes it.
    .onTapGesture { if !HoldTracker.menuInTheWay { action() } }
    .slidingOption(key, in: nav, fill: fill, clipped: clipped)
    .accessibilityElement(children: .contain)
    .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
  }
}

extension NavRow where More == EmptyView {
  init(label: String, count: Int, selected: Bool, nav: Namespace.ID, key: Shelf, @ViewBuilder icon: () -> Icon, action: @escaping () -> Void) {
    self.init(label: label, count: count, selected: selected, nav: nav, key: key, icon: icon, action: action, more: { EmptyView() })
  }
}

/// A notebook in the library (Android's `NotebookCard`): a landscape card of its first page with a
/// cover-colour spine stitched in white, a gold star chip when starred, then its name and when it
/// was edited.
struct NotebookCard: View {
  var notebook: NotebookMeta
  var starred: Bool
  var inTrash: Bool
  var picking = false
  var picked = false
  /// Its hold menu is open: the cover alone is ringed in the accent, where it is.
  var held = false
  @Environment(\.tali) private var c

  @Environment(\.layoutDirection) private var direction

  var body: some View {
    let document = notebook.kind != .notebook
    let rtl = direction == .rightToLeft
    // A PDF, picture or scan is a sheet with a folded corner; a notebook has a spine.
    let shape = document ? AnyShape(DogEarShape(radius: 18, fold: dogEar, rtl: rtl)) : AnyShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    VStack(alignment: .leading, spacing: 0) {
      ZStack(alignment: .topLeading) {
        if let thumb = ThumbnailCache.shared.image(id: notebook.id, version: notebook.thumbVersion) {
          // Its first page with the writing on it, from the top (Android's crop, top centre).
          Color.clear.overlay(alignment: .top) { Image(uiImage: thumb).resizable().scaledToFill() }.clipped()
        } else {
          PaperPreview(
            style: notebook.paper, landscape: notebook.landscape, dark: notebook.dark, zoom: 1, custom: PaperSettings.shared.custom(notebook.customPaper))
        }
        if document {
          // The folded-over corner, and what it is (PDF, picture, scan) in a small badge.
          Canvas { ctx, size in
            let w = size.width
            var flap = Path()
            if rtl {
              flap.move(to: CGPoint(x: w, y: 0))
              flap.addLine(to: CGPoint(x: w, y: w))
              flap.addLine(to: CGPoint(x: 0, y: w))
            } else {
              flap.move(to: .zero)
              flap.addLine(to: CGPoint(x: 0, y: w))
              flap.addLine(to: CGPoint(x: w, y: w))
            }
            flap.closeSubpath()
            ctx.fill(flap, with: .color(c.sunken))
            ctx.stroke(flap, with: .color(c.line), lineWidth: 1)
          }
          .frame(width: dogEar, height: dogEar)
          .frame(maxWidth: .infinity, alignment: .topTrailing)
          KindBadge(kind: notebook.kind).padding(8)
        } else {
          Rectangle().fill(Color(argb: notebook.cover)).frame(width: 9)
          Canvas { ctx, size in
            var y: CGFloat = 6
            while y < size.height {
              ctx.fill(Path(roundedRect: CGRect(x: size.width / 2 - 0.75, y: y, width: 1.5, height: 5), cornerRadius: 1), with: .color(.white.opacity(0.55)))
              y += 11
            }
          }
          .frame(width: 9)
        }
      }
      .frame(maxWidth: .infinity)
      .aspectRatio(1.32, contentMode: .fit)
      .background(c.paper)
      .clipShape(shape)
      .overlay(shape.stroke(picked || held ? c.accent : c.line, lineWidth: picked || held ? 2.5 : 1))
      .animation(.easeOut(duration: 0.16), value: held)
      // The card's shadow comes from its plain shape, not from everything drawn on it: a shadow
      // worked out from the whole cover (picture, spine, check circle, star) was drawn again every
      // frame of a scroll, and picking (a check circle with its own shadow on each card) dropped
      // frames on the owner's iPad (7 Dec 2026).
      .background(shape.fill(c.paper).shadow(color: c.accent.opacity(0.2), radius: 12, x: 0, y: 6))
      .overlay(alignment: .topTrailing) {
        if picking {
          ZStack {
            Circle().fill(picked ? c.accent : Color.white.opacity(0.85))
            Circle().stroke(picked ? c.accent : c.inkFaint, lineWidth: 1.5)
            if picked { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.white) }
          }
          .frame(width: 28, height: 28)
          .padding(10)
          .transition(.scale(scale: 0.7).combined(with: .opacity))
        }
      }
      .animation(Ease.outStrong(duration: 0.2), value: picking)
      .overlay(alignment: .bottomTrailing) {
        if starred && !inTrash {
          Image(systemName: "star.fill").font(.system(size: 13)).foregroundStyle(starGold)
            .frame(width: 26, height: 26).background(Circle().fill(c.surface.opacity(0.92)).shadow(color: .black.opacity(0.12), radius: 2, y: 1))
            .padding(8)
            .transition(.scale(scale: 0.6).combined(with: .opacity))
        }
      }
      .animation(.spring(response: 0.3, dampingFraction: 0.5), value: starred)
      .scaleEffect(picked ? 0.955 : 1)
      Spacer().frame(height: 10)
      Text(notebook.title).font(TaliType.titleMedium).foregroundStyle(c.ink).lineLimit(1)
        // A kept version's "(conflict)" stays in sight in a long name.
        .truncationMode(ConflictNames.current.stem(notebook.title) != nil ? .middle : .tail).padding(.leading, 2)
      // A PDF, picture or scan says what it is first: "PDF · Edited 3 h ago".
      Text(document ? L("n_n_2", KindBadge.label(notebook.kind), subtitle) : subtitle).font(TaliType.bodySmall).foregroundStyle(c.inkFaint).lineLimit(1)
        .padding(.leading, 2)
    }
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("notebook-\(notebook.title)")
  }

  /// How far a PDF's, picture's or scan's corner is folded over.
  private let dogEar: CGFloat = 24

  private var subtitle: String {
    let millis = inTrash ? (notebook.deleted ?? notebook.updated) : notebook.updated
    let word = relativeTime(millis)
    return (inTrash ? L("deleted") : L("edited")) + word.prefix(1).lowercased() + word.dropFirst()
  }
}

/// A card's outline with rounded corners, except the top one at the end (right, or left in Hebrew
/// and Arabic), which is cut off where the corner is folded over (Android's `DogEarShape`).
struct DogEarShape: Shape {
  var radius: CGFloat
  var fold: CGFloat
  var rtl = false

  func path(in rect: CGRect) -> Path {
    let r = radius, f = fold, w = rect.width, h = rect.height
    var p = Path()
    p.move(to: CGPoint(x: r, y: 0))
    p.addLine(to: CGPoint(x: w - f, y: 0))
    p.addLine(to: CGPoint(x: w, y: f))
    p.addLine(to: CGPoint(x: w, y: h - r))
    p.addQuadCurve(to: CGPoint(x: w - r, y: h), control: CGPoint(x: w, y: h))
    p.addLine(to: CGPoint(x: r, y: h))
    p.addQuadCurve(to: CGPoint(x: 0, y: h - r), control: CGPoint(x: 0, y: h))
    p.addLine(to: CGPoint(x: 0, y: r))
    p.addQuadCurve(to: CGPoint(x: r, y: 0), control: .zero)
    p.closeSubpath()
    let mirrored = rtl ? p.applying(CGAffineTransform(scaleX: -1, y: 1).translatedBy(x: -w, y: 0)) : p
    return mirrored.offsetBy(dx: rect.minX, dy: rect.minY)
  }
}

/// The side menu's Backups row: how she's backed up and when it last did (Android's sidebar footer:
/// iCloud's when it's on, else Drive's, else the backup file's), or the backup or restore running
/// now, wherever it was started.
struct BackupFooter: View {
  @Environment(\.tali) private var c

  var body: some View {
    let now = BackupJobs.shared.line
    HStack(spacing: 8) {
      Image(systemName: icon(now)).font(.system(size: 15)).foregroundStyle(c.blue)
      VStack(alignment: .leading, spacing: 1) {
        Text(title).font(TaliType.labelMedium).foregroundStyle(c.inkMuted)
        WorkingText(now ?? line, font: TaliType.bodySmall, color: now != nil ? c.blue : failed ? c.danger : c.inkFaint)
          .lineLimit(2)
          .accessibilityIdentifier("backup-line")
      }
      Spacer()
      Image(systemName: "chevron.forward").font(.system(size: 13)).foregroundStyle(c.inkFaint)
    }
  }

  private var cloud: CloudBackup { CloudBackup.icloud.enabled ? .icloud : .drive }
  private var file: Bool { !cloud.enabled && FileBackup.shared.enabled }

  private func icon(_ now: String?) -> String {
    if now != nil { return "arrow.triangle.2.circlepath" }
    return cloud.enabled || file ? "checkmark.icloud" : "checkmark.circle"
  }

  private var title: String {
    if CloudBackup.icloud.enabled { return L("backed_up_to_icloud_2") }
    if cloud.enabled { return L("backed_up_to_google_drive_2") }
    return file ? L("backs_up_by_itself") : L("saved_on_this_tablet")
  }

  private var failed: Bool { file ? FileBackup.shared.error != nil : cloud.enabled && cloud.error != nil }

  private var line: String {
    guard file else { return backupLine(cloud) }
    let f = FileBackup.shared
    if let e = f.error { return e }
    if f.running { return L("backing_up") }
    return f.lastSuccess > 0 ? L("last_backup_n", relativeTime(f.lastSuccess)) : L("tap_for_backups")
  }
}

/// "Just now", "5 min ago", "3 h ago", "Yesterday", or the date (Android's `relativeTime`).
/// The sidebar's line under "Backed up to Google Drive": a problem, backing up, or when it last did.
@MainActor func backupLine(_ drive: CloudBackup) -> String {
  guard drive.enabled else { return L("tap_for_backups") }
  if let e = drive.error { return e }
  if drive.running { return L("backing_up") }
  if drive.lastSuccess > 0 { return L("last_backup_n", relativeTime(drive.lastSuccess)) }
  return L("tap_for_backups")
}

func relativeTime(_ millis: Int64) -> String {
  let diff = nowMillis() - millis
  let minute: Int64 = 60_000
  let hour = 60 * minute
  let day = 24 * hour
  if diff < minute { return L("just_now") }
  if diff < hour { return L("n_min_ago", diff / minute) }
  if diff < day { return L("n_h_ago", diff / hour) }
  if diff < 2 * day { return L("yesterday") }
  return Date(timeIntervalSince1970: TimeInterval(millis) / 1000).formatted(.dateTime.day().month(.abbreviated).locale(appLocale))
}

/// Presses in a little, quickly.
/// Every button style here gives its label a plain rectangle to be touched by. A rounded touch
/// shape (or none, over a rounded background) answered taps about 20 pt to its left on the iOS 26.4
/// simulators: the right side of the button before it fired this one.
struct PressStyle: ButtonStyle {
  var scale: CGFloat = 0.96
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.scaleEffect(configuration.isPressed ? scale : 1)
      .animation(.easeOut(duration: configuration.isPressed ? 0.09 : 0.16), value: configuration.isPressed)
      // The frame meter: did the press begin and end (test builds; for taps that seemed lost).
      .onChange(of: configuration.isPressed) { _, now in FrameMeter.shared.button(now ? "pressed" : "released") }
      // Touched over its whole size even while it's pressed in: shaped before the scale, the touch
      // area shrank with it, and a finger landing near the edge was outside it by the time it lifted,
      // so the tap was lost (the owner, 28 Nov 2026: buttons hard to press with a finger).
      .contentShape(Rectangle())
  }
}

/// The main action (Android's `PrimaryButton`): 48 pt, 16 pt corners, violet to blue.
struct PrimaryButtonStyle: ButtonStyle {
  var side: CGFloat = 20
  /// As wide as the room it has, not as its words.
  var fills = false
  @Environment(\.tali) private var c
  @AppStorage(GlassLook.key) private var glass = true
  @Environment(\.glassHere) private var glassHere
  @Environment(\.stretchesButtons) private var stretches
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(TaliType.labelLarge).foregroundStyle(c.onAccent).lineLimit(1).minimumScaleFactor(fills ? 0.7 : 1).fixedSize(horizontal: !fills, vertical: false)
      .padding(.horizontal, side).frame(maxWidth: fills || stretches ? .infinity : nil, minHeight: 48)
      // Glass: Apple's prominent glass button, a capsule tinted with the accent.
      .glassOr(glass && glassHere, in: Capsule(), tint: GlassFrost.accent(c), interactive: true) { RoundedRectangle(cornerRadius: 16).fill(c.accentGradient) }
      .scaleEffect(configuration.isPressed ? 0.96 : 1)
      .animation(.easeOut(duration: configuration.isPressed ? 0.09 : 0.16), value: configuration.isPressed)
      // Touched over its whole size while pressed in too (see `PressStyle`).
      .contentShape(Rectangle())
  }
}

/// A soft lilac button with accent text (Android's `QuietButton`): 44 pt, 14 pt corners, no outline;
/// in light mode the wash is a touch deeper so it shows on the pale sky.
struct QuietButtonStyle: ButtonStyle {
  var warning = false
  var side: CGFloat = 18
  @Environment(\.tali) private var c
  @AppStorage(GlassLook.key) private var glass = true
  @Environment(\.glassHere) private var glassHere
  @Environment(\.stretchesButtons) private var stretches
  func makeBody(configuration: Configuration) -> some View {
    let wash = warning ? c.danger.opacity(c.isDark ? 0.12 : 0.15) : (c.isDark ? c.accentSoft : mix(c.accentSoft, c.accent, 0.12))
    configuration.label.font(TaliType.labelLarge).foregroundStyle(warning ? c.danger : c.accent).lineLimit(1).fixedSize(horizontal: true, vertical: false)
      .padding(.horizontal, side).frame(maxWidth: stretches ? .infinity : nil, minHeight: 44)
      // Glass: a clear glass capsule with a faint wash of the accent (or the warning colour).
      .glassOr(glass && glassHere, in: Capsule(), tint: warning ? c.danger.opacity(0.12) : GlassFrost.soft(c), interactive: true) { RoundedRectangle(cornerRadius: 14).fill(wash) }
      .scaleEffect(configuration.isPressed ? 0.96 : 1)
      .animation(.easeOut(duration: configuration.isPressed ? 0.09 : 0.16), value: configuration.isPressed)
      // Touched over its whole size while pressed in too (see `PressStyle`).
      .contentShape(Rectangle())
  }
}


/// What a PDF, picture or scan is, on its card (Android's `KindBadge`, `kindTint`, `kindIcon`).
struct KindBadge: View {
  var kind: DocKind
  @Environment(\.tali) private var c

  static func tint(_ kind: DocKind, dark: Bool) -> Color {
    switch kind {
    case .notebook: Color(argb: 0xFF7A_4ED6)
    case .pdf: Color(argb: dark ? 0xFFFF_8E8A : 0xFFD9_443F)
    case .picture: Color(argb: dark ? 0xFFF2_A0C4 : 0xFFC9_3B7A)
    case .scan: Color(argb: dark ? 0xFF6F_D3B5 : 0xFF1C_8466)
    case .slides: Color(argb: dark ? 0xFFFF_AA7F : 0xFFC4_501C)
    }
  }

  static func label(_ kind: DocKind) -> String {
    switch kind {
    case .notebook: L("notebook")
    case .pdf: "PDF"
    case .picture: L("picture")
    case .scan: L("add_scan")
    case .slides: L("slides")
    }
  }

  private var icon: String {
    switch kind {
    case .notebook: "book.closed"
    case .pdf: "doc.richtext"
    case .picture: "photo"
    case .scan: "doc.viewfinder"
    case .slides: "rectangle.on.rectangle.angled"
    }
  }

  var body: some View {
    let tint = KindBadge.tint(kind, dark: c.isDark)
    HStack(spacing: 4) {
      Image(systemName: icon).font(.system(size: 11, weight: .semibold))
      Text(KindBadge.label(kind)).font(TaliType.labelMedium)
    }
    .foregroundStyle(tint)
    .padding(.leading, 6).padding(.trailing, 8).padding(.vertical, 3)
    .background(RoundedRectangle(cornerRadius: 10).fill(c.surface.opacity(0.92)))
    .overlay(RoundedRectangle(cornerRadius: 10).stroke(tint.opacity(0.25), lineWidth: 1))
  }
}
