import SwiftUI
import TaliCore

/// A notebook, laid out like Android's `NotebookScreen`: the canvas with its pages; at the top, back
/// and undo/redo on the left, the main toolbar in the middle (under them when narrow), the name and
/// the eye on the right; the active tool's panel hanging below; the page and zoom chips at the bottom.
struct NotebookView: View {
  var notebook: NotebookMeta
  var onBack: () -> Void
  /// Quick open: another notebook in place of this one (Back still goes to the library).
  var onSwitch: (NotebookMeta) -> Void

  init(notebook: NotebookMeta, onBack: @escaping () -> Void, onSwitch: @escaping (NotebookMeta) -> Void = { _ in }) {
    self.notebook = notebook
    self.onBack = onBack
    self.onSwitch = onSwitch
    _viewing = State(initialValue: notebook.draft || PhoneWriting.opensViewOnly(notebook.id, kind: notebook.kind))
    _draft = State(initialValue: notebook.draft)
    _title = State(initialValue: notebook.title)
    _paper = State(initialValue: notebook.paper)
    _customPaper = State(initialValue: notebook.customPaper)
    _dark = State(initialValue: notebook.dark)
    _endless = State(initialValue: notebook.pages == nil)
    // Known from the start: the page strip opens or stays closed by it.
    _pageCount = State(initialValue: max(notebook.pages ?? 1, 1))
  }
  @Environment(Library.self) private var lib
  @Environment(\.tali) private var c
  @Environment(\.colorScheme) private var scheme
  @State private var tool: Tool = .pen(PenStore.activePen)
  @State private var pens: [PenSlot] = PenStore.load()
  @State private var panel: PanelKind?
  /// What the Shapes tool draws (Android's `lastShape`), and the standard shape last chosen.
  @AppStorage(ShapeSettings.Key.lastShape) private var lastShape = ShapeKind.LINE.rawValue
  @State private var lastKind = ShapeChoice.kind(UserDefaults.standard.string(forKey: ShapeSettings.Key.lastShape) ?? "")
  @AppStorage(ShapeSettings.Key.customShapes) private var customShapesJSON = "[]"
  /// The pen last written with, which the Shapes tool can follow.
  @State private var lastPenId: String?
  @State private var browsingShapes = false
  /// The function being typed in its card.
  @State private var typingFunction: FunctionEdit?
  /// What's picked up, as the shape being named before it joins My shapes.
  @State private var savingShape: ShapeGeometry?
  /// The tool in use before this one, for Apple Pencil's double-tap to go back to.
  @State private var toolBefore: Tool?
  /// Switch back after erasing (the ⋯ menu, on an iPad), and what waits for her to be done.
  @AppStorage(SwitchBack.key) private var switchesBack = false
  @State private var switchBack = SwitchBack()
  @AppStorage("eraserPrecise") private var eraserPrecise = false
  @AppStorage("eraserSize") private var eraserSize: Double = 16
  @AppStorage("scribbleDelete") private var scribbleDelete = false
  @AppStorage("eraserFills") private var eraserFills = true
  @State private var eraserAffects = PenFilters.load("eraserAffects")
  @State private var canUndo = false
  @State private var canRedo = false
  @State private var pageCount = 1
  /// The page in view and the zoom: read only by the chips, the strip and the pages overview, so
  /// the screen isn't rebuilt every frame the page moves (`FrameMeter.cameraFix`).
  @State private var camera = CameraState()
  /// The side scroller along the right edge (Android's `SideScroller`).
  @State private var scroller = SideScrollerModel()
  /// With the fix off (to measure against): bumped every frame the page moves, rebuilding the screen as before.
  @State private var cameraTick = 0
  @State private var command: CanvasCommand?
  /// On a phone a notebook opens just for looking until Write is tapped (remembered per notebook, on this phone only).
  @State private var viewing: Bool
  /// Toolbars hidden with the eye (Android's focus mode).
  @State private var hidden = false
  /// Where each bar last sat, and the mist playing where they are or were.
  @State private var bars = BarFrames()
  /// The viewer's bar (just looking) and the page strip, apart from the toolbars: the eye's puff
  /// plays only where something is on screen.
  @State private var viewerBars = BarFrames()
  @State private var stripBar = BarFrames()
  @State private var puff: BarPuff?
  /// The notebook's name as shown (tapping the name pill renames it, as on Android).
  @State private var title: String
  @State private var renaming = false
  /// The notebook's paper and dark paper, changed from the ⋯ menu.
  @State private var paper: PaperStyle
  /// One of her own papers, drawn instead of [paper] while it exists.
  @State private var customPaper: String?
  @State private var paperCard: PaperCard?
  @State private var dark: Bool
  /// One endless page instead of A4 pages, switched from the ⋯ menu.
  @State private var endless: Bool
  @State private var moreOpen = false
  /// The viewer's ⋯ card (just looking).
  @State private var viewerMenuOpen = false
  /// What the lasso picked up (window coordinates), a held spot offering Paste, and a hint line.
  @State private var selection: SelectionInfo?
  /// Where it is on screen, watched by the menu alone (it changes every frame of a scroll or zoom).
  @StateObject private var selectionPlace = SelectionPlace()
  @State private var pasteOffer: CGPoint?
  /// The text box being typed in, for the small bar above it.
  @State private var textBar: TextBarInfo?
  /// The phone's tools are dropped down: they sit over the text box's bar until a tool is chosen.
  @State private var phoneToolsOpen = false
  /// Changes to fold the phone's tools away.
  @State private var foldPhoneTools = 0
  /// A picture just taken with the screenshot lasso, waiting to be saved, shared or copied.
  @State private var screenshot: URL?
  @AppStorage(LassoSettings.Key.free) private var lassoFree = false
  @AppStorage(LassoSettings.Key.rect) private var lassoRect = false
  @AppStorage(LassoSettings.Key.shot) private var lassoShot = false
  @State private var hint: String?
  @State private var hintTask: Task<Void, Never>?
  @State private var bridge = CanvasBridge()
  @State private var showPages = false
  /// From the page strip: the page to pick as the pages open, the one looked at closely, and the ones asked about.
  @State private var pickedPage: Int?
  @State private var peekPage: Int?
  @State private var clearingPage: Int?
  @State private var deletingPage: Int?
  @State private var exporting = false
  /// The pages picked to export (nil: all), and whether they're being picked.
  @State private var exportOnly: Set<Int>?
  @State private var choosingPages = false
  /// Insert's choice, being run (the photo picker, camera or file picker).
  @State private var inserting: InsertChoice?
  @State private var memos = MemoModel()
  @State private var crop = CropModel()
  /// Opened from another app and not saved yet: just for looking, with Save (Android's draft).
  @State private var draft: Bool
  @State private var savingDraft = false
  @State private var leavingDraft = false
  @Environment(\.scenePhase) private var scenePhase
  /// Draw with finger: -1 Auto, 0 off, 1 on (app-wide, as on Android).
  @AppStorage("fingerDraws") private var fingerDrawsRaw = -1
  @AppStorage("smartUndo") private var smartUndo = true
  /// Finger hold picks up objects (the ⋯ menu; off at first, app-wide, as on Android).
  @AppStorage("inkBetweenPages") private var between = false
  // On unless she turns it off (the owner, 1 Dec 2026).
  @AppStorage("hideNavBar") private var fullScreen = true

  /// The room the slide strip takes on the left (points), given to the canvas so pages fit beside it.
  @State private var stripRoom: CGFloat = 0
  /// The strip of pages down the left of everything with pages, one page too, while looking and while
  /// writing alike (the owner, 29 Nov and 22 Dec 2026, as Android), unless the eye has hidden everything.
  private var stripShown: Bool { !hidden && stripWanted }
  private var stripWanted: Bool { !endless }

  /// How wide the top row's parts are, to tell whether they fit on one line (see `oneRow`).
  @State private var rowWidths = RowWidths()

  var body: some View {
    let _ = FrameMeter.shared.body()
    let _ = cameraTick
    GeometryReader { geo in
      // The bars are laid out at the notebook's own scale (NotebookScale): w × h of its units.
      let k = NotebookScale.factor
      let w = geo.size.width / k, h = geo.size.height / k
      let narrow = NotebookScale.twoRows(width: geo.size.width)
      // A phone's layout (Android's `screenWidthDp < PHONE_DP`): by the width it's held at, so a phone
      // on its side gets the upright tablet's toolbars, as on Android. (Opening just for looking goes
      // by the device: `PhoneWriting.onPhone`.)
      let phoneRow = w < Layout.phoneWidth
      // Upright, a phone's viewer has no room for the name beside its buttons: it goes under them.
      let upright = PhoneWriting.onPhone && w < 600
      ZStack(alignment: .top) {
        // An endless canvas is paper all the way to the screen's edges; pages lie on the desk.
        Color(uiColor: endless ? paperSpec.paperColor : UIColor(barColors.desk)).ignoresSafeArea()
        NoteCanvas(
          notebook: canvasNotebook, db: lib.db, tool: tool, pens: pens, viewOnly: viewing,
          topClearance: (narrow ? 164 : 104) * k,
          leftInset: stripShown ? stripRoom : 0,
          settings: CanvasSettings(
            paper: paperSpec, fingerDraws: fingerDraws, smartUndo: smartUndo, between: between, pageGuides: PaperSettings.shared.pageGuides),
          bridge: bridge,
          eraser: EraserSettings(precise: eraserPrecise, size: Float(eraserSize), affects: eraserAffects, fills: eraserFills, scribbleDelete: scribbleDelete),
          shape: shapeSource,
          onUndoState: { u, r in
            canUndo = u
            canRedo = r
            switchBack.busy()
          },
          onPageCount: { pageCount = $0 },
          onSelection: { r in
            if let r { selectionPlace.rect = r.rect }
            // Only moved (the page scrolled or zoomed under it): the menu goes with it at once, as
            // on Android. Eased each frame, it trailed the selection and caught up, and shook.
            if let r, var was = selection {
              was.rect = r.rect
              if was == r {
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) { selection = r }
                return
              }
            }
            withAnimation(.easeOut(duration: 0.14)) { selection = r }
          },
          onSelectionMoved: { selectionPlace.rect = $0 },
          onHint: { show($0) },
          onTextBar: { textBar = $0 },
          onPasteOffer: { p in withAnimation(.easeOut(duration: 0.16)) { pasteOffer = p } },
          menuOpen: panel != nil || phoneToolsOpen,
          onCloseMenus: {
            withAnimation(.easeOut(duration: 0.1)) { panel = nil }
            if phoneToolsOpen { foldPhoneTools &+= 1 }
          },
          onPencil: pencilGesture,
          onErase: { switchBack.erase($0) },
          onPick: { picked in
            panel = nil
            tool = picked
          },
          onScreenshot: { url in withAnimation(Ease.outStrong(duration: 0.24)) { screenshot = url } },
          onView: { p, z in
            // Only what changed: this comes every frame the page scrolls.
            if camera.page != p { camera.page = p }
            if camera.zoom != z {
              camera.zoom = z
              if !FrameMeter.cameraFix { cameraTick &+= 1 }
            }
            switchBack.busy()
            memos.cameraMoved()
            crop.cameraMoved()
            scroller.moved()
          },
          command: $command
        )
        .ignoresSafeArea(edges: .bottom)
        // The keyboard (typing in a text box) doesn't push the page up: the canvas scrolls the box into view.
        .ignoresSafeArea(.keyboard)
        // A tap on the page closes an open panel, as on Android.
        .simultaneousGesture(TapGesture().onEnded {
          if panel != nil { withAnimation(.easeOut(duration: 0.1)) { panel = nil } }
          if memos.openMemo != nil { memos.openMemo = nil }
        })
        .modifier(DropOnPage(enabled: !viewing, bridge: bridge, hint: show))
        .overlay { MemoLayer(memos: memos, hint: show) }
        .overlay { CropLayer(crop: crop) }
        if stripShown {
          CameraReader(camera: camera) { page, _ in
            SlideStrip(
              count: pageCount, current: page, kind: notebook.kind, aspect: CGFloat(notebook.pageLayout.width / notebook.pageLayout.height),
              phone: phoneRow, bridge: bridge,
              actions: viewing
                ? nil
                : StripActions(
                  onClear: { i in withAnimation(Ease.outStrong(duration: 0.22)) { clearingPage = i } },
                  onDelete: { i in withAnimation(Ease.outStrong(duration: 0.22)) { deletingPage = i } }, onHint: { show($0) }),
              onLook: { i in withAnimation(Ease.outStrong(duration: 0.24)) { peekPage = i } },
              onOpenInPages: { i in
                pickedPage = i
                withAnimation(Ease.outStrong(duration: 0.24)) { showPages = true }
              },
              onGo: { command = .goToPage($0) }, room: $stripRoom,
              onFrame: { stripBar.frames["strip"] = $0 }
            )
          }
          // Writing, it starts under the toolbars (two lines of them on a narrow screen).
          .padding(.top, (viewing ? 20 + 52 + 12 : narrow ? 20 + 52 + 18 + 60 + 12 : 20 + 60 + 12) * k)
          .padding(.bottom, 12)
          .transition(.opacity.combined(with: .offset(x: -24)))
        }
        // The side scroller: shows while the page moves; dragged, it travels through the whole notebook.
        CameraReader(camera: camera) { page, _ in
          SideScroller(model: scroller, page: page, pages: pageCount)
        }
        .padding(.top, (viewing ? 120 : narrow ? 220 : 150) * k)
        .padding(.bottom, 84)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        // Under the bars and their panels, as on Android, where it belongs to the page.
        if let sel = selection, !hidden, !viewing {
          GeometryReader { safe in
            SelectionMenuLayer(
              info: sel, place: selectionPlace, narrow: narrow, bottomInset: safe.safeAreaInsets.bottom, onSaveShape: saveShape,
              onCrop: { if let p = bridge.coordinator?.pickedItems.first?.picture { crop.start(p) } },
              onEditFunction: { id in if let f = bridge.coordinator?.functionIn(id) { typeFunction(id, text: f.text, scale: f.scale) } }
            ) { command = $0 }
            .ignoresSafeArea()
          }
        }
        VStack(spacing: narrow ? 18 : 0) {
          if viewing && draft && !hidden {
            DraftBar(
              title: title, pages: notebook.pages != nil ? pageCount : nil, kind: notebook.kind, narrow: upright, dark: $dark,
              onBack: { leavingDraft = true }, onSave: { savingDraft = true },
              onPages: notebook.pages != nil ? { withAnimation(Ease.outStrong(duration: 0.24)) { showPages = true } } : nil,
              onFit: { command = .fitZoom }, onHide: { setHidden(true) }, onMore: { viewerMenuOpen = true })
            .bar("viewer", 0, viewerBars)
          } else if viewing && !hidden && PhoneWriting.onPhone {
            // A phone opens everything just for looking: Android's viewer bar, with the item's name,
            // what it is and its pages, Write, and a short ⋯.
            DraftBar(
              title: title, pages: notebook.pages != nil ? pageCount : nil, kind: notebook.kind, saved: true, narrow: upright, dark: $dark,
              onBack: onBack, onSave: {},
              onPages: notebook.pages != nil ? { withAnimation(Ease.outStrong(duration: 0.24)) { showPages = true } } : nil,
              onFit: { command = .fitZoom }, onHide: { setHidden(true) }, onWrite: startWriting, onMore: { viewerMenuOpen = true })
            .bar("viewer", 0, viewerBars)
          } else if viewing && !hidden {
            HStack(spacing: 10) {
              leftBars.bar("viewer-left", 0, viewerBars)
              Spacer(minLength: 10)
              Button(action: startWriting) {
                Label(L("write"), systemImage: "pencil").font(TaliType.labelLarge)
              }
              .buttonStyle(PrimaryButtonStyle())
              .frame(height: 52)
              .accessibilityIdentifier("write")
              .bar("viewer-write", 1, viewerBars)
              // The eye and ⋯, as when writing: the eye hides everything, Write included.
              cornerBar.bar("viewer-corner", 2, viewerBars)
            }
          } else if narrow {
            // A narrow phone (under 380 across, Android's `tightTop`): the top line's buttons a little
            // smaller and closer, so they stay on one line; only if even that doesn't fit do the eye
            // and ⋯ take a line of their own, still on the right.
            let tight = w < 380
            ViewThatFits(in: .horizontal) {
              HStack(spacing: 0) {
                if !hidden { leftBars.bar("title", 0, bars).measured { rowWidths.title = $0 } }
                Spacer(minLength: tight ? 6 : 10)
                if !hidden { rightBars(showName: !phoneRow).bar("undo", 2, bars) }
              }
              VStack(alignment: .trailing, spacing: 8) {
                if !hidden { leftBars.bar("title", 0, bars).frame(maxWidth: .infinity, alignment: .leading) }
                if !hidden { rightBars(showName: !phoneRow).bar("undo", 2, bars) }
              }
            }
            .environment(\.toolButtonSize, tight ? 40 : 44)
            .environment(\.pillGap, tight ? 6 : 10)
            if !hidden { mainToolbar(showColors: !phoneRow, compact: phoneRow, toolsRoom: phoneRow ? w - 44 : rowWidths.stripRoomAlone(w)).bar("tools", 1, bars).measured { rowWidths.tools = $0 } }
          } else {
            // One row, as on Android: the name and the eye and ⋯ share the corner, and the name
            // shortens when the tools need the room (see TopBarLayout).
            TopBarLayout {
              if !hidden { leftBars.bar("title", 0, bars).measured { rowWidths.title = $0 }.topBarRole(.title) }
              // The tools fold into pages (the arrow) rather than leave the name less than its room.
              if !hidden { mainToolbar(showColors: true, toolsRoom: rowWidths.stripRoom(w)).bar("tools", 1, bars).measured { rowWidths.tools = $0 }.topBarRole(.tools).zIndex(1) }
              if !hidden { rightBars(showName: true).bar("undo", 2, bars).topBarRole(.corner) }
            }
            .frame(minHeight: 60, alignment: .top)
          }
          if !hidden, !viewing, let shown = panel {
            Spacer().frame(height: 10)
            Group {
              switch shown {
              case .pen:
                if let i = activePenIndex { PenPanel(pen: $pens[i], onAddPen: addPen, onRemovePen: pens.count > 1 ? { removePen(pens[i].id) } : nil) }
              case .eraser:
                EraserPanel(precise: $eraserPrecise, size: Binding(get: { Float(eraserSize) }, set: { eraserSize = Double($0) }), affects: $eraserAffects,
                  fills: $eraserFills, scribbleDelete: $scribbleDelete)
              case .shapes:
                ShapesPanel(picker: shapePicker, pen: shapePen, compact: w < 660) {
                  withAnimation(Ease.outStrong(duration: 0.24)) { browsingShapes = true }
                }
              case .fill:
                FillPanel()
              case .lasso:
                LassoPanel()
              }
            }
            .environment(\.panelRoom, h - (narrow ? 292 : 196))
            .transition(
              .asymmetric(
                insertion: .opacity.combined(with: .scale(scale: 0.97, anchor: .top)).combined(with: .offset(y: -6)),
                removal: .opacity.combined(with: .scale(scale: 0.98, anchor: .top))))
            // Clear of the page and zoom chips, so a tall panel scrolls instead of running under them.
            .padding(.bottom, 56)
          }
        }
        .padding(.horizontal, 16)
        .padding(.top, 20)
        // The name as wide as it would be, measured out of sight (on one row it may be shortened).
        .background(alignment: .topLeading) {
          nameBar.fixedSize().hidden().allowsHitTesting(false).accessibilityHidden(true)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowWidths.name = $0 }
        }
        // Drawn at the notebook's scale: as wide as the screen, everything in it k times its size.
        .frame(width: w)
        .scaleEffect(k, anchor: .top)
        .frame(width: geo.size.width)
        .zIndex(phoneToolsOpen ? 5 : 0)
        // Over the toolbars, as on Android: the box may be scrolled up under them.
        if let bar = textBar, !viewing {
          TextBarLayer(
            info: bar, topLimit: (narrow ? 164 : 104) * k - 10,
            onSize: { bridge.coordinator?.resizeText($0) }, onColour: { bridge.coordinator?.recolourText($0) },
            onDelete: { bridge.coordinator?.deleteText() }, onDone: { bridge.coordinator?.finishText() })
        }
        RecorderPanel(memos: memos, hint: show)
        if crop.edit != nil {
          VStack {
            Spacer()
            CropBar(crop: crop)
          }
        }
        if let puff {
          BarPuffs(puff: puff).ignoresSafeArea().environment(\.tali, barColors)
        }
        if hidden {
          ShowToolbarsButton { setHidden(false) }
            .padding(.top, 26).padding(.trailing, 22)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .transition(
              .asymmetric(
                insertion: .opacity.combined(with: .scale(scale: 0.9)).animation(Ease.outStrong(duration: 0.24).delay(0.08)),
                removal: .opacity.combined(with: .scale(scale: 0.95)).animation(Ease.outStrong(duration: 0.14))))
        }
        // The page and zoom chips, bottom right, under any card that opens over the notebook.
        if !hidden {
          VStack {
            Spacer()
            HStack(spacing: 8) {
              Spacer()
              CameraReader(camera: camera) { page, zoom in
                if !endless {
                  PageChip(page: page, count: pageCount, onGo: { command = .goToPage($0) }) {
                    withAnimation(Ease.outStrong(duration: 0.24)) { showPages = true }
                  }
                }
                ZoomChip(zoom: zoom) { command = .fitZoom }
                  // Held for a second: the frame meter's zoom-and-page fix flips (test builds).
                  .onLongPressGesture(minimumDuration: 1) { if FrameMeter.enabled { FrameMeter.shared.flipCameraFix(); show(FrameMeter.cameraFix ? "Fix on" : "Fix off") } }
              }
            }
          }
          .padding(.horizontal, 16)
          .padding(.bottom, 12)
          .transition(.opacity)
        }
        if let at = pasteOffer {
          // A press anywhere else takes the offer away.
          Color.clear.contentShape(Rectangle()).ignoresSafeArea()
            .gesture(DragGesture(minimumDistance: 0).onChanged { _ in withAnimation(.easeOut(duration: 0.12)) { pasteOffer = nil } })
          PasteBubble(at: at) { command = .paste }.ignoresSafeArea()
        }
        if NotebookView.menuIsCard {
          phoneMenu(top: 80 * k, room: geo.size.height - 80 * k - 12).zIndex(6)
        }
        viewerMenuLayer(top: 80 * k, room: geo.size.height - 80 * k - 12).zIndex(6)
        if showPages {
          ZStack {
            c.scrim.ignoresSafeArea().onTapGesture(perform: closePages)
            PagesOverview(
              count: pageCount, current: camera.page, aspect: CGFloat(notebook.pageLayout.width / notebook.pageLayout.height), bridge: bridge,
              onGo: { command = .goToPage($0) },
              onAdd: { command = .addPage },
              onRearrange: { order, message in
                command = .rearrangePages(order)
                if !message.isEmpty { show(message) }
              },
              onClear: clearPages, startPicked: pickedPage, onClose: closePages
            )
          }
          .transition(.opacity)
        }
        pageCards
        if let card = paperCard {
          DialogOverlay(onClose: closePaperCard) {
            switch card {
            case .builtIn(let style): BuiltInPaperCard(style: style, onDone: closePaperCard)
            case .new, .edit:
              NewPaperCard(
                editing: card.editing,
                onSave: { p in
                  if card.editing != nil {
                    PaperSettings.shared.update(p)
                  } else {
                    PaperSettings.shared.add(p)
                    paperChoice.wrappedValue = .custom(p.id)
                  }
                  closePaperCard()
                }, onCancel: closePaperCard)
            }
          }
          .transition(.opacity)
        }
        if browsingShapes {
          DialogOverlay(onClose: { withAnimation(.easeOut(duration: 0.16)) { browsingShapes = false } }) {
            ShapePacksCard(picker: shapePicker, size: geo.size) { withAnimation(.easeOut(duration: 0.16)) { browsingShapes = false } }
          }
          .transition(.opacity)
        }
        if let edit = typingFunction {
          let close = { withAnimation(.easeOut(duration: 0.16)) { typingFunction = nil } }
          DialogOverlay(onClose: close) {
            FunctionCard(edit: edit, onClose: close) { text in
              edit.keepScale()
              command = edit.itemId.map { .retypeFunction($0, text, edit.scale) } ?? .insertFunction(text, edit.scale)
              close()
            }
          }
          .transition(.opacity)
        }
        if let geometry = savingShape {
          DialogOverlay(onClose: { withAnimation(.easeOut(duration: 0.16)) { savingShape = nil } }) {
            SaveShapeCard(geometry: geometry, onClose: { withAnimation(.easeOut(duration: 0.16)) { savingShape = nil } }) { name in
              let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
              let shape = CustomShape(id: String(UUID().uuidString.lowercased().prefix(8)), name: name.isEmpty ? L("my_shape") : name, geometry: geometry)
              customShapesJSON = ShapeSettings.json(of: ShapeSettings.shapes(from: customShapesJSON) + [shape])
              withAnimation(.easeOut(duration: 0.16)) { savingShape = nil }
              bridge.coordinator?.clearSelection()
              show(L("saved_to_my_shapes_hold_the"))
            }
          }
          .transition(.opacity)
        }
        if let shot = screenshot {
          let close = { withAnimation(.easeOut(duration: 0.16)) { screenshot = nil } }
          DialogOverlay(onClose: close) {
            ScreenshotSheet(url: shot, onCopy: { bridge.coordinator?.copyScreenshot(shot) }, onHint: show, onDone: close)
          }
          .transition(.opacity)
        }
        if renaming {
          // The same Edit card as the library's hold menu: name and cover colour.
          let meta = lib.notebooks.first { $0.id == notebook.id } ?? notebook
          let close = { withAnimation(.easeOut(duration: 0.16)) { renaming = false } }
          DialogOverlay(onClose: close) {
            EditNotebookCard(notebook: meta, onClose: close) { name, cover in
              if name != meta.title { lib.rename(notebook.id, to: name) }
              if let cover, cover != meta.cover { lib.setCover(notebook.id, cover) }
              title = lib.notebooks.first { $0.id == notebook.id }?.title ?? name
              close()
            }
          }
          .transition(.opacity)
        }
        if exporting {
          DialogOverlay(onClose: { withAnimation(.easeOut(duration: 0.16)) { exporting = false } }) {
            ExportCard(
              bridge: bridge, paged: !endless, pageCount: pageCount, only: $exportOnly,
              onChoosePages: { withAnimation(Ease.outStrong(duration: 0.24)) { choosingPages = true } }
            ) { withAnimation(.easeOut(duration: 0.16)) { exporting = false } }
          }
          .transition(.opacity)
          .onDisappear { exportOnly = nil }
        }
        if choosingPages {
          ZStack {
            c.scrim.ignoresSafeArea().onTapGesture { withAnimation(.easeOut(duration: 0.16)) { choosingPages = false } }
            ChoosePages(
              count: pageCount, current: camera.page, aspect: CGFloat(notebook.pageLayout.width / notebook.pageLayout.height), bridge: bridge, already: exportOnly ?? [],
              onClose: { withAnimation(.easeOut(duration: 0.16)) { choosingPages = false } }
            ) { picked in
              // Nothing picked, or everything: all the pages.
              exportOnly = picked.isEmpty || picked.count == pageCount ? nil : picked
              withAnimation(.easeOut(duration: 0.16)) { choosingPages = false }
            }
          }
          .transition(.opacity)
        }
        if savingDraft {
          DialogOverlay(onClose: { savingDraft = false }) {
            SaveDraftCard(title: title, onCancel: { savingDraft = false }) { name, folder in saveDraft(name, folder) }
          }
          .transition(.opacity)
        } else if leavingDraft {
          DialogOverlay(onClose: { leavingDraft = false }) {
            LeaveDraftCard(
              title: title, onStay: { leavingDraft = false },
              onLeave: {
                leavingDraft = false
                onBack()
                let id = notebook.id
                // After the canvas has closed (it saves its view and preview as it goes).
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { lib.discardDraft(id) }
              },
              onSave: {
                leavingDraft = false
                savingDraft = true
              })
          }
          .transition(.opacity)
        }
        if let hint {
          VStack {
            Spacer()
            HintPill(text: hint).padding(.bottom, 64)
          }
          .allowsHitTesting(false)
        }
      }
    }
    // A colour's code being typed: its panel goes up by itself (`ClearOfKeyboard`). The keyboard taking
    // its room instead made the panel anew, and it lost the keyboard. Cards with a name to type still
    // make room for it.
    .ignoresSafeArea(panel == .pen && !cardOpen ? .keyboard : [], edges: .bottom)
    .environment(\.tali, barColors)
    .environment(\.glassOverPage, true)
    .tint(barColors.accent)
    .modifier(InsertFlow(request: $inserting, bridge: bridge, hint: show))
    .onAppear {
      scroller.bridge = bridge
      memos.bridge = bridge
      crop.bridge = bridge
      bridge.memosMoved = { [memos] in memos.pagesRearranged() }
      memos.load(lib.db, notebook: notebook.id)
      // Never replaced from Google Drive while it's on screen.
      CloudBackup.setOpen(notebook.id)
    }
    .onDisappear {
      switchBack.cancel()
      memos.leave()
      CloudBackup.setOpen(nil)
      // Closed: back up what changed in it straight away.
      CloudBackup.backupSoon(after: CloudBackup.Wait.closed)
    }
    .onChange(of: scenePhase) { _, phase in if phase == .background { memos.leave() } }
    .onChange(of: pens) { _, new in PenStore.save(new) }
    .onChange(of: paperColumn) { _, p in try? lib.db.run("UPDATE notebooks SET paper=? WHERE id=?", [.text(p), .text(notebook.id)]) }
    .onChange(of: tool) { old, new in
      toolBefore = old
      if case .pen(let id) = old { lastPenId = id }
      if case .pen(let id) = new { PenStore.activePen = id }
      if new != .eraser { switchBack.cancel() }
    }
    .onChange(of: panel) { _, now in if now == .eraser { switchBack.cancel() } }
    .onChange(of: switchesBack) { _, on in if !on { switchBack.cancel() } }
    .onChange(of: eraserAffects) { _, new in PenFilters.save(new, "eraserAffects") }
    .onChange(of: dark) { _, d in try? lib.db.run("UPDATE notebooks SET dark=? WHERE id=?", [.int(d ? 1 : 0), .text(notebook.id)]) }
    .statusBarHidden(fullScreen)
    // The bars sit just under the top edge, where iOS held touches back to see whether they were a
    // pull-down (Notification or Control Centre): buttons took 2-3 taps (measured on an iPad Pro
    // 10.5, 29 Nov 2026: `_UISystemGestureGateGestureRecognizer` delaying every touch there). The
    // notebook gets them first; a pull-down from the top takes a second swipe, as in drawing apps.
    .defersSystemGestures(on: .top)
    .persistentSystemOverlays(fullScreen ? .hidden : .automatic)
  }

  /// A card with something to type in is over the notebook.
  private var cardOpen: Bool { renaming || paperCard != nil || savingShape != nil || typingFunction != nil || savingDraft }

  /// Write: the viewer leaves and the toolbars come in, remembered for this item (not on a phone).
  private func startWriting() {
    withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
      viewing = false
      PhoneWriting.setViewOnly(notebook.id, false)
    }
  }

  /// The draft becomes one of hers: the viewer leaves and the toolbars come in.
  private func saveDraft(_ name: String, _ folder: String?) {
    title = lib.saveDraft(notebook.id, title: name, folder: folder)
    savingDraft = false
    draft = false
    PhoneWriting.setViewOnly(notebook.id, false)
    withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) { viewing = false }
  }

  /// The notebook as the canvas should lay it out: A4 pages or one endless page.
  private var canvasNotebook: NotebookMeta {
    var n = notebook
    n.pages = endless ? nil : max(notebook.pages ?? 1, 1)
    return n
  }

  private var paperSpec: PaperSpec {
    let papers = PaperSettings.shared
    return papers.spec(paper, custom: papers.custom(customPaper), dark: dark)
  }

  /// What the notebook's paper column holds (Android's "custom:<id>" for one of hers).
  private var paperColumn: String { customPaper.map { CustomPaper.prefix + $0 } ?? paper.rawValue }

  /// Choosing a paper also makes it the one new notebooks start with, as on Android.
  private var paperChoice: Binding<PaperChoice> {
    Binding(
      get: { customPaper.map(PaperChoice.custom) ?? .style(paper) },
      set: { choice in
        switch choice {
        case .style(let s):
          paper = s
          customPaper = nil
          UserDefaults.standard.set(s.rawValue, forKey: "defaultPaper")
          PaperSettings.shared.defaultCustomPaper = nil
        case .custom(let id):
          paper = .BLANK
          customPaper = id
          PaperSettings.shared.defaultCustomPaper = id
        }
      })
  }

  private func openPaperCard(_ card: PaperCard) {
    moreOpen = false
    withAnimation(Ease.outStrong(duration: 0.24)) { paperCard = card }
  }

  private func closePages() {
    withAnimation(.easeOut(duration: 0.16)) { showPages = false }
    pickedPage = nil
  }

  private func clearPages(_ which: Set<Int>) {
    bridge.coordinator?.clearPages(which)
    show(which.count == 1 ? L("page_cleared_undo_brings_it_back") : L("pages_cleared_undo_brings_them_back"))
  }

  /// What the page strip's menu opens: a page large over the notebook, and the questions before a page
  /// is cleared or deleted.
  @ViewBuilder private var pageCards: some View {
    if let i = peekPage {
      let close = { withAnimation(.easeOut(duration: 0.16)) { peekPage = nil } }
      ZStack {
        c.scrim.ignoresSafeArea().onTapGesture(perform: close)
        PagePeek(
          index: i, aspect: CGFloat(notebook.pageLayout.width / notebook.pageLayout.height), bridge: bridge,
          onAddAfter: viewing ? nil : {
            close()
            bridge.coordinator?.insertPage(after: i)
          },
          onClear: viewing ? nil : { withAnimation(Ease.outStrong(duration: 0.22)) { clearingPage = i } },
          onDelete: viewing || pageCount < 2 ? nil : { withAnimation(Ease.outStrong(duration: 0.22)) { deletingPage = i } },
          onGo: {
            close()
            command = .goToPage(i)
          })
      }
      .transition(.opacity)
    }
    if let i = clearingPage {
      let close = { withAnimation(.easeOut(duration: 0.16)) { clearingPage = nil } }
      DialogOverlay(onClose: close) {
        ClearPagesCard(pages: [i], onClose: close) {
          close()
          withAnimation(.easeOut(duration: 0.16)) { peekPage = nil }
          clearPages([i])
        }
      }
      .transition(.opacity)
    }
    if let i = deletingPage {
      let close = { withAnimation(.easeOut(duration: 0.16)) { deletingPage = nil } }
      DialogOverlay(onClose: close) {
        DeletePageCard(page: i, onClose: close) {
          close()
          withAnimation(.easeOut(duration: 0.16)) { peekPage = nil }
          let delete = { (page: Int) in
            bridge.coordinator?.rearrangePages(Pages.withoutPages(pageCount, [page]), stay: true)
            show(L("page_n_deleted_undo_brings_the", page + 1))
          }
          // It goes into mist in the strip first (the owner, 23 Dec 2026).
          if stripShown { bridge.strip.vanish(i, delete: delete) } else { delete(i) }
        }
      }
      .transition(.opacity)
    }
  }

  private func closePaperCard() { withAnimation(.easeOut(duration: 0.16)) { paperCard = nil } }

  /// Hides or brings back the toolbars, with a puff of mist where each bar is: fuller when they go.
  private func setHidden(_ h: Bool) {
    // Only what's on screen: the viewer's bar while just looking, the toolbars while writing, and
    // the page strip when it's there.
    // A draft and a phone show one viewer bar ("viewer"); an iPad just looking shows its pieces.
    let oneBar = draft || PhoneWriting.onPhone
    let shown = viewing ? Array(viewerBars.frames.filter { oneBar ? $0.key == "viewer" : $0.key != "viewer" }.values) : Array(bars.frames.values)
    let shot = BarPuff(spots: shown + (stripWanted ? Array(stripBar.frames.values) : []), strength: h ? 0.85 : 0.5)
    puff = shot
    withAnimation(Ease.outStrong(duration: 0.26)) {
      panel = nil
      hidden = h
    }
    Task { @MainActor in
      try? await Task.sleep(for: .seconds(PuffTiming.subtlePuff))
      if puff?.id == shot.id { puff = nil }
    }
  }

  /// Shows [text] for a few seconds.
  private func show(_ text: String) {
    hintTask?.cancel()
    withAnimation(Ease.outStrong(duration: 0.22)) { hint = text }
    hintTask = Task { @MainActor in
      try? await Task.sleep(for: .seconds(2.8))
      guard !Task.isCancelled else { return }
      withAnimation(.easeOut(duration: 0.2)) { hint = nil }
    }
  }

  private func pencilGesture(_ preference: PencilGesture.Preference) {
    switch PencilGesture.action(for: preference, erasing: tool == .eraser) {
    case .none: break
    case .eraser: pickWithPencil(.eraser)
    case .previousTool: pickWithPencil(earlierTool)
    case .penSettings:
      if activePenIndex == nil { tool = .pen(PenStore.activePen) }
      withAnimation(Ease.outStrong(duration: 0.18)) { panel = panel == .pen ? nil : .pen }
    }
  }

  private func pickWithPencil(_ picked: Tool) {
    panel = nil
    withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) { tool = picked }
    if picked == .eraser, switchesBack { switchBack.pickedWithPencil(doneErasing) }
  }

  private var earlierTool: Tool { Self.earlier(toolBefore, pens: pens, active: PenStore.activePen) }

  /// The tool in use before this one ([before]); a pen removed meanwhile gives way to the one in use ([active]).
  static func earlier(_ before: Tool?, pens: [PenSlot], active: String) -> Tool {
    if let before {
      guard case .pen(let id) = before else { return before }
      if pens.contains(where: { $0.id == id }) { return before }
    }
    return .pen(pens.contains { $0.id == active } ? active : pens.first?.id ?? active)
  }

  /// She's done erasing: the tool from before comes back, unless she has something else in hand
  /// (picked up, being typed or cropped), which changing tools would put down; then it waits on.
  private func doneErasing() {
    guard tool == .eraser, !viewing else { return switchBack.cancel() }
    if selection != nil || textBar != nil || crop.edit != nil { return switchBack.busy() }
    withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) { tool = earlierTool }
  }

  private func addPen() {
    let id = String(UUID().uuidString.prefix(8))
    guard let more = PenSlot.adding(id: id, firstColor: Palettes.shared.saved.first, to: pens) else { return }
    pens = more
    tool = .pen(id)
  }

  private func removePen(_ id: String) {
    guard let fewer = PenSlot.removing(id, from: pens), let first = fewer.first else { return }
    tool = .pen(first.id)
    pens = fewer
  }

  private var activePenIndex: Int? {
    if case .pen(let id) = tool { return pens.firstIndex { $0.id == id } }
    return nil
  }

  /// [toolsRoom]: how wide the phone's folded tools may be (the screen less the bar's margins and padding).
  private func mainToolbar(showColors: Bool, compact: Bool = false, toolsRoom: CGFloat = .infinity) -> some View {
    MainToolbar(
      pens: $pens, tool: $tool, panel: $panel, shape: shapeSource, lasso: lassoShot ? .screenshot : lassoRect ? .rectangle : lassoFree ? .freeForm : .lasso,
      onKeyboard: {
        // The Text tool was picked: she taps where the text goes.
        panel = nil
        show(L("tap_where_the_text_goes"))
      }, onInsert: { panel = nil; inserting = $0 }, memos: memos,
      onVoice: { panel = nil; memos.mic(hint: show) }, showColors: showColors, compactTools: compact,
      toolsRoom: PhoneWriting.narrowerForTests ?? toolsRoom, darkPaper: dark, onStripWidth: { rowWidths.strip = $0 },
      onToolsOpen: { phoneToolsOpen = $0 }, foldTools: foldPhoneTools)
  }

  private func saveShape() {
    guard let geometry = bridge.coordinator?.selectionGeometry() else { return }
    withAnimation(Ease.outStrong(duration: 0.24)) { savingShape = geometry }
  }

  private var shapeSource: ShapeSource {
    ShapeChoice(stored: lastShape).source(custom: ShapeSettings.shapes(from: customShapesJSON), kind: lastKind)
  }

  /// Choosing a shape switches to the Shapes tool and closes what it was chosen from, so she can draw it straight away.
  private var shapePicker: ShapePicker {
    ShapePicker(
      stored: $lastShape, kind: $lastKind, toolOn: tool == .shape,
      onPicked: {
        tool = .shape
        withAnimation(.easeOut(duration: 0.12)) {
          panel = nil
          browsingShapes = false
        }
      }, onTyped: { typeFunction() })
  }

  /// Opens the card for a function of her own: a new one, or [id] on the page with what was typed for it.
  private func typeFunction(_ id: String? = nil, text: String = "", scale: Bool? = nil) {
    withAnimation(.easeOut(duration: 0.12)) {
      panel = nil
      browsingShapes = false
    }
    withAnimation(Ease.outStrong(duration: 0.24)) { typingFunction = FunctionEdit(itemId: id, text: text, scale: scale) }
  }

  private var shapePen: PenSlot {
    ShapeSettings.shapeSlot(active: activePenIndex.map { pens[$0] } ?? pens.first { $0.id == lastPenId }, pens: pens)
  }

  private var fingerDraws: Bool? { fingerDrawsRaw < 0 ? nil : fingerDrawsRaw == 1 }

  /// The notebook is dark when the app is, and whenever its paper is (the owner, 23 Dec 2026): in the
  /// dark theme, turning dark paper on or off changes only the page.
  private var barColors: TaliColors {
    let f = ColorTheme.current
    return scheme == .dark || dark ? f.dark : f.light
  }

  /// Back on a little cloud of its own, then undo and redo (Android's `TitlePill`).
  private var leftBars: some View {
    PillRow {
      FloatingBar(crown: .little) {
        ToolIcon(material: .back, label: L("back"), action: onBack).accessibilityIdentifier("back")
      }
      if !PhoneWriting.onPhone || !viewing {
        QuickOpen(current: notebook.id, onOpen: onSwitch)
      }
      if !viewing {
        FloatingBar(crown: .softEdge) {
          ToolIcon(material: .undo, label: L("undo"), enabled: canUndo) { command = .undo }.accessibilityIdentifier("undo")
          ToolIcon(material: .redo, label: L("redo"), enabled: canRedo) { command = .redo }.accessibilityIdentifier("redo")
        }
      }
    }
  }

  /// The notebook's name with a pencil (no crown), then the eye, in the top-right corner.
  private func rightBars(showName: Bool) -> some View {
    PillRow {
      if showName { nameBar }
      // Only the name gives way when the row is short (Android's `NamePill` shortens first).
      cornerBar.fixedSize().measured { rowWidths.corner = $0 }
    }
  }

  /// The notebook's name with a pencil: tapping it opens the Edit card (name and cover colour).
  private var nameBar: some View {
        FloatingBar(crown: .none, height: 44) {
          HStack(spacing: 8) {
            // As wide as the name and no wider (at most 200), shortened only when the row is short:
            // with room to spare the bar hugs it and the gaps between the bars grow, as on Android.
            UpTo(200) { Text(title).font(TaliType.titleSmall).foregroundStyle(barColors.ink).lineLimit(1) }
            Image(systemName: "pencil").font(.system(size: 14)).foregroundStyle(barColors.inkFaint).fixedSize()
          }
          .padding(.leading, 10).padding(.trailing, 8).padding(.vertical, 6)
          .contentShape(Rectangle())
          .onTapGesture { withAnimation(.easeOut(duration: 0.16)) { renaming = true } }
          .accessibilityElement(children: .combine)
          .accessibilityAddTraits(.isButton)
          .accessibilityHint(L("edit"))
          .accessibilityIdentifier("notebook-title")
        }
  }

  /// Whether the ⋯ menu is the app's own card (`phoneMenu`) instead of the system's popover: on a
  /// phone, and before iOS 26. On iPadOS 17 the popover laid this menu out again and again without end
  /// and the app froze (read from the owner's iPad's live log, 23 Dec 2026).
  static var menuIsCard: Bool {
    if #available(iOS 26.0, *) { return PhoneWriting.onPhone }
    return true
  }

  /// The ⋯ menu as a card under the corner (`menuIsCard`); a tap anywhere else closes it. It scrolls when it's
  /// taller than the room ([room]: from its top to the bottom of the screen).
  private func phoneMenu(top: CGFloat, room: CGFloat) -> some View {
    ZStack(alignment: .topTrailing) {
      if moreOpen {
        Color.clear.contentShape(Rectangle()).ignoresSafeArea()
          // Any press, not only a tap: a stroke begun outside closes it too.
          .gesture(DragGesture(minimumDistance: 0).onChanged { _ in if moreOpen { moreOpen = false } })
          .accessibilityHidden(true)
        CappedHeight(limit: room) {
          ScrollView { moreMenu }.scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
        }
        .frame(width: 330)
        .menuCardSurface(barColors)
        .padding(.top, top).padding(.trailing, 16)
        .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .topTrailing)))
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
    // It folds back into its corner evenly: with the opening's curve it was all but gone in the first
    // frames, a jump (the owner, 5 Dec 2026).
    .animation(moreOpen ? Ease.outStrong(duration: 0.24) : .easeInOut(duration: 0.22 * Ease.slow), value: moreOpen)
  }

  /// The viewer's ⋯ card, under the corner like the phone's writing ⋯; a press anywhere else closes it.
  private func viewerMenuLayer(top: CGFloat, room: CGFloat) -> some View {
    ZStack(alignment: .topTrailing) {
      if viewerMenuOpen && viewing && !hidden {
        Color.clear.contentShape(Rectangle()).ignoresSafeArea()
          .gesture(DragGesture(minimumDistance: 0).onChanged { _ in if viewerMenuOpen { viewerMenuOpen = false } })
          .accessibilityHidden(true)
        CappedHeight(limit: room) {
          ScrollView {
            ViewerMenu(
              onPages: notebook.pages != nil ? {
                viewerMenuOpen = false
                withAnimation(Ease.outStrong(duration: 0.24)) { showPages = true }
              } : nil,
              onFit: {
                viewerMenuOpen = false
                command = .fitZoom
              },
              onExport: {
                viewerMenuOpen = false
                withAnimation(Ease.outStrong(duration: 0.24)) { exporting = true }
              },
              dark: $dark, saved: !draft,
              onWrite: {
                viewerMenuOpen = false
                startWriting()
              })
          }
          .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
        }
        .menuCardSurface(barColors)
        .padding(.top, top).padding(.trailing, 16)
        .environment(\.tali, barColors)
        .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .topTrailing)))
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
    .animation(viewerMenuOpen ? Ease.outStrong(duration: 0.24) : .easeInOut(duration: 0.22 * Ease.slow), value: viewerMenuOpen)
  }

  private var moreMenu: some View {
    MoreMenu(
      paged: !endless,
      locked: bridge.coordinator?.lockedCount ?? 0,
      onUnlockAll: {
        moreOpen = false
        command = .unlockAll
      },
      papers: {
        // Five across the menu (four papers and More), as on Android.
        PaperPicker(
          choice: paperChoice, customs: PaperSettings.shared.customPapers, tileWidth: 57, perRow: 5, dark: dark,
          onAdd: { openPaperCard(.new) },
          onRemove: { PaperSettings.shared.remove($0.id) },
          onEditCurrent: {
            if let id = customPaper, let p = PaperSettings.shared.custom(id) { openPaperCard(.edit(p)) } else { openPaperCard(.builtIn(paper)) }
          })
      },
      dark: $dark,
      fingerDraws: Binding(get: { fingerDraws }, set: { fingerDrawsRaw = $0 == nil ? -1 : ($0! ? 1 : 0) }),
      smartUndo: $smartUndo, switchesBack: SwitchBack.offered ? $switchesBack : nil, between: $between,
      pageGuides: Binding(get: { PaperSettings.shared.pageGuides }, set: { PaperSettings.shared.pageGuides = $0 }), fullScreen: $fullScreen,
      onEndless: { on in
        endless = on
        command = .setEndless(on)
        show(on ? L("endless_canvas_write_anywhere") : L("a4_pages"))
      },
      onPages: {
        moreOpen = false
        withAnimation(Ease.outStrong(duration: 0.24)) { showPages = true }
      },
      onExport: {
        moreOpen = false
        withAnimation(Ease.outStrong(duration: 0.24)) { exporting = true }
      },
      onFit: {
        moreOpen = false
        command = .fitZoom
      },
      viewOnly: viewing,
      onViewOnly: {
        moreOpen = false
        if viewing { return startWriting() }
        PhoneWriting.setViewOnly(notebook.id, true)
        withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
          panel = nil
          viewing = true
        }
      }
    )
  }

  /// The eye and ⋯, always in the top-right corner.
  private var cornerBar: some View {
      FloatingBar(crown: .softEdge) {
        ToolIcon(material: .hide, label: L("hide_toolbars")) { setHidden(true) }
          .accessibilityIdentifier("hide-toolbars")
        // ⋯ always last, in the top-right corner.
        ToolIcon(system: "ellipsis", label: L("more")) { moreOpen = true }
          .accessibilityIdentifier("more")
          // On a phone and an older iPad it's a card of our own (`menuIsCard`): the system's popover showed
          // pale corners round it on a phone.
          .popover(isPresented: NotebookView.menuIsCard ? .constant(false) : $moreOpen, arrowEdge: .top) {
            moreMenu
            // The papers need it.
            .environment(lib)
            .environment(\.tali, barColors)
            .presentationCompactAdaptation(.popover)
            // The menu's own surface (Android's white or mist menu), not the system's popover colour.
            .popoverSurface(barColors.surface, dark: barColors.isDark)
          }
      }
  }
}

/// As tall as its content (a scroll view's), up to [limit].
struct CappedHeight: SwiftUI.Layout {
  var limit: CGFloat

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    guard let v = subviews.first else { return .zero }
    let ideal = v.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
    return CGSize(width: ideal.width, height: min(ideal.height, limit))
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
  }
}

/// Its content as wide as it wants up to [limit], or the room offered when that's less (a plain
/// `.frame(maxWidth:)` fills whatever room it's offered, leaving blank space beside a short name).
struct UpTo: SwiftUI.Layout {
  var limit: CGFloat

  init(_ limit: CGFloat) { self.limit = limit }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    guard let v = subviews.first else { return .zero }
    let ideal = v.sizeThatFits(.unspecified)
    let w = min(ideal.width, limit, proposal.width ?? .infinity)
    return CGSize(width: w, height: v.sizeThatFits(ProposedViewSize(width: w, height: proposal.height)).height)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    subviews.first?.place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
  }
}

/// The top line's bars side by side, 10 apart (6 on a narrow phone, Android's `pillGap`).
struct PillRow<Content: View>: View {
  @ViewBuilder var content: Content
  @Environment(\.pillGap) private var gap

  var body: some View { HStack(spacing: gap) { content } }
}

/// A floating bar (Android's `FloatingBar`): a cloud surface with 22 pt corners, 52 pt tall.
struct FloatingBar<Content: View>: View {
  var crown: CloudCrown = .none
  var height: CGFloat = 52
  @ViewBuilder var content: Content

  var body: some View {
    HStack(spacing: 0) { content }
      // Its icon buttons are touched over the bar's whole height, never past it.
      .environment(\.barTouchRoom, max((height - 44) / 2, 0))
      .padding(.horizontal, 6).padding(.vertical, 4)
      .frame(height: height)
      .cloudSurface(radius: 22, crown: crown)
  }
}

extension EnvironmentValues {
  /// How far above and below its 44 pt an icon button in a bar may be touched (the bar's own room).
  @Entry var barTouchRoom: CGFloat = 0
  /// The usual 44 pt of a bar's icon button; a narrow phone's top line makes them 40 (Android's
  /// `LocalToolButtonSize`) to stay on one line.
  @Entry var toolButtonSize: CGFloat = 44
  /// The gap between the top line's bars: 10, or 6 on a narrow phone (Android's `pillGap`).
  @Entry var pillGap: CGFloat = 10
}

/// A 44 pt icon button with 14 pt corners and a 22 pt icon (Android's `ToolButton`).
/// Catches a tap with a UIKit control: it fires when a touch ends inside it however late iOS hands
/// the touch over (see ToolIcon), and says while it's held for the pressed look.
struct TapCatcher: UIViewRepresentable {
  var enabled = true
  /// Only touches on the oval inside its box count (a sky cloud: `CloudTap`), so two clouds whose
  /// boxes cross at a corner can both still be tapped.
  var oval = false
  @Binding var pressed: Bool
  var action: () -> Void

  final class Control: UIControl {
    var onTap: () -> Void = {}
    var onPress: (Bool) -> Void = { _ in }
    var oval = false
    private var downAt: (CFTimeInterval, CGPoint)?
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
      guard oval else { return super.point(inside: point, with: event) }
      return CloudTap.hits(bounds, point)
    }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
      super.touchesBegan(touches, with: event)
      downAt = touches.first.map { (CACurrentMediaTime(), $0.location(in: self)) }
      onPress(true)
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
      super.touchesEnded(touches, with: event)
      onPress(false)
      // A finger may slide a little while tapping: inside the button grown by 20 points still counts.
      if let t = touches.first, bounds.insetBy(dx: -20, dy: -20).contains(t.location(in: self)) { onTap() }
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
      super.touchesCancelled(touches, with: event)
      onPress(false)
      // iOS cancels a tap something else claimed first (an open menu's tap-outside-to-close took
      // every other tap on Quick open, 30 Nov 2026). Barely moved and quickly lifted, it's a tap.
      if let (at, from) = downAt, let t = touches.first, CACurrentMediaTime() - at < 0.3,
        hypot(t.location(in: self).x - from.x, t.location(in: self).y - from.y) < 10 {
        FrameMeter.shared.button("tap taken from a cancelled touch")
        onTap()
      }
      downAt = nil
    }
  }

  func makeUIView(context: Context) -> Control {
    let c = Control()
    c.backgroundColor = .clear
    return c
  }

  func updateUIView(_ c: Control, context: Context) {
    c.isUserInteractionEnabled = enabled
    c.oval = oval
    c.onTap = action
    c.onPress = { p in if pressed != p { pressed = p } }
  }
}

struct ToolIcon: View {
  var system: String = ""
  /// Android's own icon (Material's), drawn 22 pt as its `ToolButton` draws it, instead of [system].
  var material: MaterialIcon? = nil
  var label: String
  var enabled = true
  var action: () -> Void
  @Environment(\.tali) private var c
  @Environment(\.barTouchRoom) private var room
  @Environment(\.toolButtonSize) private var side

  @State private var pressed = false

  var body: some View {
    // Taps are caught by a UIKit control (`TapCatcher`), not SwiftUI's button: at the top of the
    // screen iOS holds a touch back ~0.1 s (in case it's a pull-down), so a quick tap reaches the
    // app as a press and lift together, and SwiftUI's button often dropped those (the owner's
    // iPad Pro 10.5, 30 Nov 2026: 7 taps in a row on Quick open lost). A control takes them all.
    Group {
      // A plain rectangle: with a rounded one, taps on the right half of the button before this one
      // came here instead (seen on iOS 27: half of Undo fired Redo).
      Group {
        if let material {
          MaterialIconView(icon: material, color: enabled ? c.ink : c.inkFaint.opacity(0.5), size: 22)
        } else {
          Image(systemName: system).font(.system(size: 19)).foregroundStyle(enabled ? c.ink : c.inkFaint.opacity(0.5))
        }
      }
      .frame(width: side, height: side)
      // The bar's whole height takes a finger's tap, the layout unchanged.
      .padding(.vertical, room).contentShape(Rectangle())
    }
    .scaleEffect(pressed ? 0.9 : 1)
    .animation(.easeOut(duration: pressed ? 0.09 : 0.16), value: pressed)
    .overlay(TapCatcher(enabled: enabled, pressed: $pressed) {
      FrameMeter.shared.button("ACTION \(label)")
      action()
    })
    .padding(.vertical, -room)
    .accessibilityElement(children: .ignore)
    .accessibilityAddTraits(.isButton)
    .accessibilityLabel(label)
    .accessibilityAction { if enabled { action() } }
    .disabled(!enabled)
  }
}

func penName(_ t: PenType) -> String {
  switch t {
  case .FINELINER: L("pen_fineliner")
  case .FOUNTAIN: L("pen_fountain")
  case .PENCIL: L("pen_pencil")
  case .CALLIGRAPHY: L("pen_calligraphy")
  case .HIGHLIGHTER: L("pen_highlighter")
  case .DASHED: L("pen_fineliner")
  }
}

/// What opens just for looking, and what's ready to write in.
@MainActor
enum PhoneWriting {
  static var onPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

  /// On a phone everything opens for looking, every time (a finger writes there, and it's easy to
  /// draw by accident); Write lasts until the notebook is closed. On a tablet a PDF, picture or scan
  /// does until she first taps Write there (Android's `writeOn`), and anything set to View only.
  static func opensViewOnly(_ id: String, kind: DocKind = .notebook) -> Bool {
    if onPhone { return true }
    if kind != .notebook && !(UserDefaults.standard.stringArray(forKey: "writeOn") ?? []).contains(id) { return true }
    return ViewOnly.contains(id)
  }

  /// A UI test can ask for a narrower phone than the simulator's (`-toolsRoom 300`), to see the tools page.
  static let narrowerForTests: CGFloat? = {
    guard ProcessInfo.processInfo.arguments.contains("-uitest"), let room = UserDefaults.standard.string(forKey: "toolsRoom").flatMap(Double.init) else { return nil }
    return CGFloat(room)
  }()

  /// Android's `setViewOnly`: nothing is kept on a phone; on a tablet Write also counts as the first
  /// Write for a PDF, picture or scan.
  static func setViewOnly(_ id: String, _ on: Bool) {
    if onPhone { return }
    var list = UserDefaults.standard.stringArray(forKey: "writeOn") ?? []
    list.removeAll { $0 == id }
    if !on { list.append(id) }
    UserDefaults.standard.set(list, forKey: "writeOn")
    ViewOnly.set(id, on)
  }
}

/// Items set to View only from the ⋯ menu (Android's `AppSettings.viewOnly`), on a tablet.
enum ViewOnly {
  static func contains(_ id: String) -> Bool { (UserDefaults.standard.stringArray(forKey: "viewOnly") ?? []).contains(id) }
  static func set(_ id: String, _ on: Bool) {
    var list = UserDefaults.standard.stringArray(forKey: "viewOnly") ?? []
    list.removeAll { $0 == id }
    if on { list.append(id) }
    UserDefaults.standard.set(list, forKey: "viewOnly")
  }
}

/// The pens, kept between launches.
enum PenStore {
  private static let reset: Void = {
    if ProcessInfo.processInfo.arguments.contains("-uitest"), !ProcessInfo.processInfo.arguments.contains("-keep-pens") {
      for key in ["pens", "activePen", "savedColors", "highlighterColors", "eraserAffects", "eraserFills", "eraserPrecise", "eraserSize", "scribbleDelete", SwitchBack.key, PencilGestureSeen.key, ShapeSettings.Key.autoArrow] + LassoSettings.Key.all {
        UserDefaults.standard.removeObject(forKey: key)
      }
    }
  }()

  /// A UI test starts from a new install's pens, colours, eraser and lasso unless it asks to keep them:
  /// what an earlier run left on the simulator (Freehand, another pen in use) changed what a test drew.
  static func resetForTests() { _ = reset }

  /// Android's `activePen`: the pen she last wrote with, or the first.
  static var activePen: String {
    get {
      let pens = load()
      let saved = UserDefaults.standard.string(forKey: "activePen")
      return pens.first { $0.id == saved }?.id ?? pens.first?.id ?? "p1"
    }
    set { UserDefaults.standard.set(newValue, forKey: "activePen") }
  }

  static func load() -> [PenSlot] {
    resetForTests()
    guard let d = UserDefaults.standard.data(forKey: "pens"), let p = try? JSONDecoder().decode([PenSlot].self, from: d), !p.isEmpty else {
      return PenSlot.defaults
    }
    return PenSlot.migrated(p)
  }
  static func save(_ p: [PenSlot]) {
    if let d = try? JSONEncoder().encode(p) { UserDefaults.standard.set(d, forKey: "pens") }
  }
}

/// The paper card open over the notebook: a built-in paper's, a new paper of hers, or one of hers.
enum PaperCard: Equatable {
  case builtIn(PaperStyle)
  case new
  case edit(CustomPaper)

  var editing: CustomPaper? {
    if case .edit(let p) = self { return p }
    return nil
  }
}

/// Where each toolbar last sat on screen (Android's plain map: written while bars move, so it
/// mustn't redraw anything).
/// The notebook's bars at the size they are on the owner's Android tablet. Its screen (a Galaxy
/// Tab S6 Lite: 1333 dp across, about 149 dp an inch) is as wide as an 11-inch iPad's (1180 points,
/// 132 an inch: both about 22.6 cm), but an iPad point is 13% bigger than a dp there, so the same
/// bars at the same numbers took 13% more of the screen, and the name was left only "…" (in the
/// emulator Android does the same at 1180 dp). On an iPad the bars are drawn at 132/149 of their
/// size, so they're as big as on the tablet and the row has the room it has there. A phone keeps
/// its size. Fixed for the device: nothing is resized for the name or the tools.
@MainActor
enum NotebookScale {
  static let factor: CGFloat = {
    guard UIDevice.current.userInterfaceIdiom == .pad else { return 1 }
    // An iPad mini's points are smaller (163 an inch): its bars need less taking in.
    let native = max(UIScreen.main.nativeBounds.width, UIScreen.main.nativeBounds.height)
    return native == 2266 ? 0.95 : 132.0 / 149.0
  }()

  /// One row from this many units across (any iPad held sideways, a 13-inch one upright; an
  /// 11-inch one upright has 925 and lays the row out as Android's upright tablet does, in two
  /// lines). Decided by the screen alone, so the bars' height never changes as she works.
  static let oneRowFrom: CGFloat = 1140

  static func twoRows(width: CGFloat) -> Bool { width / factor < oneRowFrom }
}

/// The widths of the one-row toolbar's parts (in the notebook's units), to give the name its room.
/// Android's rule, the name taking what the tools leave, gave "…" on a narrower screen; here the
/// name keeps at least what it shows on the owner's tablet ("Microeconomics Lec…") and the tools
/// fold into pages with the arrow (Android's ToolStrip) when the row is short. Nothing changes size.
struct RowWidths: Equatable {
  /// Back, quick open and undo; the whole toolbar; its tools strip as shown; the eye and ⋯; the
  /// name as wide as it would be.
  var title: CGFloat = 230
  var tools: CGFloat = 760
  var strip: CGFloat = 0
  var corner: CGFloat = 100
  var name: CGFloat = 0
  /// The name's bar (pencil included) is never shortened below this before the tools page. Android
  /// measures the tools first and the name takes what's left, shortened with …; on an iPad Pro 10.5
  /// (1112 pt across, the Android tablet's 1333) 170 here put "New notebook (2)"'s tools on two pages
  /// where Android shows them all (the owner, 1 Dec 2026). 120 is about 80 of text, "New notebook…".
  static let nameRoom: CGFloat = 120
  /// TopBarLayout's two gaps, the corner's own spacing, and the row's margins.
  static let gaps: CGFloat = 2 * 12 + 10 + 2 * 16

  /// How wide the tools strip may be on a row [width] across.
  func stripRoom(_ width: CGFloat) -> CGFloat {
    let fixed = max(tools - strip, 0)
    return max(width - Self.gaps - title - corner - min(name, Self.nameRoom) - fixed, 0)
  }

  /// How wide the tools strip may be when the toolbar has a line of its own.
  func stripRoomAlone(_ width: CGFloat) -> CGFloat { max(width - 2 * 16 - max(tools - strip, 0), 0) }
}

extension View {
  /// Reports this view's width when it changes (and isn't zero: a bar hiding keeps its last width).
  fileprivate func measured(_ width: @escaping (CGFloat) -> Void) -> some View {
    onGeometryChange(for: CGFloat.self) { $0.size.width } action: { w in if w > 0 { width(w) } }
  }
}

final class BarFrames {
  var frames: [String: CGRect] = [:]
}

/// The mist over the bars as they hide or come back.
struct BarPuff: Identifiable {
  let id = UUID()
  let start = Date()
  var spots: [CGRect]
  var strength: Double
}

struct BarPuffs: View {
  var puff: BarPuff
  @Environment(\.tali) private var c

  var body: some View {
    GeometryReader { g in
      let origin = g.frame(in: .global).origin
      // Light mode's mist is 1.56× (the owner, 2 Dec 2026: white on pale paper hardly showed; 30%
      // more, then another 20%).
      let strength = puff.strength * (c.isDark ? 1 : 1.56)
      ForEach(Array(puff.spots.enumerated()), id: \.offset) { _, r in
        PuffPlayer(start: puff.start, duration: PuffTiming.subtlePuff, strength: strength, even: true)
          .frame(width: r.width, height: r.height)
          .position(x: r.midX - origin.x, y: r.midY - origin.y)
      }
    }
    .allowsHitTesting(false)
  }
}

/// While the toolbars are hidden, the one thing left (Android's `ShowToolbarsButton`): a small
/// frosted circle in the corner with the eye, which brings them back.
struct ShowToolbarsButton: View {
  var action: () -> Void
  @Environment(\.tali) private var c
  @AppStorage(GlassLook.key) private var glass = true

  var body: some View {
    Button(action: action) {
      // Material's open eye (`Icons.Outlined.Visibility`), as on Android: the pair of the eye with a
      // line through it that hid the toolbars.
      MaterialIconView(icon: .viewOnly, color: c.inkMuted, size: 20)
        .frame(width: 40, height: 40)
        .glassOr(glass, in: Circle(), tint: GlassFrost.bar(c, overPage: true), interactive: true) {
          Circle().fill(c.surface.opacity(0.72)).overlay(Circle().stroke(c.line, lineWidth: 1))
        }
        .contentShape(Circle())
    }
    .buttonStyle(PressStyle(scale: 0.9))
    .accessibilityLabel(L("show_toolbars"))
    .accessibilityIdentifier("show-toolbars")
  }
}

/// A bar arriving lifts in from its own top edge, growing from 96%; the bars follow one another by
/// 40 ms and leave together, quicker (Android's `Modifier.bar`).
private struct BarLift: ViewModifier {
  var shown: Double

  func body(content: Content) -> some View {
    content.opacity(shown).scaleEffect(0.96 + 0.04 * shown, anchor: .top).offset(y: (1 - shown) * -10)
  }
}

extension View {
  fileprivate func bar(_ key: String, _ order: Int, _ frames: BarFrames) -> some View {
    onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames.frames[key] = $0 }
      .transition(
        .asymmetric(
          insertion: .modifier(active: BarLift(shown: 0), identity: BarLift(shown: 1)).animation(Ease.outStrong(duration: 0.26).delay(0.04 * Double(order))),
          removal: .modifier(active: BarLift(shown: 0), identity: BarLift(shown: 1)).animation(Ease.outStrong(duration: 0.17))))
  }
}
