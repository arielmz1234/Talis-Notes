import PencilKit
import TaliCore
import UIKit

/// *Finger hold picks up objects* (the ⋯ menu, off at first; Android's `armPickHold`, the owner,
/// 6 Dec 2026): a finger held still on a shape, a picture or a text box picks it up as a lasso tap
/// does, with any tool but the lasso (which already does). Never handwriting or anything painted
/// (area fills, a PDF's pages), and never something locked. Guarded against a resting palm like the
/// hold that unlocks: one fingertip-sized touch with no pencil at work just before, that doesn't
/// move, doesn't grow (a palm rolling down) and isn't joined by another finger; the system's own
/// palm rejection cancels it too.
extension NoteCanvas.Coordinator {
  /// How long the finger is held (Android's `PICK_HOLD_MS`).
  static let pickHold: TimeInterval = 0.5
  /// A contact growing past this share of its first size is a palm settling (`PICK_GROWTH`).
  static let pickGrowth: CGFloat = 1.5

  func installPickHold(on v: PKCanvasView) {
    let w = StrokeWatcher(target: nil, action: nil)
    w.delegate = self
    w.accepts = { [weak self] t in self?.holdsToPick(t) ?? false }
    w.began = { [weak self] t, _ in self?.pickHoldBegan(t) }
    w.moved = { [weak self] t, _ in self?.pickHoldMoved(t) }
    w.ended = { [weak self] _ in self?.cancelPickHold() }
    v.addGestureRecognizer(w)
  }

  /// The topmost unlocked thing at [p] that isn't painted: a shape (by its outline), a text box or a
  /// picture. Never handwriting, an area fill or a PDF page, whatever lies over them.
  func objectAt(_ p: Pt) -> PageItem? {
    if let shape = item(at: p, shapesOnly: true) { return shape }
    if let text = texts.filter({ !$0.locked && TextLook.frame($0).contains(CGPoint(p)) }).max(by: { $0.z < $1.z }) { return .text(text) }
    let under = pictures.filter { !PageItem.picture($0).locked && !$0.pdfPage && $0.rect.contains(p) }
    return under.max { $0.z < $1.z }.map(PageItem.picture)
  }

  private func holdsToPick(_ t: UITouch) -> Bool {
    guard parent.settings.fingerPicksUp, parent.tool != .lasso else { return false }
    guard t.type == .direct, !draws(t), !parent.viewOnly, textEdit.view == nil, claim(t) == nil, t.majorRadius <= Self.palmRadius else { return false }
    if let pencil = lasso.lock.lastPencilAt, Date().timeIntervalSince(pencil) < Self.pencilNearby { return false }
    return objectAt(worldPoint(of: t)) != nil
  }

  private func pickHoldBegan(_ t: UITouch) {
    guard let canvas, let target = objectAt(worldPoint(of: t)) else { return }
    lasso.lock.pickTarget = target.id
    lasso.lock.pickAt = t.location(in: canvas)
    lasso.lock.pickRadius = t.majorRadius
    lasso.lock.pickTimer?.invalidate()
    lasso.lock.pickTimer = Timer.scheduledTimer(withTimeInterval: Self.pickHold, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.pickHeld() }
    }
  }

  /// The hold must stay put and stay fingertip-sized.
  private func pickHoldMoved(_ t: UITouch) {
    guard let canvas, lasso.lock.pickTarget != nil else { return }
    let at = t.location(in: canvas)
    let grew = lasso.lock.pickRadius > 0 && t.majorRadius > lasso.lock.pickRadius * Self.pickGrowth
    if hypot(at.x - lasso.lock.pickAt.x, at.y - lasso.lock.pickAt.y) > 5 || t.majorRadius > Self.palmRadius || grew { cancelPickHold() }
  }

  private func cancelPickHold() {
    lasso.lock.pickTimer?.invalidate()
    lasso.lock.pickTimer = nil
    lasso.lock.pickTarget = nil
  }

  /// The finger stayed: what's under it is picked up, as by a lasso tap.
  private func pickHeld() {
    guard let canvas, let target = lasso.lock.pickTarget else { return }
    lasso.lock.pickTimer = nil
    lasso.lock.pickTarget = nil
    if let pencil = lasso.lock.lastPencilAt, Date().timeIntervalSince(pencil) < Self.pencilNearby { return }
    guard let item = objectAt(Pt(lasso.lock.pickAt) / zoom), item.id == target else { return }
    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    // The finger lifting afterwards isn't a tap, and moving it doesn't slide the page.
    lasso.lock.unlockedAt = Date()
    canvas.panGestureRecognizer.isEnabled = false
    canvas.panGestureRecognizer.isEnabled = true
    selectGroup(item)
  }
}
