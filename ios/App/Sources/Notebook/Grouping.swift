import TaliCore

/// Group and Ungroup in the selection menu (Android's `groupSelection`, `whole`, `groupOf`): what's
/// picked up becomes one object, picked up, moved, resized, copied and locked together from then on.
/// Only the eraser still takes single strokes out of it.
extension PageItem {
  var group: String? {
    switch self {
    case .ink(let s): s.group
    case .shape(let s): s.group
    case .text(let t): t.group
    case .picture(let p): p.group
    }
  }

  func withGroup(_ g: String?) -> PageItem {
    switch self {
    case .ink(var s):
      s.group = g
      return .ink(s)
    case .shape(var s):
      s.group = g
      return .shape(s)
    case .text(var t):
      t.group = g
      return .text(t)
    case .picture(var p):
      p.group = g
      return .picture(p)
    }
  }
}

extension InkStroke {
  /// The group it's part of (the "G=" tag in the pen column, as Android stores it).
  var group: String? {
    get { InkTags.group(tags) }
    set { tags = InkTags.with(tags, group: newValue) }
  }
}

extension NoteCanvas.Coordinator {
  /// [ids] with everything that moves as one with them: their groups, and fills with their outlines.
  func whole(_ ids: [String], pickLocked: Bool = LassoSettings.pickLocked) -> [String] {
    let members = pageItems.map { ItemGroups.Member(id: $0.id, group: $0.group, locked: $0.locked) }
    return ItemGroups.whole(ids, members: members, pickLocked: pickLocked) { withFills($0, pickLocked: pickLocked) }
  }

  /// The one group [items] are, if they are one object.
  func groupOf(_ items: [PageItem]) -> String? { ItemGroups.shared(items.map { ($0.group, $0.isFill) }) }

  func groupSelection() {
    let items = pickedItems
    guard items.count >= 2 else { return }
    regroup(items, newId())
    parent.onHint(L("grouped"))
  }

  /// Takes the group picked up apart again; its things stay picked up.
  func ungroupSelection() {
    regroup(pickedItems.filter { $0.group != nil }, nil)
    parent.onHint(L("ungrouped"))
  }

  private func regroup(_ items: [PageItem], _ g: String?) {
    guard !items.isEmpty else { return }
    let picked = lasso.picked
    commit(remove: items, add: items.map { $0.withGroup(g) })
    setSelection(picked, menu: nil)
  }
}
