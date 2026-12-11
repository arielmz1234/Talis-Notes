# Tali's Notes for iPad and iPhone

The Apple version of Tali's Notes, a handwriting notes app, on the App Store; the Android app it follows is the rest of this repository.
History and notes: `PROGRESS.md`.

- `project.yml`: run `xcodegen generate` to make `TalisNotes.xcodeproj` (not in git).
- `Packages/TaliCore`: the logic without a screen; `swift test --package-path Packages/TaliCore`.
- `App/`: SwiftUI app. `UITests/`: screenshot tests.
- `tools/import_strings.py`: the string catalog from the Android app's strings.
- `tools/make_icon.py`: the app icon from the Android app's `tools/icon-source.png`.
- `scripts/local-shots.sh`: the screenshot test on a local simulator (see PROGRESS.md).
- CI (`../.github/workflows/ios.yml`, runs when `ios/` changes): every push runs the core tests and a build; TestFlight uploads, App Store screenshots and chosen UI tests run by hand. See `CLAUDE.md`.
