import TaliCore
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// The two-finger undo and three-finger redo tap: UIKit's tap, which lets each finger move about 10
/// points, held to `FingersTap`'s rule, so a short pinch or slide is never an undo as well.
final class FingersTapRecognizer: UITapGestureRecognizer {
  private var start: FingersTap?
  private var zoom: CGFloat?

  private func fingers(_ event: UIEvent) -> [Pt] {
    (event.touches(for: self) ?? []).filter { $0.phase != .ended && $0.phase != .cancelled }.map {
      // On the screen: the page moves under the fingers.
      let p = $0.location(in: nil)
      return Pt(Float(p.x), Float(p.y))
    }
  }

  private var zoomed: Bool {
    guard let zoom, let now = (view as? UIScrollView)?.zoomScale else { return false }
    return abs(now / zoom - 1) > FingersTap.zoomSlop
  }

  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
    super.touchesBegan(touches, with: event)
    if zoom == nil { zoom = (view as? UIScrollView)?.zoomScale }
    let down = fingers(event)
    if down.count == numberOfTouchesRequired { start = FingersTap(down) }
  }

  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
    super.touchesMoved(touches, with: event)
    let now = fingers(event)
    if now.count == numberOfTouchesRequired, let start, !start.stillTap(now), state == .possible { state = .failed }
  }

  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
    if zoomed, state == .possible {
      state = .failed
      return
    }
    super.touchesEnded(touches, with: event)
  }

  override func reset() {
    super.reset()
    start = nil
    zoom = nil
  }
}
