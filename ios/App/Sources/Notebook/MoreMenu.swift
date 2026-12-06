import SwiftUI
import TaliCore
import UIKit

/// The notebook's settings that the ⋯ menu changes (Android's per-notebook and app-wide ones).
struct CanvasSettings: Equatable {
  var paper: PaperSpec
  var dark: Bool { paper.dark }
  /// Draw with finger: nil = Auto (iOS's own Apple Pencil setting), true = on, false = off.
  var fingerDraws: Bool?
  /// Tap 2 fingers to undo, 3 to redo.
  var smartUndo: Bool
  /// Write between pages: strokes may cross the gap instead of staying on their own page.
  var between: Bool
  /// Faint A4 page edges on an endless canvas.
  var pageGuides = false
  /// Finger hold picks up objects: a fingertip held on a shape, picture or text box picks it up.
  var fingerPicksUp = false
}

/// The ⋯ menu (Android's `MoreMenu`), kept compact: the actions as tiles, the paper choices, then
/// one-line switches. Only what's ported shows; the rest joins as it's ported.
struct MoreMenu<Papers: View>: View {
  var paged: Bool
  /// How many things in the notebook are locked (counted as the menu opens), and Unlock all.
  var locked = 0
  var onUnlockAll: () -> Void = {}
  @ViewBuilder var papers: Papers
  @Binding var dark: Bool
  @Binding var fingerDraws: Bool?
  @Binding var smartUndo: Bool
  @Binding var fingerPicksUp: Bool
  @Binding var between: Bool
  @Binding var pageGuides: Bool
  @Binding var fullScreen: Bool
  /// Endless canvas on (true) or back to A4 pages.
  var onEndless: (Bool) -> Void = { _ in }
  var onPages: () -> Void = {}
  var onExport: () -> Void = {}
  var onFit: () -> Void
  /// Ticked while just looking; tapped then, it's the same as Write (Android's viewer menu).
  var viewOnly = false
  var onViewOnly: () -> Void
  @Environment(\.tali) private var c

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if locked > 0 {
        row(.system("lock.open"), locked == 1 ? L("unlock_all_one") : L("unlock_all_n", locked), action: onUnlockAll).accessibilityIdentifier("unlock-all")
        Divider().overlay(c.line).padding(.vertical, 4)
      }
      HStack(spacing: 6) {
        if paged { tile(.material(.pages), L("pages"), action: onPages) }
        tile(.system("arrow.up.left.and.arrow.down.right"), paged ? L("whole_page") : L("everything"), action: onFit)
        tile(.system("square.and.arrow.up"), L("export_pdf"), action: onExport)
      }
      Text(L("paper").uppercased()).font(TaliType.labelSmall).tracking(0.66).foregroundStyle(c.inkFaint)
        .padding(.leading, 6).padding(.top, 10).padding(.bottom, 6)
      papers.padding(.horizontal, 2)
      HStack(spacing: 6) {
        chip(.material(.darkPaper), L("dark_paper"), on: dark) { dark.toggle() }
        chip(.material(.endless), L("endless_canvas"), on: !paged) { onEndless(paged) }
      }
      .padding(.top, 8)
      Divider().overlay(c.line).padding(.top, 8).padding(.bottom, 4)
      row(.material(.finger), L("draw_with_finger"), value: fingerDraws == nil ? L("auto") : (fingerDraws! ? L("on") : L("off"))) {
        fingerDraws = fingerDraws == nil ? true : (fingerDraws! ? false : nil)
      }
      row(.material(.undo), L("tap_2_fingers_to_undo_3"), checked: smartUndo) { smartUndo.toggle() }
      row(.system("hand.raised"), L("finger_hold_picks_up"), checked: fingerPicksUp) { fingerPicksUp.toggle() }
        .accessibilityIdentifier("finger-picks-up")
      if paged {
        row(.system("arrow.up.and.down.text.horizontal"), L("write_between_pages"), checked: between) { between.toggle() }
      } else {
        row(.system("doc"), L("a4_page_guides"), checked: pageGuides) { pageGuides.toggle() }
      }
      row(.system("viewfinder"), L("full_screen"), checked: fullScreen) { fullScreen.toggle() }
      row(.material(.viewOnly), L("view_only"), checked: viewOnly, action: onViewOnly)
        .accessibilityIdentifier("view-only")
    }
    .padding(.horizontal, 10).padding(.vertical, 8)
    .frame(width: 330)
  }

  private func tile(_ icon: MenuIcon, _ label: String, action: @escaping () -> Void) -> some View {
    MenuParts(c: c).tile(icon, label, action: action)
  }
  private func chip(_ icon: MenuIcon, _ label: String, on: Bool, action: @escaping () -> Void) -> some View {
    MenuParts(c: c).chip(icon, label, on: on, action: action)
  }
  private func row(_ icon: MenuIcon, _ label: String, checked: Bool? = nil, value: String? = nil, action: @escaping () -> Void) -> some View {
    MenuParts(c: c).row(icon, label, checked: checked, value: value, action: action)
  }
}

/// The ⋯ menus' pieces, shared by the notebook's menu and the viewer's (so both look alike).
struct MenuParts {
  var c: TaliColors

  /// An action in the top row: icon over a short label.
  func tile(_ icon: MenuIcon, _ label: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      VStack(spacing: 3) {
        icon.view(size: 17, color: c.accent)
        Text(label).font(TaliType.labelMedium).foregroundStyle(c.ink).lineLimit(2).multilineTextAlignment(.center)
      }
      .frame(maxWidth: .infinity).padding(.vertical, 8).padding(.horizontal, 4)
      .background(RoundedRectangle(cornerRadius: 12).fill(c.accentSoft.opacity(0.55)))
    }
    .buttonStyle(PressStyle())
  }

  /// An on/off paper choice, as a chip that fills with the accent when on.
  func chip(_ icon: MenuIcon, _ label: String, on: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 8) {
        (on ? MenuIcon.system("checkmark") : icon).view(size: 15, color: on ? c.accent : c.inkMuted)
        Text(label).font(TaliType.labelLarge).foregroundStyle(on ? c.accent : c.ink).lineLimit(2)
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 10).frame(minHeight: 38)
      .background(RoundedRectangle(cornerRadius: 12).fill(on ? c.accentSoft : .clear))
      .overlay(RoundedRectangle(cornerRadius: 12).stroke(on ? .clear : c.line, lineWidth: 1))
      .contentShape(Rectangle())
      .animation(.easeOut(duration: 0.2), value: on)
    }
    .buttonStyle(.plain).contentShape(Rectangle())
    .accessibilityAddTraits(on ? .isSelected : [])
  }

  /// A one-line setting: a tick when on, or a value for a three-way one.
  func row(_ icon: MenuIcon, _ label: String, checked: Bool? = nil, value: String? = nil, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 12) {
        icon.view(size: 16, color: c.inkMuted).frame(width: 20)
        Text(label).font(TaliType.bodyMedium).foregroundStyle(c.ink).lineLimit(2).multilineTextAlignment(.leading)
        Spacer(minLength: 10)
        if let value {
          Text(value).font(TaliType.labelLarge).foregroundStyle(c.accent)
        } else if checked == true {
          Image(systemName: "checkmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(c.accent)
        }
      }
      .padding(.horizontal, 6).frame(minHeight: 40).contentShape(Rectangle())
    }
    .buttonStyle(.plain).contentShape(Rectangle())
  }
}

/// A menu icon: Android's own (Material's) or an SF Symbol where none was asked for yet.
enum MenuIcon {
  case system(String)
  case material(MaterialIcon)

  /// [size]: the symbol's font size; Material's icons are drawn a little larger, as their 24-unit
  /// grid leaves room round the shape.
  @ViewBuilder func view(size: CGFloat, color: Color) -> some View {
    switch self {
    case .system(let name): Image(systemName: name).font(.system(size: size)).foregroundStyle(color)
    case .material(let icon): MaterialIconView(icon: icon, color: color, size: size * 1.3)
    }
  }
}

/// Gives the popover holding this view the menu's own colour from its very first frame. In dark
/// mode the system's black popover showed for a moment before the menu's colour, and taller than the
/// menu, as it opened (the owner, 1 Dec 2026); in light mode the two colours were alike, so it didn't show.
/// The popover also takes the app's light or dark: with the app in Light and the iPad in Dark, the
/// system drew its dark popover behind the menu as it opened.
struct PopoverTint: UIViewControllerRepresentable {
  var color: UIColor
  var dark: Bool

  func makeUIViewController(context: Context) -> Tinter { Tinter(color: color, dark: dark) }
  func updateUIViewController(_ vc: Tinter, context: Context) {
    vc.color = color
    vc.dark = dark
    vc.tint()
  }

  final class Tinter: UIViewController {
    var color: UIColor
    var dark: Bool
    init(color: UIColor, dark: Bool) {
      self.color = color
      self.dark = dark
      super.init(nibName: nil, bundle: nil)
      view.isUserInteractionEnabled = false
      view.backgroundColor = .clear
    }
    required init?(coder: NSCoder) { fatalError() }

    override func willMove(toParent parent: UIViewController?) {
      super.willMove(toParent: parent)
      tint(from: parent)
    }
    override func didMove(toParent parent: UIViewController?) {
      super.didMove(toParent: parent)
      tint()
    }
    override func viewWillAppear(_ animated: Bool) {
      super.viewWillAppear(animated)
      tint()
    }

    func tint(from start: UIViewController? = nil) {
      var vc: UIViewController? = start ?? self
      while let v = vc {
        if let p = v.popoverPresentationController, v.presentingViewController != nil {
          let style: UIUserInterfaceStyle = dark ? .dark : .light
          if v.overrideUserInterfaceStyle != style { v.overrideUserInterfaceStyle = style }
          // Glass: the popover keeps the system's Liquid Glass; only its light or dark is set.
          if !GlassLook.on { p.backgroundColor = color }
          return
        }
        vc = v.parent
      }
    }
  }
}
