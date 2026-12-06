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

## 2. Later: Apple Developer account ($99/year), when you want TestFlight or the App Store

Not needed yet. When you have it, I'll need: the Team ID, an App Store Connect API key (Issuer ID,
Key ID, the .p8 file) added as GitHub secrets, the bundle id `com.tali.notes` registered, and an
iCloud container `iCloud.com.tali.notes`. I'll write the exact steps when we get there.

## 3. Done (7 Dec 2026): Google Drive on iPhone and iPad

The iOS OAuth client "iPad and iPhone" is made in the Google Cloud project (bundle id `com.tali.notes`)
and its client ID is in the app (`GoogleAuth.swift`). Nothing else to do. To try it: Backups ›
Google Drive › Back up automatically, and sign in.

