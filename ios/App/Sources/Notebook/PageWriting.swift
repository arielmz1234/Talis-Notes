import TaliCore
import UIKit

/// The writing on the page. The notebook keeps it (`stored`) and the page draws it (PageTiles.swift);
/// PencilKit has none of it.
///
/// Until 23 Dec 2026 PencilKit was given all of it too, hidden, and everything that worked on the
/// writing (erasing, picking up, undo) went through its copy. In a notebook with thousands of strokes
/// each change then meant handing the whole notebook over and reading it back a few times, so
/// deleting and moving dropped frames on an older iPad.
extension NoteCanvas.Coordinator {
  /// Where a stroke that begins at a height is kept to (its page), as the notebook is now; to be asked
  /// from any thread.
  var pageClipper: @Sendable (Float) -> CGRect? {
    guard paged else { return { _ in nil } }
    let layout = self.layout, count = pageCount, between = parent.settings.between
    return { y in layout.clip(anchorY: y, count: count, between: between).map { CGRect($0) } }
  }

  /// [strokes] as the page draws them.
  func made(_ strokes: [InkStroke]) -> [PageInk] {
    let clip = pageClipper
    return InkWork.each(strokes) { s in PageInk(s, page: s.inputs.points.first.flatMap { clip($0.y) }) }
  }

  /// What's picked up of the writing.
  var pickedInk: [PageInk] {
    if lasso.picked.isEmpty { return [] }
    if let known = pickedInkKnown, known.of == lasso.picked { return known.ink }
    let ink = stored.filter { lasso.picked.contains($0.stroke.id) }
    pickedInkKnown = (lasso.picked, ink)
    return ink
  }

  /// The writing is [next] from now on (in drawing order): what's new or changed is saved, what's
  /// missing removed, and the page is drawn again where it changed.
  func setInk(_ next: [PageInk]) {
    let (went, came) = Self.changes(from: stored, to: next)
    let was = Dictionary(went.map { ($0.stroke.id, $0.stroke) }, uniquingKeysWith: { a, _ in a })
    let kept = Set(came.map(\.stroke.id))
    let fresh = came.map(\.stroke).filter { was[$0.id] != $0 }
    save(remove: went.map(\.stroke.id).filter { !kept.contains($0) }, put: { fresh.map(\.row) })
    stored = next
    showInk(next)
    touch()
  }

  /// What's in [old] and not in [next], and the other way round. Nearly all of a full notebook is the
  /// same in both, in the same order, so that's passed over without looking anything up.
  static func changes(from old: [PageInk], to next: [PageInk]) -> (went: [PageInk], came: [PageInk]) {
    var went: [PageInk] = [], came: [PageInk] = []
    if old.count == next.count {
      for i in old.indices where old[i] !== next[i] {
        went.append(old[i])
        came.append(next[i])
      }
    } else {
      // Taken out or put in, the rest in order: passed over side by side.
      let fewer = old.count > next.count ? next : old, more = old.count > next.count ? old : next
      var j = 0, extra: [PageInk] = []
      for p in more {
        if j < fewer.count, p === fewer[j] { j += 1 } else { extra.append(p) }
      }
      let rest = Array(fewer[j...])
      (went, came) = old.count > next.count ? (extra, rest) : (rest, extra)
    }
    if went.isEmpty || came.isEmpty { return (went, came) }
    // In both, only in another place.
    let a = Set(went.map(ObjectIdentifier.init)), b = Set(came.map(ObjectIdentifier.init))
    return (went.filter { !b.contains(ObjectIdentifier($0)) }, came.filter { !a.contains(ObjectIdentifier($0)) })
  }

  /// Saves a change to the notebook's items, in the background (see `NotesDb.change`).
  func save(remove gone: [String], put rows: @escaping @Sendable () -> [ItemRow]) {
    parent.db.change(remove: gone, put: rows, in: parent.notebook.id) { error in CrashNote.log("saving: \(error)") }
  }

  /// The page draws the writing as it's stored (less what's being carried).
  func restack() {
    let away = lasso.inkAway
    showInk(away.isEmpty ? stored : stored.filter { !away.contains($0.stroke.id) })
  }

  /// The page draws [next]: only where it differs from what it has is drawn again.
  func showInk(_ next: [PageInk]) {
    guard let pages else { return }
    let old = pages.pages.under.ink
    let (went, came) = Self.changes(from: old, to: next)
    let area = (went + came).reduce(CGRect?.none) { joined($0, $1.box) }
    if area == nil, old.elementsEqual(next, by: { $0 === $1 }) { return }
    pages.pages.under.ink = next
    redrawPage(area, writingOnly: true)
  }

  /// [ink] kept to the pages as they are now: an undo step may be from before *Write between pages*
  /// was switched.
  func fitted(_ ink: [PageInk]) -> [PageInk] {
    let clip = pageClipper
    return InkWork.each(ink) { p in
      let page = p.stroke.inputs.points.first.flatMap { clip($0.y) }
      if page == p.page || (p.clip == nil && page?.contains(p.box) ?? true) { return p }
      return PageInk(p.stroke, page: page)
    }
  }
}
