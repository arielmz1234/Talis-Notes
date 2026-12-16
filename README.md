<p align="center">
  <img src="site/logo-120.png" width="96" height="96" alt="Tali's Notes icon">
</p>

<h1 align="center">Tali's Notes</h1>

<p align="center">
  <b>Handwritten notes, made for the pen.</b><br>
  A free note-taking app for iPad, iPhone and Android, built for students.
</p>

<p align="center">
  <a href="https://apps.apple.com/app/id6845514054"><img alt="Download on the App Store" src="https://img.shields.io/badge/App_Store-iPad_%26_iPhone-0D96F6?style=for-the-badge&logo=apple&logoColor=white"></a>
  <a href="https://play.google.com/store/apps/details?id=com.tali.notes"><img alt="Get it on Google Play" src="https://img.shields.io/badge/Google_Play-Android-34A853?style=for-the-badge&logo=googleplay&logoColor=white"></a>
  <a href="https://talisnotes.github.io/"><img alt="Website" src="https://img.shields.io/badge/Website-talisnotes.github.io-7C5CFF?style=for-the-badge"></a>
</p>

<p align="center">
  Free forever · No ads · No account · Nothing tracked<br>
  English · Español · Français · Português · العربية · עברית
</p>

<p align="center"><img src="docs/readme/hero-ipad.jpg" alt="Writing beam calculations by hand on a grid page on iPad, with a drawn beam, supports and a distributed load" width="900"></p>

## What it is

Tali's Notes started as an app for one civil-engineering student writing with an S Pen, and grew into a full handwriting notes app for anyone who studies. It is built around how students actually take notes: lecture slides, problem sheets, sketches, diagrams and formulas.

<p align="center"><img src="docs/readme/iphone.jpg" alt="iPhone: the library, a notebook, iPad and iPhone in sync, and the backup options" width="900"></p>

## Highlights

**Writing that feels like paper.** Low-latency ink for Apple Pencil, the S Pen and other styluses (or a finger), with pressure. Fineliner, fountain pen, pencil, calligraphy and highlighter, dotted and dashed lines, three thicknesses per pen, your own colours, a laser pointer, and an eraser that rubs out exactly what it touches.

**Shapes that snap clean.** Draw a rough shape, hold the pen still, and it becomes a perfect one. Lines lock to tidy angles, shapes line up with each other as you move them, and every shape can be reshaped by its dots with live angles and lengths. Arrows written by hand can tidy themselves up too.

**Functions, drawn for you.** Pick x², sin, log and more, and pull a dot for more of the curve, or type your own on a maths keyboard and get it with its axes and title, with a scale if you like. Or take a picture of a function, written or printed, and it's read into the keyboard for you, on the device itself.

**Diagrams for eleven subjects.** Ready-made shapes for civil and mechanical engineering (supports, loads, trusses), electrical circuits, computer science, economics graphs, biology, business, law, psychology, design and more, most with joints you can drag.

**Your slides, your notes.** Open lecture PDFs and PowerPoint files and write right on them, sharp at any zoom. Export any notebook back to PDF, all of it or just the pages you pick, at the quality you choose.

**Organised.** Folders inside folders with colours, starred notebooks, search, A4 pages or an endless canvas, papers for every subject (lined, grid, dots, engineering, Cornell, isometric or your own), voice memos beside the page, typed text, pictures and photos.

**Fast to edit.** Lasso to move, resize, turn, recolour, mirror, copy or lock. Scribble over something to delete it. Hold a finger on a shape to pick it up. Two-finger undo, three-finger redo.

**Yours to style.** Light and dark, five colour families, and a Cloudy or Minimal look (plus Glass on iPad and iPhone).

<p align="center"><img src="docs/readme/ipad-pdf-diagrams.jpg" alt="iPad: writing on lecture slides, and an RC circuit drawn with circuit symbols" width="900"></p>
<p align="center"><img src="docs/readme/ipad-dark-shapes.jpg" alt="iPad: the library in dark mode, and the shapes panel" width="900"></p>

## How backups and sync work

Notebooks are saved on the device first, and the app works fully offline. Backups are optional and go only where you choose:

| | What it does | Where it's available |
| --- | --- | --- |
| **iCloud** | Backs up into your own private iCloud, under your Apple Account. | iPad and iPhone |
| **Google Drive** | One file per notebook in a "Tali's Notes" folder in your own Drive. The app can only see the files it made there. | iPad, iPhone and Android |
| **Back up by itself** | Keeps one backup file of your choice up to date (Drive, OneDrive, Dropbox or the device). | Android |
| **Backup file** | One file with everything, saved wherever you like. Restoring merges; it never deletes anything. | iPad, iPhone and Android |

With iCloud or Google Drive switched on, the app keeps your devices in step:

- **A backup goes up by itself** a moment after you leave a notebook or the app, and a few seconds after a change in the library. Only notebooks that changed are sent.
- **Other devices catch up on their own.** While the app is open it looks for news every 10 seconds, and as soon as it's opened. A notebook you have open is never changed under your pen; it updates when you go back to the library.
- **The newest change wins**, for notebooks and for folders (names, colours, order and which folder they're in).
- **Nothing is overwritten.** A notebook changed on two devices before they saw each other keeps both versions: the other one is added beside it as "Name (conflict)", and the app says so.
- **Deleting follows you safely.** A notebook deleted on one device goes to *Recently deleted* on the others, where it can be brought back for 30 days, and bringing it back brings it back everywhere. Erasing for good only ever happens on the device where you do it.
- **You're told what changed**, for example *"Up to date with Google Drive: 2 updated, 1 deleted"*, and things deleted elsewhere fade away in the library.
- **A new device restores everything in one tap** from its welcome screen.

## Privacy

There are no ads, no analytics and no account. Everything you write stays on your device, and backups go straight from your device to your own iCloud or Google Drive; they never pass through us. The full details are in the [privacy policy](https://talisnotes.github.io/privacy.html).

<p align="center"><img src="docs/readme/free-students.jpg" alt="Free, and it stays free; made for students" width="900"></p>

---

## For developers

### Two apps in one repository

| Folder | App | Notes |
| --- | --- | --- |
| repo root (`app/`, Gradle) | **Android**: Kotlin, Jetpack Compose, androidx.ink. The reference app: the other one follows its behaviour and numbers. | This README, [CLAUDE.md](CLAUDE.md), [BACKUP_SETUP.md](BACKUP_SETUP.md) |
| [`ios/`](ios/) | **iPad and iPhone**: Swift, SwiftUI, PencilKit, CloudKit | [ios/README.md](ios/README.md), [ios/CLAUDE.md](ios/CLAUDE.md), `ios/PROGRESS.md` |

<p align="center"><img src="docs/readme/android-tablet.jpg" alt="Android tablet: the library, and a tablet and phone in sync" width="900"></p>

- Change one app at a time, each in its own commit; start the message with `iOS:` when a change is for the iPad and iPhone app and that isn't obvious.
- **CI** is only for the iPad and iPhone app (`.github/workflows/ios.yml`, workflow *iOS*), and runs only when something in `ios/` changes. Every push runs the core tests and a build. A new version goes to TestFlight by hand (`gh workflow run iOS --ref master -f testflight=true`), is tried there, and is then sent to the App Store together with the Android update. App Store screenshots and chosen UI tests also run by hand.
- **Android** is built and tested locally (below) and released to Google Play as an app bundle.
- Shared sources: `ios/tools/` reads the Android app's strings, palettes and icon (`tools/icon-source.png`) from the repo root. Store pictures are made by `tools/store_frames.py`.

### Every feature, in detail

<details>
<summary>The full list (written for the Android app, the reference; the iPad and iPhone app matches it)</summary>

**Writing**
- Five pen types: fineliner, fountain pen, pencil, calligraphy and highlighter. She can keep up to 8 pens, and her saved colours are shared by all of them. Changing a pen's type keeps its thickness; thickness shows as a whole number, with − and + buttons that step by one (hold to repeat).
- The highlighter draws straight lines by default (level or upright when within 4°), or freehand; its tip can be round or square. Both are set in its pen settings.
- **Laser:** a pointer in the toolbar that leaves a glowing red trail; it stays lit while she keeps pointing (several strokes too) and fades about a second after she stops. Nothing is saved.
- **Line styles:** any pen (not the highlighter) can draw Solid, Dotted, Long dash, Short dash, Dot and dash or Mixed dash, chosen in the pen settings. The pattern draws live under the pen, and shapes drawn with that pen use it too (arrow barbs stay solid).
- **Quick colours:** the first few of her saved colours sit beside the pens (how many, 0-6, is set under the colours in the pen settings, for every notebook). Hold a colour in the pen settings and drag it to change the order.
- Low-latency inking (androidx.ink), with pressure.
- The S Pen side button erases while held.
- **Hold to perfect:** pause at the end of a stroke and it snaps into a clean shape: a line (locking onto 45° steps when within 3°), arrow, circle, ellipse, triangle, rectangle, polygon or star. Keep moving without lifting to resize it (a line follows the pen tip).
- **My shapes:** lasso any drawing and tap *Save as shape*. Holding the pen at the end of a similar one-stroke drawing then snaps to it. Matching uses a point-cloud recognizer, `geometry/ShapeMatcher.kt`.
- Engineering shapes: pin, roller and fixed supports, point and distributed loads, moment and dimension lines. A dimension line is a line like the others (end dots, angle snapping, its length shown), with a bar and a slash at each end that keep their size. A distributed load's end dots lengthen it (arrows are added or taken away to keep their spacing) and its middle dot sets the arrows' length.
- **Tables:** draw one like any shape, tap or pull a + for more columns and rows, drag the dots to move its lines, and colour a cell with the Fill tool.
- **Shapes tool style:** the Shapes panel has two tabs, *Choose* (the shapes) and *Style*: the tool's own outline colour, thickness, opacity, line style, fill and fill opacity, apart from the pen she writes with.
- **Snapping:** shapes, pictures and text in view lock onto each other when moved, resized or drawn close: a line's end onto another line or corner (keeping its angle) holds firmly, with a small cross; edges and middles lining up hold more softly, with dashed guides. Pull something out of a lock and that lock lets go until you move well away, so things can sit close without touching. Handwriting picked up with the lasso lines up its middle with shapes; nothing snaps to handwriting (*Snap to other shapes* in the Style tab).
- Small shapes get smaller dots (none when tiny), and the middle of a shape always moves it. A selection has a resize chip at its bottom-right and a move chip at its bottom-left (handy for shapes that are mostly lines and dots). A tap with the Shapes tool draws nothing; slide to draw.
- Tap a shape (with a finger, or any tap with the Shapes tool; a pen tap only writes) to get its dots and its menu; drag them with either, and the shape changes live. Dragging a line's end stretches it without changing its thickness, and shows the angle and printed length beside the line (not under the pen). Dragging a shape's corner dot resizes it from the opposite side and keeps its shape (rectangles stay rectangles, circles stay circles).
- **Triangle:** one triangle whose corners each move on their own; a dragged corner moves a degree at a time and locks on to right angles, isosceles and the usual angles (30°, 45°, 60°… and lightly every 5°), showing each angle.
- A shape stays selected right after it's drawn or adjusted, so it can be changed straight away (the pen still writes inside it).
- **Part circle:** a closed slice of a circle, drawn from the centre outwards (the curve faces the way you drag). It starts as a half; its end dots make it any percent (snapping to quarters and 5% steps) and show "% · °" at the centre. Arc ends can be dragged round either way; going past a full turn starts again from nothing (361° is 1°), and the arc shows its angle.

- Every one-of-many choice (segmented switches, tools, pen types, colours, papers, the library sidebar) has one highlight that glides and stretches to the new choice.

**Typing**
- The keyboard button in the toolbar starts a text block where the next line would go on a normal page: at the left margin, below what's already written (near the top of an empty page). A small bar above it sets the size and colour, deletes it, or finishes; tapping elsewhere or Back also finishes.
- Tap typed text to select it, then move it, resize it from the corner (the text grows with it), recolour it, or tap *Edit text* to type in it again. It exports to PDF as real, sharp text.

**Editing**
- The eraser can remove whole strokes or erase precisely. Filters choose which pen types the eraser and the lasso affect. On a fill, the stroke eraser takes the whole colour and the precise eraser rubs out just the part it passes over.
- **Fill:** tap inside a shape to fill it with colour, or inside an area you drew around to fill it behind your writing (small gaps in the outline are bridged). It has its own colour, opacity, and "None" to take a fill away.
- The lasso picks up anything it touches (circling the tip of a line takes the whole line). Pictures and writing can be brought to the front or sent to the back.
- **Screenshot lasso** (a switch in the lasso panel): draw around anything and the rectangle around it becomes a picture to save to the gallery, share or copy (Copy also lets you hold on a page to paste it there).
- The lasso (or *Free form*, which picks whatever the pen traces over) can move, resize and rotate a selection (with live angle and 15° steps). Its menu shows Copy, Cut, Duplicate and Delete; ⋯ adds more buttons in the same row: colour and thickness (each opens its own drop-down; thickness also has the line style), to front, to back, mirror left–right or upside down, lock, edit text, save as shape.
- **Paste:** after copying or cutting, hold the pen or a finger still on the page and tap *Paste*; it lands where you held, in this notebook or any other.
- A fill and the outline it was made in act as one item (move, copy, mirror, lock); only the eraser treats them apart.
- **Lock:** the selection menu's lock keeps things in place; the lasso, taps and the eraser leave them alone. Hold a locked item with a finger to unlock it, or use *Unlock all* in the ⋯ menu.
- Deleting a page asks first.
- Undo and redo work with the buttons, or with *Smart undo and redo* (⋯ menu): a two-finger tap undoes, a three-finger tap redoes.
- The eye button in the top-right corner hides the toolbars, leaving the page and a small frosted button to bring them back. A puff of mist plays where the bars were; when a notebook opens, the bars just slide in.
- *Full screen* (⋯ menu) hides Android's status and navigation bars in every notebook; swipe from the edge to see them for a moment.
- Scrolling glides on after a flick.

**Pages and paper**
- New notebooks are A4 pages, one under the other, each with its number in the corner. To add one, pull up from the end of the last page: a small sign says "Drag for a new page", then "Release to add a page"; letting go early springs back. A fast scroll just stops at the end.
- *Pages* (⋯ menu, or tap the page number) opens an overview of every page. Tapping a page lifts it up large, with *Delete page* (undo brings the writing back) and *Go to page*; the last tile adds a page.
- *Endless canvas* in the ⋯ menu switches a notebook between A4 pages and one endless page.
- New notebooks pick their paper, A4 pages or endless canvas, portrait or landscape pages, dark paper and cover colour up front.
- Paper styles: blank, dots, grid, lines, engineering (2 mm / 10 mm), isometric, Cornell notes and ruled exercise-book pages, in quiet grey on white. *Line thickness* under the papers (Thin, Standard, Bold, Bolder) makes every paper's lines, grid and dots thinner or bolder (PDF export too). The paper menu shows Blank, Lines and Grid, with *More* for the rest and *Your own*.
- *Your own* paper: design a pattern (lines, grid or dots, spacing, line and paper colours, an exercise-book margin line, and how strongly the lines show), or use a picture such as a planner page, which fills each A4 page (with its own opacity). Her papers are saved in settings and offered in every notebook (hold one to remove it).
- *Dark paper* (⋯ menu, per notebook) shows a black page. Ink colours flip to light versions on screen, but the real colours are kept, so switching back restores them. It's separate from the tablet's dark mode, which only changes the toolbars to soft lilac.
- Pictures can come from the gallery or the camera.
- The library's + adds a notebook, a file (PDFs and pictures), a photo from the app's own camera (crop with corners and a magnifier, straightened, with Document, Grey and B&W looks) or photos from the gallery. A PDF or picture becomes an item of its own, shown in the library as what it is (a badge and a folded corner instead of a notebook spine), and opens just for looking, with a Write button that brings the toolbars to write on it.
- PDF import renders lecture slides as pages to write on, with a page chip to jump between them. In a paged notebook each slide gets an A4 page of its own.
- On an endless canvas, optional A4 page guides show where pages will break.
- PDF export offers three layouts: the notebook's pages (or A4 pages cut from an endless canvas), one long page, or the imported PDF's own pages. The dialog offers *Best* (pictures at full resolution), *Balanced* (150 dpi), *Light* (75 dpi) or *One long page*, and shows the real file size of the choice: the PDF is made in the background and that same file is shared or saved. Writing always stays sharp lines.

**Library**
- Folders, folders inside folders (a tree in the sidebar, folder tiles and a path back up in the main area), each with its own colour (chosen when it's made; the selected folder's highlight takes that colour), search, cover colours, and a *Recently deleted* area that keeps notebooks for 30 days. New folders arrive, and deleted notebooks, folders and pages go, on a puff of mist that dissipates. Tapping a cloud in the sky bursts it into the same mist; it forms again a few seconds later.
- Backups: *Back up by itself* into one file she picks once (her Google Drive, OneDrive, Dropbox or the tablet), kept up to date in the background; a backup file with merge-restore; Android's own backup; and optional Google Drive backup. See [BACKUP_SETUP.md](BACKUP_SETUP.md).
- From other apps: a PDF or pictures opened with or shared to Tali's Notes open as an item of their own (pages shaped like the PDF or picture) just for looking, with a Save button to keep it and write on it in the folder you choose; her backup file opened with the app offers to restore; pictures, PDFs and text dragged over from an app side by side land where they're dropped.

**More**
- **Scribble to delete** (eraser panel): scrub over writing with the pen to delete it.
- **Circle to select** (per pen): draw a loop round something, then press and hold on the loop to pick it up.
- **Auto arrow** (Shapes panel): an arrow written by hand becomes a clean arrow shape when the pen lifts.
- **Voice memos:** record from the toolbar; memos sit beside the page and play back with a sound wave.
- **Crop pictures** in place, **a box around a selection**, curves with add dots, starred pens cycled with the S Pen button, quick open of recent notebooks, starred notebooks.
- **Settings:** light or dark, Cloudy or Minimal style, five colour families (Lilac, Sky, Sage, Peach, Orange), and six languages (English, Spanish, French, Portuguese, Arabic, Hebrew; the library mirrors in Arabic and Hebrew, notebooks don't).
- A first-run tour and *Tips and tricks* in Settings explain the hidden features.
- Phones get their own layout (library drawer, a smaller toolbar) and open items just for looking until *Write* is tapped.

</details>

### Building

Requirements:
- JDK 17 (Android Studio's bundled one works).
- Android SDK platform 37 and build-tools; `local.properties` with `sdk.dir=`.

```
./gradlew assembleDebug      # debug build
./gradlew installPreview     # release-optimised, debug-signed: for trying changes on a device
./gradlew bundleRelease      # Play Store bundle, signed with keystore/ (run it on its own; see CLAUDE.md)
./gradlew testDebugUnitTest  # geometry, shapes, lasso, fill, storage and Robolectric UI/animation tests
./gradlew connectedDebugAndroidTest   # touch tests on a device or emulator
```

### Code map (Android)

| Folder | What's there |
| --- | --- |
| `canvas/` | `NoteCanvasView` (input, tools, selection, fill), `TileCache` (GPU display-list tiles, kept as pictures when zoomed out), `Camera`, `Document` (items and undo), `PaperRenderer`, `ItemRenderer`, `Pages` (portrait/landscape A4 layout), `AreaFill` (flood fill of hand-drawn areas) |
| `ink/` | Brushes and helpers that build strokes from geometry; `PackedMeshFix` corrects Ink 1.0.0's finished-stroke shader (strokes torn or cut off on some tablets' chips) |
| `geometry/` | Points and affine maths, `ShapeRecognizer` (hold-to-shape), `ShapeMatcher` (her own shapes), `Lasso` (what a loop touches), `Snap` (shapes locking onto each other) |
| `model/` | Canvas items, shape geometry, the subject shapes (`ShapePacks`), functions (`FunctionShape`, with `MathInput` and `MathText` for typed ones) and `CustomShape` |
| `data/` | Plain SQLite (`NotesDb`), `NotesRepository` (single writer thread, trash, merge-restore, PDF import), `ImageStore` (lazy, memory-capped pictures), `Conflicts` (keeping both versions of a notebook changed on two devices), settings |
| `backup/` | `BackupArchive` (the .zip), `AutoBackup` (into a file she picked, WorkManager) and `DriveBackup` (one file per notebook in the user's Drive, REST and WorkManager), `RestoreFiles` (restoring many files or a folder) |
| `export/` | PDF export and thumbnails |
| `audio/` | `VoiceRecorder` for voice memos |
| `theme/` | Colours, colour families (`Palettes.kt`), fonts per language |
| `reader/` | Reading a function in a photo, on the device: `FunctionNet` (a small network that finds the symbols) and `FunctionReader` (puts them together). How it was trained, and the handwriting sets it learned from ([HASYv2](https://zenodo.org/record/259444), ODbL, and EMNIST, NIST): [`tools/function-reader/`](tools/function-reader/README.md) |
| `camera/` | `PageImage` (straightening and the Document, Grey and B&W looks) and `Quad` (crop corners), for the camera screen in `ui/camera/` |
| `ui/` | Compose screens: library, notebook, panels, dialogs, and the cloud components (`Clouds.kt` with bursting sky clouds, `CloudSurface.kt`, `CloudPuff.kt` for the mist things come and go on, `SlidingSelection.kt` for the gliding highlight) |
