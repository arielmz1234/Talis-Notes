# Progress

## 30 Dec 2026: a colour's code, and an eraser that puts itself away (not yet in a release)

What it does is item 170 in [`../CLAUDE.md`](../CLAUDE.md). How:

- **The code** (`ColourCodeField` in `PenColours.swift`): the notebook ignores the keyboard while the pen panel is open and no
  card is; the panel goes up by itself instead (`ToolPanel.lift`, worked out from where the field and the keyboard are). With the keyboard taking its room,
  `ViewThatFits` made the panel anew and the field lost the keyboard. `ShownWhole` scrolls the panel so the picker's last row
  shows whole, as it's added and while it's typed in. Letters that aren't a code's leave the field at once (`keepCode`): left to
  the view's next pass, the letter typed after one was lost (`AppTests/ColourCodeTests`).
- **Remove colour** points at the colour that was held (it pointed at the first one).
- **Switch back after erasing**: the rules are `EraserReturn` (TaliCore, times come in, so they're tested without waiting);
  `SwitchBack` keeps the time; the canvas only says when the eraser lands and lifts (`onErase`).
- **Tests**: `AppTests/PencilSettingsTests` opens a real notebook and hands the canvas each `UIPencilPreferredAction`, from every
  tool, with the Pencil on the page, a menu open and view only. A simulator has no Pencil, so the double-tap and squeeze
  themselves are only tried on a real iPad. `NewCardsTests/testWhatsNew` (`-whatsNew` shows the card), `testWhatsNewComesOnce` (a real start), `PenTests/testColourCode`.

## 23 Dec 2026, night: big notebooks are quicker to work in (2.1.9)

The owner on the older iPad (iPad Pro 10.5, iPadOS 17.7), in a notebook with thousands of strokes: deleting lagged, fast
moves dropped frames, dark paper took a second.

- **PencilKit no longer has the writing at all** (`PageWriting.swift`; `InkStack.swift` and `InkTable` are gone). It had
  a hidden copy that every delete, move, erase and undo went through: the whole notebook handed over and read back several
  times. `stored` is now a list of `PageInk` (a class, never changed once made: a changed stroke gets a new one), and the
  page draws just that. `setInk` saves and shows a change, `showInk` only shows one, `changes(from:to:)` finds what differs.
- **Changes are saved in the background, in one go** (`NotesDb.change`), not one stroke at a time on the main thread. What's
  read afterwards still sees them, since everything asked of the database runs in turn.
- **Picking up**: strokes already worked out are reused, and the tiles under them are drawn on all cores at once and only
  once (`PageTiles.drawNow`, `waitsForNow`).
- **Dark paper**: only the tiles on screen are drawn before the switch shows; the rest follow.
- Two older bugs found on the way: cutting a highlight with the precise eraser showed the rest of it over typed text until
  the eraser lifted (`staying` in `ErasePatch.swift` now follows `PagesLayer.paint`); and where the finger writes, picking
  something up by holding, carrying it and resting before letting go left a straight line (hold-to-shape was still
  following the finger; `dropTouchInk`).
- CI: the app's own tests can be run by hand (`-f tests=App/ErasePatchTests`). `testBigNotebook` also picks up, moves,
  deletes and undoes; the times are in `*-times.log`.

## 23 Dec 2026: 2.1.8, big notebooks and invisible cards

See item 167 in [`../CLAUDE.md`](../CLAUDE.md): cards from a sync are never left invisible, notebooks with 400 strokes or more open at once and get their writing a moment later, dark paper changes in one go. Checked with `testBigNotebook` on CI's simulators; the times on the older iPad (iPad Pro 10.5, iPadOS 17.7) are the owner's to judge.

## 23 Dec 2026, evening: dark paper, previews and the outline (2.1.7)

- **The outline stays on her page when another is dropped** (the owner's video: for one frame it jumped to the page just
  moved). The strip's order changes a moment before the canvas reports the page in view; `StripPages.keepOutline` pins it
  for 400 ms, also when a page is copied or added from the strip.
- **The strip's pages follow the paper**: another paper, its colours or lines, dark paper (`applySettings` →
  `strip.redrawAll`). The old picture stays until the new one is ready.
- **Dark paper makes the notebook dark** (`barColors`): the family's dark look when the app or the paper is dark. In the
  dark theme, dark paper changes only the page. The desk is the family's own in both. Dark ink dots get a light rim on
  dark bars. The clock at the top keeps the app theme's colour.

- **Dark glass over a page is nearly solid** (`glassOverPage`, `GlassFrost`): over white paper the see-through dark bars came
  out grey with icons hard to see, and a menu open while dark paper was turned on went pale. Light glass is unchanged.
- Checked on the simulators (iPad and iPhone): `testMoveOnceAndDeleteMist`, `testDarkPaperLightTheme`, `testDarkPaperDarkTheme`. CI stops a test that
  hangs after 7 minutes, so its log is kept.

## 23 Dec 2026, later: the menu's freeze, a page lifts, page moves (2.1.6)

- **The ⋯ menu froze an iPad with iPadOS 17.7; 2.1.5's guess (the library not reaching the popover) was wrong.** The
  iPad's live log over USB (`pymobiledevice3 syslog live -pn TalisNotes`) showed the menu's own views being rebuilt
  about 130 times a second without end, and nothing else in the notebook: the system popover never settled. iOS wrote no
  crash report for it. Before iOS 26 the menu is now the app's own card, as on a phone (`NotebookView.menuIsCard`).
- **A page held in the strip only lifts** (a little bigger, a deeper shadow, over its neighbours) while its menu is
  open or it's carried; the outline only ever means the page in view.
- **What goes with a page** when it's moved, copied, cleared or deleted (`PageHomes`, as on Android): a group as one, a
  stroke by where it began, a coloured area with its outline, anything else by its middle. Editing something that already
  hung past the last page doesn't add a page (`Pages.grown`).

## 23 Dec 2026: the three-dot menu on older iPads, the strip's move and delete (2.1.5)

- **The ⋯ menu closed the app on an iPad with iPadOS 17.7** (the owner's iPad7,3; not on his iPhone). Suspected cause: that
  iPadOS doesn't hand the notebook library on into the popover, which the paper picker in it needs. It's now given to the
  menu directly (`.environment(lib)` in `NotebookView`). To be confirmed on that iPad. The newest Xcode can't run
  iOS 17 and 18 simulators, so the usual tests never see them.
- **A page moved in the strip animates once**: the strip takes the new order itself and `rearrangePages(stripMoved: true)`
  doesn't play the move again.
- **A page deleted in the strip goes in mist first**, then the others close up (`SlideStrip.vanish`); from its preview too.
- Only writing is cut at the page edge; shapes, fills, pictures and text show whole across two pages (unchanged here,
  Android now does the same).
- `testMoreMenuOpens`, `testMoveOnceAndDeleteMist`.

## 22 Dec 2026: the page strip everywhere, page actions, Group (2.1.4)

- Android's item 163. The strip (`SlideStrip`) is in everything with pages; open or closed is kept apart for notebooks,
  files and files of one page. Its pages are `StripPages.Slot`s that keep their picture as they move; pictures are made
  only while it's out, and a page being written on is drawn again once she stops.
- Holding a page there opens `HoldMenu`; moving on up or down carries it (`StripList`, on `PageHold`, which runs beside
  the pages' buttons). What's on screen stays put (`rearrangePages(stay:)`). The last tile adds a page.
- Pulling for a page with two fingers now works on an iPad. Two fingers landing at the very same moment left the
  `StrokeWatcher`s neither following nor failed, and scrolling waits for them; that was fixed on iPhones only
  (4 Dec 2026). They now fail unless the pencil is down. The pinch guard (`PagePullGate`) is on iPads too.
- `Pages.blank` in an order is a new page (add after). Clear page keeps a PDF's own page and voice memos; clearing every
  page keeps the memos too. The pages card has both, with named buttons on a phone.
- Group: `ItemGroups` and the "G=" tag / "group" key, the same as Android's (`Grouping.swift`).

## 22 Dec 2026: restores that carry on, a backup file kept by itself, rating and hello, paper cards (2.1.3)

- Android's item 162. `BackupJobs` runs every backup and restore for the whole app: Backups, the side menu's bottom
  line and the phone's pill show it, whatever is closed. A restore cut short is remembered and carries on when the
  app is next opened; meanwhile iOS gives a little background time (`BackgroundTask`), and iOS 26 a long task it
  shows itself (`LongTask`), which ends if the app is swiped away.
- The first-open card has *A backup file* too (`FileBackup`), *Recommended* on iCloud and Google Drive, and turns the
  chosen backup on before asking about restoring.
- `AskTimes` (TaliCore) and `Moments`: the system's rating card and `HelloCard`, same numbers as Android.
- Paper cards: a tap on her own paper in use opens the card with Delete; the replace card lies on top of it
  (`HeldPaperCover`), so nothing flashes and Cancel goes back; papers don't jump to the first place while picking.
- Backup files are saved through UIKit's own save screen (`SaveScreen`), which waits for a screen to go over.
- Checked: core tests and build in CI; `NewCardsTests` on iPad and iPhone in Glass, Cloudy and Minimal, with the
  pictures looked at (first-open cards, save screen, a slow stand-in restore, hello card, paper cards). Some tries timed out
  when CI's machine froze (the app was idle, and a recorder beside it stopped too; 2.1.2 does the same). Not run on a
  device: real iCloud and Drive restores, carrying on once closed, the rating card.

## 20 Dec 2026: merging table cells (2.1.1)

- Rubbing the eraser along a line inside a table merges the cells either side; crossing a line does nothing, so rubbing out writing never merges. Merges stay rectangles. A straight pen line along a hidden line splits the merged cell again and isn't kept. A table is erased only by its outside, once the eraser lifts. Same rules as Android (`TableShape.merges`, `rubbed`, `mergedAcross`, `splitAlong`; `Eraser.swift`'s `rubTable`, `splitTable(after:)` in `AutoArrow.swift`). Built and unit-tested in CI; not run on a device.

## 20 Dec 2026: backup on first open, smooth circles, clouds that move, removing a used paper

- Android's item 159: the first-open card asks where to back up (iCloud or Google Drive), then whether to restore
  from it, turns it on and closes by itself; shape outlines bend smoothly on curves (`smoothBends`); sky clouds
  form again in a new place (`SkyRoom`, oval tap areas `CloudTap`); removing a paper notebooks use asks what they
  get instead (`ReplacePaperCard`, `Library.replacePaper`). The Shapes panel's bottom fade goes at the end.
- Checked: core tests and build in CI. Not run on a device.

## 17 Dec 2026: page dragging scrolls, easier edge scrolling, buttons line up

- Pages screen: holding a page and resting it near the top or bottom of the pages scrolls them (a display link in `PageHold.Probe`, speed from `EdgeScroll.pages`, Android's numbers). There was none before.
- Notebook: carrying something to the screen's edge scrolls sooner and from further in (`EdgeScroll`: zones 130, at most a fifth of the screen, wait 0.08 s, settle 0.25 s, a definite start speed, fastest 1100), the same as Android.
- Buttons: `ButtonRow` wraps into lines that each fill the card (`stretchesButtons`), so they line up at both edges; `CardButtons`, the leave card, Settings and the screenshot sheet use it.
- Checked: core tests and build in CI. Not run on a device.

## 16 Dec 2026: the glass on a chosen folder, and adding from inside a folder (2.0.3)

- Android's item 157: + › File starts on the open folder; Table after Rectangle.
- The glass highlight was cut at the edges of the folder lists (its rim reached past the scrolled list): the
  room round the rows is inside the list now. In the side menu it was squeezed into what still showed of its
  folder; now it keeps its shape and is cut where the rows are (`GlideClip` in `SlidingSelection.swift`).

## 16 Dec 2026: tables, exporting chosen pages, files always open with Save (2.0.3)

- Android's items 154-156, same code in step: `TableShape` in TaliCore (dots, +, cells, locking), its cell
  colours drawn on the page, while carried and on export, *Rows and columns* in the selection menu, the Fill
  tool on a cell; `ExportPages.sheets(only:)` and the `ChoosePages` card; `Role.rise` on 1/x; the setting for
  files from other apps removed.
- Checked: 575 core tests; `testATable`, `testExportingChosenPages`, `testAFileFromAnotherAppAsksForItsFolder`,
  `testFunctions` and `testExport` on iPad and iPhone, with the pictures looked at. Not tried on iOS: dragging a +,
  moving or turning a filled table, 1/x's new dot (those by hand on Android's emulator), and any of it on a real device.

## 16 Dec 2026: a scale for functions, and functions read from a picture

- *Scale* on the function card: numbers along the axes (Android's item 150, same steps).
- A camera and a photos button on the function card (`Camera/FunctionPhoto.swift`): the picture with a crop
  frame that starts round the writing it finds, what it reads live beside it, *Use this function* puts it in
  the card. `FunctionNet` (Accelerate) and `FunctionReader` in TaliCore are Android's, line for line, with the
  same weights file (`../app/src/main/assets/function-reader.bin`, bundled by `project.yml`).
- Checked: core tests read the same photos as Android's (`FunctionReaderTests`); `testAFunctionFromAPhoto`
  (a drawn page stands in for the camera, `-functionPicture`) on iPad and iPhone. Not tried: a real camera and
  real handwriting on a device, and the photo library's picker (the system's own).

## 16 Dec 2026: waves start at one cycle, exponentials grow at either end

- Android's item 153, same code in step (`FunctionShape.from`, `plan`, `roles`; `FunctionKind.grows`).
- Checked: core tests, and the functions' UI tests on iPad and iPhone. The dots were pulled by hand on Android's emulator only.

## 16 Dec 2026: functions lock onto other shapes

- Android's item 152, same code in step: `FunctionShape.snaps()` and `dragging`, `Snap.alongPath`, real corners
  only for curves in short pieces, and the higher limit in `Snapping.startMoveSnap`.
- Checked: core tests (`SnapTests`, functions). Tried by hand on Android's emulator only.

## 10 Dec 2026: full iCloud or Google Drive says so; Open With from Files

- The owner's iPhone: iCloud backup with no room left still said *Backed up*. Writing into iCloud always
  works at once (the system uploads later), so `ICloudFolder.confirmUploads` (a `CloudFolder` step after each
  backup, nothing for Drive) waits up to 15 s for iCloud to try and throws `full` on
  `ubiquitousFileNotUploadedDueToQuota`: *Your iCloud is full…* (`icloud_is_full`). A full Google Drive (403
  "storageQuotaExceeded") says *Your Google Drive is full…* instead of *refused access (403)*, as Android now
  does. Neither is sent as a crash report.
- Build 237 on the owner's full iCloud still said *Backed up*, and his iPad found no backup: iCloud said nothing
  at all, it just kept the files on the iPhone. So a backup now counts only once iCloud has the files: still
  not up after 15 s → `waiting` (*Saved on this device, waiting for iCloud to upload it…*,
  `icloud_waiting_to_upload`), checked again by the quiet backup with growing waits even with nothing new
  (`unconfirmed`), and *Backed up* only once it's up. "Full" is also read from the file provider's
  `insufficientQuota` and from wrapped errors (`isQuota`).
- Then on the iPad (still full) it flipped between a red *Backing up now* and *waiting* as it retried. Now: not up
  after 15 s while online → `probablyFull` (*iCloud isn't taking the backup: your iCloud storage is probably full…*,
  `icloud_probably_full`; offline → the usual *couldn't reach iCloud*, retried). Full or probably full isn't
  retried: later backups still write their files (for when there's room) without waiting again, quiet runs with
  nothing new only look whether the files went up (`recheck`, no *Backing up now*), and Backups keeps showing the
  problem while `stuck`. `Online.now()` (NWPathMonitor). `icloud_waiting_to_upload` went.
- With room (the owner bought iCloud), iCloud took a minute or more to upload, and the app treated that as a
  failure: it redid the whole backup again and again (*Backing up now* ↔ red *waiting*). Now a backup writes its
  files once and a quiet watcher (`watchUploads`, every 3 s, no *Backing up now*) follows iCloud's upload
  (`CloudFolder.uploadState()`: done / uploading / waiting / full, from `ubiquitousItemIsUploading(ed)`). Meanwhile
  Backups and the side menu say *Saved. iCloud is uploading it…* (`icloud_uploading`, grey, not red), then *Last
  backup: just now*. *Probably full* only after 150 s with nothing moving while online; a quota error says full at
  once. Restore starts every file downloading together (`prefetch`) instead of one after another.
- The real reason it never settled: the upload check counted the `Backup files` folder (inside Documents) and
  iCloud's stand-ins (`.name.icloud`) for another device's files, which never report "uploaded". Now only real
  files whose bytes are on this device are checked.
- Another device's changes (the owner's new folder never reached the iPad): while the app is on screen a live
  iCloud search runs (`ICloudLive`), which keeps iCloud fetching changes and catches up 2 s after a file arrives,
  instead of only a one-off search every half minute that could miss what iCloud hadn't fetched yet.
- **iCloud backup moved to CloudKit** (the owner: a settings file sat at *Waiting…* in Files for 10+ minutes with
  nothing slowing his phone; Apple Notes and GoodNotes sync in seconds). Each backup is a record in the private
  database's `Backups` zone (`ICloudRecords`: `nb-<id>` / `settings`, fields kind, notebook, updated, device, name,
  file asset), saved straight away with a clear answer: `quotaExceeded` → *Your iCloud is full*, network errors
  retried, `notAuthenticated` → *iCloud is off*. Listing is `recordZoneChanges` without the files. The PDFs stay
  in iCloud Drive (`Documents/`, seen in Files); older iCloud Drive backup files still restore and are removed as
  each notebook is backed up again. The upload watching, `ICloudLive`, `Online`, `icloud_uploading` and
  `icloud_probably_full` went. Needs the `Backup` record type in the container's Production schema (CloudKit
  Console), and `CloudKit` in `icloud-services` (project.yml).
- The owner asked to see the backups in Files: they're now in iCloud Drive › Tali's Notes › *Backup files*,
  named after the notebook with its properties in brackets (`Statics [n~id~updated~device].zip`,
  `ICloudNames.data(title:)`, `backupFolder`); the query searches the Documents scope too. Older hidden ones in
  `Backups/` are still read and replaced by a named one the next time that notebook goes up. PDF markers stay
  hidden. Backups' iCloud *How it works* says where they are.
- The library's "not backed up" banner is no longer about Google Drive only: *Back them up to iCloud, Google Drive
  or a file…* (`back_them_up_to_icloud`), and a tap (or *Back up* on a tablet, `set_up_backup`) opens Backups
  instead of Google's sign-in. It goes once any backup is on, or a backup file is saved, as before. Android
  keeps its Drive banner (no iCloud there).
- App Store screenshots show real notes: the store run (`store_shots`) now runs `StoreShotTests`, which launches
  with `-demo <UITests/store-demo.zip>` (the promo video's demo backup, `promo-video/capture/base/base_en2.zip`:
  handwritten Statics, Calculus II, Circuits, Economics…, a Cell Biology PDF) instead of `-seed`, and shoots the
  library, Statics (and its Shapes panel), Calculus II with the pen panel, Circuits, Economics, the PDF, and on
  iPad Backups and Settings. The first store run (blank sample notebooks, a few test lines) looked empty.
- Files' *Open With* didn't list the app for a PDF in iCloud Drive: it lists only apps that open files in
  place, so `LSSupportsOpeningDocumentsInPlace` is true and `Incoming.open` copies the file at once
  (security-scoped, coordinated) and reads the copy. Also opens .ppt and PowerPoint templates, and backup
  .zip files: *Restore this backup?* (`Incoming.backup`, a `ConfirmCard` on the root view), then a merge as
  Backups › Restore does, the result shown in the pill. Built in CI, not run.

## 10 Dec 2026: restoring from an empty iCloud said "Google Drive"

- The owner's iPhone: Restore from iCloud with nothing backed up there yet said there was no backup "in this
  Google Drive". Each backup place now words its own (`CloudDestination.noBackup`; iCloud's says to back up
  from the other device first, `there_s_no_backup_in_icloud`, all six languages). The wait before it (up to
  20 s while iCloud says what it has, as a new device may not know yet) is unchanged. Built in CI.

## 10 Dec 2026: tidying

- PencilKit never draws a pen any more (every pen is `OwnInk`), so `inkOn` (always false) went, with
  every place that switched PencilKit's drawing off and on again (hold-to-shape, the hold that picks
  up or offers Paste, moving the selection, the text box's handles); `applyTool` keeps it off. Also
  removed: `GoogleAuth.hasAccount`, `View.glassGroup`, `TaliType.displayLarge` (nothing used them),
  two `guard let canvas` that no longer used it.
- Checked: no TODOs, debug logging or commented-out code left. Built in CI.

## 10 Dec 2026: folders follow the newest change across devices (with Android)

- `folders.updated` (schema 9, as Android's) is set when a folder is made, renamed, recoloured, moved or
  reordered (a reorder stamps every folder it renumbers). A merge (Drive or iCloud catch-up, any restore)
  still adds folders it lacks and now takes another device's name, colour, parent and place for a folder
  both have when that copy is newer; older backups never win. Folders left inside each other or under a
  missing parent go to the top (`untangleFolders`). Deleted folders stay deleted.
- `BackupTests.foldersFollowTheNewestChange`. Built in CI; not tried between two real devices.

## 10 Dec 2026: carrying an open text box with a drawing finger drew a line

- The owner's iPad (pen picked, *Draw with finger* on): a finger tap opened a text box (picked up,
  not typing), and dragging it then drew a line behind it. The open box and its dots and chips are
  views inside the canvas, so the canvas's own ink (which draws every pen) got the same finger as
  the box's carry gesture. `draws(t)` is now false for a touch that landed on the open box or its
  handles (`onOpenText`), so own ink, the eraser, the Shapes tool and hold-to-shape all leave it be.
  And as on Android (the owner's call): with a finger that writes, a tap on a text box writes like
  any tap and no longer opens it; a hold picks it up (`textTap` returns for `fingersDraw` first; the
  Text tool still opens a box with a tap, through `textPlaceEnded`). The first fix
  (the finger hold, below) was right but covered only the hold. Android never had it: a drawing
  finger's tap writes there, and the open box is a Compose layer above the canvas.
  `SelectingTests.testHoldingATextBoxWithAPenWritesNothing` holds and carries a box, counting dark
  pixels along the way, then checks a tap doesn't open it.

## 10 Dec 2026: Backups and Settings scroll when they don't fit

- The owner: Backups ran off the screen and couldn't be scrolled. `CardBody` always took its full
  height (`fixedSize`), so a card taller than the screen was just cut off. `CardBody(fits: true)`
  (Backups, Settings) is one scroll view capped at its content's height: as tall as it needs when
  there's room, scrolling when there isn't, and never made again (a fold she opened or a backup's
  status stays; switching with `ViewThatFits` would have reset them). Cards now sit 24 pt clear of
  the screen's top and bottom (`DialogOverlay` padded after sizing, so a tall card had the whole
  height). Android's `CardBody` already did this (`weight(1f, fill = false)` + `verticalScroll`).
  Built in CI, not run.

## 10 Dec 2026: a carried folder can go to the other row where the grid wraps

- By the first folder of a row, the upper half of its leading edge puts the carried folder at the end
  of the row above, the lower half at the start of this row; by the last folder of a row, the lower
  half of its trailing edge the start of the row below (the owner: by a row's first folder it could
  only go just before or after it). `LibraryCarry.rowBreak` (rows found from the tiles' frames,
  `HoldSpots.live`); the same as Android's `atRowBreak`, checked there on the emulator in all three
  cases. iOS built in CI, not run.

## 10 Dec 2026: iCloud backup, a finger hold no longer draws while carrying, "may take a while"

- **A finger hold on a text box (or shape, picture) drew while carrying it** (the owner's iPhone video:
  held on "Hihihi", moved, and a line followed the box). The hold's own drop only covered our ink;
  PencilKit's stroke had started 0.7 s before the carry, older than the carry's 0.2 s drop window, and
  the selection's update switched PencilKit's drawing back on. Now `dropTouchInk(began:)`
  (`HoldToShape.swift`) drops everything the touch wrote since it came down (our ink and PencilKit's,
  and anything handed in later, through `hold.dropSince`), and PencilKit stays off while a held finger
  carries (`applyTool`: `!lasso.lock.pickHeld`). The paste hold had the same gap (its comment said
  the dot was dropped; nothing did it): it uses `dropTouchInk` too. Circle select and scribble already
  dropped theirs; the unlock hold never takes a writing finger.
- **iCloud backup** (`Data/ICloudBackup.swift`, `CloudBackup.icloud`, TaliCore `ICloudNames` with
  `ICloudNamesTests`): the same rules as Google Drive (`CloudBackup`): a file per notebook, a settings
  file, PDFs if wanted, catching up every half minute and when the app comes back, restore merges.
  Container `iCloud.com.tali.notes` (entitlements and `NSUbiquitousContainers` in `project.yml`).
  Backups live in `Backups/` (hidden from Files), each file's properties in its name
  (`n~<notebook>~<updated>~<device>.zip`, `s~…`, PDF markers `p~<notebook>~<pdf name>`), since iCloud
  keeps no hidden properties; PDFs in `Documents/` = iCloud Drive's "Tali's Notes" folder. Listing
  asks iCloud (`NSMetadataQuery`, data scope) so a new device sees files it hasn't downloaded; a
  restore waits up to 20 s for iCloud to say what's there. Reading downloads first
  (`startDownloadingUbiquitousItem`, up to 3 min). Two devices' files for one notebook: the newest
  stays (`newestOnly`). Not signed in / iCloud Drive off / sideloaded: "iCloud isn't on…".
  UI: the welcome card has four tiles, two by two on iPad (iCloud and Google Drive both
  *Recommended*, then files and folder; stacked on iPhone); Backups has an iCloud section above Google
  Drive (`CloudSection`, `CloudWords`, the middle now scrolls in `CardBody` if it must); the sidebar
  footer shows iCloud when it's on; the banner goes when either is on; "Up to date with iCloud: N".
- **Status lines still working after 10 s** add a quieter line "This can take a few minutes.
  Everything's fine, it's still working." (`WorkingText`, Android too).
- **Not checked on a device** (the owner can't test iCloud): built and core-tested in CI only. The
  TestFlight run tells whether automatic signing can add the iCloud container to the App ID by itself.

## 10 Dec 2026: bundle ID is com.tali.notes.app

- Apple refused `com.tali.notes` when the owner registered the App ID ("not available": another account holds it,
  maybe his old free Apple ID team from running on a device in November). The app is now `com.tali.notes.app`
  (`project.yml`); test targets keep their ids (never registered). Android keeps `com.tali.notes`.
- The Google OAuth iOS client ("iPad and iPhone") must have its bundle id changed to `com.tali.notes.app`, or
  Drive sign-in fails on iOS. The Keychain service and log subsystem strings stay as they were (just names).
- App Store Connect's new app uses `com.tali.notes.app`. Team ID 69QHMBC76L.
- First TestFlight upload worked first time (run 209, build 209.1). Apple's ITMS-90725 warning: built with the
  iOS 26.5 SDK; **from April 2027 uploads need Xcode 27 / the iOS 27 SDK**: move the workflow off `macos-26`'s
  default Xcode before then. **Done 10 Dec 2026:** `macos-26` only had Xcode up to 26.6 (build 237 still
  got the warning), so every job now runs on GitHub's `xcode-27` image (Xcode 27.0-27.2, iOS 27 simulators:
  iPhone 17 for phone runs, iPhone 18 Pro Max for the 6.9-inch store shots).

## 10 Dec 2026: placing a text box glides smoothly

- The owner's video (iPad): when a new box needed the page to zoom or move, the page sat still for
  a few frames, then leapt about half the way in one frame and crawled the rest. Measured frame by
  frame from the video. Causes: the glide was asked for before the box and keyboard were set up,
  so its first frame came after that stall and jumped 33 ms ahead; and its strong ease-out does
  most of the move in the first frames.
- `CameraGlide`: the clock starts at the first frame and moves on at most 1/60 s a frame. It stops
  before its last step, so `done` sees no glide running (the "check again when done" after placing
  a box never ran before).
- `placeText` starts its glide in the same moment the box opens (before it, so the keyboard's
  arrival leaves the page to it), with CSS's `ease` curve over 0.36 s (`glideCamera(gentle:)`).
- `showForTyping` moves the page with the same glide (0.28 s) instead of UIKit's animated scroll.
- Built in CI; not run on a device.

## 10 Dec 2026: folders make way live while carried

- A folder carried to another folder's edge takes that place in the grid and the side menu at once, the others springing aside (`LibraryCarry.shuffle`, `shown(_:)`); let go, it lands where it shows. The accent line with a dot is gone (the owner's request). Same as Android 1.0.88.
- A folder tile takes a carried folder from any side: its middle puts it inside, anywhere else on or round it (12 pt) sets it before (start half) or after (end half); the folders make way only after the finger stays 0.22 s, so a quick pass moves nothing.
- The "not backed up" banner goes once backed up (Drive on, or a backup file saved; it used to stay once shown).
- Built in CI; not run on a device.

## How to pick this up

1. Read `BRIEF.md`, `PLAN.md`, this file, `OWNER_TODO.md`.
2. **Since 25 Nov 2026 this app lives in `ios/` of `arielmz1234/Talis-Notes`** (the Android repo,
   branch `master`), with all its history; `Talis-Notes-iOS` is archived. See `ios/CLAUDE.md` and
   the top of `../CLAUDE.md`. Look at the last run of the *iOS* workflow and its screenshots
   (`gh run list -w iOS -L 3`, `gh run download <id> -D <scratch dir>`, where the GitHub CLI is
   installed; otherwise the public API and links, see `ios/CLAUDE.md`). Landscape iPad screenshots
   come out sideways (rotate them when reviewing).
3. There is no Swift on the Windows PC; every compile happens in CI. The quick run takes about 15
   minutes; the full UI suite runs only when asked (see `ios/CLAUDE.md`). Batch changes, and read
   compile errors with `gh run view <id> --log-failed | grep error:`.
4. **Rule: never change what a basic tap, hold or touch does without the owner asking.** (A Pencil
   tap that picked shapes up was added unasked and had to be taken out; see 24 Nov below.)

## 10 Dec 2026: files are picked in copy mode (Google Drive kept loading)

- A tester's iPad: + › File opened files from the iPad and iCloud, but Google Drive in the picker
  only showed "Loading" forever. The spinner is inside Apple's picker, waiting for Google Drive's
  storage extension, so it may be Drive's side (signed out, needs opening once, out of date). What
  the app chooses is the picker's mode: `.fileImporter` opens files in place, which asks the
  storage app to support opening in place and leaves downloading to us. + › File and a notebook's
  *Add PDF* now use `UIDocumentPickerViewController(forOpeningContentTypes:asCopy: true)`
  (`copyingFilePicker`, `Library/CopyingFilePicker.swift`): the picker has the storage app download
  the file and hands over a local copy, as Files and Mail do. Backup restore still uses
  `.fileImporter` (zips, folders). Built in CI; not tried with Google Drive on a device.

## 10 Dec 2026, evening: placing text, after the owner's video

- One glide: zoom, sideways and up for the keyboard, to a place worked out once and clamped inside
  the pages (`insets(at:)`), 0.3 s; the keyboard's height is remembered (`lastKeyboard`), so the page
  doesn't move again when it comes. The box can't give up the keyboard in its first 1.2 s unless it's
  being put down (`textViewShouldEndEditing`, `openedAt`, `lettingGo`): something took it away as the
  box opened and the retry brought it back. Not reproduced here; the owner to check.
- A new box stays a line while it's open (typed in or not), hugs its words once put down.
- A tap off the paper opens nothing; near the right edge the line ends at the page's edge.
- Same as Android item 136. Built in CI; not run on a device.

## 10 Dec 2026, later still: Restore from Drive turns Drive backup on

- In Backups, *Restore from Drive* now calls `restore(turnOn: true)`, like the welcome card, so the
  card shows Drive connected and the banner goes. Same on Android.

## 10 Dec 2026, night: placing text feels quicker; Apple Pencil handwriting in the box

- The owner on 1.0.86: the keyboard opened, closed and opened again; zoom, lift and keyboard came one
  after the other and felt slow; Scribble (writing words with the pencil into the box) was taken as a
  stroke. Now `placeText` glides zoom and lift in one 0.22 s move (`showForTyping` waits while
  `cameraGlide.running`, then checks once) and opens the box at the same time, once the touch is
  over (`DispatchQueue.main.async`, the old box put down in the same moment). While typing, pencil
  touches over the box's line or near it aren't drawn (`scribbles(_:)` in `draws`), so Scribble gets
  them; a pen drag with the Text tool then never makes a new box. A new empty box starts as a line
  (`lineLetters`, 12 letters). Same as Android item 135. Built in CI; not run on a device.

## 10 Dec 2026, later: the keyboard is a tool, placed like a shape

- The owner: the keyboard button opened a box at once; now it's a tool (`Tool.text`, lit like the
  others; the hint `tap_where_the_text_goes`). A pen tap (or a finger tap) on the page puts a box
  there and opens the keyboard; a tap on a box opens it; a pen drag draws a dashed box
  (`showTextPlace`, through `OwnInk.text`) and makes a sized box that wide and tall (`placeText`).
  If the letters would show under 20 pt (`typeMin`), the page first glides in round the spot
  (`glideCamera(done:)`), then the box opens and `showForTyping` lifts it clear of the keyboard.
  The tool stays on until another is picked. Same as Android (item 134). Built in CI; not run on a
  device.

## 10 Dec 2026: a folder carried into the folder on screen glides into place

- The owner: a folder carried from the side menu and let go beside a tile in the grid arrived on
  the new-folder mist, as if just made. Now `moveFolder(carried: true)` from a drop, when the
  folder lands in the place shown (the open folder, or All folders for the top level), skips the
  arrival puff: the tile glides from where the carried copy was let go (`LibraryCarry.landedAt`,
  the copy's middle in the window) into its slot (`landsFrom` in `Carry.swift`: a UIKit probe reads
  its window frame, it's hidden until then, then a spring from that offset; mirrored for RTL), above
  its neighbours, which make way. Moved anywhere else it still arrives on a puff there. Same on
  Android (item 133). Built in CI; not run on a device.

## 9 Dec 2026, night: deleted folders stay deleted; folders in any order

- **A deleted folder stays deleted** (Tali: folders deleted on one device came back). Every notebook
  file and the settings file on Drive carry the folder list, and every merge used `INSERT OR IGNORE`,
  so another device or an older file brought a deleted folder straight back. `Library.deleteFolder`
  remembers the folders it removes (UserDefaults `deletedFolders`), and `NotesDb.merge(from:
  deletedFolders:)` removes them again after merging (what was in them lands at the top). Passed in by
  Drive's catch-up (`CloudBackup.merge`) and restoring files (`RestoreFiles`). Core test
  `BackupTests.aDeletedFolderIsNotBroughtBack`. Same as Android (item 131).
- **Folders in any order** (the owner): a folder carried (hold, then move on) to the edge of another
  goes beside it: the top or bottom 30% of a side-menu row (`DropEdges.row`), the start or end 25% of
  a folder tile (`.tile`, mirrored in RTL); the middle still puts it inside. An accent line with a dot
  shows where (`LibraryCarry.line`, drawn by `CarryLayer` over the copy). Beside a folder in another
  folder moves it there too; a row with its folders unfolded under it has no bottom edge; nothing
  lights where it would change nothing. `DropTarget.beside(neighbour, after:, parent:)`;
  `Library.moveFolder(_:to:at:)` renumbers the folders there. Moving along among the same folders
  gives no undo pill (moving to another folder does, and undo puts it back in its old place). Same
  as Android (item 132, checked there on the emulator). Here: compiled in CI only, not run.

## 9 Dec 2026, late: a PDF that crashes iOS is read only once

A tester's copy closed at every backup (crash reports: SIGSEGV inside CoreGraphics'
`CGPDFScannerScan` under PDFKit's page drawing, on a Swift task). The PDF also crashed Apple Notes:
a broken (or malicious) PDF hitting a bug in iOS 27.2.1's own PDF reader. With *Also keep a PDF of
each notebook* on, every backup drew each imported PDF from its file (`CloudBackup.makePdf`, Export
at Balanced), so it crashed every time. Turning that switch off stopped it.

`Data/PdfGuard.swift`: a crash in Apple's reader can't be caught, so before a PDF's pages are read
(`SharpPage.draw` with its own lines: export, backup PDFs, zooming in, previews; and the page pictures
made on import, `Library.renderPDF`) a note naming the PDF is written to `PdfReading/`, removed when
done. `CrashLog.collectLastRun` hands what the last run left to `PdfGuard.collectLastRun`: if it ended
with a signal whose backtrace has PDFKit or CoreGraphics in it, or closed on screen with nothing to
say why, the PDF is added to `unreadablePdfs` (UserDefaults) and never read again: `SharpPage.of`
gives nil, so its pages show, export and back up from the pictures made on import. One that crashed
while being added has its files removed. The crash banner says which item (`pdf_unreadable_in`,
`pdf_unreadable`, `pdf_unreadable_adding`, iOS-only strings in `tools/ios_strings.json`, six
languages), and the report gets a RECOVERED line naming the PDF. `AppTests/PdfGuardTests`. Built
and tested in CI only; a real crashing PDF wasn't tried (the tester's file isn't here). The Android
app reads PDFs with `PdfRenderer` in the same process and could get the same guard.

## 9 Dec 2026, night: a fast zoom out never shows the page empty

The owner's video: zoomed in, a quick pinch out showed only the writing near where he'd been for
about 0.2 s (10 frames); the strokes above, the Hebrew text and the hatching beside it were missing
and then all popped in. Tiles were kept only round the screen (sharp 0.35 screens round it, a quarter
as sharp 1.5 screens round it), and a fast zoom out went past both. `PageTiles` now also keeps the
whole notebook at one coarse level (`overview`: the sharpest level that takes at most 20 tiles, never
sharper than 1 px a unit; 4 A4 pages = level -1), drawn in the background, never culled, and never
waited on by a change (`onlyOverview`: redrawn behind and put up when ready). `hideCovered` shows it
only where nothing sharper is up, so a fast zoom out is soft there for a moment, then the sharp
tiles replace it together as before. Built in CI only; needs the owner's eye on the iPad.

## 9 Dec 2026, night: a pinch zooms a third less

The owner (comparing with Samsung Notes): a pinch zoomed too much. Like Android 1.0.83, a pinch now
zooms by the fingers' spread to the power `ZoomResist.pinchRate` (0.67): twice as far apart is
1.59x. Pages used UIScrollView's own pinch, which can't be slowed, so pages now zoom with our pinch
(`endlessPinched` in `Endless.swift`, no resistance on pages) and glide back inside the pages
after (`settleInside`, as the scroll view bounced back); `PagePullGate` now stops our pinch during
a pull. Core test `aPinchTakesTwoThirdsOfTheSpread`. Built in CI only; the feel, zooming near the
top and end of a notebook, and the pull for a new page need trying on a device.

## 9 Dec 2026, evening: ready for TestFlight and the App Store

The owner is enrolling in the Apple Developer Program. Plan: the first App Store version without
iCloud, then iCloud as an update a few days later (the App ID and container are set up now, see
`OWNER_TODO.md` §2).
- `App/Resources/PrivacyInfo.xcprivacy`: Apple's privacy manifest (no tracking, nothing collected;
  required-reason APIs: UserDefaults CA92.1, file timestamps C617.1 for CrashLog).
- Version 1.0.0 (`MARKETING_VERSION`; was 0.1.0).
- CI job *Upload to TestFlight* (`testflight` input of *Run workflow*): archive with automatic signing
  through an App Store Connect API key (`-allowProvisioningUpdates`, Admin key), export with
  `destination: upload`, build number `run_number.run_attempt`. Secrets `APPLE_TEAM_ID`, `ASC_KEY_ID`,
  `ASC_ISSUER_ID`, `ASC_KEY_P8`. The check and .ipa jobs are skipped on such a run.
- **Not checked**: the job can't run until the secrets exist; its first run may need fixing
  (signing on a fresh runner is the likely spot: if xcodebuild can't make a development certificate,
  archive unsigned and let the export's cloud signing sign it, or keep a distribution .p12 as a secret).
- Later the same evening: `appstore/LISTING.md` (every App Store Connect field, Apple's twin of
  `play/README.md`); the privacy policy covers iPad and iPhone (`site/privacy.html`, also pushed to
  `talisnotes/talisnotes.github.io`); a *store_shots* option of *Run workflow* (job *App Store
  screenshots*: ScreenshotTests on the 13-inch iPad and a 6.9-inch iPhone (`iphonemax` in
  `ci-shots.sh`, iPhone 17/16 Pro Max), light and dark, status bar at 9:41 via `STORE=1`).
- iCloud still off; next: the `iCloud.com.tali.notes` entitlement and an `ICloudDestination` (line ~132).

## 9 Dec 2026: Mirror flips pictures, crop Reset, the camera's flip and flash

- **Reset while cropping crashed** (the owner's report: `swift_beginAccess` abort): `edit?.frame = edit?.whole` read
  `edit` while already writing it. `CropModel.reset` reads first, then writes.
- **Mirror flips pictures** (a picture picked up alone didn't change: pictures only moved). `PictureRow.mirrored`
  flips every picture but a PDF page; `pictureImage` flips the decoded image, so the page, the eraser's
  patches and the export show it the same way; a flipped picture isn't reused unflipped (`setPictures`) and
  never goes into a PDF as its untouched file.
- **Mirrored pictures can be cropped**: the crop stays in the picture's own pixels (`PictureRow.facing`, `whole`,
  `CropEdit.finished`). `CropTests`, `SelectingTests` updated.
- **Camera**: the flip button no longer turns. A front camera with no flash of its own (iOS gives most a screen
  flash itself) flashes with our own: the screen comes up a soft warm white at full brightness, holds 0.42 s
  for the exposure, takes the picture and fades (`flashWithScreen`). A back camera with no flash (an iPad Air's)
  has no button, as before.
- New screenshot `q1-quick-open-dark` (`ScreenshotTests.testQuickOpenInTheDark`).
- Checked: built and core-tested in CI only; not run. Android got the same (its item 126).

## 8 Dec 2026, late: Quick open's glass in dark mode

- **Quick open in Glass, dark mode, looked murky** (the owner's photo): its words take the bars' colours, which
  are light in a notebook in dark mode (dark words, pale grey dates), but the popover's glass took the app's
  dark mode and came out dark grey under them. Every popover (`popoverSurface(_:dark:)`: Quick open, the hold
  menus, pen colours, the toolbar's, ⋯) now sets its light or dark from the colours inside it through
  `PopoverTint`, as the ⋯ menu already did.
- Checked: built in CI only; not run.

## 8 Dec 2026, night: Hebrew and Arabic fixes, folder colours, and the page gliding with the strip

From the owner's photos and videos on a newer iPad, in Hebrew:
- **The Glass style's gliding highlight went to the mirrored option** (Settings' Theme, the paper
  picker, the side menu, the colour families; Cloudy was fine). The option's place is read in
  left-to-right coordinates and the Glass lens is placed with `.position`, which counts from the
  right in Hebrew and Arabic; the Cloudy style draws in a `Canvas`, which never flips. The highlight's
  layer is now laid out left to right (`SlidingSelection`).
- **Carrying a card in the library moved the copy the mirrored way** (it landed where the finger
  was, but travelled the wrong way): the same `.position` in `CarryLayer`, now left to right, with
  the card itself keeping the reading direction.
- **The library's date follows the app's language**, not the device's (`appLocale` in
  `Strings.swift`; the heading's date and cards' "Edited 3 Dec").
- **The folder and Edit cards' colours fill the line** (`SpreadRows` in `Segmented.swift`): as few
  rows as they need, shared out evenly (17 = 9 + 8), each spread edge to edge and lined up in
  columns. Before, 9 to a row stopped halfway across and carried on underneath. The new-notebook
  card's colours use it too (one row there, as before).
- **The page glides when the eye hides or shows the slide strip** (slides, PDFs, pictures; the
  owner's video: the page snapped somewhere else, then moved). The zoom was animated in a UIView
  block while the page's tiles are placed with actions off, so the page jumped to its end at once
  under the moving writing. `glideCamera` (`NoteCanvas.swift`) moves zoom and scroll together frame
  by frame, the page's corner sliding on screen from where it is; Whole page uses it too. Its clock
  skips at most two frames, so a stall as the bars leave doesn't make it leap. A finger stops it.
- Android got the same (carry, date, colours, glide).

Not run here (no Mac): built in CI. To check on the iPad: Settings' Theme and paper picker in Glass
and Hebrew, carrying a card in Hebrew, the date with the app in English on a Hebrew iPad, a new
folder's colours, and the eye on a slides item (and Whole page).

## 8 Dec 2026: the Drive message's number, and smoother scrolling while picking

- "Up to date with Google Drive: -5717056548585648272 updated" (the owner's iPhone, after a notebook
  came in from his iPad): `L(key, args)` hands every argument over as text, but the string's
  placeholder was `%1$lld` (Android's `%1$d`), so it printed the text's address. `L` now reads
  whole-number placeholders as text placeholders. (`cam_save_n` and `file_size_1f_mb` format their
  numbers directly and were right.)
- Scrolling the library while picking dropped frames on the iPad: each card's shadow was worked out
  from everything on it, and picking added a check circle with its own shadow to every card. The
  card's and the folder tile's shadows now come from their plain shapes, and the check circle has none.

## 7 Dec 2026, evening: Backups is shorter, and has *On this device*

- Google Drive's and Backup file's explanations fold under *How it works* with a small arrow
  (`HowItWorks` in `BackupCard.swift`, as Android's); the restore note went into Backup file's fold.
- A first card, *On this device* (iPad or iPhone icon), like Android's; "tablet" became "device" in
  Backups and the side menu (strings re-imported from Android, which changed them and rewrote the
  Drive explanation shorter). Built in CI; not run on a device.

## 7 Dec 2026, later: Google Drive quicker both ways; smoother scrolling with something picked up

- The owner tried it on an iPhone and iPad: a new notebook took a while to reach the other device.
  Now (`CloudBackup.Wait`): a second after a notebook closes, 3 s after any change in the library
  (`Library.reload`: made, deleted, moved, renamed, folders), 30 s after she stops writing in a
  notebook left open (`CloudBackup.wrote`, from the canvas's `touch`), and at once when the app is
  left. The other device looks for changes when it comes to the front and every 30 s while it's on
  screen (`CloudBackup.watching`), at most every 10 s. A backup already due sooner keeps its time.
  Android got the same timings the same day.
- Backup messages that are under way hop their dots (`WorkingText`, Android's).
- Scrolling with the selection menu open re-built the menu every frame (its place is published each
  frame). `SelectionMenu` is `Equatable` (info, width, folded/open) and used with `.equatable()`, so
  only its offset changes while the page scrolls. Not measured on a device.

## 7 Dec 2026: Google Drive backup, as Android's (branch `ios-google-drive`, built in CI)

- **What she gets** (the same as Android's `DriveBackup`, into the same "Tali's Notes" folder and the
  same files and appProperties, so an iPad and an Android tablet restore each other's backups):
  - Backups › *Google Drive*: *Back up automatically* (Google's sign-in the first time), *Also keep a
    PDF of each notebook*, a status line (Backing up now… / Last backup 5 min ago / the problem),
    *Back up now* and *Restore from Drive*.
  - One zip per notebook (`BackupArchive.writeNotebook`: a database pruned to that notebook, its
    pictures, PDF sources, recordings and preview), one settings zip (`writeSettings`: folders, saved
    colours, own shapes and papers), and a PDF beside each notebook when wanted (A4, Balanced). Only
    notebooks whose signature changed since this device sent them go up (`CloudPlan.signature`,
    `sent`); a notebook erased here for good has its files moved to Drive's trash; Android's old
    single backup file is restored if it's all there is, and trashed after the first backup.
  - Backs up 5 s after a notebook closes or something is added (photo, file), and when the app goes to
    the background (`beginBackgroundTask`). Quiet: if Drive can't be reached it says so in Backups and
    the sidebar and tries again later (1 min, doubling to 30 min), as WorkManager does on Android.
  - Catches up when the app comes to the front (at most once a minute): notebooks another device sent
    that are newer there or new here are merged in (never the one open on screen, never one this
    device sent), and settings another device wrote later than this one last saw. The library says
    *Up to date with Google Drive: N updated*.
  - The library: *Your notebooks aren't backed up* banner (one tap connects Drive; × hides it for
    good, `backup-nudge`), the sidebar's *Backed up to Google Drive · Last backup …*, and on a first
    open with nothing in it the welcome card (*Google Drive* recommended / *Backup files* / *A folder*),
    then the tour.
  - Restoring from files (Backups, the welcome card) now also merges the backup's colours, shapes and
    papers (`AppFiles.mergeSettings`, Android's `mergeSettings`), and can take a whole folder.
- **Ready for iCloud** (the owner asked for the ground work): the rules are in TaliCore
  (`CloudPlan`, tested) and the engine (`CloudBackup`: what to send, what to bring back, merging,
  retries, the device id) knows nothing about Google. A destination (`CloudDestination`) only says how
  to reach its folder and how to word its errors; the folder (`CloudFolder`) only lists, reads, writes
  and trashes files with a few properties. Google Drive is `GoogleDriveDestination` + `DriveFolder`
  (`GoogleDrive.swift`). iCloud would be an `ICloudDestination` whose folder is the ubiquity
  container's `Documents/Tali's Notes` (properties in a small sidecar JSON or extended attributes,
  `NSFileCoordinator` for writes), added to `CloudBackup.all`; each destination keeps its own state
  (`driveEnabled`, `driveSent`… → `icloudEnabled`…), and Backups gets a second section.
- **Sign-in**: our own OAuth (PKCE in `ASWebAuthenticationSession`, refresh token in the Keychain;
  `GoogleAuth.swift`), no Google SDK. Client: "iPad and iPhone" in the "Tali's Notes" Cloud project.
  Scope `drive.file` only, as Android.
- **Checked**: TaliCore tests (`CloudPlanTests`: one notebook's file restores just it, the settings
  file, what's sent again, what catch-up brings) in CI. **Not checked**: a real sign-in and backup on
  a device (needs the owner's iPad), and two devices syncing.

## 6 Dec 2026, night: hold menu in two columns on a phone on its side (built in CI, ipa only)

- On an iPhone held sideways the notebook's and folder's hold menus open in two columns side by side
  from the start (`HoldMenu`, `verticalSizeClass == .compact`). The one tall column fitted the screen
  but not the room above a card in the bottom row, so the popover was cut at its top there.
- Built in CI (ipa only, no tests); not run on a device here.

## 6 Dec 2026, evening: one Edit card for name and colour (branch `ios-liquid-glass`, built in CI)

- Hold menus are only buttons: the notebook's (Select, Star, Edit | Duplicate, Move to folder, Delete) and the folder's (Select, New folder inside, Edit | Move to, Delete). Rename and the colour dots (`HoldMenuColours`, removed) are one *Edit* row (`menu-edit`, `menu-edit-folder`).
- `NameColourCard` (Dialogs.swift): title with a picture that takes the colour live (folder, notebook with spine, page), the name field, the colours (none for PDFs, pictures, scans), Cancel and Save; tighter when `verticalSizeClass` is compact. `NewFolderCard` and `EditNotebookCard` are this card; `NameCard` went. `LibraryDialog.edit` / `.editFolder` replace `.rename` / `.renameFolder`.
- The notebook's name pill opens `EditNotebookCard` in a `DialogOverlay` (was a system alert with `RenameField`, which the shapes panel still uses).
- UI tests: `menu-rename` became `menu-edit` (word "Edit"); the long-name test types into `name-field` and taps `name-confirm`.
- Same on Android (1.0.76).

## 6 Dec 2026, later: hold menus never cut off, side-menu highlight not clipped (branch `ios-liquid-glass`, built in CI)

- `HoldMenu(content:side:)` (HoldMenu.swift): the notebook's and folder's hold menus are split into actions and a side part (cover colours, Delete). `ViewThatFits(in: .vertical)` tries the full column, the two parts side by side, the same denser (`holdMenuDense`: 34 pt rows), a dense column, then a scrolling column. On an iPhone held sideways the menu showed cut off at the bottom.
- `FolderHoldMenu(part:)` (`.actions` / `.side`); `LibraryView.menuSide(for:)` holds the notebook's colours and Delete.
- The side menu's ScrollView (Cards.swift) has 10 pt inner padding, taken back with negative outer padding, so a folder row lit by a carried card isn't cut at its sides.
- Android got the same two-column hold menu on short screens (1.0.75).
- Fix after the owner tried it: the popover asks for the menu's size with no room given, so `ViewThatFits` answered with the one column's width (280) and then laid the two columns into it: the actions slid off the left and the colours were cut. `InWindowRoom` / `RoomLayout` lay the menu out in the room the key window has (less the safe area, 32 across and 44 down for the popover's margins and arrow) and report that size.

## 6 Dec 2026, late night: sideways carry found, hold menus never choose under a still finger (branch `ios-liquid-glass`, built in CI)

- **Carrying held sideways, the real cause** (the owner's video: down moved the copy left, up moved it right): the finger, the cards, the hold menu's rows and the drop spots were read against `nil` ("the window"), which on his iPhone and iPad held sideways gave the upright screen's coordinates. Everything in the library carry now uses the view's own window (`location(in: window)`, `convert(_, from: view.window)`). The owner confirmed it works. The earlier tries (a UIKit anchor, then a picture of the card in the window) are gone; the copy is drawn as before.
- **A lit row's wash no longer spills past its outline**: the 1.03 lift scaled the wash but not the outline; now both grow together, and the accent glow round lit cards, folder tiles and rows is gone.
- **Lifting never chooses a menu row the finger was already on when the menu opened** (Android, a phone on its side, chose Duplicate): a row counts once the finger has been off the menu or slid 18 pt along it (`mayChoose`, counted once `MenuSlide.shown`).
- Checked: built in CI; the carry tried by the owner on iPhone and iPad.

## 6 Dec 2026, night: sideways carrying, back swipe, Glass by default, tour card (branch `ios-liquid-glass`, built in CI)

- **Carrying in the library held sideways** (iPhone and iPad): the copy moved as if the device were upright, because SwiftUI's `.global` frame didn't match the window's coordinates that `location(in: nil)` gives. The copy is placed through a UIKit view at the carry layer's corner (`CarryAnchor`), and the hold menu's rows are measured by their own UIKit views (`SlideRowProbe`, `MenuSlide.attach`).
- **Back to the previous library place**: `Library.go` records the shelf she leaves, `back()` returns to the last one that still exists; a swipe in from the leading edge does it (`EdgeBack`, RTL-aware, only on the library with somewhere to go). Android's Back the same.
- **Glass is the default style**: once for everyone, Glass is switched on (`glassByDefault`), so a saved Cloudy or Minimal from before becomes Glass; she can still pick another in Settings. Glass needs iOS 26; before that it looks like Cloudy.
- **Tour step *Hold to pick up*** after the lasso (`FingerHoldPicture`), as on Android.
- **CI**: the ipad11 eraser tests save their pictures into the screenshots (`TEST_RUNNER_SHOT_DIR`), to see why `testPreciseEraser` differs by 11,604 pixels in every full run since 3 Dec.
- Checked: built in CI. Not tried on a device.

## 6 Dec 2026, evening: finger hold for good, and the side menu's carry (branch `ios-liquid-glass`, built in CI)

- **Finger hold picks up objects is always on** (the owner liked it): the ⋯ menu's row and `fingerPicksUp` are gone (the `holdPick` icon stays unused). Android the same (1.0.72).
- **It works where the finger draws** (the owner's iPhone: it did nothing there, because the hold was only armed for a finger that doesn't draw): `holdsToPick` now also takes a drawing finger with a pen tool, and when the hold fires `dropFingerInk()` drops what the finger started (own ink's trace or straight line via `hold.dropSince`, a PencilKit stroke by switching its recogniser off and on, the paste hold likewise).
- **A folder carried from the side menu is that row's size**: the copy is the row itself (`CarriedFolderRow`: glyph, name, count), not a folder tile.
- **Side-menu folders answer a carried card like folder tiles**: lit with an accent wash and outline and lifted a little (`HeldLook(target:)` scales to 1.03 on a spring).
- Checked: built in CI. Not tried on a device; Android's half was checked on the emulator at phone size.

## 6 Dec 2026, afternoon: glass in the notebook again, and finger hold picks up (branch `ios-liquid-glass`, built in CI)

- **The notebook is glassy again** in the Glass style (the owner: since Glass is a style of its own in Settings, the notebook should have it too). The overnight notebook changes are back (`git checkout b47deb4 -- App/Sources/Notebook`): toolbars, panels, cards and the ⋯ menu are Liquid Glass (`menuCardSurface` is back in `Glass.swift`), and no longer `glassHere = false`, so the gliding selectors there are glass lenses too. Cloudy and Minimal keep the drawn notebook. The Settings hint says so in all six languages.
- **A folder carried from the side menu fits it**: the tile is as wide as the row it came from (the iPhone's drawer showed a library-sized tile spilling out of it, the owner's video), held where the finger took it.
- **Finger hold picks up objects** (the ⋯ menu, off at first, app-wide `fingerPicksUp`; Android item 118 the same): a fingertip held still 0.5 s on a shape, a picture or a text box picks it up as a lasso tap does, with any tool but the lasso. Never handwriting, area fills, PDF pages or locked things (`objectAt`). Guarded like hold-to-unlock: fingertip-sized (`palmRadius`), no pencil in the last 1.5 s, no move past 5 pt, no growth past 1.5× its first radius, no second finger, the system's palm rejection cancels it; afterwards the lift isn't a tap and the page doesn't slide (`PickHold.swift`). Keeping the finger down and moving on carries what it picked (past 8 pt: `beginDrag(.move)`, `continueDrag`, the edge scrolling as for the lasso; the page held still meanwhile), as on Android.
- **Its icon** is a fingertip pressing on a ring with arrows up and to each side (`MenuIcon.holdPick`, `HoldPickGlyph` in `MoreMenu.swift`; Android `TaliIcons.HoldPick` draws the same lines), the owner's pick from sketches, with the finger over the ring.
- Android got the library's hold-and-move-on too (its item 119): slide through the hold menu and lift to choose, or carry the card to a folder, with *Tap to undo*.
- Checked: built in CI. Not tried on a device.

## 6 Dec 2026, midday: the hold, carrying and gliding glass (branch `ios-liquid-glass`, built in CI)

The owner's next list, after trying the morning's build:
- **The hold's mark is on the cover only**: a notebook held shows its cover outlined in the accent with a stronger glow (`NotebookCard(held:)`), not a ring round the whole card and its title.
- **Sliding along the hold menu**, as iOS's own menus did: with the finger still down from the hold, moving onto the menu lights the row (or colour) under it, the highlight gliding between rows, with a tick each time; lifting there chooses it (`MenuSlide`, `slideRow` in `HoldMenu.swift`; the list's own long press tells it where the finger is). Carrying starts only once the finger leaves the held card and isn't on the menu.
- **A folder carried from the side menu is the whole folder tile**, as in the library, not its text row.
- **After a carry, a toast**: "“Name” moved to Folder" with *Tap to undo* (the adding pill's `offer`, 5 s; tapping moves it back). New strings `n_moved_to_n`, `tap_to_undo` in all six languages.
- **Gliding selectors are glass**: in the Glass style (the library and its cards), every gliding highlight without a ring (segmented choices such as orientation, theme and style, the paper picker, the side menu, the hold menu's rows) is a lens of Liquid Glass gliding on the same springs, tinted with the option's fill (`GlidePaint.glassLens`). Ringed ones (Settings' colour families) and the notebook keep the drawn highlight.
- Not done: dragging along a segmented control to choose (as iOS's own does); it would change what a touch does there, so it waits for the owner.
- Checked: built in CI; screenshots and the hold-and-carry test in the full run. Not tried on a device.

## 6 Dec 2026, morning: the owner's changes to the Glass experiment (branch `ios-liquid-glass`, built in CI)

- **Glass is the library's only.** A notebook is as on master in every style: its files are master's again, and
  `RootView` gives the notebook `glassHere = false` (`Theme/Glass.swift`), which the shared pieces read (cards,
  segmented controls, the main and quiet buttons, popovers, text fields). The Style hint says so.
- **Holding a notebook or folder** (the owner: no lift, no dimming, no colour change, just show it's picked): iOS's
  own menu does all three and can't be told not to, so the hold is the app's own again (the list's hold, `HoldMenu`,
  on iOS's glass popover in Glass). The card stays where it is with an accent ring while its menu is open
  (`HeldLook`; the old sink is gone). Moving the finger on without lifting closes the menu and carries the card:
  a copy follows the finger (`CarryLayer`), the card left behind fades, and a folder tile, a folder in the side menu
  or *All notebooks* lights up under it; let go there and it moves (`Library/Carry.swift`, which replaces
  `NativeHold.swift`). The lists that take drops are asked where the finger is in them at that moment
  (`UIView.convert`), so it's right however they've scrolled. Not while picking or in Recently deleted.
- **Glass text fields**: the search box and the name fields in the library's cards (new notebook, rename, new
  folder) are clear glass capsules (`glassField`); drawn as before in Cloudy, Minimal and notebooks.
- **Settings no longer flashes** when a colour family, light/dark or the style is picked: the fade from a still
  picture of the screen couldn't hold Liquid Glass, so Settings itself was missing from it and the library showed
  through. With glass on, a colour family or style change animates in place, and light/dark cross-dissolves the
  window (`ThemeFade.change`, `ThemeFade.window`). Glass cards no longer play iOS's own materializing as they open
  (`glassEffectTransition(.identity)`), which looked like a jump as Settings opened.
- CI: LibraryTests get a job of their own (`ipad-library`), and each run's log lists every test's time: with iOS's
  menu they took 46 minutes against 10 on master.

## 6 Dec 2026, overnight: the Glass experiment (branch `ios-liquid-glass`, built in CI)

The owner's experiment: use iOS's own design pieces, Liquid Glass above all, the way
WhatsApp's new look does, while keeping the app's colours, sky and clouds, and changing nothing that works.

- **Settings › Style › Glass** (new, first, the default on iOS 26; `GlassLook` in `Theme/Glass.swift`). Cloudy and
  Minimal are as before; before iOS 26 Glass isn't offered and the app looks as Cloudy.
- In Glass every cloud surface (`cloudSurface`) is Liquid Glass tinted with the colour family, with continuous
  corners and no crown: the notebook's bars (capsules), chips, panels, the selection menu, the memo buttons, and
  every card (frostier, `card: true`). Popovers keep the system's glass (`popoverSurface`, `PopoverTint`), the
  phone's ⋯ and the viewer's ⋯ are glass cards (`menuCardSurface`).
- Buttons: the main one is a prominent glass capsule in the accent, the quiet one a clear glass capsule with a
  wash; +, ☰, sort, the show-toolbars eye are glass circles; search is a glass capsule; segmented controls are
  capsules. The library's side menu floats on a glass panel (the phone's drawer is glass too).
- **Holding a notebook or folder in the library is iOS's own** (the owner's request, from the video): the card
  lifts with the system's menu beside it, the finger can slide along the menu to a row, and moving away carries
  the card instead, to drop on a folder tile, a folder in the side menu, or *All notebooks* (out of its folder).
  Folders can be carried into folders. A notebook carried while picking takes the picked ones along
  (`NativeHold.swift`). Cover and folder colours are a palette row in the menu, Move to folder a submenu.
  While picking and in Recently deleted a hold does what it did.
- Checked in CI (quick and full runs, screenshots in light, dark, Hebrew, iPhone and the 11-inch iPad): glass bars,
  side menu, cards, popovers and buttons; the native hold menu with its palette and Move submenu; a notebook dragged
  onto a side-menu folder lands there (`testHoldMenuAndDragToFolder`). No sky cloud sits behind the glass side menu
  (`SkyClouds(clearOfSidebar:)`). The pen panel's bottom fade is iOS's own scroll edge in Glass.
- CI: the library/pages/shapes job was split in two (`ipad-library-pages`, `ipad-shapes-phone`); with Glass and the
  new test it ran past its 75-minute limit.
- Test failures that are not from this branch (the same on master's full run of 6 Dec): `ErasePatchTests`
  `testPreciseEraser` (11604 vs 3000), `MediaTests.testExportWriting`, `PhoneTests.testPanels` on iPad,
  `SelectingTests` `testTheKeptPageAndClosingMenus` / `testTypedTextInTheLasso` on iPhone, `PhoneTests.testMemosAndText`
  and `testNotebookNameOnTheToolbarRow` in the looks job. Flaky on both: `testPagesOverview`'s 0.6 s puff check,
  `testEraser`, `testFillUnderAHighlight`.
- Not tried on a real iPad yet: how the glass reads over real notes, and the hold-then-drag feel with a finger.

## 5 Dec 2026, view mode (built in CI, not run)

- The eye's mist plays on a phone just looking (the phone's viewer bar is keyed "viewer", which `setHidden` only used for drafts).
- View mode's ⋯ has Export PDF (`ViewerMenu(onExport:)`, opens the same `ExportCard`).

## 5 Dec 2026, cleanup (core tests and build in CI)

- Removed code nothing used: the old `FolderMenu` and `ColourPalette` (the hold menu is `FolderHoldMenu`), `subfoldersOfOpenFolder`, `seeThrough`, `storedPicture`, `hasDrawingPicked`, `pickedStrokes`, `StillPress`, `outStrongAnimation`, TaliCore's `SlideColor.withAlpha` and `SlideGeometry.hasPreset`. Android item 117.

## 5 Dec 2026, late night: the owner's last list (built in CI, not run)

- View mode's ⋯ looks like the writing ⋯ (`MenuParts`: tiles, the Dark paper chip, a tick for View only).
- A phone on its side: + scrolls its row to the top so the whole menu shows; picking keeps its buttons together at the right; no sky cloud behind ☰ (`SkyClouds(clearOfMenu)`); the tour and Tips cards are smaller.
- An upright iPhone's name fields open the keyboard again (the keyboard shrank the overlay, which flipped the card into its sideways layout and lost focus; now `verticalSizeClass` and `wholeCard`).
- Done on the keyboard only puts it away in every name card; the card's button makes or saves.
- Android item 116 has the same.

## 5 Dec 2026, night: the owner's iPhone report (built in CI, not run)

- **View mode's ⋯ is our own menu** (`ViewerMenu` in `DraftViewer.swift`, shown by `NotebookView.viewerMenuLayer`): All pages, Fit to screen, Dark paper, View only.
- **A phone on its side**: the library is pinned to the safe area (a notebook and the + ran off the right), the side menu scrolls as one (folders were cut off), and the sky clouds sit behind the heading inside the list, so they can be tapped.
- **Camera**: the shutter is centred upright (iPhone and iPad; an empty Save slot pushed it right), and the Look step fits one screen sideways (four looks across, names shrink to fit).
- Android item 115 has the same fixes on Android.

## 5 Dec 2026, evening: phones held sideways, camera buttons sideways (built in CI, not run)

- **A phone on its side gets the phone's library** (by the screen's shorter side). On a short screen the heading scrolls away with the notebooks, the side menu starts higher, and cards that don't fit scroll as a whole (`DialogOverlay`, `CardBody` as a `ViewThatFits`). Android item 114.
- **The camera held sideways**: the shutter is centred top to bottom in the dark strip beside the picture (close to the edge on a phone), flip above it, Save below, never over the picture.
- The card flip for the camera switch (like the iPad's own camera).
- Checked: the ipa built in CI (run 47537049972); the owner tries it on his iPhone and iPad.

## 5 Dec 2026, afternoon: lines stretched together, the highlighter under shapes (tested in CI's simulators, not tried on a real iPad)

- **Several lines picked up together stretch together** (Android item 111; the iPad had no line joint at all):
  `TaliCore/LineJoint.swift` (`LineJointTests`) and `SelectionEdit.swift`. Unless they meet at a point, the longest
  line has a dot at each end, each stretching them all from the other side; the dragged end snaps like a line's end
  (onto an edge it reaches, else lining up with sides, middles and corners). A "%" badge while dragging; one undo step.
  UI test `SelectingTests/testLinesStretchTogether`.
- **The highlighter always goes under shapes, text and pictures once written** (Tali's video: it stayed over a shape
  drawn before it, since the page was drawn by z). As on Android, every highlighter mark and highlighter shape is drawn
  first, over the fills (`NoteCanvas.swift`); while being written it still shows on top. UI test
  `SelectingTests/testHighlighterGoesUnderShapes`. PDF export draws the same way.
- **The camera can flip to the front camera** (both apps, the owner's request): a button right beside the shutter
  (left of it upright, above it when wide), only when the device has both cameras (`LiveCamera.flip`). Front photos
  skip the learned half turn and don't teach it. Not tried: the simulator has no camera.
- **The camera flips like the iPad's own camera** (the owner's video): the picture blurs and turns over like a card
  around its middle with dark behind it, the cameras swap while it's edge-on, and the blur clears a moment after
  (`LiveCamera.flipAnimated`: a `UIVisualEffectView` on the preview's view and its `transform3D`). Built in CI only.

## 5 Dec 2026, night: menus close on a press outside, swipes never slide the page (tested in CI's simulators, not tried on a real iPad or iPhone)

- **With any menu open, a press outside it only closes it** (the owner, both apps): a tool's panel, the phone's tools
  bar, what's picked up with its menu, whatever the tool (`dismisses` in `SelectionEdit.swift`). So with the Shapes
  tool, the press after a shape is drawn only puts that shape down.
- **A hard swipe of what's picked up never slides the notebook.** Two causes: ending near a screen edge set off the
  scrolling meant for resting there (`EdgeScroll.settle`: it waits until the selection has been carried, and starts
  slowly), and the scroll view's own pan came back on before the touch was quite over (`freePage`).
- iPhone: the pages overview scrolls after a page is moved (one UIKit hold, `PageHold`, instead of a gesture per page);
  its picking buttons are on one line; everything opens just for looking every time.
- Grey buttons in the bars (Undo with nothing to undo) tell VoiceOver they're disabled.

## 5 Dec 2026: the phone's ⋯ menu folds away smoothly (built in CI, not tried: the owner asked for no tests)

Closing it ran the opening's curve in 0.16 s, so it was gone in the first frames. It now shrinks back into its corner
and fades evenly. On a phone, *Fewer* under its papers also folds smoothly, the tiles rolling up (`FoldWindow`).

## 4 Dec 2026, evening: the owner's phone list, and folders (tested in CI's simulators, not tried on a real iPhone)

Only on an iPhone:
- **One finger scrolls while just looking**, and **two fingers can pull for a new page** (`PagePullGate`: the pinch is
  off for the length of a pull). Both were stuck on one bug: two fingers landing at the very same moment left
  `StrokeWatcher` neither following nor failing, and scrolling waits for it to fail. The fix is for phones only: on
  an iPad it may be the pencil and the hand.
- Picking in the library is one line (`PickBar`), with the count by the date and a smaller heading; the side menu
  glides, and is only on the screen while it's open (`drawerIn`); three clouds that don't overlap; the ⋯ menu is the
  app's own card (`phoneMenu`); Settings' buttons; the viewer bar is just the name, with Write under the eye and ⋯ when
  they don't all fit on one line.
- The side menu glides in and out softly (`Ease.glide`, started a moment after it's built or the folder picked is laid
  out). The tools bar's pages slide past each other inside the bar (`BarWindow`); their icons were left beside it.

iPad and iPhone:
- A highlight on something that has only just opened is simply there (`Glide.born`): the ⋯ menu's paper highlight
  flashed. A UI test can slow the glides to film them (`-slowMotion 10`).
- **Deleting a folder deletes everything in it** (`NotesDb.deleteFolder`): the folders inside and all their notebooks,
  which go to Recently deleted. Tangerine is called Orange.
- A picked folder lights up instead of wearing a check circle. The open folder can be folded away in the side menu, and
  unfolding one scrolls to what's in it.
- The sky's clouds take quick taps (`TapCatcher`); a hold menu scrolls when there isn't room for all of it.

## 4 Dec 2026: pages glide into place when let go (built and tested in CI, not tried on a real iPad or iPhone)

Moving pages in the pages overview froze for a moment with the page hanging where it was dropped. The move itself is
unchanged and takes as long; now the dropped pages glide into their places first (0.22 s), everything comes to rest
(0.18 s), and only then is the notebook laid out again (`PageLanding`, `finishMove` in `PagesOverview.swift`; Android's
`Landing`). Touches on the pages wait meanwhile; closing the pages or leaving the app mid-glide still makes the move, once.

## 4 Dec 2026: the iPhone works as the Android phone (Mac: tested on iPhone 17 Pro, iPhone SE and iPad Pro 13 simulators, not tried on a real iPhone)

Branch `iphone-port`. The Android phone app (items 67, 68b, 69b, 73, 83 of `../CLAUDE.md`) is the reference.
- **Everything opens just for looking on a phone**, notebooks too. The viewer bar matches Android's `PdfViewerBar`:
  back, the name with "Notebook · 1 page" (or "N pages · Not saved" for an unsaved PDF), Write, and a short ⋯ with
  *View only* ticked (unticking it = Write). Write is remembered for that item on this phone only
  (`PhoneWriting.setViewOnly`, never in synced settings), and ⋯ › View only while writing takes it back and is
  remembered too. Before, View only on a phone didn't stick. The iPad keeps its own viewer bar.
- **Side scroller** (`Notebook/SideScroller.swift`, Android's item 69b, iPad and iPhone): a slim accent thumb on the right
  edge as long as the share on screen (at least 44). It wakes on every move of the page and sleeps 1.2 s after.
  Held, it widens and drags through page 1 to the last page (endless: writing plus the view), with an "N / M"
  bubble. One difference from Android: while asleep it takes no touches, so writing at the right edge stays writing.
- **Phone layout by width, as Android** (`w < 600`): the folded tools button, no name pill, and no colours in the
  bar. A phone on its side is wider, so it gets the upright tablet's bars (full toolbar, name). Under 380 wide,
  the top line's buttons are 40 with 6 gaps (`toolButtonSize`, `pillGap`), and only if even that doesn't fit do
  the eye and ⋯ take their own line (`ViewThatFits`).
- **Nothing cut off on small screens** (Android item 83): `Segmented` goes onto as few rows as show every label
  whole (`SegmentRows`); Export's Cancel / Save / Share is a `ButtonRow` that wraps; the paper picker no longer
  widens the new-notebook card past a 375-pt screen (`OfferedWidth`); the pages overview keeps two columns there.
- The phone's tools, dropped down, sit above a text box's bar (they were covered, so the lasso couldn't be chosen).
- **Checked:**
  - iPhone 17 Pro: PhoneTests, PhoneViewerTests (new: the viewer, View only both ways, the side scroller, on its
    side and back), LibraryTests and ScreenshotTests (light, dark and Hebrew).
  - iPhone SE (375 pt): PhoneTests and ScreenshotTests.
  - iPad Pro 13: ScreenshotTests and LibraryTests, unchanged.
- **Not done or not checked:** a real iPhone. Android's backup banner and the welcome card's Drive tile (Drive
  isn't on iOS). Small differences left alone: the crop bar's height above the bottom, and the phone tools button
  showing the chosen shape rather than a generic shapes icon.

## 3 Dec 2026, late: Export PDF's sizes make sense (Windows: tested on CI's simulator, not tried on an iPad)

- **The bug** (the owner: a nearly empty file was smallest at Best and biggest at Balanced): Best draws an
  imported PDF's pages as lines, Balanced and Light put in unpacked pictures of them. Pictures now go in as JPEG
  (`ExportPicture`), and Balanced and Light use pictures of PDF pages only when that makes a smaller file.
- **Drawn as on the page:** writing goes by its place in the stack (a picture brought to the front covers it) and
  mirrored fills stay mirrored; before, writing was always on top.
- **Checked** with `AppTests/ExportSizeTests.swift`: writing only, an ordinary notebook, a nearly empty PDF, a text
  PDF with photos, a scanned PDF, slides, pictures and a see-through PNG. Best is never smaller than Balanced, nor Balanced than Light, and all
  three look alike. The stacking and mirrored fills have no test of their own.

## 3 Dec 2026, night: PDFs never white while moving; the mist a moved notebook arrives in (Windows: tested on CI's simulator, not tried on an iPad)

- **PDFs** (the owner's video: white while zooming and scrolling): above about 110% zoom every tile read the
  whole PDF page again, one at a time. Now nothing on screen waits for the PDF, as on Android. Tiles draw the best
  picture of the page there is (`SharpPage`), sharper ones are made in the background and the part on screen is
  drawn sharp 0.14 s after the view rests (`PdfSharpener`), and small copies of the 20 nearest pages always lie
  under the tiles (`PdfUnderlay`). `AppTests/ScrollPdfTests.swift` flicks through a heavy PDF at ten screens a
  second: at least 90% of the screen drawn at 1x (the rest is the gap between pages) and 100% at 3x; 0% before.
- **Moved to another folder:** the mist starts 0.12 s after the folder opens, at the delete's full strength, and
  the card comes out of it (`PuffBox(arriving:)`, `AppTests/ArrivalTests.swift`). It used to play unseen.

## 3 Dec 2026, evening: erasing across highlights and fills no longer freezes (Windows: tested on CI's simulator, not tried on an iPad)

- **The freeze** (the owner's video: a line crossing highlights and fills took longer to erase the more
  it crossed). What's erased is covered by a patch until the page is drawn again (`TileStack.hide`). The
  patch was made once per paper tile, each copy drawing everything near the line again, so see-through
  ink came out darker. To hide that, highlights had been left out and the page under them drawn again on
  the main thread: that was the freeze. Now the patch is **one** group (`ErasePatch.swift`) holding what
  stays, highlights included, exactly once in the page's own order, and only what's at the erased spots.
- **A see-through fill the eraser takes** goes completely at once (it stayed faintly there until the page
  was drawn, before too).
- **Checked** with `AppTests/ErasePatchTests.swift` (target `TalisNotesTests`): real canvas, eraser sweep,
  the screen straight after against the page once drawn, in 8 cases (line, dark paper, highlight, plain,
  precise, fill, page edge, a sweep through many). Same tests on the old code, time on the main thread:
  line 587 → 64 ms, dark 489 → 32, highlight 513 → 45, precise 561 → 78, many 576 → 152. Run them after
  any change to the eraser or the tiles: they're in the full CI run.

## 3 Dec 2026, afternoon: the tour's new-page card (written on Windows: not compiled or run yet)

- *Add pages as you go* shows the notebook's own pull sign (arrow, then plus), as on Android 1.0.63. The two
  dots that stood for fingers are gone. Pushed without CI at the owner's request.

## 3 Dec 2026, midday: the owner's list after trying 1.0.61 (written on Windows: compiled in CI, not tried on an iPad)

- **Pen panel colours:** the chosen colour's ring is drawn inside its dot's frame (`strokeBorder`), so
  the first colour's ring is no longer cut off at the panel's side.
- **Switching notebooks from Recent:** the earlier fix (keeping the old notebook under the new one)
  still let the library show on her iPad. Now `ScreenFade.cover()` lays a snapshot of the window over
  everything, the new notebook replaces the old one under it with no animation, and the snapshot fades
  out (0.26 s after 0.08 s), so nothing in between is ever on screen.
- **Pages overview:** dropping a dragged page no longer stalls. The tiles take their new order with no
  animation (the pictures handed on first), and the notebook's rearranging (saving and loading every
  item) runs on the next turn of the run loop, after the drop is on screen. Before, the page slid back
  to where it came from and the screen stood still until the save finished.
  Deleting pages asks with our own `ConfirmCard`, not iOS's pop-over.
- **Folder hold menu:** *Select* first, which starts picking with that folder picked (as on Android).
- **Triangle corners:** only the dragged corner's own angle locks (`TriangleShape.cornerLock`: 90° within
  3°, 15° steps within 2.5°, 5° steps within 1°), moving the corner onto the arc with exactly that angle.
  Anywhere else it follows the finger. The old rule locked all three angles to whole degrees, so the
  corner moved in steps. Tests updated (`TriangleShapeTests`).
- **Shapes tool:** the first tap only picks it (with the shape used last); a second tap opens the panel,
  like the other tools. The *Save as shape* name hint is just "Shape name".

## 3 Dec 2026: holds in the library after scrolling (Mac: reproduced and checked on simulators)

- The owner: since the library scrolls again, a hold often did nothing or opened another card's menu, while taps were right. Reproduced on an iPad simulator: scroll the list, hold Lab report, and Exam revision's menu opened; other holds did nothing. Without scrolling, every hold was right.
- Cause: `holdSpot` kept each card's place on the **screen** (`frame(in: .global)`), and SwiftUI doesn't report that again as the list scrolls, so after any scroll the places were where the cards used to be. Taps are SwiftUI's own hit test, which is why they stayed right.
- Fix (`HoldMenu.swift`): cards are placed in the list's own coordinates (`HoldSpots.space`, a named space on the scrolling content, set by `holdsCards`) and the finger is read in the same ones (`g.location(in:)` the installer's view, which is exactly the content). Those places only change when the list is laid out again, which is reported. Same for the sidebar's folders. What a hold does is unchanged.
- `LibraryTests.testHoldAfterScrolling`: scrolls three different amounts, holds each card in reach and checks the menu's Rename shows that card's name (`menu-rename`, `name-cancel` identifiers added). 8 failures before the fix, none after, on the 11-inch iPad (English and Hebrew) and an iPhone 17 Pro. 
- **A short list opened blank after a longer one was scrolled** (found by `testAddPickAndMist`: Recently deleted said 2 and showed nothing): the list kept how far the last shelf was scrolled, so a shorter one opened past its own end. Every shelf now starts from its top (`ScrollViewReader`, `listTop`, on `lib.shelf` changing). All nine `LibraryTests` pass on the 11-inch iPad simulator.
- Not tried on a real iPad.

## 3 Dec 2026, night: switching notebooks from Recent (written on Windows: compiled in CI, not tried on an iPad)

- Picking a notebook in Quick open no longer shows the library between the two: the two notebooks cross-faded over it. `RootView` keeps the one switched away from (`behind`) whole under the new one while it fades in (one `ForEach` keyed by id, so it stays the same view), and drops it 0.35 s later.

## 3 Dec 2026, later: holds in folders, menus closing cleanly, Recent, text boxes (written on Windows: compiled in CI, not tried on an iPad)

- The owner: in a folder a hold often did nothing, or found the wrong card (holding the middle of three folders gave the notebook's menu). `HoldSpots` kept the places of cards no longer on screen (another folder's, scrolled away), and `card(at:)` took the first match in a dictionary. Now a card's last place is kept, but only cards with a view on screen count, and only cards the list shows now (`holdsCards(allowed:)`: `shownNow` in the library, the folder ids in the sidebar); of two overlapping, the one whose middle is nearer.
- A tap outside an open hold menu only closes it: `HoldTracker.menu(_:open:)` is told when the library's and the sidebar's menus open and close; card taps (`takeHold`), sidebar rows (`NavRow`) and the hold itself ignore a press while a menu is open or within 0.5 s of it closing.
- Quick open keeps its list as it was when it opened (`list`, set in `show()`), so picking a notebook doesn't reorder the rows as the menu fades; the next opening shows the new order.
- A new text box doesn't open on top of another: `clearOfText` steps it down below any box it would sit on (Android's `clearOfText`, same rule).

## 3 Dec 2026: picking folders, the app's own pickers (written on Windows: compiled in CI, not tried on an iPad)

- Folders can be picked like notebooks (in a folder, and in All folders): Select shows when there are folder tiles; a picked tile has the check circle and accent outline; Move moves picked folders too (never into themselves or a folder inside them), Delete asks once for both ("Delete N items?" / "Delete N folders?"), Duplicate is only for notebooks. Same as Android.
- Holds react every time (we hope): `HoldSpots` keeps a card's place while any of its views is on screen (a lazy grid's old view leaving forgot it), the hold allows a little drift (14 pt), and it re-attaches when SwiftUI puts the list in a new scroll view.
- The keyboard button starts the text box straight on the canvas (`bridge.coordinator.startNewText()`), not through `command`, and the keyboard is asked for again at 0.25 s and 0.6 s.
- Move to (pick bar and a notebook's hold menu) and Sort are the app's own cards (`FolderPickList`, `SortButton`'s popover), as Android's drop-downs: folders in their colours, nested, "here" greyed; Sort stays open and turns round on a second tap.
- Opening a notebook is recorded once it covers the library (0.5 s later), and the library is read again before it shows on Back, so Recent doesn't reorder in front of her.

## 2 Dec 2026, past midnight: back to the steady menu, holds that don't block scrolling, a Folders row (written on Windows: compiled in CI, not tried on an iPad)

- The owner: selecting got stuck, and scrolling was still blocked. The selection menu is back to how it was before the shaking fixes (`SelectionMenu.swift`, `NoteCanvas.swift` as at f66f047); the menu-in-UIKit and the PencilKit text-feature switch-off are gone (the switch-off didn't remove the line anyway).
- Holding a card or a sidebar folder is now one UIKit long press on the list's own scroll view (`HoldSpots`, `holdsCards`, `holdSpot`, `HoldSink` in `HoldMenu.swift`): it finds the card under the finger by the cards' frames. A hold gesture on every card (SwiftUI's or UIKit's) stopped the lists scrolling.
- The sidebar's Folders row (`NavRow` with no count, Material's FolderCopy icon, the + where a count would be) opens All folders and is part of the gliding highlight, as on Android.
- A card already on screen that's marked as arriving plays its arrival puff (`PuffBox`'s `onChange(of: appearing)`): a notebook moved from All notebooks into a folder is the same card when the folder opens, so it never "appeared".
- Still open: the thin line in the pen's colour when the pen rests mid-stroke (the owner's video). Not found in code yet.

## 2 Dec 2026, late night: scrolling back, All folders (written on Windows: compiled in CI, not tried on an iPad)

- Scrolling everywhere again: the cards' and sidebar rows' hold is UIKit's long press with its real 0.45 s wait (`HoldRecognizer`); the press that began at once (to sink the card) took every touch from the scroll views. The card now sinks as the hold is recognized.
- The selection menu sits in a view the size of the menu beside the canvas (`SelectionPlace.show`, `UIHostingController` added to the canvas's container): the full-screen layer before took every touch, so the page couldn't scroll with something picked up.
- PencilKit's handwriting text features (Scribble, its insertion cursor) are switched off on the canvas (`NoteCanvasView.isTextFeature`, also as the pen lands): a pen resting mid-stroke drew a grey cursor line through the writing until it lifted (the owner's video). Not reproduced here.
- Deleting the folder that's open moves the sidebar highlight to its parent (or All notebooks) as it puffs, instead of leaving it behind.
- A folder moved out of the folder on screen puffs away; things moved into a folder arrive on a puff when that folder is opened (`arrived`), as on Android.
- The show-toolbars eye is Material's open eye (`MaterialIcon.viewOnly`), Android's.
- Light-mode toolbar mist ×1.56.
- All folders (`Shelf.allFolders`): the word FOLDERS in the sidebar opens every top-level folder as tiles, with New folder; moves, deletes and arrivals puff there too.

## 2 Dec 2026, night: library touches, as on Android (written on Windows: compiled in CI, not tried on an iPad)

- Restoring from Recently deleted puffs the notebook away and says "“Name” restored" in the pill at the bottom (`AddingModel.say`). Delete forever and Empty puff each notebook away too; a notebook moved out of the folder on screen puffs away (`LibraryView.move`; under All notebooks and Starred it stays). Recently deleted keeps notebooks 30 days, as on Android (`trashDays`).
- Duplicates are named "Name (copy)", then "(copy 2)"… (`Names.copy`, tests in `PagesTests`).
- The library scrolls again: the cards' hold is UIKit's own long press on iOS 18+ (`HoldRecognizer`, recognized alongside the scroll view's pan; it times the hold itself so the card still sinks while pressed). SwiftUI's `LongPressGesture` on every card had stopped the scroll view. Not checked on a device.
- Sidebar folders: the same app hold menu as the folder tiles (`FolderHoldMenu`), no system rectangle.
- Light mode's toolbar mist in a notebook is 30% stronger (`BarPuffs`).

## 2 Dec 2026, evening: the object menu moves with the page (written on Windows: compiled in CI, not tried on an iPad)

- The owner's video: the menu shook while scrolling and zooming (Android's stays still on its selection). It was placed by SwiftUI, which comes a frame after the page and eased its moves with the selection's updates. Now SwiftUI only draws it: it sits in a UIKit view (`SelectionMenuView`, a `UIHostingController` given the screen's environment) that `SelectionPlace.apply()` moves (centre, whole points, no implicit animation) the moment the canvas reports the new place from `scrollViewDidScroll`/`scrollViewDidZoom`, in the same frame as the page. Same placement rule and numbers as before (above, below past the rotate handle, or just inside the top). Only the menu takes touches (`hitTest`). The VoiceOver `selection-frame` stays in SwiftUI.

## 2 Dec 2026, later: the owner's videos (written on Windows: compiled and tested only in CI, not tried on an iPad)

- Fill: narrow corners where a line meets an outline fill to their tip (`AreaFill.underLines` grows through the band as far as it goes, ignoring specks; `smallParts`, `growWithin`); test `aNarrowCornerFillsToItsTip`.
- Erasing a line over a fill no longer flashes a white line: the erase patch draws the fills that stay back over the paper (`TileStack.hide(fillsUnder:)`).
- A text box only touched is still drawn by the page (`TextEditState.pageShows`; the editor's text is clear until it's typed in, moved, sized or recoloured: `takeOverText`), so it doesn't shift; zooming sets the editor's font before measuring (no tall box for a frame).
- The object menu follows scrolling and zooming through its own `SelectionPlace` (`onSelectionMoved`), so the notebook screen isn't laid out again every frame while something is picked up.
- Folder tiles: the notebook-style hold menu (no system rectangle).
- Tips: rounder hand circle, a hand-like scribble, the eraser sweep ending cleanly, PowerPoint in the files card.
- Mirrored Cornell and Ruled papers (`CORNELL_RIGHT`, `RULED_RIGHT`), the rectangle lasso (`lassoRect`), and the carried writing drawn finer while a resize grows it (`sharpenCarriedInk`).

## 2 Dec 2026: fills stay inside their outline, as on Android (written on Windows: compiled and tested only in CI)

- The fill's mask keeps how much ink covers each cell (`FillTool.mask()` gives 0-255) and `AreaFill.find(alpha:)` grows the bare flood in Android's three steps (`AreaFill.underLines`): across the band it was kept out of, up to any ink; one cell into the ink's edge; then under solid ink only. Before, it either went out past thin lines or (with the four-sided grow) left paper showing round a circle.
- Tests: a thin faint outline (the colour reaches it and stops), two fills either side of a line meeting under it.

## 2 Dec 2026: tour, tips and the ⋯ menu's papers, matching Android (written on Windows: compiled only in CI, not tried on an iPad)

- Tangerine colour family (Android's palette, imported) and the five Settings previews shrunk to fit one row.
- Tour: a step on adding pages (pull past the last one), a backups step (`tour_backup_body_ios`: Files or iCloud Drive), and a last step on the colour families whose button is *Settings* (opens the Settings card); Skip stays on the last step.
- Tips and tricks, same order as Android: removed Hold to paste, Tidy lines, Shape dots and Colour family; added Circle to select, Hold to make a shape, All the shapes, Record a lecture, and Notebooks, PDFs and pictures; the scribble is hand-like slanted loops; Quick open shows the button's own icon.
- ⋯ menu: the paper row fits five tiles (57 pt, four papers and More).
- UI tests: the tour walks 10 steps then closes Settings; tips walk 17.

## The owner's list of 30 Nov 2026 (Mac with Xcode: built for the simulator and core tests run; not tried on an iPad)

Shared with Android (its item 104 in `../CLAUDE.md`):
- **Hold to unlock** is 1.2 s (`unlockHold`, was 1.5), as on Android.
- **Theme colours on the page**: `SelectionChromeView.accent` is now the colour family's accent
  (light or dark with the screen), so the lasso and its fill, the selection's dashed frame, the
  padlock, the eraser circle, the square hint, snapping guides and circle select follow Settings ›
  Colours; the padlock's chip and the text box handles' chip take the family's dark surface.
- **The eraser leaves a stroke's hidden part alone** (Write between pages off): `Eraser.hit(shown:)`
  only counts the part of the stroke on its own page (`hiddenPast`, `StrokeCut.touches(within:)`).
  Ink only: shapes aren't clipped to pages on iOS. How strokes are drawn or stored is unchanged.
- **The eye's puff** plays only over what's on screen: the viewer's bar pieces while just looking
  (`viewerBars`; the draft bar as one), the toolbars while writing, plus the page strip.
- **Free form takes a quick circle**: `Lasso.freeLoop` (TaliCore, as Android): 60% of the way round
  counts as a loop, completed along its fitted circle; the trail closes once it counts.
- **Keyboard**: a new text box goes into the part of the page on screen, above where the keyboard
  comes (`expectedKeyboard`: the real one, or 45% of the screen before it's up); `showForTyping`
  only scrolls just enough to lift the line over the keyboard or bring the box out from the toolbars.
- **Lasso takes text by its words** (`TextLook.textFrame`), not the whole box.
- **Voice memos stay fixed to the page** when zoomed in (`MemoPlacement.centre` no longer clamps to
  the screen); holding one to move it takes 0.28 s (was 0.4).
- **The library doesn't move for the keyboard** (`.ignoresSafeArea(.keyboard)`).

iPad only:
- **Page strip scrolls smoothly**: thumbnails are cached (`StripPage.cache`), drawn only for rows
  still on screen after 90 ms (a fling no longer draws every page it passes on the main thread),
  and only the page in view casts a shadow.
- **Toolbar**: choosing a pen or a tool animates the bar calmly (springs 0.94 / 0.88 damping, was
  0.82 / 0.6), and coming back to a pen from another tool animates too (it jumped).
- **Library pick bar** stays on one line beside the heading (`layoutPriority`); Move to folder and
  Duplicate use Android's icons (`MaterialIcon.moveToFolder`, `.duplicate`).
- **Colour picker**: the pen takes the colour when the drag ends; every move used to update and
  save the pens and rebuild the notebook screen, dropping most frames.
- **A text box of several lines opens whole**: the editor was measured before its text was put in,
  so it opened one line tall.
- **Whole page** (⋯ and the zoom chip): one glide of zoom and scroll together to the page in the
  middle, top to bottom, centred under the toolbars (`fitWholePage`); it used to zoom to the width
  and then jump.

## Smoothness and taps, measured on a real iPad, 29-30 Nov 2026 (Windows + USB, no Mac)

How: `FrameMeter.swift` (test builds, `FrameMeter.enabled`): one log line a second (frames shown and
dropped, worst frame, what was happening, screen rebuilds, main-thread work, page tile draw and wait
times), every touch down/up with the view it hit and what delays it, button presses and actions,
pick-up/put-down timings. Read live from Windows: `pip install pymobiledevice3`, iPad on USB,
`python -m pymobiledevice3 syslog live | grep FrameMeter`. The ipa comes from *Run workflow* on the
branch (the ipa job alone takes ~10 min). Measured on the owner's iPad Pro 10.5 (A10X, 120 Hz, iPadOS
17.7.9). Earlier sessions judged by feel in Mac simulators, which can't show either problem.

Found and fixed:
- **Writing dropped 50-100 frames a second**: OwnInk re-rendered a picture of the whole stroke
  (`PKDrawing.image`) on every pen move. Now vector pieces (`InkStroke.livePieces`) drawn by Core
  Animation: 1-13 dropped. The live layer is anchored at the page's corner and sized to the content
  (anchored in its middle the stroke sat a few points off when zoomed in; with no size it wasn't
  drawn on the page's right side).
- **Tiles took 10-60 ms each**: they drew writing with `PKDrawing.image` per tile. Now
  `InkStroke.draw` (vector, as the PDF export): 1-5 ms. Carried writing is drawn the same way.
- **Bar buttons took 2-3 taps, Back 7 in a row once**: iOS's top-edge gate
  (`_UISystemGestureGateGestureRecognizer`) holds touches there ~0.1 s, so a quick tap reached the
  app as press and lift together, and SwiftUI's Button dropped many. Now `.defersSystemGestures(on:
  .top)`, and bar buttons, Quick open, pens and thickness dots catch taps with a UIKit control
  (`TapCatcher`), which also takes a quick tap iOS cancels (an open menu claimed every other tap).
  The zoom/page fix (`CameraState`) keeps per-frame values out of NotebookView's state.
- **Picked-up strokes stuck at their old place**: the carried copy was hidden 170-190 ms after a
  pick-up until the queued tiles were redrawn. Now `PageTiles.drawNow` draws the on-screen tiles
  under it at once and the copy shows in the same frame (not yet checked on the iPad).

Still to do: very fast taps on Quick open sometimes missed (check with the cancelled-touch rule);
the eraser feels rough; the pick-up fix needs checking; switch `FrameMeter.enabled` off before a
release (it keeps a 120 Hz display link running).

## PowerPoint slides and the page strip, 29 Nov 2026 (Windows, no Swift: checked in CI only)

Following Android 1.0.38 (`app/src/main/java/com/tali/notes/pptx/`, see `../CLAUDE.md`).

- **Slides:** a .pptx opens from other apps or + › File as a Slides item (`DocKind.slides`), in view
  mode with Write. The reader and model are TaliCore's `Slides/` (a line-for-line port of Android's
  `PptxReader`); drawing is `App/Sources/Slides` (Core Graphics, Core Text; the same layout rules as
  Android: PowerPoint's 1.2 × size lines, measured baselines, per-letter widths for fonts with no
  stand-in, smoothstep gradients). `importSlides` draws every slide into a page of a vector PDF and
  hands it to the PDF import, so sharp zooming, export and backups work as for PDFs. The shapes,
  letter widths and fonts are Android's `assets/pptx`, bundled from there by `project.yml`. Fonts the
  device has (Arial, Georgia, Verdana…) are used as they are.
- **Strip:** `Notebook/SlideStrip.swift`, while just looking at a PDF, slides or pictures with 2+
  pages; the canvas places pages beside it (`NoteCanvas.leftInset`, `insetChanged`).
- **Tests:** `SlideReaderTests` reads `../testdata/sample-deck` (Android's tests read the same parts);
  the seed adds it as "Statics slides", and `ScreenshotTests` shoots it (5e-5h).
- **Effects** (later the same day, after Android): soft edges, glow and reflections on shapes and
  pictures (`PPT.Effects`; `withEffects`, `glow` in `SlidePainter`). Soft edges and glow are
  blurred grey masks (`blurredMask`: the outline drawn off to one side with its shadow thrown
  back, so only the blur lands), clipped to with `clip(to:mask:)`, which PDF keeps as a soft mask;
  a reflection is the faded body mirrored under the box through a gradient mask (`fadeMask`).
  Numbers matched on Android against PowerPoint's own export; the sample deck's second slide has
  all three (CI shot 5f). A shape's reflection shows its text too (not for mirrored shapes or
  SmartArt text boxes). Shadows: a framed picture's shadow is cast by the frame too, and
  "floor" shadows (`sx`, `sy`, skews, `algn`) are squashed about their anchor, level on the slide
  unless `rotWithShape` (`shapedShadow`, a blurred mask too: a CG shadow would show the squashed
  shape it's cast from).
- **Charts, as on Android:** an old numbered chart style (1-48) now sets what the chart leaves out,
  measured in PowerPoint: line widths by row, row 5 a white framed chart with the colour tinted
  20% behind the plot, row 6 a black one, grey gridlines, black labels (`styleGrey`, `rowLine`).
  The chart area's own outline is drawn. Value-axis steps are at least twice the labels' size apart
  (a hidden axis as if 10 pt); the category axis keeps its own label size; a category label wider
  than its slot wraps at its spaces. A chart naming no style draws its gridlines and axes black.
  3D pies (`pie3DChart`) are drawn tilted (`view3D` rotX, rotY, depthPercent) with a darker rim on
  the front half; data labels take their own colour and boldness.
- Not tried on an iPad.

## The owner's list of 29 Nov 2026 (Mac with Xcode; no Android emulator or JDK)

- **One renderer for the whole page** (PageTiles.swift, replacing the CATiledLayer, PencilKit's own
  drawing of the writing, HighlightView, ZoomInk, the page patches and `holdTheLook`). Everything
  on the page (paper, PDF pages, pictures, fills, shapes, text, all the writing and the highlighter)
  is drawn by `PagesLayer.paint` in one stack, in 512-pixel tiles, off the main thread (up to 4 at
  once), at levels √2 apart, never softer than the screen. PencilKit keeps every stroke in its
  drawing (lasso, eraser, undo unchanged) behind the hidden mask, so it draws nothing; the page's
  ink list is rebuilt from the drawing by `refreshInk` whenever it's set (`InkTable` remembers how
  each stroke is drawn, keyed by its path and width so an undone thickness change finds the old one).
  - A tile keeps what it shows until its new picture is ready; the new pictures of one change go up
    together in one frame (`PageTiles.Group`), and `afterRender` runs its work in that frame. So the
    live stroke, the carried copy of a selection (`revealCarried`, `dropShapes`), the live shape of
    hold-to-shape and the Shapes tool, and the text editor leave in the frame the page shows what
    replaces them: never in two places, never in none.
  - Zooming, tiles already up scale with the page; a whole screen of tiles at the new level replaces
    them at once when ready, while the fingers are still down (held zoom sharpens). A ring of a third
    of a screen is drawn ahead, and a quarter-sharp level 1.5 screens round, so scrolling and
    zooming out find something there.
  - Opening a notebook: the canvas stays hidden until the screen's tiles are all drawn (at most
    1.2 s), then fades in. Loading again (undo across pages, Endless canvas making room) keeps the
    old tiles up (moved with the writing) until the new ones are.
- **Pens (both apps)**: the fountain pen is the fineliner's round tip, 0.55 to 1.45 times its size
  by pressure (iOS: monoline ink with per-point sizes, measured in the simulator; Android: a round
  tip with a pressure SIZE_MULTIPLIER behaviour). The pencil isn't offered; pencil pens become
  fountain pens; old pencil strokes look the same. Calligraphy shows the old fountain nib; the
  fountain pen a new brush-tip glyph.
- **Auto arrow (both apps)**: sizes are as seen on screen when zoomed in (`AutoArrow.unit`,
  1 / max(zoom, 1)); shortest shaft 30 (was 40).
- **Hold-to-shape (both apps)**: a little more forgiving (closing gap 0.28 of the size, was 0.22;
  line bow 0.085, was 0.07; ellipse error 0.14/0.19, was 0.12/0.16; polygon 0.11, was 0.09;
  rectangle corners within 24°, was 20°; arcs a little looser).
- **Box round the selection (both apps)**: the new rectangle is picked up alone.
- **Android only**: the screenshot lasso, Shapes, insert, mic and keyboard icons as the iPad's
  (`TaliIcons`, own outline paths on the 24 grid).
- Checked: core tests; SelectingTests locally; scratch UI tests with synthesized held pinches and
  drags shot mid-gesture. Not checked: Android (no JDK here; nothing compiled), a real iPad, Pencil
  pressure on a device.

## The owner's third list of 28 Nov 2026 (Windows, no Swift: compiled and checked in CI only)

- **Writing blurry while a zoom is held** (sharp only once the fingers lift): the stand-in picture
  (ZoomInk.swift) is drawn again off the main thread while the pinch goes on, as sharp as the zoom
  then asks, whenever it has gone soft (under 80% of the screen's sharpness) or no longer covers
  the screen (`sharpenZoomInk`, from every zoom and scroll step and again after each picture
  comes); the new picture goes over the old before that goes.
- **The selection menu shook while the page moved, and the page jittered with a menu open**: every
  frame of a scroll set the menu's place inside a 0.14 s ease-out, so it trailed and caught up.
  Only moved, it now goes with the selection at once, as on Android (the ease stays for showing,
  hiding and changing what's picked up). Each of those frames also redrew the notebook screen, and
  `applyTool` set PencilKit's tool, drawing policy and drawing gesture every time: now only what
  changed is set. The selection's frame and dots, which lie on the page and scroll with it, are
  drawn again on a scroll only for a new zoom or when a part not drawn yet comes on screen.
- **Buttons still took two or three taps**: pens and thickness dots were tap gestures, which give
  up if the finger moves a little while it's down; they're buttons now (`StillPress`, drawn the same
  pressed). `testTapsAnywhereOnTheBarsButtons` (in the quick run's ScreenshotTests) taps the back
  button, two pens and two tools near their edges and corners and prints the misses as "TAPGRID".
  Not found: why the back button (already a button) missed on the owner's iPad; the test is there
  to show whether it's where a finger lands.

## The owner's second list of 28 Nov 2026 (Windows, no Swift: compiled and checked in CI only)

Nothing here was run on an iPad: the owner tries the `.ipa`. Core tests (new ones included) and the
quick CI's screenshots checked it.

- **Crash drawing the page** (report from the owner's iPad7,3, iOS 17.7.9: signal 5 on a Core
  Animation worker thread, symbolicated by hand from the CI `.ipa`: `PagesLayer.draw(in:)` →
  `paint`, letting go of a copy of a covered stroke's `PKStroke`). The page's tiles are drawn on
  background threads while the main thread changes what they draw from (`under`, the paper, the
  page count): a tile could take hold of the old lists just as the main thread let them go.
  `PagesLayer` now keeps all of it in one `State` behind a lock; a tile copies it once at the start
  and draws from its copy, and the old values are let go outside the lock.
- **Writing reloaded when something over it moved** (a picture carried off writing it covered, a
  shape put down over a stroke): the covered writing moved between PencilKit and the page, and
  PencilKit drew all its writing again meanwhile, so the writing was missing, or showed over what
  now covers it, for a moment. `restack` makes that change inside `holdTheLook`, as Bring to front
  and Send to back already did, so it's one clean switch. Any touch landing lets go of the held
  picture at once (`letGoOfTheLook`, from `NoteCanvasView.hitTest`), and it isn't taken while the
  canvas scrolls or zooms, or while a notebook loads (`restack(hold: false)`).
- **Writing flickered and reloaded after zooming in and out** (her video: zooming out quickly from
  close in, the writing was gone for about 6 frames, then came back bit by bit). PencilKit drops
  what it drew for one zoom and draws again for the next. ZoomInk.swift: as a pinch begins (the
  scroll view's or the endless canvas's), a picture of the writing is drawn off the main thread
  with `PKDrawing.image` (sharp for the screen and a quarter round it, coarser for two screens on
  every side, 8 MP between them), laid over the page like its own layers, and PencilKit's views
  (subviews whose class starts "PK") are hidden while it stands in; once the pinch is over and
  PencilKit says it has rendered, they come back and the picture goes. If no such views are found,
  nothing stands in and it's noted once in the crash log with the views' names.
- **The pen landing mid-scroll wrote while the page slid** (`stopScrollForPen`): Apple Pencil
  landing stops a gliding page where it is, and ends a finger's drag when a writing tool is in
  use; a finger landing is unchanged.
- **Buttons in the notebook were hard to press with a finger**: `PressStyle` shrinks a button to
  90% while it's pressed, and the touch area shrank with it, so a finger landing near an edge was
  outside the button by the time it lifted and the tap was lost (the pen lands in the middle).
  The touch area is now set after the shrink. The toolbar's tools, keyboard, insert (which only
  took touches on the icon's own lines), mic, quick colours and thickness dots are also touched
  over the bar's whole height (`tallTouch`), with nothing moved.
- **Erasing many strokes went one by one**: PencilKit was given the writing left after every pen
  sample that touched something (several a frame), and each time it starts drawing everything
  again. Now it's given it once per batch of samples and never while it's still drawing the last
  (`showErased`, with a 0.1 s fallback); the sweep's end always gives it the final state.
- **Shapes had round corners**: drawn with round joins as open lines. `ShapeRow.outlinePieces`
  (TaliCore, Android's `ShapeOutline.pieces`) closes a line that comes back to its start, and every
  place a shape is drawn (the page's tiles, the carried selection, hold-to-shape and the Shapes
  tool's live shape, Auto arrow, the fill tool's walls) uses `outlinePath` with mitred joins
  (limit 4, as Android) and round ends on open lines. Redrawn areas grow by `cornerReach`.
  `ShapeOutlineTests`.
- **An arc's or part circle's middle dot also turned it**: it now only changes the radius
  (`ShapeHandles`, `theMiddleDotOnlyChangesTheRadius`). The owner asked for this in both apps; the
  Android commit is separate.

## The owner's list of 28 Nov 2026 (Windows, no Swift: compiled and checked in CI only)

Nothing here was run on an iPad: the owner tries the `.ipa`. The core tests (new ones included) and
the quick CI's iPad screenshot pass are what checked it.

- **Bring to front / Send to back redrew the whole page**: setting PencilKit's drawing (the covered
  writing moving between PencilKit and the page) makes it draw all its writing again, and the page's
  tiles take a moment too. `holdTheLook` (Selection.swift) keeps a picture of the canvas as it was
  over it while the change is drawn (until PencilKit says it has rendered and the tiles have had
  0.16 s), then fades over to it in 0.1 s, so a press is one clean switch.
- **Writing sent back didn't go under a picture sent back earlier** (pictures behind the writing are
  drawn under everything, so a line over one could never go under it, and a second press said
  "already at the back"). `Arrange.plan`: sent to the back, writing, shapes and text go under the
  pictures they lie on too: those pictures come forward into the stack (`front`), just above what
  was sent back and below everything else, so nothing else changes. Area fills and an imported PDF's
  pages are paper and never count (a PDF page at z 0 used to make every Send to back "work").
  `ArrangeTests` has the owner's case.
- **The name bar filled its room with blank space**: `.frame(maxWidth: 200)` takes all the room
  it's offered. `UpTo(200)` (NotebookView.swift) is as wide as the name, at most 200, shortened only
  when the row is short, so with room to spare the gaps between the bars grow, as on Android.
- **A fast stroke showed a tail past its end for a moment after lifting**: the live stroke was drawn
  through the system's predicted touches as they came. `PredictionGuard` (TaliCore, Android's, with
  its tests ported) only draws a guess that carries on the pen's way (within 50°), at most 1.2 times
  the distance of the last five samples and 2.5 mm on screen, none when the pen is nearly still, and
  none while the pen is lifting (its pressure under 75% of its firmest of the last eight samples
  and still falling; iOS only, Android's Ink ends the stroke on the lift event itself).
- **The stroke changed as the pen lifted**: the predicted samples were smoothed and modelled
  (`InkModel`'s 20 ms window) together with the real ones, so the stroke's last few millimetres were
  bent toward the guess, and moved back once it was kept without it. Now the live stroke is the
  stroke exactly as it would be kept if the pen lifted now, with the tamed guess drawn on from its
  end at the end's width (`showLive(tail:)`, `pkStroke(mask:drawn:)`). And the live picture is placed
  on whole device pixels of the page (it was on whole world units, between pixels at most zooms, so
  it was resampled a touch soft and seemed to sharpen when the canvas took over).

## Joined into the Android repo; shorter CI (25 Nov 2026, Windows)

The owner merged the two repos: this app is now `ios/` in `arielmz1234/Talis-Notes` (Android at
the root, branch `master`). Done by one commit moving every file into `ios/` and a merge with
unrelated histories, so every old commit and id is kept (`git log --follow` traces files back).
The Android files are unchanged. CI moved to `../.github/workflows/ios.yml` and only runs when
`ios/` changes. It is quick by default (core tests, a build of the app and the UI tests, the iPad
screenshot set, the `.ipa`); the full UI suite, unchanged, runs only on request (*Run workflow*
with *full*, or a `full-ci` label), since the owner tries the rest on a real iPad. The tools that
read the Android app (`import_strings`, `import_palettes`, `make_icon`, `check_shape_port`) default
to `../`. Whoever pushes from the Mac needs write access to `Talis-Notes` now.

## The owner's second round of 25 Nov 2026 (26 Nov, Mac without Xcode, with the Android emulator)

Written on the Mac with only the command line tools (Xcode isn't installed): the core tests pass
and the app type-checks for Mac Catalyst; the full UI suite runs in CI on this branch. The Android
app was built and run in an emulator (a Pixel Tablet image, resized with `adb shell wm size` to
each iPad's size in points) to see what Android does.

- **Stroke smoothness**: Android's handwriting goes through two stages, PenSmoother (the same One
  Euro filter) and then Ink's `SlidingWindowModel(20 ms, 360 Hz)` (`Brushes.WRITING_MODEL`): the
  path averaged over a sliding 20 ms window and filled in at 360 points a second. The iPad only had
  the first. `TaliCore/InkModel.swift` is the second, applied when a stroke is drawn
  (`InkStroke.drawnPoints`, used by `pkStroke`, the highlighter layer and the PDF), never to what's
  stored. Sparse samples (shapes, a sample every 37 ms) are left as they are, as Android keeps the
  default model for shapes. PenSmoother now also eases pressure (Android's 18 ms) and no longer
  pulls the stroke's last samples back onto the pen (Android doesn't; it brought the jitter back at
  the end). A lasso move now carries the stored samples (`InkStroke.transformed`) instead of
  reading PencilKit's points back, which are the drawn ones.
- **The highlighter still flickered** (video v4: gone mid-drag, darker after drawing). PencilKit
  never says exactly when it has drawn, so any hand-over between it and an overlay showed the
  see-through ink twice or not at all. The highlighter is now drawn by the notebook
  (`HighlightInk.swift`: a vector layer over the page, under PencilKit's writing), changed in the
  same frame as everything else; PencilKit keeps the strokes hidden (the buried-ink mask) so the
  lasso, eraser and undo are unchanged. Pictures of the page (thumbnails, overview, screenshot
  lasso, the fill's walls) use `visibleDrawing`. New test: `SelectingTests.testHighlighterKeepsItsStrengthWhenMoved`.
- **The name showed as "…"** on the one-row toolbar, and the two-line fallback tried next made
  the bars' height change. The owner's tablet (Tab S6 Lite) is 1333 dp across at ~149 dp an inch;
  an 11-inch iPad is 1180 points at 132 an inch: the same width (~22.6 cm), but a point is 13%
  bigger than a dp there, so the same bars took 13% more of the screen (the emulator showed Android
  giving "…" too at 1180 dp). Now on an iPad the notebook's bars and panels are drawn at 132/149 of
  their size (`NotebookScale`, 0.95 on an iPad mini), as big as on his tablet. Any iPad held
  sideways (and a 13-inch upright) has one line; an 11-inch upright uses Android's upright layout.
  Decided by the screen only, so the height never changes. The name keeps at least 170 units
  ("Microeconomics L…", Android's bar holds at most 200 of text): when the row is short the tools
  fold into pages with the arrow (Android's ToolStrip) instead (`RowWidths.stripRoom`).
  `ScreenshotTests.testNotebookNameOnTheToolbarRow` checks one line and a long name's start.
- **Endless zoom didn't slow down**: the scroll view turns its own pinch back on when its zoom limits
  are set, and that pinch zooms straight past the resistance; `NoteCanvasView` now refuses it on an
  endless canvas (`ownPinchAllowed`). What's written is measured as Android does (with the pen's width).
- **Auto finger drawing** with an older Apple Pencil: Android's Auto is "no stylus on this device".
  The iPad can't list a Pencil, so a Pencil touch is remembered (`PencilSeen`) and from then on Auto
  means Pencil only.
- **The iOS edit menu** (Select All / Insert Space) that came up on a held touch is removed from the
  canvas (`quietSystemMenus`).
- **Library**: the select bar keeps one width for Select all / Select none (it wrapped); a duplicate
  copies the preview; a hold that picks a notebook up isn't also taken as a tap (`HoldTracker`).
- **Back, undo, redo** use Android's Material icons.
- **Bring to front / Send to back on pictures**: not reproduced. The full UI suite's
  `testPicturesInTheLasso` (a line over a picture covered by Bring to front, shown again by Send to
  back, checked with pixels) passes on the iPad Pro 13 simulator; it had never run before (the full
  run of 25 Nov was cancelled).
- **Full UI suite on this branch (26 Nov)**: everything passes except `PenTests.testEraser`'s check
  that the precise eraser cuts a shape (made by holding the pen) into two pieces of ink: it stays
  whole. The same test fails the same way on master without this branch's changes (checked with a
  one-test run), so it's older than this work and still open. `testTypedTextInTheLasso` failed on the
  11-inch iPad only because the page scrolls back as the keyboard goes now the tools are on their own
  line; the test now finds the text where it's drawn, and passes.

## The owner's videos of 25 Nov 2026, evening (Mac without Xcode)

Written on a Mac with only the command line tools: the core tests pass and the whole app
type-checks for Mac Catalyst (see the entry below for how); nothing was run on a simulator or an
iPad here. The full UI suite runs in CI on this branch's pull request.

- **Ink thickened when resized** (his video: the pen's writing grew ~2.5 times thicker for a
  1.4 times bigger box, and stayed thick when shrunk). PencilKit doesn't draw a point in
  proportion to its size: a point P across is drawn 2P − 4 wide by the monoline (1.75P − 0.4 the
  pencil; the fountain pen's nib reaches P − 2), measured again on a Mac at every zoom and
  matching InkOutline's simulator numbers. `pkStroke` gave points the pen's size times a fixed
  factor, so widths weren't proportional. Now `InkWidth.pointSize(drawing:)` works the point size
  out from the width wanted: every stroke is drawn as wide as its size (× 0.55…1.45 for pressure
  pens), as Android's brushes are, and a resize scales it exactly. Note: solid lines now draw at
  the pen's size (a 2.4 fineliner was about 1.6 wide), the same as dashed lines and Android.
- **The highlighter flashed** at every pick-up and drop: the carried copy and the canvas both
  showed it for a moment, and see-through ink drawn twice looks darker. `liftInk` shows see-through
  ink in the overlay only once the canvas has drawn the page without it (`afterRender`), and
  `dropShapes` takes carried ink away as soon as the canvas has drawn it put down.
- **Endless zoom jumped** (a small pinch out went to 24% and down-right, the writing gone):
  changing the zoom from inside the scroll view's own pinch fought it. On an endless canvas the
  scroll view's pinch is now off and `endlessPinched` (Endless.swift) zooms and places the page
  itself, Android's `PinchResist`: out along `ZoomResist`, in following the fingers, the page under
  the fingers' middle kept under it, the measure taken again when a finger lifts or lands.
- **A page picked up in the overview jumped**: the hold ended before the drag gave the finger's
  place, so the grab was taken as the page's middle; now it's taken at the first place the finger
  is reported (`PagesOverview.grab`).
- **Selection menu**: Bring to front / Send to back use Android's Material icons (`FlipToFront`,
  `FlipToBack`, `MaterialIcons.swift`, read by Folders.swift's `SVGPath`). Pictures behind the
  writing are now drawn in their stack order, so Send to back puts one behind another picture.
  `SelectingTests.testPicturesInTheLasso` writes a line over a picture and checks Bring to front
  covers it and Send to back shows it again (the owner said pictures didn't react).
- **Top row as Android**: `TopBarLayout` is Android's `Layout` exactly: the name and the eye and ⋯
  are one corner measured with the room the title and tools leave (the name shortens, never moves
  under the bar), the tools in the middle sliding between them. The row is no longer drawn smaller
  for the name (that was today's earlier try).

## Auto arrow, and the owner's list of 25 Nov 2026 (a second Mac, without Xcode)

**Nothing from this session has been run on a simulator or an iPad yet**: this Mac has only Apple's
command line tools. What was checked here:
- The core package builds and all its tests pass (`sh scripts/core-test.sh`), Android's
  `AutoArrowTest` ported as it is (`AndroidAutoArrowTests`) and `ZoomResistTests`.
- The whole app target type-checks in Swift 6 mode with no errors, built for Mac Catalyst (the
  command line tools' macOS SDK has UIKit, PencilKit, PDFKit and SwiftUI under
  `System/iOSSupport`): `swiftc -emit-module` of TaliCore for `arm64-apple-ios17.0-macabi`, then
  `swiftc -emit-sil -wmo -parse-as-library -target arm64-apple-ios17.0-macabi -sdk <MacOSX.sdk>
  -Fsystem <sdk>/System/iOSSupport/System/Library/Frameworks -swift-version 6 -I <module dir>` over
  `App/Sources`. Nine older files need small edits in a scratch copy for this older toolchain (the
  `@Entry` macro, `glassEffect`, a few slow expressions); none are files changed here.
- `UITests/` was only read. CI runs them (the PR for this branch), with a new run on an 11-inch iPad.

Auto arrow (Android 1.0.34), checked against the Kotlin (`geometry/AutoArrow.kt`,
`NoteCanvasView.autoArrow`):
- `TaliCore/AutoArrow.swift` is a port of the Kotlin, same order and thresholds. A line shape has
  a sixth part, `head` (JSON `"head"`, left out when 0, scaled with the shape, kept by end dots).
- 1.0.34 is more forgiving: rounded and nearly-U heads, slightly bowed lines, and the head may come
  first (`AutoArrow.pair`). Android's `AutoArrowTest` is ported as it is (`AndroidAutoArrowTests`).
- App (`AutoArrow.swift`): runs from `OwnInk.hand` once the stroke is kept (so the strokes are their
  own undo steps and the swap one more); looks at the stroke as kept (smoothed), alone first, then
  with the stroke before it (any stroke of at most 2000 points, same pen slot and colour, lifted
  less than 3 s before this one). As 1.0.34, the arrow isn't picked up and there's no haptic.
- The setting `autoArrow` and the strings `auto_arrow`, `auto_arrow_detail` are Android's names (the
  strings are also in `tools/ios_strings.json` until they're imported from Android; then they come
  out of that file, or the import stops with a clash).

The list:
- **Lines across page edges** (Write between pages off): strokes keep all their points (as Android,
  item 40 of its notes). Kept still, a stroke is drawn only on the page it starts on; carried with
  the lasso it's drawn whole (`liftInk`, locked ink in `liftShapes`); put down, it's drawn on the
  page it now starts on, so moved onto that page it shows in full. An earlier version on this
  branch cut strokes at the edge when kept; that was taken back.
- **Carrying things is choppy**: `SelectionChromeView` is only as big as what it draws
  (`SelectionChrome.extent`), not the whole screen redrawn at every step of a drag.
- **A filled circle flickers or changes opacity when moved**: `PagePatch.swift`. `PaperUnderlay`
  is plain paper under the tiles; `coverPage` draws a picture of that part of the page as it now is
  over tiles being drawn again (0.4 s); `dropShapes(pageShows:)` takes what the page draws out of
  the overlay as soon as the page shows it. Also when a shape is drawn or an arrow made.
- **PDFs load square by square**: `SharpPage.Way.picture` draws a PDF page once as a picture at the
  tiles' sharpness (up to 12 megapixels, 192 MB kept) and the tiles are cut from it.
- **Text boxes open under the keyboard**: `showForTyping` (keyboard notifications, the cursor's
  line, room under the page while typing; also for a box opened from the page).
- **Endless canvas zoom-out**: no hard limit. `ZoomResist` (Android 1.0.34 has the same,
  `canvas/ZoomResist.kt`): down to where everything written fits (at most 100%), the fingers' zoom;
  past it each step out counts for less, never beyond 2.5 times further out. Pinching in follows
  the fingers from where the pinch began (`pinched`); out carries on along the resistance with no
  jump. Done in `scrollViewDidZoom` (`resistZoom`) from the fingers' spread against when the pinch
  was last measured from (again when a finger lifts or lands, or the zoom is held at its closest),
  keeping the page under their middle. Pages keep their 20% floor.
- **A page being moved leaves the finger** (pages overview): the carried pages float at the finger
  (`PagesOverview.floating`) instead of being their grid tiles pushed over.
- **The notebook's name under the bar**: e9ec94c keeps it beside the tools while it gets 110 pt
  (`TopBarLayout.nameMin`). On an 11-inch iPad on its side that isn't left (CI's iPad Air 11: the
  name went under the bar, and at 110 pt it showed as "New n…"). The owner's Android pictures show
  the whole name in the row, so `topRowScale` draws the row just small enough for the whole name
  (measured with a hidden copy of the name bar; never under 0.86); it does nothing where it fits.
  `ScreenshotTests.testNotebookNameOnTheToolbarRow` shoots it both ways (`-noTopRowScale`) on CI's
  11-inch iPad (`ipad11` job). The quick-open button has Android's icon (`RecentNotebookIcon`, a
  port of `TaliIcons.RecentNotebook`). Android's pictures had 2 pens and 5 colours: that tablet's
  own settings; both apps start with the same 4 pens and 3 toolbar colours.
- **Lasso makes text far too big**: not found. The iPad uses Android's rule exactly (scale = the
  corner's distance from the top-left corner; `TextRow.transformed` = `TextItem.transformed`,
  `InkStroke.transformed` = `StrokeFactory.transform`; same chip offsets). The owner's Android video
  shows handwriting resized with the box's corner following the finger. On CI's iPad Air 11,
  `testTypedTextInTheLasso` grew text by less than 1.3 for a 1.15 drag (passed). Needs a recording
  from the iPad.

## Curve with add dots, lines lock within 3° (25 Nov 2026, Windows)

As Android 1.0.32 (the owner's reference video). The Shapes tool draws a Curve as one S-shaped
wave from pen-down to lift (`ShapeKind.curveBetween`: four points, a; a + 0.3d + n·w;
a + 0.7d − n·w; b, with w = `curveWave` 0.17 of its length, up first on the left of the way it's
drawn). Its dots (`handles()`): point, add dot, point, …; the add dot sits on the curve halfway
along each stretch (`curveMiddle`, Catmull-Rom at t = ½). `withHandle` moves a point for an even
index and inserts one for an odd index (`addsPoint`); the dot drag rebuilds from the shape it began
with, so it inserts once. Add dots are drawn smaller (`addDotScale` 0.7, blue with a white rim,
`SelectionChromeView.addDot`) and hide, taking no touch, with less than `addDotRoom` (16 pt) clear of
the points either side (`SelectionHandles.shown`). Curves saved before keep their points and gain
add dots; hold-to-shape curves are unchanged. Lines lock onto 45° steps only within 3°
(`ShapeRecognizer.lineSnapDeg`, was 6°): drawing, end dots, hold-to-shape, a load's ends. Turning a
selection still locks within 5°. Tests in `ShapeHandleTests`; not yet tried with a Pencil.

## A Pencil tap only writes (24 Nov 2026, Windows)

At the owner's request (Tali kept picking shapes up by accident while writing), as Android 1.0.30:
a tap with the pen no longer picks up a shape under it (`shapeTappedByPen` and `penTap` are gone);
it leaves its dot like any tap. Shapes are picked up with the lasso or a Shapes-tool tap
(`ShapeTool.swift`), both unchanged, as are circle to select, scribble to delete and text boxes
(finger taps only). The shape-dots tip (`feat_dots_body`) now says to use the lasso or the Shapes
tool. `ShapesMoreTests.testATapWithThePenOnlyWrites` checks all three taps.

## Scribble to delete (23 Nov 2026, Windows)

Owner's request: a toggle in the eraser panel (`scribbleDelete`, off by default) so a pen scribble
over writing deletes it; Apple Pencil has no button to hold, and the 1st-gen and USB-C Pencils
have no gesture at all. `TaliCore/ScratchOut.swift` tells a scribble (at least 4 turns, legs across
most of it, legs close together, at least 16 pt on screen) and what it mostly covers (60% of a
thing's line inside its hull). `ScribbleDelete.swift` runs from `holdEnded` before circle to select:
not with a highlighter, only what the eraser's Erases filter takes, nothing locked, no text or
pictures; the scribble is dropped (`dropInk`) and the rest goes in one `commit`, with fills they
outline. A scribble over nothing stays ink. As Android 1.0.28: `ScratchOut.takes` also takes a thing with 15% under the
scribble when it lies within the scribble's box grown by its larger side (tall letters sticking out),
and the scribble and what it took vanish at once (no fade).
As Android 1.0.29 (ported from `geometry/ScratchOut.kt` and its tests): legs are looked for in 12
directions (every 15°, from the main one) with legs reaching half the scribble, so slanted loops
count; `ScratchOut.scribble` keeps its path and a reach (¾ of the legs' gap, at least 6 pt), and
`takes` needs 60% of what's under it to be within that reach of the path (circling a word leaves
it). `ScribbleKindsTests` is Android's rate bench with a SplitMix generator; a Python run of it gave
scrub 99, zigzag 72, loops 100, tangle 99, in place 100; word 7, runs 28 (limit 30), spring 22, resistor,
star and wave 0, spiral 1. UI tests can only drag straight, so `ScratchOutTests`
checks the shapes and `PenTests.testScribbleToDeleteSetting` the toggle. Try it on the iPad.

## Owner's list of 24 Nov 2026 (Mac, after testing on the iPad)

One commit per fix. What changed and what to know:
- `OwnInk.swift`: every pen is drawn live by the notebook (PencilKit's drawing gesture is off for pens). The live picture is PencilKit's own renderer (`PKDrawing.image`, about 2–3 ms) of the very `InkStroke.pkStroke(mask:)` that's kept, smoothed live with `PenSmoother` and masked to its page; on lift it stays until `canvasViewDidFinishRendering` (`afterRender`). This fixed the flicker on lift (the old smooth-on-lift swap), live smoothing and strokes showing past the page edge. `PageEdgeCover` is gone. Strokes kept from here are remembered (`own.kept`) so a scribble or a caught loop can take them back (`dropInk`).
- Selection put-down: `endDrag` no longer draws the old drawing back; `inkBase` holds it for `commit`, `restoreLifted(redraw: false)` leaves the overlay where it was, and `dropShapes` waits for the canvas to render.
- `InkStack.swift`: the page layer draws shapes, text, front pictures and locked or covered ink in one z order; ink covered by something above it is hidden in PencilKit with a far-off 1 pt mask (an empty mask is ignored) and drawn by the page instead (`restack()` after every change).
- `CircleCatch`: Android's close-in animation (`drawCircleCatch`, `framePoints`).
- Text boxes keep the height they grew to while typing. Dark paper's toolbar puff uses the dark theme's mist.
- First open: the canvas is hidden until its saved zoom and place are set (`firstPlacing`).
- Pages overview: the tap ending a hold is ignored; carried tiles share the held tile's offset.
- Endless: `makeRoom` moves everything into 6000 units of room (and again near the left/top edge when a scroll ends); the shift is kept per notebook in UserDefaults (`endlessShift-<id>`) and taken back first when going to pages. Undo is cleared on the switch.
- Toolbar tools 40 pt wide and pens 32 pt; the name stays beside the tools down to 110 pt.

## Owner's list of 23 Nov 2026 (Mac)

One commit per fix. What changed and what to know:
- Tour slides 28 pt and is clipped to the card. Camera preview follows `RotationCoordinator`'s preview angle (KVO). Quick open shows thumbnails.
- `StrokePreview.shownSize`: the sample maps the pen's range onto 1.6…10 world units, so the card is never filled.
- `LaserIcon` (Android's `TaliIcons.Laser`). `CircleSelect.swift`: Android's circle to select, `PenSlot.circleSelect`, toggle in the pen panel.
- `TopBarLayout` has a `.name` role: the name sits beside the corner while it gets ≥150 pt, else under it.
- Selection drags carry picked ink as an image in the overlay (`liftInk`); PencilKit's drawing isn't reset every step.
- The pen settings arrow takes the bar's whole height and the padding beside it, never a pen's area (SelectingTests checks taps on neighbours).
- Library cards and page tiles: no system context menu / drag (`HoldMenu.swift`, `HoldPress`; the pages overview's own hold-and-drag with `PageFrames`).
- `KeyboardDismiss`: a window tap recognizer ends editing of a `UITextField` (not the notebook's text boxes).
- The page layer (CATiledLayer) is only invalidated where things changed: `updateContent` redraws only on a size change (it used to redraw every tile each zoom frame), `putShape`/fills redraw their rects, `load` redraws all. Pictures and fills decode off the main thread in `load` (`decodeLater`), reusing decoded ones.
- `PenSmoother` (TaliCore, Android's One Euro filter) smooths each new stroke in `sync`; the stroke is swapped in PencilKit. PencilKit's undo of a stroke checks the drawing it made, so `undoKeepingSwaps` puts PencilKit's own drawing back (`pkSwaps`) before an undo/redo and `sync` swaps the forms back (`swappedForm`). This also fixed undo for strokes masked to their page.
- `PageEdgeCover`: with Write between pages off, a snapshot covers everything around the stroke's page once the pen leaves it.
- Not reproduced in the simulator: repeated bounce at the bottom (one normal bounce seen); per-frame SwiftUI updates while scrolling were cut instead. Check on the iPad.

## Thickness in whole numbers (17 Nov 2026, Windows, from Android 1.0.24)

Android's df39537 (its CLAUDE.md item 91a): pen, shape-style and selection thickness step by 0.25
(`thicknessStep` in `Theme/StepSlider.swift`) and show four times the stored width
(`thicknessLabel`: 0.5 shows as 2, 1 as 4); stored sizes are unchanged and the eraser and text
size keep their own steps. Changed: the pen panel (presets and slider), the toolbar's quick sizes,
the Shapes Style tab and the selection menu's thickness. `PenTests` taps "16" (was "4.0") and
holds + for 8 s to reach "160". Not built here (no Swift on Windows): CI checks it. Item 91b
(Back from a file opened from another app goes to the library) needs nothing here: `RootView`
has no stack, only one notebook over the library, and a file from another app replaces it
(`open = n`), so Back always lands in the library. 91c (the stroke flicker) is Android Ink's own.

## Windows sessions 4–5 (11–12 Nov 2026), merged without their code

While the Mac ran the parity work, the scheduled task on the owner's Windows PC kept going and
pushed 15 commits to `main` (shape dots, snapping, resize/move chips and rotate handle, the Shapes
Style tab, soft selection). The Mac's `main` had all of these in fuller form, built and tested with
the rest, so they were merged with `git merge -s ours` (commit "Merge the Windows sessions 4–5"):
their history is kept, their code isn't used. Turn that scheduled task off (OWNER_TODO.md) so the
two machines don't build the same things again.

## Parity run (session 3, 11–12 Nov 2026)

Goal: parity with Android except backups, iCloud and Drive. Six areas were built by agents in
their own worktrees and merged into `main` one by one, each checked by the full UI suite on the
iPad Pro 13 simulator (see PLAN.md's "Parity with Android" for what each left). The phone pass and
the leftovers in PLAN.md went in on 12 Nov; on 17 Nov every UI suite passed on the iPad Pro 13, and
the selection and phone suites on an iPhone, with 396 core tests.

How things fit together now (read before changing the notebook):
- `TopBarLayout` places the wide top row by role (title, tools, corner) as Android's
  `NotebookScreen` Layout: the tools shift over and the notebook's name shortens before anything
  overlaps.
- PencilKit draws only when `inkOn` (a pen, not just looking, not a pen the notebook draws itself:
  dashed lines and the highlighter are `InkLook`/`OwnInk` on our own layer). Set
  `drawingGestureRecognizer.isEnabled` after `canvas.tool`: setting the tool switches it back on.
- `draws(t)` says whether a touch writes; `claim(t)` says a touch is editing the selection (chips,
  dots). Every tool's watcher checks both.
- Dashed shapes are cut into pieces (`ShapeRow.strokes`, Android's `StrokeFactory.dashes`) and drawn
  in `ShapeRow.inkColor`, everywhere: page, lifted selection, live Shapes tool, fill mask, previews.
- `ShapeGeometry` carries Android's extra fields: poly `form`, ellipse `stretchable`, group and
  triangle `turn`, and `param` shapes with joints (subject packs).
- The selection menu is drawn under the bars and panels (it belongs to the page, as on Android); its
  trash is `selection-delete`.
- Pictures and memos are typed rows (`PictureRow`, `MemoRow`); one `contentBounds` (TaliCore `Rect`).
- Colours live in `Palettes.shared` (observable); pen helpers (`presetSizes`, `withSize`) in TaliCore.
- `CrashLog` (Android's): uncaught exceptions, fatal signals (async-signal-safe, turned into a
  report on the next start), MetricKit crash and hang reports, and an on-screen marker for a close
  nothing saw. The library's `CrashBanner` offers the report by Mail (the share sheet without an
  account). UI test runs (`-uitest`) start clean; `-crashReport` makes a test report.
- The canvas ignores PencilKit's "drawing changed" for a drawing it set itself (`ownDrawing`), not
  only while `loading`: on CI's iOS the call came late, and a lasso move's live drawing was stored
  part way (the outline stayed behind while its fill went on).
- `NoteCanvasView.onResize` refits and redraws chrome; `PagesLayer.paint(in:scale:print:)` is the one
  drawing path for screen, page pictures and PDF (`drawsPaper` off when export paints one sheet).

Testing:
- One UI test class per area (`UITests/*Tests.swift` on `ShotCase`). `ONLY=<Class>` or
  `ONLY=<Class>/<test>` with `scripts/local-shots.sh`; `scripts/one-test.sh` also stops a single test.
- Full suite on the iPad Pro 13: about 50 minutes for 59 tests, no known failures. The overview's
  "Duplicate opens Delete" was not the simulator: a button with a rounded-rectangle `contentShape`
  answered taps up to 22 pt to its left (the right half of Undo fired Redo). Every button uses a
  plain `Rectangle` content shape now.
- CI splits the UI suite over five jobs (`scripts/ci-shots.sh`, one matrix entry each): all of it
  once on the iPad in the light; the dark, Hebrew and iPhone runs take ScreenshotTests and the phone
  classes. One job for all of it ran past GitHub's hour. Failing tests are listed, not fatal.
  CI's Macs are slow virtual machines: a failed test is retried (three tries), and the tests get
  `CI=1`. There PencilKit can be slow to redraw ink moved in code (the cut-outline test reopens the
  notebook and checks what's stored; it was right every time). Its "iPhone 16" was an iPhone 16e
  until `sim.sh` preferred exact names.
- After a page drag in the overview, the drag's window stays in XCTest's tree and the tiles read as
  not hittable, though touches reach them: tap them by coordinates.
- A new notebook takes the last paper used, so a test choosing a paper must pick one that isn't
  current (tapping the current one opens its card).
- A shape just made stays picked up (Android's soft selection): tests that count pixels or tap
  "Delete" must put it down first or tell the menu's trash apart.
- Test-only launch arguments: `-uitest -seed`, `-cameraPicture`, `-fakePickers`, `-fakeDrop`,
  `-openURL <file>`, `-keep-pens`, `-fingerDraws 0`. Settings persist on a simulator between runs.
- Never run two `local-shots.sh` on one simulator at once; a killed run can leave the test runner
  alive (the script now stops it first).
- The Mac is short on disk: each booted simulator is ~2.3 GB. Keep few, delete them after use.

Device: the owner's iPad Air 11 (M2) installs with the free personal team, bundle id
of your own (build-time override only), when unlocked and plugged in:
`xcodebuild … -destination generic/platform=iOS DEVELOPMENT_TEAM=<team id> PRODUCT_BUNDLE_IDENTIFIER=<bundle id>`
then `xcrun devicectl device install app --device <udid> <app>`.

Pushing: the Mac's account has write access to `arielmz1234/Talis-Notes-iOS` since 12 Nov; `main` is pushed.

## On the Mac (session 3, 11 Nov 2026)

Building and checking locally now (Xcode 27, iOS 27 simulators; the code is unchanged for it):

```bash
brew install xcodegen && xcodegen generate
swift test --package-path Packages/TaliCore                      # 82 core tests
sh scripts/local-shots.sh "iPad Pro 13" ipad-light 0 ""           # build + the screenshot test
NO_BUILD=1 sh scripts/local-shots.sh "iPhone 17 Pro" iphone-dark 1 ""
python3 scripts/contact-sheet.py out.png shots/iphone-light-4*.png   # several shots in one image
```

A run takes about 1.5 minutes per device. `local-shots.sh` stops `xcodebuild` once the test summary is
out (on Xcode 27 it sat forever after the last test). Landscape iPad shots come out upright locally.

Checked on the simulators this session (iPad Pro 13" M5, iPhone 17 Pro), light, dark and Hebrew:
- Typing in a text box works on iPad and iPhone. The box opens below the writing, scrolls under the
  toolbars, keeps its text when finished and after reopening.
- The text box was invisible to accessibility (PencilKit's canvas hides its subviews), so VoiceOver
  couldn't reach it and the UI test could never type ("Neither element nor any descendant has
  keyboard focus" in CI). The canvas is now `NoteCanvasView`, which offers the box and A−/A+ while
  one is open. The test types into whatever has the keyboard.
- Opening fitted: the first fit waited for an unrelated scroll event (about 2 s after opening a PDF,
  so the screenshot showed 100%). Nothing told the canvas it had a size. `NoteCanvasView.onResize`
  now calls `updateContent` when the size changes, so the fit comes 0.2 s after the tap. The 0.35 s
  second fit and the scroll hook were removed: the zoom was never being reset, only fitted late.
- `topClearance` from Android (`NotebookScreen`: 196 narrow, 124 wide), as 164 / 104 points
  here since the canvas starts below the status bar: the first page now starts below the phone's
  second toolbar row, and the text box's A−/A+ is no longer hidden behind it.
- The phone's folded tools, A−/A+, the lasso (2 picked) and the shapes panel look right on iPhone.
- Typed text in Hebrew (or Arabic) UI was right-aligned even when written in English. Now each
  paragraph runs the way its first letters do, as Android's `FIRSTSTRONG_LTR` (`TaliCore/TextDirection`,
  with tests), on the page and in the editor. Seen in `ipad-he-4g/4h`.
- The test-build diagnostics (ink widths, lasso hints) were removed after confirming live and
  reloaded ink match (3.31 pt both).

There is no Simulator.app in this Xcode 27 install and T3's device panel is off, so runs are
headless; review the shots in `shots/`.

Same as Android, left as is: on a phone at 30% typed text is small (Android doesn't zoom for typing);
a page nearly full puts a new box 30 mm above the page's bottom, over what's there.

## Moving to a Mac (11 Nov 2026, end of session 2)

The owner is continuing on a MacBook. There, build and test locally instead of waiting ~35 min for CI:

```bash
git clone https://github.com/arielmz1234/Talis-Notes-iOS && cd Talis-Notes-iOS
brew install xcodegen && xcodegen generate          # makes TalisNotes.xcodeproj (never hand-edit it)
swift test --package-path Packages/TaliCore          # 79 core tests
open TalisNotes.xcodeproj                            # run on an iPad simulator, or a USB iPad
```

- Needs Xcode 26 (CI uses Xcode 26.6 on macos-26, iOS 26 simulators); the app targets iOS 17+.
- UI screenshot tests: `xcodebuild test -scheme TalisNotes -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)'`
  with env `TEST_RUNNER_SHOT_DIR=$PWD/shots` (see `.github/workflows`).
- Running on a real iPad from Xcode with a free Apple ID works (Signing & Capabilities → your
  team); it's re-signed every 7 days. iCloud stays off without a paid account.
- The Android app (`Talis-Notes`, the spec) can be cloned beside it for reference.
- Test-build-only diagnostics still in the code, to remove once seen: the ink hint in
  `NoteCanvas.sync`/`load` ("live tool … | loaded …"), the fit note in `fitWidth`'s caller
  ("fit … got …"), the lasso hints in `Selection.finishLoop`. All only under `-uitest`.

**Last CI run checked: 43062180296 (green).** Pushed after it and not yet seen in CI: keyboard
avoidance off for the canvas (text box scrolled below the toolbars), refit while the canvas size
settles (iPhone page fit), the phone's folded tools, the test's tap-inside-the-box fix, A−/A+.
First thing on the Mac: run the app and check those (typing a text box on iPad and iPhone, the
iPhone opening fitted, the phone tools button).

## Session 1 (10 Nov 2026, the owner's Windows PC)

Environment: Windows, no Swift or Xcode locally, Docker not running. CI on GitHub Actions
(`macos-15`, Xcode 16.4). The repo is public, so its macOS minutes are free.

Done:
- Repository set up: BRIEF, PLAN, OWNER_TODO, XcodeGen `project.yml`, `Packages/TaliCore`, CI
  (core tests, build, screenshots on iPad light/dark/Hebrew and iPhone light/dark, unsigned .ipa).
- TaliCore (pure Swift, tested):
  - `Pt`, `Rect`, `Affine` (Android's field names and `then` order), `Geo`, `Pages`
    (A4 layout, clip rules, page reorder helpers).
  - The library model: `NotebookMeta`, `Folder`, `DocKind`, `PaperStyle`, covers, sort,
    natural order, numbered names, greeting.
  - `NotesDb`: SQLite3 with the Android schema VERSION 8 and its upgrade steps.
  - `InkCodec`: androidx.ink's stroke storage (gzip'd protobuf, delta-coded runs), worked out
    from a real Android stroke (fixture in the tests) and written the same way.
  - `Gzip`, `CRC32`, `Deflate` (Apple's Compression), and `Zip` reader/writer.
  - `BackupArchive`: write/restore the Android backup .zip, with merge (newer wins, nothing
    deleted, older schemas, names kept apart).
  - `Lasso` geometry.
  - Ported tests: MovePageTest, FreeNameTest, LassoTest, FreeSelectTest, plus page layout,
    database, ink, zip and backup round trips.
- App:
  - Theme: lilac light/dark, variable fonts (Figtree, Bricolage, Heebo, Vazirmatn with weight
    axes), the cloud surface (bumps ported exactly), sky clouds, papers (all eight built-in ones).
  - Library: sidebar, phone drawer, search, sort, cards, folders, Recently deleted, context menu,
    new-notebook card, Backups card (save a backup file, restore files).
  - Notebook: `NoteCanvas` is a PKCanvasView. PencilKit draws the live stroke; each finished stroke
    is stored as an Android ink row. Strokes that run off their page are hidden past it with
    PencilKit's stroke mask. Pages are drawn by a CATiledLayer underneath. Writing on the last page
    adds a page. Pens (fineliner, fountain, pencil, calligraphy, highlighter) with a panel for type,
    colour and thickness; PencilKit's eraser and lasso; undo and redo.
- Strings: 827 keys in six languages generated from Android.
- App icon from `tools/icon-source.png`.

Verified by looking at CI screenshots:
- Run 42853258304: the library on iPad (landscape, portrait, dark, Hebrew mirrored with the
  sidebar on the right) and iPhone (light, dark).
- Run 42863082146 (all green, core tests included):
  - Fonts load: Figtree for text, Bricolage for headings, Heebo in Hebrew.
  - Paper previews show their lines.
  - The new-notebook card fits iPad and iPhone.
  - Backups and Settings cards look right.
  - Writing works: two finger strokes drawn in the UI test show on the page in a new notebook,
    on iPad and iPhone.
  - The notebook keeps the English layout in Hebrew.
- Found in that run and fixed in the next commit (run 42870297252):
  - Dark mode lightened black ink on the white page (PencilKit adapts ink to the interface style).
  - The bars should be the mist colours.
  - The page started under the toolbar.
  - Also added in that commit: iPhone view-only with Write.

Not verified yet: anything about real Apple Pencil feel (pressure, latency) — needs a device.
Restoring a real Android backup on iOS is covered by unit tests (ink fixture, schema 7 database),
not yet by opening one in the app.

- Run 42883014643 (green): the library and notebook bars redone to match the Android app's
  current screenshots (`C:/dev/Talis-Notes/tools/emulator/shots\lib.png`, `nb.png`, 9 Nov 2026):
  - one continuous sky behind the sidebar and the main area;
  - the wordmark with its highlighter swipe;
  - the 52 pt heading with a count and date line;
  - plain white search and sort boxes (no cloud), the + as a 48 pt gradient square;
  - the ruler, the RECENT label, and landscape cards (1.32) with a stitched spine;
  - in the notebook: back on a three-puff cloud, undo and redo, the name pill with a pencil, the eye.
  Checked in screenshots: iPad light, dark, portrait, iPhone.
- Dialog cards (new notebook, backups, settings) lost their cloud bumps to match Android's
  `DialogCard` (radius 24, shadow 12). Pushed at the end of session 1, not yet seen in a screenshot.

**Owner's rule (10 Nov 2026): the app must look exactly like Android.** Before any design
decision, read the Android composable and look at its screenshots in
`C:/dev/Talis-Notes/tools/emulator/shots` (newest first: `ls -t`). Copy crowns (`CloudCrown`), radii,
sizes and type styles (`TaliType` mirrors Android's Material names) rather than guessing.

Later in session 1 (owner's requests, 10 Nov 2026 evening):
- CI moved to `macos-26` (Xcode 26.6, iOS 26 simulators) for Liquid Glass. Screenshot runs take
  about 25–35 minutes there.
- The owner allows iOS-only touches that are clearly better (BRIEF.md, "Look"); behaviour and logic
  stay exactly as on Android. Apple design rules: `docs/apple-design-SKILL.md`.
- Done and seen in screenshots (run 42891226523):
  - glass thickness slider (`Theme/StepSlider.swift`, native Slider plus glass − / + on iOS 26);
  - Settings laid out like Android (Language row, colour tiles, Theme | Style segmented);
  - Android's `Segmented` with the gliding white pill (`Theme/Segmented.swift`).
- Done, build green, not yet seen in screenshots:
  - sky clouds burst into mist when tapped and re-form after 4 s (`Theme/CloudPuff.swift` ports
    `CloudPuff.kt`: same wisp grid, timing, easing);
  - cards shown over a dimmed screen (`Theme/DialogOverlay.swift`) instead of sheets (iOS 26 drew a
    panel behind them);
  - Select mode in the library (PickBar);
  - tap the notebook's name to rename it;
  - the main toolbar like Android's (`Notebook/Toolbar.swift`): `PenGlyph` ported exactly, pens
    standing in a tray with the active one lifted, the arrow to pen settings, toolbar colours,
    `QuickSizes`, eraser and lasso with the blue gliding highlight;
  - `PenPanel` (types, sample stroke, three sizes, Size slider, colours, how many in the toolbar);
  - `EraserPanel` (whole strokes / precise, size);
  - page and zoom chips (go to page, tap zoom to fit).

Night of 10–11 Nov 2026 (same session, continuing):
- Seen in screenshots:
  - the toolbar and pen panel match Android on iPad, light and dark (run 42901014073);
  - the pen panel fits an iPhone (run 42906901522);
  - the ⋯ menu (`Notebook/MoreMenu.swift`), readable in dark mode once popovers got the app's
    surface colour (run 42913922426);
  - quick open beside Back (`Notebook/QuickOpen.swift`);
  - the new-notebook card on iPad (`Theme/PaperPicker.swift`, Android's paper picker with More);
  - library cards showing the first page with its writing (`Notebook/Thumbnail.swift`, saved as
    `thumbs/<id>.png` when a notebook closes).
- Built, not yet seen in a screenshot (run 42919352781 has them):
  - our own lasso (`Notebook/Selection.swift`): a dashed loop picks up whatever it touches
    (`Lasso.touchesPath`), a dashed frame, drag inside to move;
  - the selection menu (`Notebook/SelectionMenu.swift`): Copy, Cut, Duplicate, Box around, Delete;
  - hold 0.6 s on the page with something copied → Paste bubble;
  - the hint line;
  - the new-notebook card fitting an iPhone.
- Fixed: undo bringing back erased or deleted strokes stored them with the pen in use (wrong colour
  or type). The coordinator now keeps `archive` (every stroke seen, by key) and `pending` (strokes
  the app adds itself), and `sync` uses them.
- Ported into the ⋯ menu: Whole page, Paper, Dark paper, Draw with finger (Auto/On/Off → PencilKit
  drawingPolicy), Tap 2 fingers to undo and 3 to redo, Write between pages, Full screen, View only
  (tablets keep a `viewOnly` list, as Android's `AppSettings.viewOnly`).

Next (in this order):
- Check run 42919352781's screenshots: `4d-lasso` (selection frame and menu), iPhone new notebook.
- Selection menu's ⋯ (Colour, Thickness, to front/back, mirror, lock); the resize chip, the move
  chip and the rotate handle on the selection frame; the lasso panel (Lasso / Free form,
  Screenshot, Pick up locked items).
- Pages overview (⋯ menu › Pages), Endless canvas switch, Export PDF.
- Fill, laser, shapes (with hold-to-shape), picture/camera/PDF insert, voice memo, typed text; line
  styles (dashes); the highlighter's straight lines and square tip.
- Shapes and pictures from Android show under the writing; typed text and "param" designs don't yet.
- iCloud (switched off in the free-signing build), then Google Drive.

Decisions:
- The bundle id is `com.tali.notes`, the same as Android (Apple's ids are separate).
- Swift Testing (`import Testing`) for TaliCore tests.
- Ink: PencilKit for live drawing and display (Apple Pencil latency, zoom, tiling for free), with
  the Android ink format as the stored truth. A PKStroke's control points are stored as the
  Android inputs. Pressure = force / 2; tilt = π/2 − altitude; orientation = azimuth.
  Dashed line styles will need our own rendering later (PencilKit has no dashes).
- World units = points at zoom 1 (Android's dp).

Known problems:
- The lasso pan is allowed to begin but never begins (run 42989992216; see Session 2's "Found").
- Shapes (from Android or hold-to-shape) can't be erased or lassoed yet.
- After a lasso move, the moved strokes are swapped for their stored form, so the lasso selection
  ends (PencilKit's lasso). Our own lasso will replace it.
- New strokes are kept as PencilKit drew them until reopened (control points ≈ samples); strokes
  loaded from Android go through PencilKit's spline, so they look slightly smoother than on Android.

## Session 2 (11 Nov 2026, scheduled run, owner's Windows PC)

Found on start: the night session's last commit (Export PDF, 11ba273) was never pushed, and its
notes stopped before its last three commits. Those commits, all built green in CI before Export:
- the selection menu's ⋯ (colour, thickness, to front/back, mirror) — 61cbdef;
- the lasso running alongside PencilKit's touch handling, simulators booted before tests — 314a6a1;
- the pages overview from the ⋯ menu (every page, go to, delete, add) — e9b3906;
- Export PDF from the ⋯ menu (Best / Balanced / Light with the real size, Save or Share) — 11ba273,
  pushed this session; it builds in the same run as hold-to-shape below.

Seen in run 42930179315's screenshots: the lasso still picks nothing up in the UI test (no loop,
frame or menu in `4d-lasso` on iPad or iPhone; a tiny mark appears in the iPad's bottom-right
corner). Not solved yet: see Known problems.

Done this session:
- `TaliCore/ShapeRecognizer.swift`: Android's `ShapeRecognizer.kt` ported line for line (lines
  snapping to 45°, arrows, arcs with the half-circle snap and hook trimming, curves, L/Z polylines,
  circles, ellipses, triangles incl. right-angle and isosceles snaps, rectangles/squares, diamonds,
  regular pentagons/hexagons, stars), plus `Geo.resample/simplify/meanDistToPolyline/centroid`.
  `ShapeRecognizerTests` ports all of `ShapeRecognizerTest.kt` (a seeded SplitMix generator
  replaces Kotlin's `Random(7)`, so the wobble differs; the thresholds are the same).
- Shapes are written the Android way: `ShapeGeometry.json` (kotlinx's form: "type" key, defaults
  left out), `ShapeRow.row(id:z:)` (kind 1, extra "fill"/"locked"/"line"), `bounds`, `transformed`.
  `.poly` gained `rotation` (Android stores it for rectangles).
- App: hold-to-shape (`Notebook/HoldToShape.swift`). A `StrokeWatcher` gesture recogniser watches
  the writing touch without ever recognising (PencilKit keeps the stroke). After 0.45 s resting
  (7 pt tolerance, stroke ≥ 24 pt on screen) the stroke is recognised; PencilKit's live stroke is
  cancelled by switching its drawing recogniser off and on (and `sync` drops it if it arrives anyway,
  `isSnappedStroke`); the live shape is drawn in a CAShapeLayer and follows the pen (a line's end
  snaps to 45°, others scale round their middle, 0.15–8×); on lift it's stored as a shape row,
  drawn by the page layer, one undo step (redo works too). Medium haptic on the snap.
- UI test: a sloping line held at its end, which should come out exactly level in `4-notebook`.

Decisions:
- Hold-to-shape is always on (Android's default); the switch lives in the Shapes panel's Style tab,
  which isn't ported yet.
- Shapes keep being drawn by the page layer under the writing. So shapes made here can't yet be
  erased or picked up with the lasso (PencilKit only knows ink). Needs our own item model for
  shapes in the eraser and lasso — next big step.
- Not done from Android's hold-to-shape: snapping a line's start/end to other shapes (`Snap`),
  custom and subject-pack shapes, the measuring badge, the square/circle diagonal hint.

Verified (run 42989992216, green):
- All 73 TaliCore tests pass, the ported `ShapeRecognizerTests` included. (The first run,
  42989607121, failed: Swift couldn't type-check a `max { }` closure in `fitCurve` in time; it's now
  plain loops.)
- Hold-to-shape in the app: in `ipad-he-4-notebook` the sloping line held at its end came out
  exactly level, drawn by the page layer. On the iPhone the same drag is ~7° off level (narrow
  screen), past the 6° snap, so it stays at its angle but is a clean shape (thin, straight).
- Only ipad-he and iPhone screenshots came out: the ipad-light run couldn't find its simulator, and
  ipad-dark timed out setting the orientation. CI flakiness; rerun before reading anything into it.

Found:
- A shape draws thinner than PencilKit's ink at the same pen size (PencilKit's monoline widens the
  width it's given). Android draws both with the same brush. Match them, e.g. scale PencilKit
  widths, or draw shapes with the factor PencilKit uses. Check against Android shots.
- Lasso: the test build now shows `gestureRecognizerShouldBegin` returning true for the lasso pan
  ("lasso should begin"), but the pan's `.began` never arrives ("lasso began" never shows). So
  another recogniser wins after it's allowed to start, probably one inside PKCanvasView. Try:
  `canvas.gestureRecognizers?.forEach { if $0 !== lasso.pan { $0.require(toFail:) … } }` for
  PencilKit's own ones while the lasso is on, or watch raw touches like `StrokeWatcher` does.

Next:
- Lasso UI test picking nothing up (see above).
- Eraser and lasso for shapes; the Shapes tool and panel; snapping.

### Session 2, continued (owner said keep going)

- Lasso fixed (run 42997378616, seen in `ipad-light-4d-lasso`): it now follows its own touches with a
  `StrokeWatcher` (like hold-to-shape) instead of a `UIPanGestureRecognizer`, which PKCanvasView let
  begin but never began. 191 loop points, both strokes picked, frame and menu showing. A second
  finger cancels the loop (pinch/scroll).
- The UI test now reopens the notebook (`5b-reopened`). It showed two bugs:
  1. **Reloaded ink is a hairline** (~1 px) while live ink was ~4.5 pt for a 2.5 pt fineliner. So
     `InkStroke.pkStroke` point sizes don't render like PencilKit's live tool width. The test build
     now shows "ink tool W point P max M n N" for each new stroke (hint in `4-notebook`) to
     measure the relation. Then make live and reloaded match Android's width.
  2. The lasso's own drag was stored as an invisible ink stroke (PencilKit kept drawing in the
     lasso's clear ink). Strokes arriving while the lasso is the tool are now dropped in `sync`.
     PencilKit drawing during the lasso should also be truly off (`drawingGestureRecognizer`
     disabled evidently isn't enough on iOS 26).
- Shapes in the lasso and eraser (`Notebook/ShapeSelection.swift`): the lasso picks up shapes it
  touches (unlocked); move (carried in an overlay layer, page tiles redrawn once), copy, cut,
  duplicate, paste, recolour (keeps the shape's alpha), thickness, mirror and delete include them,
  and undo restores shapes with the drawing (`record(_:shapes:)` → `setShapes`, which saves only
  what changed). The eraser takes whole shapes it passes over (its own watcher; one undo step for
  the shapes). Arrange (front/back) is ink only: shapes are always under the writing here.
- Shapes tool (`Notebook/ShapeTool.swift`, `ShapesPanel.swift`, `TaliCore/ShapeKinds.swift` with
  `ShapeKindTests`): seen in run 43004155595 — the panel (`4e-shapes-panel`: 16 standard tiles and the
  7 civil-engineering symbols, Rectangle chosen in blue) and an ellipse dragged out
  (`4f-shape-drawn`), the toolbar button showing the ellipse. The engineering symbols are in the
  panel under "Civil Engineering" (Android has them in the Civil subject of More shapes; the
  subject packs aren't ported). No Style tab yet: shapes take the last pen's colour and size.
- Same run, reopened (`5b-reopened`): the lasso's drag is no longer saved. Reloaded ink was still
  a hairline, probably because a finger's stroke stores pressure 0 and was reloaded with force
  0.01. Pens without pressure now reload at force 1 (`InkStroke.force`). The test build shows
  "live … | loaded …" numbers in `5b-reopened` to confirm.
- The lasso's menu stayed up after switching tools: `clearSelection` from inside `updateUIView`
  changed SwiftUI state mid-update. It's now deferred.
- PDF and picture import (`Data/Imports.swift`, the + is now a system menu: Notebook / File;
  `KindBadge` on cards). Seen in run 43011336605: the menu (`2b-add-menu`), and a seeded two-slide
  PDF opening just for looking with Write (`5c-pdf`). On a tablet a PDF/picture opens for looking
  until its first Write (`writeOn`, as Android). Found there: the slide wasn't fitted to the screen
  (zoom 100%), and the page chip said 1 / 1. Both came from state changed during the canvas's first
  update (`reportUndo`, first fit), now deferred. Not seen yet.
- Ink width, measured (`5b-reopened` hint): a monoline tool of width 2.4 gives live points 4.40
  wide (1.83×); reloaded strokes use 2.4 exactly (Android's width), hence "thin after reopening". Now
  the tool gets size ÷ factor (`InkWidth`, 1.83 for monoline at first, learned per ink from strokes
  without pressure), so live and reloaded match Android. Not seen yet. Pressure inks (fountain,
  pencil, calligraphy) keep factor 1 until measured.
- Not done for PDFs yet: sharp pages at zoom (`SharpPdf`), the Adding… pill, Photo and Camera in
  the + menu, Save-as-draft PDFs from other apps.
- Run 43023666787: the page chip now says 1 / 2 for the two-slide PDF; tapping the zoom chip fits
  the slide (71%) and the slide text is crisp (pages drawn from the PDF itself as vectors,
  `SharpPage` in NoteCanvas.swift, in the tiled page layer; the JPEG stays as the fallback).
  The first fit on opening was still undone right after (100%); it's now fitted again 0.35 s later
  unless she has pinched (`fitWidth`, `zoomedByHand`). Live ink now measures ~2.2 pt for a 2.4 pen
  (was 4.5). Reloaded points of 2.4 still render ~1.2 pt: suspected PencilKit's `secondaryScale`
  left unset by the old point initialiser; now set to 1 (not yet seen).
- Reloaded ink matches live ink exactly (run 43039738075, `ipad-he` profiles identical): rebuilt
  points copy live points' size per pen size and `secondaryScale` (`InkWidth.pointStyle`, learned
  from each live stroke of an ink without pressure; monoline defaults 1.17 and 0.36).
- Added, not yet seen: Photo and Camera in the + menu (PhotosPicker up to 30; the system camera via
  `CameraPicker`, shown only where there's a camera; `NSCameraUsageDescription` in project.yml,
  English only for now, to be localised with an InfoPlist string catalog); opening where she left
  off (saved viewport restored, else the page's width, with the animated zoom PKCanvasView honours);
  typed text (`Notebook/TextBoxes.swift`, `TextRow` in TaliCore with a payload test): keyboard
  button, Android's placement, finger tap on a box to type in it, tool change or tap elsewhere
  finishes, undo, Android's text boxes drawn by the page layer.
- Not yet for text: lasso and eraser on text boxes, A−/A+ and the side dots, Android's two-step tap
  (pick up, then type).
- Remember to keep `RUNNING` fresh in long sessions (a stale time lets the next scheduled session in).
- Typed text, debugging in CI (runs 43056814643, 43062180296): the first box didn't take the
  keyboard ("neither element nor any descendant has keyboard focus", which also stopped the rest of
  the test run); fixed with a second `becomeFirstResponder` once it's on screen. Then the test's tap
  inside the box finished it (the canvas's text tap saw it): the tap recogniser now ignores touches
  on the box. And SwiftUI's keyboard avoidance pushed the whole canvas up: the canvas now
  `.ignoresSafeArea(.keyboard)` and scrolls the box below the toolbars itself. Being checked in
  run 43068434218.
- The page didn't fit on opening (iPhone at 100%, page far wider than the screen): the canvas
  refits whenever its size changes until she zooms by hand (`fittedSize`); min zoom 0.2.
- Phone toolbar: the tools fold into one button (`compactTools`, Android's `MainToolbarPhone`),
  dropping a bar of eraser, lasso, shapes, keyboard. The UI test opens it (`showTool`).
- CI now prints the failure lines of each screenshot test run (the element, the reason).

- **Deletes and bring-backs follow across devices** (10 Dec 2026, as Android's CLAUDE.md item 139): `setDeleted(_:_:at:)` and
  `deleteFolder` move a notebook's `updated` on, backups send notebooks in Recently deleted too (`CloudPlan.signature`
  includes `deleted`), `merge` takes them with their `deleted`. Folder deletes travel in the settings zip as
  `deleted-folders.json` (`Library.deletedFolderTimes`, `remember(goneFolders:)`); merging deletes those folders unless
  changed here since (`MergeResult.goneFolders`). Catch-up looks every 10 s while on screen (`Wait.look`).

- **The update after 2.0.1** (16 Dec 2026, as Android's CLAUDE.md items 145-149; version 2.0.2): the Functions subject and
  typed functions (`FunctionShape`, `MathInput`, `MathText` in TaliCore, `Notebook/FunctionCard.swift`), the Dimension line's
  new ends, the folder list (`Library/FolderPicker.swift`), both versions kept of a notebook changed on two devices
  (TaliCore `Conflicts.swift`), and two- and three-finger taps that a pinch never sets off (`FingersTapRecognizer`).
  `UITests/UpdateTests.swift` goes through them (`-conflict` makes a conflict on the seeded library).
