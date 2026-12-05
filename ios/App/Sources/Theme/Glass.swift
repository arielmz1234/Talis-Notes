import SwiftUI

/// The Glass style (Settings › Style › Glass, the first choice on iOS 26): the app's surfaces, bars,
/// buttons and menus are Apple's Liquid Glass, tinted with the colour family, over the same sky,
/// clouds and paper. Cloudy and Minimal keep the app's own drawn surfaces. Before iOS 26 there is
/// no Liquid Glass, so Glass looks as Cloudy does there.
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

  /// Several glass shapes near each other that blend and morph together as they move (iOS 26's
  /// `GlassEffectContainer`); nothing before.
  @ViewBuilder func glassGroup(spacing: CGFloat = 12) -> some View {
    if #available(iOS 26.0, *) {
      GlassEffectContainer(spacing: spacing) { self }
    } else {
      self
    }
  }
}

/// How see-through a glass surface's tint is: bars and chips let the page show through; cards with a
/// lot to read are frostier.
enum GlassFrost {
  static func bar(_ c: TaliColors) -> Color { c.surface.opacity(c.isDark ? 0.18 : 0.38) }
  static func card(_ c: TaliColors) -> Color { c.surface.opacity(c.isDark ? 0.55 : 0.72) }
  static func accent(_ c: TaliColors) -> Color { c.accent.opacity(c.isDark ? 0.85 : 0.9) }
  static func soft(_ c: TaliColors) -> Color { c.accent.opacity(c.isDark ? 0.22 : 0.14) }
}

extension View {
  /// A menu card of the app's own (the phone's ⋯, the viewer's ⋯): Liquid Glass in the Glass style,
  /// else the bars' surface with a soft shadow.
  func menuCardSurface(_ c: TaliColors) -> some View { modifier(MenuCardSurface(c: c)) }
}

private struct MenuCardSurface: ViewModifier {
  var c: TaliColors
  @AppStorage(GlassLook.key) private var glass = true

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
    if glass && GlassLook.available {
      content.clipShape(shape).taliGlass(in: shape, tint: GlassFrost.card(c))
    } else {
      content.background(c.surface).clipShape(RoundedRectangle(cornerRadius: 22))
        .shadow(color: .black.opacity(c.isDark ? 0.5 : 0.16), radius: 18, y: 8)
    }
  }
}
