# Things only you can do

## 0. Now on a Mac (11 Nov 2026)

See the top of PROGRESS.md for building and testing locally. The scheduled task on the Windows PC
("talis-notes-ios-port") still runs every few hours until 17 Nov; turn it off there (or in Claude's
scheduled tasks) so it doesn't push to `main` while you work on the Mac.

Nothing here is blocking the work right now. Each item says when it starts to matter.

## 1. Try it on an iPad by sideloading (when you want to, from Windows)

Every green CI run makes an unsigned app file.

1. Open https://github.com/arielmz1234/Talis-Notes/actions/workflows/ios.yml, click the newest green run, and download
   **TalisNotes-unsigned-ipa** at the bottom (a zip holding `TalisNotes-unsigned.ipa`; unzip it).
2. Install **Sideloadly** (sideloadly.io) on the PC, and iTunes from Apple's site (not the Microsoft Store version) so Windows sees the iPad.
3. Plug in the iPad, trust the computer on the iPad, open Sideloadly, drop the `.ipa` in, enter your
   Apple ID, press Start. Sideloadly signs it with your free Apple ID.
4. On the iPad: Settings › General › VPN & Device Management › your Apple ID › Trust.
   On iPadOS 16 or later also turn on Settings › Privacy & Security › Developer Mode (the iPad restarts).
5. A free Apple ID's signature lasts 7 days: after that, run Sideloadly again (your notes stay).

With a free Apple ID, iCloud can't be switched on. The app will say so in Backups, and Google Drive and backup files still work.

## 2. Now (9 Dec 2026): Apple Developer account, TestFlight, then the App Store

The plan: the first App Store version goes out without iCloud; iCloud comes a few days later as an
update. The iCloud parts below are set up now so the update needs no more account work.

**A. Enrol** ($99 a year, approval usually within 48 hours)
1. Easiest: the **Apple Developer** app on the iPhone or iPad › sign in › *Enroll Now* (it scans your
   ID and pays through the App Store). Or on the web: developer.apple.com/programs/enroll.
2. Enrol as an **Individual** (your legal name shows as the seller). The Apple ID needs two-factor
   authentication on.

**B. Once approved** (developer.apple.com › Account)
1. *Membership details*: copy the **Team ID** (10 characters).
2. *Certificates, Identifiers & Profiles* › *Identifiers* › filter (top right) **iCloud Containers** ›
   **+** › description "Tali's Notes", identifier `iCloud.com.tali.notes`.
3. *Identifiers* › filter **App IDs** › **+** › App IDs › App › description "Tali's Notes", Explicit
   bundle ID `com.tali.notes.app` (`com.tali.notes` is taken on Apple's side, found 10 Dec 2026; description without an apostrophe, "Talis Notes"). Under Capabilities tick **iCloud** (*Include CloudKit support*), save,
   then open it again › iCloud › *Edit* › tick `iCloud.com.tali.notes` › save.

**C. App Store Connect** (appstoreconnect.apple.com)
1. *Apps* › **+** › *New App*: iOS, name "Tali's Notes: Note-Taking App" (or another if taken),
   primary language English (U.S.), bundle ID `com.tali.notes.app`, SKU `talisnotes`, Full Access.
2. *Users and Access* › *Integrations* › *App Store Connect API* › *Team Keys* › **+**: name "GitHub CI",
   access **Admin** (CI needs it to make its own signing certificate and profiles). Copy the
   **Issuer ID** (above the list) and the **Key ID**, and **Download** the `.p8` file (only once!).
   Keep the .p8 somewhere safe, like the Android keystore; never in git or chat.

**D. GitHub secrets** (github.com/arielmz1234/Talis-Notes › Settings › Secrets and variables ›
Actions › *New repository secret*), four of them:
- `APPLE_TEAM_ID`: the Team ID
- `ASC_ISSUER_ID`: the Issuer ID
- `ASC_KEY_ID`: the Key ID
- `ASC_KEY_P8`: open the .p8 in Notepad and paste its whole text, BEGIN and END lines included

**E. Upload a build**: Actions › iOS › *Run workflow* › tick **testflight** › Run. About 15 min, then
Apple processes it for 5-30 min and it shows in App Store Connect › TestFlight. Tell Claude if the
job fails: the first run may need a fix. Then in TestFlight: *Internal Testing* › **+** group › add
yourself (and Tali, as a user in *Users and Access*), and install with the TestFlight app.

**F. Before sending it for review**: every field to paste (name, description, keywords, privacy
answers, review notes) is in [`appstore/LISTING.md`](appstore/LISTING.md), screenshots in
`appstore/screenshots/`. In short (App Store Connect › the app):
- *App Privacy*: privacy policy URL https://talisnotes.github.io/privacy.html (updated for iPad and iPhone on 9 Dec); data collection: **No,
  we do not collect data** (notes stay on the device; backups go only to the user's own Google Drive).
- *App Information*: category Productivity (second: Education); age rating questionnaire (all "No" → 4+).
- *Pricing and Availability*: Free, all countries.
- The version page: screenshots (13-inch iPad and 6.9-inch iPhone; Claude can make them from the CI
  screenshot runs), description, keywords, support URL (https://talisnotes.github.io), the build from
  TestFlight, then *Add for Review* › *Submit*.

**G. After the App Store launch**: update every place that says the app is Android-only (the
website's hero, description, About and badges, the Play text, README, and anywhere outside the repo
you've written about it). Claude will remind you and can do the website.

## 3. Done (7 Dec 2026): Google Drive on iPhone and iPad

The iOS OAuth client "iPad and iPhone" is made in the Google Cloud project (its bundle id must be `com.tali.notes.app` since 10 Dec 2026; it was `com.tali.notes`)
and its client ID is in the app (`GoogleAuth.swift`). Nothing else to do. To try it: Backups ›
Google Drive › Back up automatically, and sign in.

