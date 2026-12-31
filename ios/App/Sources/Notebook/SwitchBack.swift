import SwiftUI
import TaliCore

/// What the eraser on the page tells the notebook.
enum EraseStep: Equatable {
  case began
  case ended(erased: Bool)
}

/// Switch back after erasing (`EraserReturn` has the rules): keeps the time, and says when to pick the
/// tool that was in use before the eraser.
@MainActor
final class SwitchBack {
  /// The setting, app-wide: off until she turns it on, in the ⋯ menu or the what's new card.
  nonisolated static let key = "eraserSwitchesBack"

  /// An iPad's ⋯ menu offers it once a double-tap or squeeze was used here, or it was ever turned on
  /// (turned off again there, its row stays to turn it back on).
  static var offered: Bool {
    UIDevice.current.userInterfaceIdiom == .pad && (PencilGestureSeen.yes || UserDefaults.standard.object(forKey: key) != nil)
  }

  private var rules = EraserReturn()
  private var waiting: Task<Void, Never>?
  private var goBack: @MainActor () -> Void = {}

  var isWaiting: Bool { rules.due != nil }

  /// A double-tap or squeeze picked the eraser: [goBack] runs once she's done with it.
  func pickedWithPencil(_ goBack: @escaping @MainActor () -> Void) {
    self.goBack = goBack
    rules.pickedWithPencil()
  }

  func cancel() {
    rules.cancel()
    waiting?.cancel()
    waiting = nil
    goBack = {}
  }

  func erase(_ step: EraseStep) {
    switch step {
    case .began: rules.began()
    case .ended(let erased):
      rules.ended(erased: erased, at: CACurrentMediaTime())
      wait()
    }
  }

  func busy() {
    guard isWaiting else { return }
    rules.busy(at: CACurrentMediaTime())
    wait()
  }

  /// One wait at a time, slept again for as long as the time was put off meanwhile (a scroll puts it
  /// off every frame).
  private func wait() {
    guard isWaiting, waiting == nil else { return }
    waiting = Task { [weak self] in
      while let due = self?.rules.due {
        let left = due - CACurrentMediaTime()
        if left <= 0 {
          self?.waiting = nil
          self?.goBack()
          return
        }
        try? await Task.sleep(for: .seconds(left))
        if Task.isCancelled { return }
      }
      self?.waiting = nil
    }
  }
}
