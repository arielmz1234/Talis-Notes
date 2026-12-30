import PencilKit
import TaliCore
import UIKit

extension PencilGesture.Preference {
  /// What she chose for the gesture in the system's Apple Pencil settings.
  @MainActor init(_ action: UIPencilPreferredAction) {
    switch action {
    case .ignore: self = .ignore
    case .switchEraser: self = .switchEraser
    case .switchPrevious: self = .switchPrevious
    case .showColorPalette, .showInkAttributes: self = .showPalette
    default:
      if #available(iOS 17.5, *), action == .showContextualPalette {
        self = .showPalette
      } else if #available(iOS 17.5, *), action == .runSystemShortcut {
        self = .systemShortcut
      } else {
        self = .ignore
      }
    }
  }
}

/// Apple Pencil's double-tap and squeeze: the counterpart of the S Pen's side button.
extension NoteCanvas.Coordinator: UIPencilInteractionDelegate {
  func installPencilGestures(on v: PKCanvasView) {
    let interaction = UIPencilInteraction()
    interaction.delegate = self
    v.addInteraction(interaction)
  }

  func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
    // From iOS 17.5 the tap comes through the method below; answering both would switch tools twice.
    if #available(iOS 17.5, *) { return }
    pencil(UIPencilInteraction.preferredTapAction)
  }

  @available(iOS 17.5, *)
  func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
    pencil(UIPencilInteraction.preferredTapAction)
  }

  @available(iOS 17.5, *)
  func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
    if squeeze.phase == .ended { pencil(UIPencilInteraction.preferredSqueezeAction) }
  }

  func pencil(_ action: UIPencilPreferredAction) { pencil(PencilGesture.Preference(action)) }

  /// A gesture while something is being drawn, erased or carried is a slip of the fingers: it does
  /// nothing, so a stroke, shape or loop never changes tool halfway.
  func pencil(_ preference: PencilGesture.Preference) {
    PencilGestureSeen.note()
    guard !parent.viewOnly, !handAtWork else { return }
    parent.onPencil(preference)
  }

  private var handAtWork: Bool {
    [own.watcher, shapeTool.watcher, erasing.watcher, lasso.pan].contains { $0?.following == true }
  }
}

/// Whether a double-tap or squeeze of Apple Pencil was ever used here: only then does the ⋯ menu offer
/// what it's for (iOS doesn't tell which Pencil is there; a first-generation one has neither).
@MainActor
enum PencilGestureSeen {
  nonisolated static let key = "pencilGestureSeen"
  static var yes: Bool { UserDefaults.standard.bool(forKey: key) }
  static func note() { if !yes { UserDefaults.standard.set(true, forKey: key) } }
}
