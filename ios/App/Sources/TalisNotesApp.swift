import SwiftUI
import TaliCore

@main
struct TalisNotesApp: App {
  @State private var library = Library.open()

  init() {
    CrashLog.shared.install()
    SlideFonts.setUp()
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

struct RootView: View {
  @Environment(Library.self) private var lib
  @AppStorage("themeMode") private var themeMode = "LIGHT"
  @State private var open: NotebookMeta?
  @State private var incoming = Incoming()

  var body: some View {
    ZStack {
      LibraryView { n in
        withAnimation(.easeInOut(duration: 0.42)) { open = n }
        // Recorded once the notebook covers the library: recorded at the tap, the Recent list
        // reordered itself in front of her as the notebook faded in (the owner, 2 Dec 2026).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { lib.noteOpened(n.id) }
      }
      if let n = open {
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
            lib.noteOpened(next.id)
            withAnimation(.easeInOut(duration: 0.3)) { open = next }
          }
        )
        .id(n.id)
        .environment(\.layoutDirection, .leftToRight)
          .transition(.opacity)
          .zIndex(1)
      }
    }
    .overlay(alignment: .bottom) { OpeningPill(text: incoming.opening) }
    .onOpenURL { url in
      incoming.open(url, into: lib) { n in
        lib.noteOpened(n.id)
        withAnimation(.easeInOut(duration: 0.42)) { open = n }
      }
    }
    .onAppear {
      lib.sweepDrafts()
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
  }
}
