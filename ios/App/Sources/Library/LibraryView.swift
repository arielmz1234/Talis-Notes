import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import TaliCore

/// The one card over the library at a time.
enum LibraryDialog: Equatable {
  case newNotebook, backups, settings, tour, tips, emptyTrash, welcome, hello, whatsNew
  case edit(NotebookMeta)
  case delete(NotebookMeta)
  case deletePicked(Set<String>)
  case trash(NotebookMeta)
  case newFolder(parent: String?)
  case editFolder(Folder)
  case moveFolder(Folder)
  case deleteFolder(Folder)
  /// Files picked with + › File, waiting for her to choose their folder.
  case placeFiles([URL])
  /// Pictures from Photo, or [taken] with the camera just now, waiting the same way.
  case placePhotos([Data], taken: Bool)

  /// Photos just taken aren't kept anywhere yet: a stray tap beside the card doesn't throw them away.
  var closesOutside: Bool { if case .placePhotos(_, taken: true) = self { false } else { true } }

  /// Confirmations add no tint behind them (Android's `dim = false`).
  var dims: Bool {
    switch self {
    case .delete, .deletePicked, .trash, .emptyTrash, .deleteFolder: false
    default: true
    }
  }
}

/// The library, laid out like Android's `LibraryScreen`: one continuous sky across the top of the
/// whole screen with the sidebar and notebooks below it; a greeting, the way back up out of a
/// folder, the big heading and a count line; search, sort and + beside it (under it when narrow);
/// a ruler; then the folders and notebooks. On a phone the sidebar is a drawer (☰).
struct LibraryView: View {
  @Environment(Library.self) private var lib
  @Environment(\.tali) private var c
  @Environment(\.layoutDirection) private var direction
  var onOpen: (NotebookMeta) -> Void
  @State private var dialog: LibraryDialog?
  @State private var addCardOpen = false
  /// The last run's crash report, offered once under the heading.
  @State private var crashReport = CrashLog.shared.pendingReport()
  /// Which item's PDF closed the app, said in the crash banner (see `PdfGuard`).
  @State private var pdfNote: String?
  /// The + menu's File: the system file picker, then what was picked becomes an item of its own.
  @State private var importing = false
  /// The + menu's Photo: the system photo picker (up to 30, as on Android).
  @State private var pickingPhotos = false
  @State private var photos: [PhotosPickerItem] = []
  /// The + menu's Camera.
  @State private var camera = false
  /// What + is adding, shown in a pill at the bottom.
  @State private var adding = AddingModel()
  @State private var drawer = false
  /// The side menu is folded away behind ☰ (a phone).
  @State private var drawerPhone = false
  /// The phone's side menu is on the screen: open, or sliding in or out.
  @State private var drawerIn = false
  /// Counts the menu's openings and closings, so a late step of an earlier one does nothing.
  @State private var drawerMove = 0
  @State private var collapsed: Set<String> = []
  /// Picking several notebooks (Select): the ones ticked, or nil when not picking.
  @State private var picked: Set<String>?
  /// The notebook whose hold menu is open.
  @State private var holding: String?
  /// The folder tile whose hold menu is open.
  @State private var holdingFolder: String?
  /// Where the cards are, for the list's hold and for dropping carried cards on.
  @State private var holdSpots = HoldSpots()
  /// A held card carried on to a folder (`Carry.swift`).
  @State private var carry = LibraryCarry()
  /// The notebook whose hold menu is showing the folders to move it to.
  @State private var movingFrom: String?
  /// Notebooks and folders on their way out (puffing away), and a folder that has just been made.
  @State private var vanishing: Set<String> = []
  /// Leaving the grid only (moved to another folder): a folder moved stays in the sidebar's tree.
  @State private var leavingGrid: Set<String> = []
  /// Notebooks and folders moved into a folder, by where they went: they arrive on a puff when it's opened.
  @State private var arrived: [String: String] = [:]
  @State private var fresh: Set<String> = []
  /// A folder carried into the folder on screen, and where its copy was let go (in the window).
  @State private var landing: (id: String, at: CGPoint)?
  @State private var knownFolders: Set<String>?
  @AppStorage("minimal") private var minimal = false
  @AppStorage(GlassLook.key) private var glass = true
  @AppStorage("tourSeen") private var tourSeen = false
  /// Nothing backed up yet: the banner offering Google Drive (Android's `BackupBanner`).
  @State private var nudge = false

  /// What the crash banner says when a PDF closed the app: the item it's in (one still in the library
  /// first), or the file's name if it was being added.
  private func unreadablePdfNote() -> String? {
    guard let found = PdfGuard.found else { return nil }
    if let name = found.adding { return L("pdf_unreadable_adding", name) }
    let books = ((try? lib.db.notebooks()) ?? []).filter { !$0.draft }.sorted { ($0.deleted == nil ? 0 : 1) < ($1.deleted == nil ? 0 : 1) }
    for n in books {
      let rows = (try? lib.db.items(of: n.id)) ?? []
      if rows.contains(where: { PictureRow($0)?.pdfSource?.pdf == found.pdf }) { return L("pdf_unreadable_in", n.title) }
    }
    return L("pdf_unreadable")
  }

  var body: some View {
    page
      // A card carried from a hold: its copy under the finger, over everything.
      .overlay { CarryLayer(carry: carry) { carried($0) } }
      .environment(\.libraryCarry, carry)
      .modifier(
        LibraryNews(
          free: dialog == nil && !drawer && !addCardOpen && !camera && !importing && !pickingPhotos && picked == nil && holding == nil && holdingFolder == nil && adding.state == nil,
          told: dialog == .backups || dialog == .welcome, say: { adding.say($0, failed: $1) }, hello: { show(.hello) }))
      .onChange(of: lib.notebooks.isEmpty) { _, _ in checkNudge() }
      .onChange(of: CloudBackup.drive.enabled) { _, _ in checkNudge() }
      .onChange(of: CloudBackup.icloud.enabled) { _, _ in checkNudge() }
      .onChange(of: FileBackup.shared.enabled) { _, _ in checkNudge() }
      .onChange(of: dialog == nil) { _, _ in checkNudge() }
      // A catch-up with Google Drive brought notebooks in: say so once.
      .onChange(of: CloudBackup.drive.synced) { _, news in
        guard let news else { return }
        CloudBackup.drive.synced = nil
        synced(news, "up_to_date_with_drive_s")
      }
      .onChange(of: CloudBackup.icloud.synced) { _, news in
        guard let news else { return }
        CloudBackup.icloud.synced = nil
        synced(news, "up_to_date_with_icloud_s")
      }
      .onAppear {
        carry.accepts = { item, target in accepts(item, on: target) }
        carry.onDrop = { item, target in dropped(item, on: target) }
        carry.parentOf = { id in lib.folder(id)?.parentId.flatMap { p in lib.folder(p) != nil ? p : nil } }
      }
  }

  /// The library itself (its modifiers split from `body`, whose chain grew too long to type-check).
  private var page: some View {
    GeometryReader { geo in
      // A phone by its shorter side, so a phone on its side keeps the phone's library (the tablet's
      // didn't fit: its heading filled the screen and nothing scrolled).
      let phone = min(geo.size.width, geo.size.height) < Layout.phoneWidth
      let short = geo.size.height < Layout.shortHeight
      ZStack(alignment: .topLeading) {
        LinearGradient(
          stops: [.init(color: c.background, location: 0), .init(color: c.background, location: 0.7), .init(color: c.sidebarEnd, location: 1)],
          startPoint: .top, endPoint: .bottom
        )
        .ignoresSafeArea()
        if !minimal {
          ZStack(alignment: .topLeading) {
            SkyBand(height: 360)
            // On a short screen the clouds ride in the list, behind the heading (`main`): back here,
            // the list covering the whole screen took every tap and they couldn't be burst.
            if !short {
              SkyClouds(width: geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing, clearOfSidebar: !phone && glass && GlassLook.available)
            }
          }
          .ignoresSafeArea()
        }
        // Pinned to the room between the safe edges: on a phone on its side (a cut-out at each side)
        // the notebooks and the + ran past the right edge.
        let mainWidth = phone ? geo.size.width : geo.size.width - 268
        HStack(alignment: .top, spacing: 0) {
          if !phone {
            sidebar(phone: false).frame(width: 268)
              // Glass: the side menu floats on a glass panel, as iOS 26's own sidebars do.
              .background {
                if glass && GlassLook.available {
                  Color.clear.taliGlass(in: RoundedRectangle(cornerRadius: 30, style: .continuous), tint: GlassFrost.bar(c))
                    .padding(.vertical, 10).padding(.leading, 10).padding(.trailing, 2)
                }
              }
          }
          main(width: mainWidth, phone: phone, short: short, insets: geo.safeAreaInsets).frame(width: mainWidth)
        }
        .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        if phone, drawerIn { drawerLayer.transition(.identity) }
      }
      .onChange(of: phone, initial: true) { _, now in drawerPhone = now }
    }
    // Opening a folder unfolds the way to it, once; it can be folded away again after that.
    .onChange(of: lib.shelf) { _, now in
      guard case .folder(let id) = now else { return }
      let way = Set(FolderTree.path(to: id, in: lib.folders).map(\.id))
      if !collapsed.isDisjoint(with: way) { withAnimation(Ease.outStrong(duration: 0.24)) { collapsed.subtract(way) } }
    }
    // The keyboard (search, a name being typed) moves nothing in the library: it covers what's below.
    .ignoresSafeArea(.keyboard, edges: .bottom)
    .overlayPreferenceValue(AddButtonBounds.self) { anchor in addLayer(anchor) }
    .puffLayerHost()
    .copyingFilePicker(isPresented: $importing, types: Incoming.pickable, multiple: true) { urls in
      // No folders: nothing to choose.
      if lib.folders.isEmpty { adding.addFiles(urls, into: lib) } else { show(.placeFiles(urls)) }
    }
    .photosPicker(isPresented: $pickingPhotos, selection: $photos, maxSelectionCount: 30, matching: .images)
    .onChange(of: photos) { _, items in
      guard !items.isEmpty else { return }
      photos = []
      Task { @MainActor in
        var data: [Data] = []
        for item in items {
          if let d = try? await item.loadTransferable(type: Data.self) { data.append(d) }
        }
        place(data, taken: false)
      }
    }
    .fullScreenCover(isPresented: $camera) {
      CameraScreen(onClose: { camera = false }) { photos in
        camera = false
        place(photos, taken: true)
      }
    }
    .overlay(alignment: .bottom) {
      AddingPill(adding: adding, phone: drawerPhone) { id in if let n = lib.notebooks.first(where: { $0.id == id }) { onOpen(n) } }
    }
    .overlay {
      if let d = dialog {
        DialogOverlay(dim: d.dims, onClose: { if d.closesOutside { close() } }) { card(for: d) }
      }
    }
    // A hold menu open: the tap that closes it only closes it (HoldTracker).
    .onChange(of: holding) { _, now in HoldTracker.menu("notebook", open: now != nil) }
    .onChange(of: holdingFolder) { _, now in HoldTracker.menu("folder", open: now != nil) }
    // Changing folder or opening Recently deleted ends picking.
    .onChange(of: lib.shelf) { _, shelf in
      picked = nil
      // Arrivals play once, when their folder is opened.
      let here: String
      if case .folder(let id) = shelf { here = id } else if shelf == .allFolders { here = Self.allFoldersKey } else { return }
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { arrived = arrived.filter { $0.value != here } }
    }
    .onChange(of: lib.folders.map(\.id), initial: true) { _, ids in noteNewFolder(Set(ids)) }
    .onAppear(perform: welcome)
  }

  /// The copy of a carried card under the finger.
  @ViewBuilder private func carried(_ item: LibraryDrag.Item) -> some View {
    switch item {
    case .notebook(let id):
      if let n = lib.notebooks.first(where: { $0.id == id }) {
        NotebookCard(notebook: n, starred: lib.starred.contains(n.id), inTrash: false)
      }
    case .folder(let id):
      if let f = lib.folder(id) {
        if carry.fromSidebar {
          // From the side menu: that row, as it looks there, on a card of its own.
          CarriedFolderRow(folder: f, count: lib.count(in: f.id, deep: true))
        } else {
          FolderTile(folder: f, count: lib.count(in: f.id), inner: lib.folders.filter { $0.parentId == f.id }.count)
        }
      }
    }
  }

  /// Whether [item] can go to [target]: not where it already is, and a folder not into itself.
  private func accepts(_ item: LibraryDrag.Item, on target: DropTarget) -> Bool {
    let into: String? = target.folderId
    switch item {
    case .notebook(let id):
      guard let n = lib.notebooks.first(where: { $0.id == id }) else { return false }
      return n.folderId != into
    case .folder(let id):
      guard let f = lib.folder(id) else { return false }
      if case .beside(let neighbour, _, _) = target {
        // Beside a folder of its own list is always fine: they make way live, and its own place changes nothing.
        let sameList = f.parentId.flatMap { p in lib.folder(p) != nil ? p : nil } == into
        return neighbour != id && FolderTree.canMove(id, into: into, in: lib.folders) && (sameList || besideIndex(f, target) != nil)
      }
      return f.parentId != into && FolderTree.canMove(id, into: into, in: lib.folders)
    }
  }

  /// The folders in [parent] (nil: the top level, with any whose folder is gone), in their order.
  private func folders(in parent: String?) -> [Folder] {
    lib.folders.filter { f in f.parentId.flatMap { p in lib.folder(p) != nil ? p : nil } == parent }
  }

  /// Where a folder let go beside another lands among the folders there; nil if that's where it is.
  private func besideIndex(_ f: Folder, _ target: DropTarget) -> Int? {
    guard case .beside(let neighbour, let after, let parent) = target else { return nil }
    let others = folders(in: parent).filter { $0.id != f.id }
    guard let n = others.firstIndex(where: { $0.id == neighbour }) else { return nil }
    let at = n + (after ? 1 : 0)
    if f.parentId == parent && folders(in: parent).firstIndex(where: { $0.id == f.id }) == at { return nil }
    return at
  }

  /// A notebook or folder carried to [target] moves there.
  private func dropped(_ item: LibraryDrag.Item, on target: DropTarget) -> Bool {
    guard accepts(item, on: target) else { return false }
    let place = target.folderId.flatMap { lib.folder($0)?.name } ?? L("all_notebooks")
    switch item {
    case .notebook(let id):
      guard let n = lib.notebooks.first(where: { $0.id == id }) else { return false }
      let from = n.folderId
      move(id, to: target.folderId)
      // "Truss problems" moved to Statics, tap to undo: it goes back where it was.
      adding.offer(L("n_moved_to_n", n.title, place), detail: L("tap_to_undo")) { move(id, to: from) }
    case .folder(let id):
      guard let f = lib.folder(id) else { return false }
      let from = f.parentId
      let wasAt = folders(in: from).firstIndex { $0.id == id }
      moveFolder(f, to: target.folderId, at: besideIndex(f, target), carried: true)
      // Only moving it along among the same folders needs no undo: it's in plain sight.
      if from != target.folderId {
        adding.offer(L("n_moved_to_n", f.name, place), detail: L("tap_to_undo")) {
          if let now = lib.folder(id) { moveFolder(now, to: from, at: wasAt) }
        }
      }
    }
    return true
  }

  // MARK: Dialogs

  private func show(_ d: LibraryDialog) {
    withAnimation(Ease.outStrong(duration: 0.24)) { dialog = d }
  }

  private func close() {
    withAnimation(.easeOut(duration: 0.16)) { dialog = nil }
  }

  /// Pictures go where she says (no folders: nothing to choose).
  private func place(_ photos: [Data], taken: Bool) {
    guard !photos.isEmpty else { return }
    if lib.folders.isEmpty { adding.addPhotos(photos, folder: nil, into: lib) } else { show(.placePhotos(photos, taken: taken)) }
  }

  @ViewBuilder private func card(for d: LibraryDialog) -> some View {
    switch d {
    case .newNotebook:
      NewNotebookCard(onClose: { close() }, folders: lib.folders, startFolder: lib.openFolder?.id, nameFor: { lib.freeNotebookName(in: $0) }, defaultCover: lib.nextCover) {
        title, paper, pages, landscape, dark, cover, folder in
        let n = lib.create(title: title, paper: paper, pages: pages, landscape: landscape, dark: dark, cover: cover, folder: folder)
        close()
        onOpen(n)
      }
    // What's added starts on the folder that's open.
    case .placeFiles(let files):
      AddToFolderCard(words: AddToFolderCard.words(files: files), folders: lib.folders, start: lib.openFolder?.id, onClose: { close() }) { folder in
        close()
        adding.addFiles(files, folder: folder, into: lib)
      }
    case .placePhotos(let photos, _):
      AddToFolderCard(words: AddToFolderCard.words(pictures: photos.count), folders: lib.folders, start: lib.openFolder?.id, onClose: { close() }) { folder in
        close()
        adding.addPhotos(photos, folder: folder, into: lib)
      }
    case .backups: BackupCard(onClose: { close() })
    case .settings:
      SettingsCard(onClose: { close() }, onTour: { show(.tour) }, onTips: { show(.tips) })
    case .tour: TourCard(onDone: { close() }, onSettings: { show(.settings) })
    case .welcome:
      WelcomeRestoreCard {
        // Someone new: walk them through the app next (once).
        if !tourSeen {
          tourSeen = true
          show(.tour)
        } else {
          close()
        }
      }
    case .tips: FeaturesCard(onDone: { close() })
    case .hello: HelloCard(onClose: { close() })
    case .whatsNew: WhatsNewCard(onClose: { close() })
    case .edit(let n):
      EditNotebookCard(notebook: n, onClose: { close() }) { name, cover in
        if name != n.title { lib.rename(n.id, to: name) }
        if let cover, cover != n.cover { lib.setCover(n.id, cover) }
        close()
      }
    case .delete(let n):
      ConfirmCard(
        title: L("delete_n", n.title), message: L("it_moves_to_recently_deleted_where", trashDays), confirm: L("delete"), destructive: true,
        onClose: { close() }
      ) {
        close()
        vanish(n.id) { lib.moveToTrash(n.id) }
      }
    case .deletePicked(let chosen):
      let ids = chosen.filter { !$0.hasPrefix("folder:") }
      let gone = chosen.filter { $0.hasPrefix("folder:") }.compactMap { lib.folder(String($0.dropFirst("folder:".count))) }
      let title =
        gone.isEmpty ? (ids.count == 1 ? L("delete_1_notebook") : L("delete_n_notebooks", ids.count))
        : ids.isEmpty ? (gone.count == 1 ? L("delete_the_n_folder", gone[0].name) : L("delete_n_folders", gone.count))
        : L("delete_n_items", ids.count + gone.count)
      let message = L(gone.isEmpty ? "they_move_to_recently_deleted_where" : "folder_goes_with_everything_in_it", trashDays)
      ConfirmCard(title: title, message: message, confirm: L("delete"), destructive: true, onClose: { close() }) {
        close()
        picked = nil
        for id in ids { vanish(id) { lib.moveToTrash(id) } }
        for f in gone { vanishFolder(f) }
      }
    case .trash(let n):
      TrashCard(
        notebook: n, onClose: { close() },
        onErase: {
          close()
          vanish(n.id) { lib.eraseForGood(n.id) }
        },
        onRestore: {
          close()
          vanish(n.id) {
            lib.restore(n.id)
            adding.say(L("n_restored", n.title))
          }
        })
    case .emptyTrash:
      ConfirmCard(
        title: L("empty_recently_deleted"),
        message: lib.trash.count == 1 ? L("t_1_notebook_will_be_deleted_for") : L("n_notebooks_will_be_deleted_for", lib.trash.count),
        confirm: L("delete_forever"), destructive: true, onClose: { close() }
      ) {
        close()
        let ids = lib.trash.map(\.id)
        for (i, id) in ids.enumerated() { vanish(id) { if i == ids.count - 1 { lib.emptyTrash() } } }
        if ids.isEmpty { lib.emptyTrash() }
      }
    case .newFolder(let parent):
      NewFolderCard(
        title: lib.folder(parent).map { L("new_folder_in_n", $0.name) } ?? L("new_folder"), placeholder: lib.freeFolderName(in: parent),
        initialColor: lib.nextFolderColor(in: parent), onClose: { close() }
      ) { name, color in
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { lib.createFolder(name: name, color: color, parent: parent) }
        close()
      }
    case .editFolder(let f):
      NameColourCard(
        title: L("edit_folder"), look: .folder, initialName: f.name, placeholder: L("folder_name"), initialColor: f.color,
        confirm: L("save"), onClose: { close() }
      ) { name, color in
        if name != f.name { lib.renameFolder(f.id, to: name) }
        if let color, color != f.color { lib.recolorFolder(f.id, color) }
        close()
      }
    case .moveFolder(let f):
      MoveFolderCard(folder: f, folders: lib.folders, onClose: { close() }) { target in
        close()
        moveFolder(f, to: target)
      }
    case .deleteFolder(let f):
      ConfirmCard(
        title: L("delete_the_n_folder", f.name),
        message: L("folder_goes_with_everything_in_it", trashDays),
        confirm: L("delete_folder"), destructive: true, onClose: { close() }
      ) {
        close()
        vanishFolder(f)
      }
    }
  }

  /// The folder tiles on screen (in a folder, or All folders), which can be picked like notebooks.
  private var tileFolders: [Folder] {
    guard lib.search.isEmpty else { return [] }
    if lib.shelf == .allFolders { return lib.folders.filter { $0.parentId == nil } }
    guard let open = lib.openFolder else { return [] }
    return lib.folders.filter { $0.parentId == open.id }
  }

  /// Everything that can be picked here: the notebooks shown and the folder tiles ("folder:" + id).
  private var everything: Set<String> { Set(lib.shown.map(\.id)).union(tileFolders.map { "folder:" + $0.id }) }

  /// Moves a folder: out of the folder on screen (or out of the top level, in All folders) its tile
  /// puffs away (it stays in the sidebar's tree); where it went, it arrives on a puff.
  private func moveFolder(_ f: Folder, to target: String?, at index: Int? = nil, carried: Bool = false) {
    if f.parentId == target {
      // Only its place among the folders beside it: the tiles glide there.
      if let index { withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { lib.moveFolder(f.id, to: target, at: index) } }
      return
    }
    // Carried into the folder on screen (from the side menu), it's already in sight: it glides from
    // where it was let go into its place, and the others make way.
    let intoScreen: Bool
    if case .folder(let here) = lib.shelf { intoScreen = target == here } else { intoScreen = lib.shelf == .allFolders && target == nil }
    if carried && intoScreen {
      landing = (f.id, carry.landedAt)
      withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { lib.moveFolder(f.id, to: target, at: index) }
      return
    }
    // Moved to the top level, it arrives on a puff in All folders.
    arrived[f.id] = target ?? Self.allFoldersKey
    let leaves: Bool
    if case .folder(let here) = lib.shelf { leaves = f.parentId == here && target != here } else { leaves = lib.shelf == .allFolders && f.parentId == nil && target != nil }
    if leaves {
      vanish(f.id, gridOnly: true) { lib.moveFolder(f.id, to: target, at: index) }
    } else {
      lib.moveFolder(f.id, to: target, at: index)
    }
  }

  /// Moved out of the folder on screen, a notebook puffs away; under All notebooks and Starred it stays.
  private func move(_ id: String, to folder: String?) {
    if let folder { arrived[id] = folder }
    if case .folder(let here) = lib.shelf, folder != here {
      vanish(id, gridOnly: true) { lib.move(id, to: folder) }
    } else {
      lib.move(id, to: folder)
    }
  }

  /// A catch-up brought in what another device changed: say so ("Up to date with iCloud: 2 updated,
  /// 1 deleted"), and puff away what it deleted (Android's `broughtFromDrive`).
  private func synced(_ news: MergeResult, _ key: String) {
    let deleted = news.trashed.count + news.removedFolders.count
    let parts = [
      news.updated > 0 ? L("sync_n_updated", news.updated) : nil,
      deleted > 0 ? L("sync_n_deleted", deleted) : nil,
      news.restored.count > 0 ? L("sync_n_brought_back", news.restored.count) : nil,
      news.foldersChanged.count > 0 ? L("sync_n_folders_changed", news.foldersChanged.count) : nil,
    ].compactMap { $0 }
    if !parts.isEmpty { adding.say(L(key, parts.joined(separator: ", "))) }
    // What left the shelf on screen (deleted, moved away, brought back) puffs away where it was.
    for id in lib.lingering where !vanishing.contains(id) { vanish(id) { lib.letGo(id) } }
  }

  /// Plays [id]'s puff of mist, then does [then] once it has gone (Android's `vanish`).
  private func vanish(_ id: String, gridOnly: Bool = false, then: @escaping () -> Void) {
    if gridOnly { leavingGrid.insert(id) } else { vanishing.insert(id) }
    DispatchQueue.main.asyncAfter(deadline: .now() + PuffTiming.leave) {
      withAnimation(.spring(response: 0.36, dampingFraction: 0.9)) { then() }
      vanishing.remove(id)
      leavingGrid.remove(id)
    }
  }

  /// A folder goes with everything in it, all in one puff.
  private func vanishFolder(_ f: Folder) {
    // The folder's highlight goes to where she'll be (its parent, or All notebooks) as it puffs
    // away, instead of staying on the puff in the folder's colour and catching up after it.
    lib.leaveFolder(f.id)
    let inside = FolderTree.descendants(of: f.id, in: lib.folders)
    for id in inside { vanish(id) {} }
    for n in lib.notebooks where n.folderId.map({ $0 == f.id || inside.contains($0) }) == true { vanish(n.id) {} }
    vanish(f.id) { lib.deleteFolder(f.id) }
  }

  /// Opening the folder something was moved to, it arrives there on a puff of mist (as on Android).
  private func arrives(_ id: String) -> Bool {
    // Another device's changes brought it onto this shelf just now.
    if lib.arrivedBySync(id) { return true }
    if case .folder(let here) = lib.shelf { return arrived[id] == here }
    if lib.shelf == .allFolders { return arrived[id] == Self.allFoldersKey }
    return false
  }

  /// Where a folder moved to the top level arrives (All folders).
  private static let allFoldersKey = "all-folders"

  /// One new folder is one she just made (not the list loading in): it arrives on a puff.
  private func noteNewFolder(_ ids: Set<String>) {
    if let old = knownFolders {
      let new = ids.subtracting(old)
      if new.count == 1 {
        fresh = new
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { if fresh == new { fresh = [] } }
      }
    }
    knownFolders = ids
  }

  /// The first open with nothing in it (a new device, or installed again) offers to bring notebooks
  /// back from a backup (once; Backups has it after that), then the tour (once), as Android does.
  private func welcome() {
    // UI tests see it only when they ask (`-welcome`).
    if ProcessInfo.processInfo.arguments.contains("-welcome") { return show(.welcome) }
    if ProcessInfo.processInfo.arguments.contains("-hello") { return show(.hello) }
    if ProcessInfo.processInfo.arguments.contains("-whatsNew") {
      PenStore.resetForTests()
      return show(.whatsNew)
    }
    // A restore that takes its time (`-slowRestore`), to look at how it shows.
    if ProcessInfo.processInfo.arguments.contains("-uitest"), ProcessInfo.processInfo.arguments.contains("-slowRestore") {
      BackupJobs.shared.run(.icloud, L("restoring"), restoring: true) {
        for i in 0..<15 {
          BackupJobs.shared.progress(i, of: 15)
          try? await Task.sleep(for: .seconds(4))
        }
        return .init(words: L("everything_in_the_backup_was_already"))
      }
    }
    if crashReport != nil { Moments.shared.quiet = true }
    guard !ProcessInfo.processInfo.arguments.contains("-uitest") else { return }
    if lib.notebooks.isEmpty && lib.trash.isEmpty {
      if SeenTips.add(Self.welcomeRestore) {
        show(.welcome)
      } else if !tourSeen {
        tourSeen = true
        show(.tour)
      }
      WhatsNew.seen()
    } else if WhatsNew.due, crashReport == nil {
      // A moment after the library is there; not over anything else, or a notebook opened meanwhile (next time then).
      Task {
        try? await Task.sleep(for: .seconds(0.8))
        guard dialog == nil, !Moments.shared.inNotebook else { return }
        WhatsNew.seen()
        show(.whatsNew)
      }
    }
    checkNudge()
  }

  /// Android's `WELCOME_RESTORE` tip id.
  private static let welcomeRestore = "welcome-restore"

  /// The backup banner shows while nothing is backed up, there are notebooks, and she hasn't closed it.
  private func checkNudge() {
    let want = !ProcessInfo.processInfo.arguments.contains("-uitest") && !CloudBackup.anyOn && !lib.notebooks.isEmpty
      && !SeenTips.has(BackupBanner.seenId)
    if want && !nudge { withAnimation(.easeOut(duration: 0.22)) { nudge = true } }
    // Backed up some way meanwhile (Drive, a backup file): it goes.
    if !want && nudge { withAnimation(.easeOut(duration: 0.2)) { nudge = false } }
  }

  // MARK: The + card

  @ViewBuilder private func addLayer(_ anchor: Anchor<CGRect>?) -> some View {
    let rtl = direction == .rightToLeft
    GeometryReader { g in
      let b = anchor.map { g[$0] } ?? .zero
      let width = min(330, g.size.width - 16)
      let x = min(max(rtl ? b.minX : b.maxX - width, 8), max(g.size.width - width - 8, 8))
      ZStack(alignment: .topLeading) {
        if addCardOpen {
          Color.clear.contentShape(Rectangle())
            .onTapGesture { withAnimation(Ease.outStrong(duration: 0.24)) { addCardOpen = false } }
            .accessibilityHidden(true)
        }
        if addCardOpen, anchor != nil {
          AddCard(choices: AddChoice.allCases.filter { $0 != .camera || CameraScreen.available || ProcessInfo.processInfo.arguments.contains("-cameraPicture") }) { pickAdd($0) }
            .frame(width: width)
            .environment(\.layoutDirection, direction)
            .transition(
              .asymmetric(
                insertion: .scale(scale: 0.9, anchor: rtl ? .topLeading : .topTrailing).combined(with: .opacity),
                removal: .scale(scale: 0.95, anchor: rtl ? .topLeading : .topTrailing).combined(with: .opacity).animation(.easeOut(duration: 0.13))))
            .offset(x: x, y: b.maxY + 8)
        }
      }
      .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
    }
    .environment(\.layoutDirection, .leftToRight)
  }

  private func pickAdd(_ choice: AddChoice) {
    withAnimation(Ease.outStrong(duration: 0.24)) { addCardOpen = false }
    switch choice {
    case .notebook: show(.newNotebook)
    case .file: importing = true
    case .camera: camera = true
    case .photo: pickingPhotos = true
    }
  }

  // MARK: The screen

  private func sidebar(phone: Bool) -> some View {
    Sidebar(
      onNewFolder: { parent in
        closeDrawer(phone)
        show(.newFolder(parent: parent))
      },
      onEditFolder: { show(.editFolder($0)) },
      onMoveFolder: { show(.moveFolder($0)) },
      onDeleteFolder: { show(.deleteFolder($0)) },
      onPicked: { closeDrawer(phone) },
      onBackups: { show(.backups) }, onSettings: { show(.settings) },
      vanishing: vanishing, fresh: fresh, collapsed: $collapsed)
  }

  private func openDrawer() {
    // Put on the screen first, off its side: it glides in once it's built, or building it would take
    // the glide's first frames.
    drawerIn = true
    moveDrawer(open: true)
  }

  private func closeDrawer(_ phone: Bool) {
    guard phone else { return }
    // The folder picked is laid out first, for the same reason.
    moveDrawer(open: false)
  }

  private func moveDrawer(open: Bool) {
    drawerMove += 1
    let move = drawerMove
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
      guard move == drawerMove else { return }
      withAnimation(Ease.glide(duration: open ? 0.42 : 0.36)) { drawer = open }
      guard !open else { return }
      // Slid away, it's taken off the screen (VoiceOver still found it there).
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.6 * Ease.slow) { if move == drawerMove { drawerIn = false } }
    }
  }

  private static let listTop = "list-top"
  private static let listActions = "list-actions"

  @ViewBuilder private func main(width: CGFloat, phone: Bool, short: Bool, insets: EdgeInsets) -> some View {
    let side: CGFloat = phone ? 16 : 36
    VStack(alignment: .leading, spacing: 0) {
      // On a short screen (a phone on its side) the heading scrolls away with the notebooks.
      if !short { top(width: width, phone: phone, short: false) }
      ScrollViewReader { list in
        ScrollView {
          VStack(spacing: 0) {
            Color.clear.frame(height: 0).id(Self.listTop)
            if short {
              top(width: width, phone: phone, short: true).frame(maxWidth: .infinity, alignment: .leading)
                .background(alignment: .topLeading) {
                  if !minimal {
                    SkyClouds(width: width + insets.leading + insets.trailing, clearOfMenu: phone)
                      .offset(x: -(side + insets.leading), y: -insets.top)
                  }
                }
            }
            content(phone: phone).padding(.bottom, 40)
              .holdsCards(
                holdSpots, allowed: { shownNow($0) }, carry: carry,
                // Carried on from a hold: not while picking or in Recently deleted.
                carries: { key in
                  guard picked == nil, lib.shelf != .trash, let id = key.base as? String else { return nil }
                  return id.hasPrefix("folder:") ? .folder(String(id.dropFirst("folder:".count))) : .notebook(id)
                },
                drops: { key in
                  guard let id = key.base as? String, id.hasPrefix("folder:") else { return nil }
                  return .folder(String(id.dropFirst("folder:".count)))
                },
                // A folder carried to a tile's side goes beside it.
                edges: .tile,
                onCarry: {
                  holding = nil
                  holdingFolder = nil
                }
              ) { held($0) }
            // Room to scroll the + to the top even when the list is short (below).
            if short && addCardOpen { Color.clear.frame(height: 420) }
          }
        }
        // A phone on its side: + scrolls its row to the top, so the whole add card shows under it.
        .onChange(of: addCardOpen) { _, open in
          guard short, open else { return }
          DispatchQueue.main.async { withAnimation(Ease.outStrong(duration: 0.3)) { list.scrollTo(Self.listActions, anchor: .top) } }
        }
        // Another shelf starts from its top. The list kept how far the last one was scrolled, so a
        // short one (Recently deleted with two notebooks) opened scrolled past its end: nothing showed.
        .onChange(of: lib.shelf) { _, _ in list.scrollTo(Self.listTop, anchor: .top) }
      }
      .scrollIndicators(.hidden)
      // Cut along the top only, as Compose's grid is: cards slide under the ruler, not over the
      // heading, while their shadows keep room at the sides and the list runs on under the home bar.
      .scrollClipDisabled()
      .mask(Rectangle().padding(.horizontal, short ? -400 : -48).padding(.bottom, -200))
    }
    .padding(.horizontal, side)
  }

  @ViewBuilder private func top(width: CGFloat, phone: Bool, short: Bool) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      if phone {
        Spacer().frame(height: minimal || short ? 8 : 64)
        Button { openDrawer() } label: {
          Image(systemName: "line.3.horizontal").font(.system(size: 20)).foregroundStyle(c.ink)
            .frame(width: 44, height: 44)
            .glassOr(glass, in: Circle(), tint: GlassFrost.bar(c), interactive: true) { RoundedRectangle(cornerRadius: 14).fill(c.surface.opacity(0.7)) }
        }
        .accessibilityLabel(L("folders"))
        .accessibilityIdentifier("drawer")
        Spacer().frame(height: 12)
      } else {
        Spacer().frame(height: minimal ? 36 : 112)
      }
      // Narrow, there isn't room for all of it on one line: the search and buttons go underneath.
      if phone || width < 732 {
        heading(phone: phone, counts: true)
        Spacer().frame(height: 16)
        actions(searchWidth: nil, phone: phone, short: short).id(Self.listActions)
      } else {
        HStack(alignment: .bottom, spacing: 0) {
          heading(phone: false, counts: false).frame(maxWidth: .infinity, alignment: .leading)
          // Offered its room first: picking, the count, Select all, the actions and Done stay on
          // one line beside the heading instead of dropping the count onto a line above.
          actions(searchWidth: 240, phone: false).layoutPriority(1)
        }
      }
      if let report = crashReport {
        Spacer().frame(height: 16)
        CrashBanner(
          note: pdfNote,
          onSend: {
            CrashReportSender.send(report)
            CrashLog.shared.dismiss()
            PdfGuard.forget()
            withAnimation(.easeOut(duration: 0.2)) { crashReport = nil }
          },
          onDismiss: {
            CrashLog.shared.dismiss()
            PdfGuard.forget()
            withAnimation(.easeOut(duration: 0.2)) { crashReport = nil }
          }
        )
        .task { pdfNote = unreadablePdfNote() }
      }
      // Nothing backed up yet: a nudge to Backups (Android's `BackupBanner`).
      if nudge && lib.shelf != .trash && picked == nil {
        BackupBanner(
          phone: phone,
          onOpen: { show(.backups) },
          onClose: {
            _ = SeenTips.add(BackupBanner.seenId)
            withAnimation(.easeOut(duration: 0.2)) { nudge = false }
          }
        )
        .padding(.top, 16)
        .transition(.opacity.combined(with: .move(edge: .top)))
      }
      Spacer().frame(height: 18)
      RulerDivider()
      Spacer().frame(height: 22)
    }
    // The heading keeps its height (a short screen squeezed it, and its words shrank with it).
    .fixedSize(horizontal: false, vertical: true)
  }

  /// [counts]: the search and buttons are underneath, so how many are picked goes here, by the date.
  private func heading(phone: Bool, counts: Bool) -> some View {
    let picking = picked != nil
    return VStack(alignment: .leading, spacing: 0) {
      if lib.shelf != .trash {
        GreetingLine()
        Spacer().frame(height: 2)
      }
      // Inside a folder within a folder: the way back up, one tap per level.
      let path = Array(FolderTree.path(to: lib.openFolder?.id, in: lib.folders).dropLast())
      if !path.isEmpty {
        Breadcrumb(path: path) { id in lib.go(id.map(Shelf.folder) ?? .all) }
        Spacer().frame(height: 4)
      }
      Text(headingText).modifier(HeadingSize(size: phone && picking ? 34 : 52)).foregroundStyle(c.ink)
        .lineLimit(1).minimumScaleFactor(0.62)
        .animation(Ease.outStrong(duration: 0.26), value: picking)
      Spacer().frame(height: 6)
      ZStack(alignment: .leading) {
        if counts, let n = picked?.count {
          (Text(pickedCount(n)).font(TaliType.labelLarge).foregroundStyle(c.ink) + Text("  ·  " + today).font(TaliType.bodyLarge).foregroundStyle(c.inkMuted))
            .lineLimit(1)
            .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.06)), removal: .opacity.animation(.easeOut(duration: 0.12))))
            .accessibilityIdentifier("picked-count")
        } else {
          Text(countLine).font(TaliType.bodyLarge).foregroundStyle(c.inkMuted).lineLimit(2)
            .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.06)), removal: .opacity.animation(.easeOut(duration: 0.12))))
        }
      }
      .animation(Ease.outStrong(duration: 0.22), value: picking)
    }
  }

  private var headingText: String {
    switch lib.shelf {
    case .all: return L("all_notebooks")
    case .starred: return L("starred_notebooks")
    case .trash: return L("recently_deleted")
    case .folder(let id): return lib.folder(id)?.name ?? L("all_notebooks")
    case .allFolders: return L("all_folders")
    }
  }

  private var today: String { Date().formatted(Date.FormatStyle().weekday(.wide).day().month(.wide).locale(appLocale)) }

  /// "4 notebooks · Monday, 9 November" (or how long Recently deleted keeps things).
  private var countLine: String {
    if lib.shelf == .trash { return L("notebooks_stay_here_for_n_days", trashDays) }
    if lib.shelf == .allFolders {
      let main = lib.folders.filter { $0.parentId == nil }.count
      return L("n_n_2", main == 1 ? L("one_folder_count") : L("n_folders_count", main), today)
    }
    let count: Int
    var inside = 0
    switch lib.shelf {
    case .all: count = lib.notebooks.count
    case .starred: count = lib.notebooks.filter { lib.starred.contains($0.id) }.count
    case .folder(let id):
      count = lib.count(in: id)
      inside = lib.folders.filter { $0.parentId == id }.count
    case .trash, .allFolders: count = 0
    }
    var counts = count == 1 ? L("t_1_notebook") : L("n_notebooks", count)
    if inside == 1 { counts += L("t_1_folder") } else if inside > 1 { counts += L("n_folders", inside) }
    return L("n_n_2", counts, today)
  }

  @ViewBuilder private func actions(searchWidth: CGFloat?, phone: Bool, short: Bool = false) -> some View {
    @Bindable var lib = lib
    ZStack {
      if let chosen = picked {
        PickBar(
          count: chosen.count, phone: phone, short: short, showCount: searchWidth != nil, allPicked: !everything.isEmpty && everything.isSubset(of: chosen), folders: lib.folders,
          canDuplicate: chosen.contains { !$0.hasPrefix("folder:") },
          onAll: { picked = everything.isSubset(of: chosen) ? [] : everything },
          onMove: { folder in
            for id in chosen where !id.hasPrefix("folder:") { move(id, to: folder) }
            // A folder can't go into itself or a folder inside it: those stay where they are.
            for key in chosen where key.hasPrefix("folder:") {
              guard let f = lib.folder(String(key.dropFirst("folder:".count))) else { continue }
              if let folder, folder == f.id || FolderTree.descendants(of: f.id, in: lib.folders).contains(folder) { continue }
              moveFolder(f, to: folder)
            }
            picked = nil
          },
          onDuplicate: {
            for id in chosen where !id.hasPrefix("folder:") { lib.duplicate(id) }
            picked = nil
          },
          onDelete: { show(.deletePicked(chosen)) },
          onDone: { picked = nil }
        )
        .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 10)).animation(Ease.outStrong(duration: 0.22).delay(0.06)), removal: .opacity.animation(.easeOut(duration: 0.12))))
      } else {
        HStack(spacing: 0) {
          SearchField(text: $lib.search).frame(width: searchWidth).frame(maxWidth: searchWidth == nil ? .infinity : nil)
          if lib.shelf != .trash {
            Spacer().frame(width: 8)
            SortButton()
          }
          Spacer().frame(width: 12)
          if lib.shelf == .trash {
            Button(L("empty")) { show(.emptyTrash) }.buttonStyle(QuietButtonStyle(warning: true)).accessibilityIdentifier("empty-trash")
          } else {
            if !lib.shown.isEmpty || !tileFolders.isEmpty {
              Button(L("select")) { picked = [] }.buttonStyle(QuietButtonStyle()).accessibilityIdentifier("select")
              Spacer().frame(width: 8)
            }
            AddButton(open: $addCardOpen)
          }
        }
        .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 10)).animation(Ease.outStrong(duration: 0.22).delay(0.06)), removal: .opacity.animation(.easeOut(duration: 0.12))))
      }
    }
    .animation(Ease.outStrong(duration: 0.22), value: picked == nil)
  }

  @ViewBuilder private func content(phone: Bool) -> some View {
    let items = lib.shown
    let open = lib.openFolder
    let allFolders = lib.shelf == .allFolders
    // A folder carried along the tiles takes its new place live, the others making way.
    let subfolders: [Folder] = (open == nil && !allFolders) || !lib.search.isEmpty ? [] : carry.shown(lib.folders).filter { $0.parentId == open?.id }
    if lib.notebooks.isEmpty && lib.shelf != .trash && lib.folders.isEmpty {
      EmptyLibrary { show(.newNotebook) }
    } else if items.isEmpty && !lib.search.isEmpty {
      Text(L("no_notebooks_match_n", lib.search)).font(TaliType.bodyLarge).foregroundStyle(c.inkMuted)
    } else if items.isEmpty && lib.shelf == .starred {
      EmptyStarred()
    } else if items.isEmpty && subfolders.isEmpty && !allFolders, let open {
      EmptyFolder(onCreate: { show(.newNotebook) }, onNewFolder: { show(.newFolder(parent: open.id)) })
    } else if items.isEmpty && subfolders.isEmpty && !allFolders {
      EmptyLibrary { show(.newNotebook) }
    } else {
      let columns = [GridItem(.adaptive(minimum: phone ? 150 : 210), spacing: 24, alignment: .top)]
      LazyVGrid(columns: columns, alignment: .leading, spacing: 28) {
        if open != nil || allFolders, lib.search.isEmpty {
          Section {
            ForEach(subfolders) { f in
              let key = "folder:" + f.id
              FolderTile(
                folder: f, count: lib.count(in: f.id), inner: lib.folders.filter { $0.parentId == f.id }.count,
                picked: picked?.contains(key) == true)
                .onTapGesture {
                  if HoldTracker.takeHold() { return }
                  if let chosen = picked { togglePick(key, in: chosen) } else { lib.go(.folder(f.id)) }
                }
                // Its menu as a notebook's: the tile is marked as picked where it is while its menu
                // is open (no lift, no dimming), and moved on it's carried. The hold is the list's own.
                .modifier(HeldLook(held: holdingFolder == f.id, carried: carry.item == .folder(f.id), target: carry.over == .folder(f.id)))
                .holdSpot("folder:" + f.id, in: holdSpots)
                .popover(isPresented: Binding(get: { holdingFolder == f.id }, set: { if !$0, holdingFolder == f.id { holdingFolder = nil } })) {
                  HoldMenu { folderMenu(f) } side: { folderMenu(f, side: true) }.environment(\.tali, c)
                }
                .puffBox(leaving: vanishing.contains(f.id) || leavingGrid.contains(f.id), appearing: fresh.contains(f.id), arriving: arrives(f.id))
                .landsFrom(landing?.id == f.id ? landing?.at : nil) { if landing?.id == f.id { landing = nil } }
            }
            NewFolderTile { show(.newFolder(parent: open?.id)) }
          } header: {
            SectionLabel(text: L("folders"))
          }
        }
        if !items.isEmpty {
          Section {
            ForEach(items) { n in
              NotebookCard(
                notebook: n, starred: lib.starred.contains(n.id), inTrash: lib.shelf == .trash, picking: picked != nil,
                picked: picked?.contains(n.id) == true, held: holding == n.id
              )
              .onTapGesture {
                // The finger lifting after a hold isn't a tap: it opened the notebook.
                if HoldTracker.takeHold() { return }
                if let chosen = picked {
                  togglePick(n.id, in: chosen)
                } else if lib.shelf == .trash {
                  show(.trash(n))
                } else {
                  onOpen(n)
                }
              }
              // Held (the list's own hold, `held`): its cover is ringed where it is while its menu
              // is open (`NotebookCard.held`), and it fades while a copy of it is carried.
              .modifier(HeldLook(held: false, carried: carry.item == .notebook(n.id)))
              .holdSpot(n.id, in: holdSpots)
              .popover(isPresented: holdBinding(n.id)) {
                HoldMenu { menu(for: n) } side: { menuSide(for: n) }.environment(\.tali, c)
              }
              .puffBox(leaving: vanishing.contains(n.id) || leavingGrid.contains(n.id), arriving: arrives(n.id))
            }
          } header: {
            SectionLabel(text: sectionTitle)
          }
        }
      }
      // Folders making way for a carried one glide.
      .animation(.spring(response: 0.3, dampingFraction: 0.85), value: carry.shuffle)
    }
  }

  /// A card held in the list: a folder tile opens its menu; a notebook is picked while picking,
  /// opened in Recently deleted, and otherwise opens its menu.
  /// Whether [key] is a card the grid shows now (a notebook, or a folder tile as "folder:id").
  private func shownNow(_ key: AnyHashable) -> Bool {
    guard let id = key.base as? String else { return false }
    if id.hasPrefix("folder:") {
      let fid = String(id.dropFirst("folder:".count))
      let open = lib.openFolder
      let allFolders = lib.shelf == .allFolders
      guard (open != nil || allFolders), lib.search.isEmpty else { return false }
      return lib.folders.contains { $0.id == fid && $0.parentId == open?.id }
    }
    return lib.shown.contains { $0.id == id }
  }

  private func held(_ key: AnyHashable) {
    guard let id = key.base as? String else { return }
    if id.hasPrefix("folder:") {
      // While picking, a hold picks it as a tap does.
      if let chosen = picked { togglePick(id, in: chosen) } else { holdingFolder = String(id.dropFirst("folder:".count)) }
      return
    }
    guard let n = lib.shown.first(where: { $0.id == id }) else { return }
    if let chosen = picked {
      togglePick(n.id, in: chosen)
    } else if lib.shelf == .trash {
      show(.trash(n))
    } else {
      holding = n.id
    }
  }

  /// Ticks or unticks a notebook; unticking the last one ends picking, as on Android.
  private func togglePick(_ id: String, in chosen: Set<String>) {
    var next = chosen
    if next.contains(id) { next.remove(id) } else { next.insert(id) }
    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) { picked = next.isEmpty ? nil : next }
  }

  private var sectionTitle: String {
    switch lib.shelf {
    case .trash: return L("tap_a_notebook_to_bring_it")
    case .folder: return L("notebooks")
    default:
      if lib.sort == .EDITED && !lib.sortReversed { return L("recent") }
      if lib.sort == .OPENED && !lib.sortReversed { return L("recently_opened") }
      return L("notebooks")
    }
  }

  /// A notebook's hold menu, in Android's order.
  private func holdBinding(_ id: String) -> Binding<Bool> {
    Binding(get: { holding == id }, set: { if !$0, holding == id { holding = nil; menuClosed() } })
  }

  /// A hold menu closing forgets that it was showing the folders (the next one opens on its actions).
  private func menuClosed() {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { if holding == nil { movingFrom = nil } }
  }

  /// Closes the hold menu, then does [action] once it has gone (a card or dialog opened from it comes after).
  private func fromMenu(_ action: @escaping () -> Void) {
    holding = nil
    menuClosed()
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: action)
  }

  /// A folder tile's hold menu (the same as its menu in the sidebar).
  @ViewBuilder private func folderMenu(_ f: Folder, side: Bool = false) -> some View {
    FolderHoldMenu(
      part: side ? .side : .actions,
      folder: f, onNewFolder: { fromFolderMenu { show(.newFolder(parent: f.id)) } }, onEdit: { fromFolderMenu { show(.editFolder(f)) } },
      onMove: { fromFolderMenu { show(.moveFolder(f)) } }, onDelete: { fromFolderMenu { show(.deleteFolder(f)) } },
      onSelect: { fromFolderMenu { withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) { picked = ["folder:" + f.id] } } })
  }

  private func fromFolderMenu(_ action: @escaping () -> Void) {
    holdingFolder = nil
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: action)
  }

  @ViewBuilder private func menu(for n: NotebookMeta) -> some View {
    if movingFrom == n.id {
      // Move to folder opens the folders in the same card (Android's), not the system's menu.
      FolderPickList(folders: lib.folders, here: n.folderId) { target in fromMenu { move(n.id, to: target) } }
    } else {
      notebookMenu(n)
    }
  }

  @ViewBuilder private func notebookMenu(_ n: NotebookMeta) -> some View {
    let starred = lib.starred.contains(n.id)
    HoldMenuRow(icon: "checkmark.circle", label: L("select")) { fromMenu { withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) { picked = [n.id] } } }
    HoldMenuRow(icon: starred ? "star.fill" : "star", label: L(starred ? "remove_star" : "star")) { fromMenu { lib.toggleStar(n.id) } }
    // Only buttons (the owner, 6 Dec 2026): name and cover colour are one *Edit* card.
    HoldMenuRow(icon: "pencil", label: L("edit")) { fromMenu { show(.edit(n)) } }.accessibilityIdentifier("menu-edit")
  }

  /// The rest of the rows: under the first ones, or beside them where the screen is short.
  @ViewBuilder private func menuSide(for n: NotebookMeta) -> some View {
    if movingFrom != n.id {
      HoldMenuRow(icon: "doc.on.doc", label: L("duplicate")) { fromMenu { lib.duplicate(n.id) } }
      HoldMenuRow(icon: "folder", label: L("move_to_folder")) { withAnimation(.easeOut(duration: 0.16)) { movingFrom = n.id } }
      .accessibilityLabel(L("move_to_folder"))
      Divider().overlay(c.line).padding(.vertical, 4)
      HoldMenuRow(icon: "trash", label: L("delete"), warning: true) { fromMenu { show(.delete(n)) } }
    }
  }

  /// Glides in from the left side (the right one in Hebrew and Arabic) and out again. Laid out left to right, so the slide has one direction to work out.
  private var drawerLayer: some View {
    let rtl = direction == .rightToLeft
    return ZStack(alignment: rtl ? .topTrailing : .topLeading) {
      c.scrim.ignoresSafeArea()
        .onTapGesture { closeDrawer(true) }
        .opacity(drawer ? 1 : 0)
      sidebar(phone: true)
        .frame(width: 268)
        .frame(maxHeight: .infinity)
        .background {
          if glass && GlassLook.available {
            Color.clear.taliGlass(in: UnevenRoundedRectangle(bottomTrailingRadius: 30, topTrailingRadius: 30, style: .continuous), tint: GlassFrost.card(c))
              .ignoresSafeArea()
          } else {
            UnevenRoundedRectangle(bottomTrailingRadius: 24, topTrailingRadius: 24)
              .fill(LinearGradient(colors: [c.background, c.sidebarEnd], startPoint: .top, endPoint: .bottom)).ignoresSafeArea()
          }
        }
        .environment(\.layoutDirection, direction)
        .geometryGroup()
        .offset(x: drawer ? 0 : (rtl ? 300 : -300))
    }
    .environment(\.layoutDirection, .leftToRight)
    .allowsHitTesting(drawer)
  }
}

/// "No folder", then every folder in tree order, in a hold menu (Android's move list).
/// Where to move something, in the app's own card (Android's move drop-down, not the system's
/// menu): No folder, then every folder in its own colour, nested under its parent; the one it's in
/// says "here" and can't be picked.
struct FolderPickList: View {
  var folders: [Folder]
  var here: String?
  var onMove: (String?) -> Void
  @Environment(\.tali) private var c

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(L("move_to").uppercased()).font(TaliType.labelSmall).tracking(0.66).foregroundStyle(c.inkFaint)
        .padding(.horizontal, 8).padding(.top, 4).padding(.bottom, 6)
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          row(icon: { Image(systemName: "book.pages").font(.system(size: 16)).foregroundStyle(c.inkMuted) }, label: L("no_folder"), current: false) { onMove(nil) }
          ForEach(FolderTree.ordered(folders), id: \.folder.id) { f, depth in
            let current = f.id == here
            row(icon: { FolderGlyph(open: false).fill(Color(argb: f.color), style: FillStyle(eoFill: true)).frame(width: 18, height: 18) },
                label: current ? L("n_here", f.name) : f.name, current: current) { onMove(f.id) }
              .padding(.leading, CGFloat(depth) * 16)
          }
          if folders.isEmpty {
            Text(L("no_folders_yet_add_one_from")).font(TaliType.bodySmall).foregroundStyle(c.inkFaint).padding(8)
          }
        }
      }
      .frame(maxHeight: 420)
      .fixedSize(horizontal: false, vertical: true)
    }
  }

  private func row(icon: () -> some View, label: String, current: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 12) {
        icon().frame(width: 20)
        Text(label).font(TaliType.bodyMedium).foregroundStyle(current ? c.inkFaint : c.ink).lineLimit(1)
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 8).frame(minHeight: 42).contentShape(Rectangle())
    }
    .buttonStyle(HoldRowButtonStyle())
    .disabled(current)
    .accessibilityLabel(label)
  }
}

/// While picking: "N selected", Select all/none, then move, duplicate and delete together in one
/// frosted pill, and Done (Android's `PickBar`).
struct PickBar: View {
  @AppStorage(GlassLook.key) private var glass = true
  var count: Int
  var phone: Bool
  /// A phone on its side: the buttons sit together at the end instead of spreading over the width.
  var short = false
  /// How many are picked is here too when the bar is beside the heading; under it, it's by the date.
  var showCount: Bool
  var allPicked: Bool
  var folders: [Folder]
  /// Folders picked alone can't be duplicated.
  var canDuplicate = true
  var onAll: () -> Void
  var onMove: (String?) -> Void
  var onDuplicate: () -> Void
  var onDelete: () -> Void
  var onDone: () -> Void
  @Environment(\.tali) private var c
  @State private var moving = false

  var body: some View {
    // Always one line: where the words don't fit (a small phone in some languages), Select all is an icon.
    ViewThatFits(in: .horizontal) {
      line(words: true)
      line(words: false)
    }
    .frame(maxWidth: phone && short ? .infinity : nil, alignment: .trailing)
  }

  private func line(words: Bool) -> some View {
    HStack(spacing: 0) {
      if showCount {
        ZStack(alignment: .leading) {
          // As wide as two digits need, so the buttons beside it don't move as the count changes.
          Text(L("n_selected", 88)).hidden()
          Text(pickedCount(count)).foregroundStyle(c.ink)
        }
        .font(TaliType.labelLarge).lineLimit(1).fixedSize()
        Spacer().frame(width: 12)
      }
      if words {
        // As wide as the longer of its two words, so nothing moves when Select all turns into Select none.
        Button(action: onAll) {
          ZStack {
            Text(L("select_all")).hidden()
            Text(L("select_none")).hidden()
            Text(allPicked ? L("select_none") : L("select_all"))
          }
        }
        .buttonStyle(QuietButtonStyle(side: phone ? 12 : 18))
      } else {
        ToolIcon(system: allPicked ? "circle.dashed" : "checkmark.circle", label: allPicked ? L("select_none") : L("select_all"), action: onAll)
          .background(RoundedRectangle(cornerRadius: 14).fill(c.accentSoft))
      }
      gap
      HStack(spacing: 0) {
        Button { moving = true } label: {
          MaterialIconView(icon: .moveToFolder, color: count > 0 ? c.ink : c.inkFaint.opacity(0.5), size: 22).frame(width: phone ? 40 : 44, height: 44)
        }
        .buttonStyle(PressStyle(scale: 0.9))
        .disabled(count == 0)
        .accessibilityLabel(L("move_to_folder"))
        .popover(isPresented: $moving) {
          HoldMenu {
            FolderPickList(folders: folders, here: nil) { target in
              moving = false
              DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { onMove(target) }
            }
          }
          .environment(\.tali, c)
        }
        ToolIcon(material: .duplicate, label: L("duplicate"), enabled: count > 0 && canDuplicate, action: onDuplicate)
        ToolIcon(system: "trash", label: L("delete"), enabled: count > 0, action: onDelete).accessibilityIdentifier("pick-delete")
      }
      .environment(\.toolButtonSize, phone ? 40 : 44)
      .padding(.horizontal, 4)
      .frame(minHeight: 44)
      .glassOr(glass, in: Capsule(), tint: GlassFrost.bar(c)) { RoundedRectangle(cornerRadius: 16).fill(c.surface.opacity(0.72)) }
      gap
      Button(L("done"), action: onDone).buttonStyle(PrimaryButtonStyle(side: phone ? 16 : 20))
    }
  }

  /// On a phone held upright the bar spreads over the screen's width.
  @ViewBuilder private var gap: some View {
    if phone && !short { Spacer(minLength: 6) } else { Spacer().frame(width: 10) }
  }
}

/// "3 selected".
func pickedCount(_ n: Int) -> String { n == 1 ? L("t_1_selected") : L("n_selected", n) }

/// The library's big heading, at a size that can glide (smaller while picking on a phone).
private struct HeadingSize: ViewModifier, Animatable {
  var size: CGFloat
  nonisolated var animatableData: CGFloat {
    get { size }
    set { size = newValue }
  }
  func body(content: Content) -> some View {
    content.font(TaliFont.heading(size, .bold, opsz: 72)).tracking(-size * 0.02)
  }
}

/// "Good morning" in the accent colour, by the device's clock (no name: other people may use the app).
struct GreetingLine: View {
  @Environment(\.tali) private var c
  var body: some View {
    TimelineView(.periodic(from: .now, by: 30)) { ctx in
      Text(L(Greeting.forHour(Calendar.current.component(.hour, from: ctx.date)).rawValue))
        .font(TaliType.titleMedium).foregroundStyle(c.accent)
    }
  }
}

/// The search box: white with a hairline edge and 16 pt corners (no cloud), as on Android; clear
/// Liquid Glass in the Glass style.
struct SearchField: View {
  @Binding var text: String
  @Environment(\.tali) private var c
  var body: some View {
    HStack(spacing: 10) {
      Image(systemName: "magnifyingglass").font(.system(size: 17)).foregroundStyle(c.inkFaint)
      TextField("", text: $text, prompt: Text(L("search_notebooks")).foregroundStyle(c.inkFaint))
        .font(TaliType.bodyMedium).foregroundStyle(c.ink).tint(c.accent)
        .textInputAutocapitalization(.never).autocorrectionDisabled()
      if !text.isEmpty {
        Button { text = "" } label: { Image(systemName: "xmark").font(.system(size: 14, weight: .medium)).foregroundStyle(c.inkMuted) }
          .accessibilityLabel(L("clear_search"))
      }
    }
    .padding(.horizontal, 14)
    .frame(minHeight: 48)
    .glassField(fill: c.surface, corner: 16)
  }
}

/// Sort, beside the search box and shaped like it. Its choices are the app's own card (Android's
/// drop-down), not the system's menu: the one in use in the accent with its arrow and "tap again to
/// turn it"; it stays open, so she sees the list re-sort behind it and can turn it round.
struct SortButton: View {
  @Environment(Library.self) private var lib
  @Environment(\.tali) private var c
  @AppStorage(GlassLook.key) private var glass = true
  @State private var open = false

  var body: some View {
    Button { open = true } label: {
      Image(systemName: "line.3.horizontal.decrease").font(.system(size: 18)).foregroundStyle(c.inkMuted)
        .frame(width: 48, height: 48)
        .glassOr(glass, in: Circle(), tint: GlassFrost.bar(c), interactive: true) {
          RoundedRectangle(cornerRadius: 16).fill(c.surface).overlay(RoundedRectangle(cornerRadius: 16).stroke(c.line, lineWidth: 1))
        }
    }
    .buttonStyle(PressStyle(scale: glass && GlassLook.available ? 1 : 0.95))
    .accessibilityLabel(L("sort_notebooks"))
    .accessibilityIdentifier("sort")
    .popover(isPresented: $open) {
      HoldMenu {
        Text(L("sort_by").uppercased()).font(TaliType.labelSmall).tracking(0.66).foregroundStyle(c.inkFaint)
          .padding(.horizontal, 8).padding(.top, 4).padding(.bottom, 6)
        ForEach(LibrarySort.allCases, id: \.self) { s in
          let on = lib.sort == s
          Button {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.9)) {
              if on { lib.sortReversed.toggle() } else {
                lib.sort = s
                lib.sortReversed = false
              }
            }
          } label: {
            HStack(spacing: 12) {
              VStack(alignment: .leading, spacing: 1) {
                Text(label(s)).font(TaliType.bodyMedium).foregroundStyle(on ? c.accent : c.ink).lineLimit(1)
                if on { Text(L("n_tap_again_to_turn_it", way(s))).font(TaliType.bodySmall).foregroundStyle(c.inkFaint).lineLimit(1) }
              }
              Spacer(minLength: 0)
              if on { Image(systemName: lib.sortReversed ? "arrow.up" : "arrow.down").font(.system(size: 14, weight: .semibold)).foregroundStyle(c.accent) }
            }
            .padding(.horizontal, 8).frame(minHeight: 44).contentShape(Rectangle())
          }
          .buttonStyle(HoldRowButtonStyle())
          .accessibilityIdentifier("sort-\(s.rawValue)")
        }
      }
      .environment(\.tali, c)
    }
  }

  /// Which way round the sort in use goes, as its menu says it.
  private func way(_ s: LibrarySort) -> String {
    if s == .NAME { return lib.sortReversed ? L("z_to_a") : L("a_to_z") }
    return lib.sortReversed ? L("oldest_first") : L("newest_first")
  }

  private func label(_ s: LibrarySort) -> String {
    switch s {
    case .EDITED: return L("sort_edited")
    case .OPENED: return L("sort_opened")
    case .CREATED: return L("sort_created")
    case .NAME: return L("sort_name")
    }
  }
}

/// A ruler along the top of the notebooks (Android's `RulerDivider`): ticks, taller every fifth,
/// numbered every tenth.
struct RulerDivider: View {
  @Environment(\.tali) private var c
  var body: some View {
    Canvas { ctx, size in
      let step: CGFloat = 6.3 / 1.6
      let base = size.height - 0.5
      var line = Path()
      line.move(to: CGPoint(x: 0, y: base))
      line.addLine(to: CGPoint(x: size.width, y: base))
      ctx.stroke(line, with: .color(c.line), lineWidth: 1)
      var i = 0
      var x: CGFloat = 0
      while x <= size.width {
        let h: CGFloat = i % 10 == 0 ? 9 : (i % 5 == 0 ? 6 : 3.5)
        var t = Path()
        t.move(to: CGPoint(x: x, y: base))
        t.addLine(to: CGPoint(x: x, y: base - h))
        ctx.stroke(t, with: .color(i % 10 == 0 ? c.blue.opacity(0.55) : c.line), lineWidth: 1)
        if i % 10 == 0 && i > 0 {
          ctx.draw(Text("\(i / 10)").font(TaliFont.body(9, .semibold)).foregroundStyle(c.inkFaint), at: CGPoint(x: x + 3, y: 0), anchor: .topLeading)
        }
        i += 1
        x += step
      }
    }
    .frame(height: 22)
    .environment(\.layoutDirection, .leftToRight)
    .accessibilityHidden(true)
  }
}

/// A small upper-case label over a section.
struct SectionLabel: View {
  var text: String
  @Environment(\.tali) private var c
  var body: some View {
    Text(text.uppercased()).font(TaliType.labelSmall).tracking(0.66).foregroundStyle(c.inkFaint)
      .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// Nothing in the library yet (Android's `EmptyLibrary`): an empty engineering page between two
/// clouds, and New notebook.
struct EmptyLibrary: View {
  var onCreate: () -> Void
  @Environment(\.tali) private var c

  var body: some View {
    VStack(spacing: 0) {
      ZStack {
        RoundedRectangle(cornerRadius: 18).fill(LinearGradient(colors: [c.accentSoft, c.sky], startPoint: .topLeading, endPoint: .bottomTrailing))
          .opacity(c.isDark ? 0.15 : 1)
          .overlay(PaperPreview(style: .ENGINEERING, zoom: 1).padding(14))
          .frame(width: 200, height: 150)
          .clipShape(RoundedRectangle(cornerRadius: 18))
        DriftingCloud(width: 96, variant: 1, drift: 8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).offset(y: 6)
        DriftingCloud(width: 110, variant: 0, drift: 10, period: 12)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).offset(y: -4)
        Sparkle(size: 12, color: c.blue.opacity(0.6)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).offset(x: -30, y: 18)
      }
      .frame(width: 320, height: 190)
      Spacer().frame(height: 20)
      Text(L("start_your_first_notebook")).font(TaliType.headlineMedium).foregroundStyle(c.ink)
      Spacer().frame(height: 8)
      Text(L("a4_pages_that_keep_coming_as")).font(TaliType.bodyLarge).foregroundStyle(c.inkMuted)
      Spacer().frame(height: 24)
      Button(action: onCreate) { Label(L("new_notebook"), systemImage: "plus") }.buttonStyle(PrimaryButtonStyle()).accessibilityIdentifier("empty-new")
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: .infinity)
    .padding(.top, 50)
  }
}

/// Nothing starred yet (Android's `EmptyStarred`).
struct EmptyStarred: View {
  @Environment(\.tali) private var c

  var body: some View {
    VStack(spacing: 0) {
      ZStack {
        Image(systemName: "star").font(.system(size: 52)).foregroundStyle(starGold).frame(width: 64, height: 64).offset(y: 18)
        DriftingCloud(width: 72, variant: 2, drift: 6).offset(x: 34, y: -22)
      }
      Spacer().frame(height: 16)
      Text(L("no_starred_notebooks_yet")).font(TaliType.headlineMedium).foregroundStyle(c.ink)
      Spacer().frame(height: 8)
      Text(L("hold_a_notebook_and_choose_star")).font(TaliType.bodyLarge).foregroundStyle(c.inkMuted)
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: .infinity)
    .padding(.top, 60)
  }
}

/// An empty folder (Android's `EmptyFolder`): a folder inside, or a new notebook.
struct EmptyFolder: View {
  var onCreate: () -> Void
  var onNewFolder: () -> Void
  @Environment(\.tali) private var c

  var body: some View {
    VStack(spacing: 0) {
      ZStack {
        FolderGlyph(open: true).fill(c.blue.opacity(0.6), style: FillStyle(eoFill: true)).frame(width: 64, height: 64).offset(y: 18)
        DriftingCloud(width: 72, variant: 2, drift: 6).offset(x: 34, y: -22)
      }
      Spacer().frame(height: 16)
      Text(L("this_folder_is_empty")).font(TaliType.headlineMedium).foregroundStyle(c.ink)
      Spacer().frame(height: 8)
      Text(L("create_a_notebook_here_or_move")).font(TaliType.bodyLarge).foregroundStyle(c.inkMuted)
      Spacer().frame(height: 24)
      HStack(spacing: 10) {
        Button(L("folder_inside"), action: onNewFolder).buttonStyle(QuietButtonStyle()).accessibilityIdentifier("empty-folder-inside")
        Button(action: onCreate) { Label(L("new_notebook"), systemImage: "plus") }.buttonStyle(PrimaryButtonStyle())
      }
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: .infinity)
    .padding(.top, 60)
  }
}

/// A side-menu folder row being carried: the row as it looks there (glyph, name, count), on a card.
private struct CarriedFolderRow: View {
  var folder: Folder
  var count: Int
  @Environment(\.tali) private var c

  var body: some View {
    HStack(spacing: 0) {
      FolderGlyph(open: false).fill(Color(argb: folder.color), style: FillStyle(eoFill: true)).frame(width: 20, height: 20)
      Spacer().frame(width: 12)
      Text(folder.name).font(TaliType.titleSmall).foregroundStyle(c.ink).lineLimit(1)
      Spacer(minLength: 4)
      Text("\(count)").font(TaliType.labelMedium).foregroundStyle(c.inkFaint)
    }
    .padding(.horizontal, 12)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(c.surface))
    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(c.accent.opacity(0.35), lineWidth: 1))
  }
}
