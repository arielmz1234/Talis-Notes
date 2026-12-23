import SwiftUI

/// The Glass style (Settings › Style › Glass, the first choice on iOS 26): the library's surfaces,
/// bars, buttons, fields and menus are Apple's Liquid Glass, tinted with the colour family, over the
/// same sky and clouds, and so are a notebook's toolbars, panels and menus (the owner, 6 Dec 2026:
/// glass is a style of its own, so the notebook has it too). Cloudy and Minimal keep the drawn
/// surfaces everywhere. Before iOS 26 there is no Liquid Glass, so Glass looks as Cloudy does.
enum GlassLook {
  /// The stored choice (`glass`, on unless she picks Cloudy or Minimal).
  static let key = "glass"

  /// Whether this device can show Liquid Glass.
  static var available: Bool {
    if #available(iOS 26.0, *) { return true }
    return false
  }

  /// Glass is chosen and can be shown (for code outside views; views read `@AppStorage(GlassLook.key)`).
  static var on: Bool { available && (UserDefaults.standard.object(forKey: key) as? Bool ?? true) }

}

private struct GlassHereKey: EnvironmentKey { static let defaultValue = true }
private struct GlassOverPageKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
  /// Whether the Glass style applies here: true in the library and its cards, false in a notebook.
  var glassHere: Bool {
    get { self[GlassHereKey.self] }
    set { self[GlassHereKey.self] = newValue }
  }

  /// True in a notebook, where the glass floats over a page: dark glass over white paper came out grey,
  /// its icons and words hard to see, so it's nearly solid there (23 Dec 2026).
  var glassOverPage: Bool {
    get { self[GlassOverPageKey.self] }
    set { self[GlassOverPageKey.self] = newValue }
  }
}

extension View {
  /// Liquid Glass in [shape], tinted by [tint] (nil: clear glass); [interactive] glass answers a
  /// touch by swelling and shimmering, as Apple's own buttons do. Before iOS 26, a frosted material.
  @ViewBuilder func taliGlass(in shape: some Shape, tint: Color? = nil, interactive: Bool = false) -> some View {
    if #available(iOS 26.0, *) {
      glassEffect(Glass.regular.tint(tint).interactive(interactive), in: shape)
    } else {
      background(shape.fill(.regularMaterial))
    }
  }

  /// Glass when the Glass style is on (and on iOS 26), else [fallback] drawn behind.
  @ViewBuilder func glassOr<F: View>(_ glass: Bool, in shape: some Shape, tint: Color? = nil, interactive: Bool = false, @ViewBuilder fallback: () -> F) -> some View {
    if glass && GlassLook.available {
      taliGlass(in: shape, tint: tint, interactive: interactive)
    } else {
      background(fallback())
    }
  }
}

extension View {
  /// A drop-down card under the notebook's top bar (the ⋯ menu): Liquid Glass in the Glass style,
  /// else the bar's own surface with a shadow.
  func menuCardSurface(_ c: TaliColors) -> some View { modifier(MenuCardSurface(c: c)) }
}

private struct MenuCardSurface: ViewModifier {
  var c: TaliColors
  @AppStorage(GlassLook.key) private var glass = true
  @Environment(\.glassHere) private var glassHere
  @Environment(\.glassOverPage) private var overPage

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
    if glass && glassHere && GlassLook.available {
      content.clipShape(shape).taliGlass(in: shape, tint: GlassFrost.card(c, overPage: overPage))
        .environment(\.colorScheme, c.isDark ? .dark : .light)
    } else {
      content.background(c.surface).clipShape(RoundedRectangle(cornerRadius: 22))
        .shadow(color: .black.opacity(c.isDark ? 0.5 : 0.16), radius: 18, y: 8)
    }
  }
}

/// How see-through a glass surface's tint is: bars and chips let the page show through; cards with a
/// lot to read are frostier.
enum GlassFrost {
  static func bar(_ c: TaliColors, overPage: Bool = false) -> Color { c.surface.opacity(c.isDark ? (overPage ? 0.85 : 0.18) : 0.38) }
  static func card(_ c: TaliColors, overPage: Bool = false) -> Color { c.surface.opacity(c.isDark ? (overPage ? 0.9 : 0.55) : 0.72) }
  static func accent(_ c: TaliColors) -> Color { c.accent.opacity(c.isDark ? 0.85 : 0.9) }
  static func soft(_ c: TaliColors) -> Color { c.accent.opacity(c.isDark ? 0.22 : 0.14) }
  /// Text fields: nearly clear, so the sky or the card shows through, as iOS 26's own search fields.
  static func field(_ c: TaliColors) -> Color { c.surface.opacity(c.isDark ? 0.06 : 0.14) }
}

extension View {
  /// A text field's surface: clear Liquid Glass in a capsule in the Glass style (the library), else
  /// [fill] with a hairline edge and [corner] corners.
  func glassField(fill: Color, corner: CGFloat = 14) -> some View { modifier(GlassField(fill: fill, corner: corner)) }
}

private struct GlassField: ViewModifier {
  var fill: Color
  var corner: CGFloat
  @Environment(\.tali) private var c
  @Environment(\.glassHere) private var glassHere
  @AppStorage(GlassLook.key) private var glass = true

  func body(content: Content) -> some View {
    if glass && glassHere && GlassLook.available {
      content.taliGlass(in: Capsule(), tint: GlassFrost.field(c), interactive: true)
    } else {
      content
        .background(RoundedRectangle(cornerRadius: corner).fill(fill))
        .overlay(RoundedRectangle(cornerRadius: corner).stroke(c.line, lineWidth: 1))
    }
  }
}

/// Glass that comes and goes with its view's own transition, without iOS's materializing on top.
struct PlainGlassTransition: ViewModifier {
  func body(content: Content) -> some View {
    if #available(iOS 26.0, *) { content.glassEffectTransition(.identity) } else { content }
  }
}
