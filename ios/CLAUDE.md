# Tali's Notes for iPad and iPhone: notes for Claude

This folder is the Apple version of Tali's Notes (Swift, SwiftUI, PencilKit). The Android app it
follows is the rest of this repository (the repo root, `../`). Read [`../CLAUDE.md`](../CLAUDE.md)
first: its top section says how the two apps share the repo, and its owner's preferences apply here
too.

## Ground rules

- **Work only in `ios/`** unless the owner asks you to change the Android app as well. Read the
  Android code as much as you like (it's the reference for behaviour and numbers): it's right here,
  at `../app/src/main/java/com/tali/notes/`.
- **Never change what a basic tap, hold or touch does without the owner asking.**
- Keep [`PROGRESS.md`](PROGRESS.md) up to date: a dated entry at the top for each piece of work
  (what changed, how it was checked, what wasn't). [`PLAN.md`](PLAN.md) has the milestones,
  `BRIEF.md` the original brief, `OWNER_TODO.md` what only the owner can do (both kept on the
  owner's PC, not in git; carry on without them if they're missing).

## Building and testing

- **On a Mac:** `brew install xcodegen && xcodegen generate` (makes `TalisNotes.xcodeproj`, never
  hand-edited, not in git), `swift test --package-path Packages/TaliCore` for the core tests, then
  run on a simulator or a USB iPad from Xcode. See the top of `PROGRESS.md`.
- **On Windows** there is no Swift: every compile and test happens in CI. Push, then read the run.
  Without the GitHub CLI, the run's status can be read from the public API (unauthenticated, 60
  requests an hour: poll every few minutes, not every few seconds), e.g.
  `https://api.github.com/repos/arielmz1234/Talis-Notes/actions/runs?branch=<branch>&per_page=3`.
  Downloads (screenshots) need a sign-in: give the owner the artifact's link.
- **CI** is `../.github/workflows/ios.yml`, workflow *iOS*. It runs only when `ios/` changes.
  - **Every push** to `master` and every pull request (about 6 min): core tests and a build of the
    app. Nothing else, no `.ipa` (the owner installs from TestFlight now, 11 Dec 2026).
  - **A new version** goes out by hand: `gh workflow run iOS --ref master -f testflight=true`. It
    runs the core tests, signs with the saved certificate (secrets `CI_SIGNING_P12` and
    `CI_SIGNING_PASSWORD`, an Apple Development certificate made once with the API key; its key is
    also in `../keystore/ci-signing/`; **it runs out on 11 Dec 2027**: make a new one the same way
    then) and uploads. Build number = run number. The owner tries it in TestFlight, then it's
    sent to the App Store together.
  - **By hand when needed:** App Store screenshots (`-f store_shots=true`) and chosen UI tests
    (`-f tests=SelectingTests/testX,PenTests`). A failing UI test doesn't fail its job: search the
    job's log for `failed`. Core tests and compile errors do fail the run.
  - The full six-job UI suite and the unsigned `.ipa` were removed on 11 Dec 2026 (the owner: only
    what's used, nothing that makes runs longer). The UI test files are still there for `tests`.
- `tools/import_strings.py`, `tools/import_palettes.py` and `tools/make_icon.py` read the Android
  app's strings, palettes and icon straight from `../` by default.
