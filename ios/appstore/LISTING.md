# App Store: everything to paste in

The Apple twin of `play/README.md`. Paste each field into App Store Connect › the app.
Screenshots are in `appstore/screenshots/` (see the end).

---

## App Information (left menu › General › App Information)

| Field | Value |
| --- | --- |
| Name (30 max) | Tali's Notes: Note-Taking App |
| Subtitle (30 max) | Handwritten notes for students |
| Bundle ID | com.tali.notes.app |
| Primary language | English (U.S.) |
| Category | Productivity · secondary: Education |
| Content rights | No, it does not contain, show, or access third-party content |
| Age rating | Answer **None / No** to every question → **4+** |

If the name is taken, try "Tali's Notes – Handwriting" or "Tali's Notes for Students".

---

## Pricing and Availability

- Price: **Free** (USD 0)
- Availability: all countries and regions
- Apple Silicon Macs: untick *Make this app available* (it's made for touch and pencil; untested on Mac)
- Apple Vision Pro: untick

---

## App Privacy (left menu › Trust & Safety › App Privacy)

- Privacy Policy URL: `https://talisnotes.github.io/privacy.html` (covers iPad and iPhone since 9 Dec 2026)
- *Get Started* › "Do you or your third-party partners collect data from this app?" → **No, we do not
  collect data from this app**.
  Why this is accurate: notes, pictures, recordings and settings stay on the device; a Google Drive
  backup goes from the device to the user's own Drive under their own Google account, never to us;
  an iCloud backup goes to the user's own private iCloud under their Apple Account, which we can't read;
  crash reports leave only as an email the user sees and sends. Apple's definition of "collect" is
  data sent off the device to the developer or partners in a way they can access.
- Then *Publish*.

---

## Version page (1.0, left menu › iOS App › 1.0 Prepare for Submission)

**Promotional text** (170 max, can be changed any time without review)
> Write on lecture slides, snap perfect shapes with a hold, and keep every subject in its own folder. Free, no ads, no account.

**Description** (4000 max)
> Tali's Notes is a handwriting notes app made for iPad and Apple Pencil, and it works on iPhone too. It started as an app for a civil engineering student, so it's built around how students really take notes: lecture slides, problem sheets, sketches and formulas.
>
> WRITE NATURALLY
> • Smooth, low-latency ink with Apple Pencil, or your finger
> • Fountain pen, ballpoint, pencil, marker and highlighter, with your own colours and three thicknesses per pen
> • Dotted and dashed lines, a laser pointer, and an eraser that rubs out just what you touch
> • Scribble over something to delete it
> • Pages one under another, or an endless canvas
>
> PERFECT SHAPES
> • Draw a shape, hold the pencil still, and it snaps clean: lines, circles, rectangles, triangles, arrows, curves
> • Shapes for your subject: supports, loads and trusses for engineering, circuits, graphs, diagrams and more
> • Shapes line up with each other as you move them
>
> PDFS, SLIDES AND PICTURES
> • Open lecture slides (PDF and PowerPoint) and write right on them
> • Add photos from the camera or your library
> • Export any notebook as a PDF
>
> ORGANISED
> • Folders inside folders, coloured covers, papers for every subject (lined, grid, dots, engineering, Cornell…)
> • Lasso to move, resize, copy and recolour; lock things in place
> • Voice memos beside the page, typed text, page overview with drag to reorder
> • Five colour themes, light and dark
>
> SAFE
> • Everything stays on your device. Back up automatically to your own iCloud or Google Drive, or to a file you choose, and restore on a new device
> • No ads, no account, no tracking
>
> In English, Hebrew, Arabic, Spanish, French and Portuguese.

**Keywords** (100 max, commas, no spaces after commas; the name and subtitle already count)
> notes,handwriting,pencil,notebook,pdf,annotate,study,student,lecture,engineering,shapes,planner

**Support URL:** `https://talisnotes.github.io/`
**Marketing URL:** `https://talisnotes.github.io/`
**Copyright:** `2026 <your legal name as enrolled>`
**Version:** 1.0.0 (comes from the build)

**Build:** *Add Build* › pick the one CI uploaded (TestFlight › wait until it says *Ready to Submit*).
Export compliance is already answered in the app (no non-exempt encryption), so it won't ask.

**App Review Information**
- Sign-in required: **No**
- Contact: your name, phone and email (Apple only)
- Notes:
  > No account is needed. To try the main features: tap + › Notebook › Create, then write with Apple Pencil or a finger. Draw a rough rectangle and hold still at the end to snap it into a shape. Backups (Settings › Backups) are optional: iCloud keeps them in the user's own private iCloud, Google Drive in the user's own Google account.

**Version release:** *Automatically release this version* (or *Manually*, if you want to pick the day).

---

## Screenshots

App Store Connect › the version page › *Previews and Screenshots*. Apple scales them down for smaller
devices, so only two sizes are needed:

| Device size in App Store Connect | Files | Pixels |
| --- | --- | --- |
| iPad 13" | `screenshots/ipad-13/*.png` | 2064 × 2752 (portrait) or 2752 × 2064 |
| iPhone 6.9" | `screenshots/iphone-6.9/*.png` | 1320 × 2868 or 2868 × 1320 |

Drag them in in the numbered order (the first three show in search results). Up to 10 per size.
