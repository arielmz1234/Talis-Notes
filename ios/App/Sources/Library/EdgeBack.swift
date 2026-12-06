import SwiftUI
import UIKit

/// Swiping in from the screen's leading edge goes back to the library shelf she was on before (a
/// folder, All notebooks, Starred…), as the system's back swipe does in other apps and Android's Back
/// does in the library (the owner, 6 Dec 2026). Only while [enabled] (the library on screen, with
/// somewhere to go back to).
struct EdgeBack: UIViewRepresentable {
  var enabled: Bool
  var action: () -> Void
  @Environment(\.layoutDirection) private var direction

  func makeUIView(context: Context) -> Probe {
    let v = Probe()
    v.isUserInteractionEnabled = false
    return v
  }

  func updateUIView(_ v: Probe, context: Context) {
    v.enabled = enabled
    v.action = action
    v.edge = direction == .rightToLeft ? .right : .left
  }

  final class Probe: UIView {
    var enabled = false
    var action: () -> Void = {}
    var edge: UIRectEdge = .left {
      didSet { pan.edges = edge }
    }
    private weak var installedOn: UIWindow?
    /// Asked before the swipe starts (a separate object: UIView has its own gestureRecognizerShouldBegin).
    private lazy var gate = Gate(probe: self)

    private lazy var pan: UIScreenEdgePanGestureRecognizer = {
      let g = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(swiped(_:)))
      g.edges = edge
      g.delegate = gate
      return g
    }()

    override func didMoveToWindow() {
      super.didMoveToWindow()
      guard window !== installedOn else { return }
      installedOn?.removeGestureRecognizer(pan)
      window?.addGestureRecognizer(pan)
      installedOn = window
    }

    @MainActor final class Gate: NSObject, UIGestureRecognizerDelegate {
      weak var probe: Probe?
      init(probe: Probe) { self.probe = probe }
      func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { (probe?.enabled ?? false) && !HoldTracker.held }
    }

    @objc private func swiped(_ g: UIScreenEdgePanGestureRecognizer) {
      guard g.state == .ended, enabled, let view = g.view else { return }
      let move = g.translation(in: view).x
      let speed = g.velocity(in: view).x
      let sign: CGFloat = edge == .right ? -1 : 1
      // Far enough in, or flicked in: back.
      if sign * move > 70 || (sign * move > 24 && sign * speed > 500) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        action()
      }
    }
  }
}
