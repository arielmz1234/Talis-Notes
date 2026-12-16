import SwiftUI
import TaliCore

@main
struct TalisNotesApp: App {
  @State private var library = Library.open()

  init() {
    CrashLog.shared.install()
    SlideFonts.setUp()
    ConflictNames.useAppLanguage()
    ShapeSettings.starFunctionsOnce()
    // Glass is the look on iPad and iPhone (the owner, 6 Dec 2026): once, a device that had picked
    // Cloudy or Minimal before is put on Glass; what she picks in Settings after that stays.
    let d = UserDefaults.standard
    if !d.bool(forKey: "glassByDefault") {
      d.set(true, forKey: GlassLook.key)
      d.set(false, forKey: "minimal")
      d.set(true, forKey: "glassByDefault")
    }
  }

  var body: some Scene {
    WindowGroup {
      RootView()
        .background(KeyboardDismiss().frame(width: 0, height: 0))
        .environment(library)
        .taliTheme()
    }
  }
}

/// Light, Dark or System default, set on the app's windows themselves the moment it changes: through
/// `preferredColorScheme`, or watched from the `App` (which iOS doesn't run again for a setting
/// changed while it's open), a change showed only after leaving the app and coming back (the owner,
/// 1 Dec 2026). Unspecified follows the device live, so System default turns with it.
@MainActor
enum Appearance {
  static func style(_ mode: String) -> UIUserInterfaceStyle {
    let args = ProcessInfo.processInfo.arguments
    if args.contains("-dark") { return .dark }
    if args.contains("-light") { return .light }
    switch mode {
    case "DARK": return .dark
    case "SYSTEM": return .unspecified
    // The app starts in Light, as on Android.
    default: return .light
    }
  }

  static func apply(_ mode: String) {
    let s = style(mode)
    for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
      for w in scene.windows where w.overrideUserInterfaceStyle != s { w.overrideUserInterfaceStyle = s }
    }
  }
}

/// A still picture of the whole window laid over it, fading away: what was on screen dissolves into
/// what's now under it, with nothing in between showing (Android's `ThemeFade` does the same).
@MainActor
enum ScreenFade {
  static func cover(wait: Double = 0.08, duration: Double = 0.26) {
    let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
    guard let w = windows.first, let shot = w.snapshotView(afterScreenUpdates: false) else { return }
    shot.frame = w.bounds
    shot.isUserInteractionEnabled = false
    w.addSubview(shot)
    // A moment for the new page to draw under it first.
    UIView.animate(withDuration: duration, delay: wait, options: [.curveEaseInOut, .allowUserInteraction]) {
      shot.alpha = 0
    } completion: { _ in shot.removeFromSuperview() }
  }
}

struct RootView: View {
  @Environment(Library.self) private var lib
  @AppStorage("themeMode") private var themeMode = "LIGHT"
  @State private var open: NotebookMeta?
  @State private var incoming = Incoming()
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    ZStack {
      LibraryView { n in
        withAnimation(.easeInOut(duration: 0.42)) { open = n }
        // Recorded once the notebook covers the library: recorded at the tap, the Recent list
        // reordered itself in front of her as the notebook faded in (the owner, 2 Dec 2026).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { lib.noteOpened(n.id) }
      }
      // Keyed by id: another notebook from Quick open is a new view, not this one refilled.
      ForEach([open].compactMap { $0 }, id: \.id) { n in
        // A notebook never mirrors in Hebrew or Arabic: only its words change.
        NotebookView(
          notebook: n,
          onBack: {
            // Back on the shelf, the notebook shows its new paper, name and edit time: read again
            // while the notebook still covers the library, so the list is in its new order before
            // it shows, then once more after the canvas has saved its last changes as it closes.
            lib.reload()
            withAnimation(.easeInOut(duration: 0.42)) { open = nil }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { withAnimation(.easeInOut(duration: 0.3)) { lib.reload() } }
          },
          onSwitch: { next in
            guard next.id != open?.id else { return }
            lib.noteOpened(next.id)
            // A picture of the notebook being left covers the screen, the new one takes its place
            // under it at once, and the picture fades away: the library is never on screen between
            // them. (Fading one notebook view over the other still let the library show through on
            // her iPad, the owner, 3 Dec 2026.)
            ScreenFade.cover()
            var now = Transaction()
            now.disablesAnimations = true
            withTransaction(now) { open = next }
          }
        )
        .environment(\.layoutDirection, .leftToRight)
          .transition(.opacity)
      }
    }
    // The edge swipe back to the shelf she was on before, while the library is on screen.
    .background(EdgeBack(enabled: open == nil && lib.canGoBack) { withAnimation(.easeInOut(duration: 0.25)) { _ = lib.back() } })
    .overlay(alignment: .bottom) { OpeningPill(text: incoming.opening) }
    .overlay {
      // A backup opened with the app (Android's restore card): asks, then merges.
      if let url = incoming.backup {
        DialogOverlay(onClose: { incoming.dropBackup() }) {
          ConfirmCard(
            title: L("restore_this_backup"), message: url.lastPathComponent + "\n\n" + L("nothing_on_this_tablet_is_deleted"), confirm: L("restore"),
            onClose: { incoming.dropBackup() }, onConfirm: { incoming.restoreBackup(into: lib) })
        }
      } else if let p = incoming.placing.first {
        // A file from another app going straight into the library: which folder.
        DialogOverlay(onClose: { incoming.dropPlacing(p) }) {
          AddToFolderCard(words: AddToFolderCard.words(files: [p.url]), folders: lib.folders, onClose: { incoming.dropPlacing(p) }) { incoming.place(p, in: $0) }
        }
        .id(p.id)
      }
    }
    .onOpenURL { url in
      incoming.open(url, into: lib) { n in
        lib.noteOpened(n.id)
        withAnimation(.easeInOut(duration: 0.42)) { open = n }
      }
    }
    .onAppear {
      lib.sweepDrafts()
      CloudBackup.setLibrary(lib)
      let args = ProcessInfo.processInfo.arguments
      if args.contains("-openFirst"), let first = lib.shown.first { open = first }
      if let i = args.firstIndex(of: "-openURL"), i + 1 < args.count {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(args[i + 1])
        incoming.open(url, into: lib) { n in open = n }
      }
      Appearance.apply(themeMode)
      // The window may be put up just after the first view appears.
      DispatchQueue.main.async { Appearance.apply(themeMode) }
    }
    .onChange(of: themeMode) { _, mode in Appearance.apply(mode) }
    // Google Drive: catch up when she comes back and while the app is on screen, back up what
    // changed when she leaves.
    .onChange(of: scenePhase, initial: true) { _, phase in
      switch phase {
      case .active: CloudBackup.watching(true)
      case .background:
        CloudBackup.watching(false)
        CloudBackup.leaving()
      default: break
      }
    }
  }
}
