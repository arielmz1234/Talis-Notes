import Foundation

/// Switch back after erasing: an eraser picked with a double-tap or squeeze of Apple Pencil gives way
/// to the tool before it by itself, once something was erased and nothing more has been for [wait].
/// Picked any other way (the toolbar) it stays, as it does when nothing was erased. These are the
/// rules alone: times come in, and [due] says when to go back.
public struct EraserReturn: Equatable, Sendable {
  /// How long after the last pass the erasing counts as done.
  public static let wait: TimeInterval = 1

  /// When to go back; nil while there's nothing to wait for.
  public private(set) var due: TimeInterval?
  private var armed = false
  private var erased = false

  public init() {}

  /// The eraser was picked with the Pencil itself.
  public mutating func pickedWithPencil() {
    self = EraserReturn()
    armed = true
  }

  /// Another tool was picked, or the eraser's settings opened: it's hers again until the next gesture.
  public mutating func cancel() { self = EraserReturn() }

  /// The eraser is on the page: nothing changes under it.
  public mutating func began() { due = nil }

  /// It lifted, having erased something or not. A pass that missed starts the wait again only if an
  /// earlier one erased.
  public mutating func ended(erased something: Bool, at now: TimeInterval) {
    guard armed else { return }
    erased = erased || something
    if erased { due = now + Self.wait }
  }

  /// She's still at it some other way (the page scrolls or zooms, something was undone): the wait starts again.
  public mutating func busy(at now: TimeInterval) {
    if due != nil { due = now + Self.wait }
  }
}
