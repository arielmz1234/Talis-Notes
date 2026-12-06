import SwiftUI
import UIKit

/// Smooth theme and style changes (Android's `ThemeFade`): just before one, the screen as it looks
/// is captured; the new look is applied underneath and the capture fades away over it. Animating
/// every colour instead would redraw the whole app, painted clouds included, every frame.
@MainActor
enum ThemeFade {
  static func beforeChange() {
    // A still picture of the screen can't hold Liquid Glass: the glass cards (Settings itself) were
    // missing from it and the library showed through for a moment (the owner, 6 Dec 2026). With
    // glass on, the change animates in place instead (`ThemeFade.change`).
    if GlassLook.on { return }
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    guard let window = scenes.compactMap(\.keyWindow).first, let shot = window.snapshotView(afterScreenUpdates: false) else { return }
    shot.isUserInteractionEnabled = false
    window.addSubview(shot)
    let fade = UIViewPropertyAnimator(duration: 0.45, controlPoint1: CGPoint(x: 0.23, y: 1), controlPoint2: CGPoint(x: 0.32, y: 1)) { shot.alpha = 0 }
    fade.addCompletion { _ in shot.removeFromSuperview() }
    fade.startAnimation()
  }

  /// Light or dark: with glass on, the window cross-dissolves to the new look (iOS's own transition,
  /// which keeps the glass); otherwise the usual fade.
  static func window(_ body: @escaping () -> Void) {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    guard GlassLook.on, let window = scenes.compactMap(\.keyWindow).first else {
      beforeChange()
      body()
      return
    }
    UIView.transition(with: window, duration: 0.35, options: [.transitionCrossDissolve, .allowUserInteraction], animations: body)
  }

  /// Changes the look: a fade from the screen as it was, or with glass on, the colours easing over.
  static func change(_ body: () -> Void) {
    beforeChange()
    if GlassLook.on {
      withAnimation(.easeInOut(duration: 0.35), body)
    } else {
      body()
    }
  }
}
