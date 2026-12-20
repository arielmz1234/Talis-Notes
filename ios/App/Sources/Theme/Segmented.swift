import SwiftUI
import TaliCore

/// A segmented control for two to four options (Android's `Segmented`): a sunken track with 12 pt
/// corners, and a white pill that glides to the chosen option. Each option gets the room its label
/// needs plus an even share of the rest. When they can't all fit on one line (a narrow phone, a long
/// translation) they go on as few rows as let every label show whole, never "B…".
struct Segmented<T: Hashable>: View {
  var options: [T]
  @Binding var selected: T
  var label: (T) -> String
  @Environment(\.tali) private var c
  @AppStorage(GlassLook.key) private var glass = true
  @Environment(\.glassHere) private var glassHere
  @Namespace private var glide

  var body: some View {
    SegmentRows(gap: 3) {
      ForEach(options, id: \.self) { o in
        let on = o == selected
        Text(label(o)).font(TaliType.labelLarge).foregroundStyle(on ? c.ink : c.inkMuted).lineLimit(1)
          .fixedSize()
          .padding(.vertical, 8).padding(.horizontal, 6)
          .frame(maxWidth: .infinity)
          .slidingOption(o, in: glide)
          .contentShape(Rectangle())
          .onTapGesture {
            withAnimation(.easeOut(duration: 0.2)) { selected = o }
          }
          .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
          .accessibilityIdentifier("option-\(String(describing: o))")
      }
    }
    .padding(3)
    // Glass: capsules, as iOS 26's own segmented controls are.
    .slidingHighlight(glide, selected: selected, fill: .color(c.surface), corner: round ? 100 : 10, lift: true)
    .background(RoundedRectangle(cornerRadius: round ? 22 : 12, style: .continuous).fill(c.sunken))
    // Moves as one piece, as the cover colours do: when something above it folds (the new-notebook
    // card's papers), the track slid up while the Glass lens, placed from where it would end up,
    // trailed behind and slid in late (the owner's iPhone, 20 Dec 2026).
    .geometryGroup()
  }

  private var round: Bool { glass && glassHere && GlassLook.available }
}

/// The colours offered for covers and folders, the chosen one ringed in ink; the ring glides
/// between them (Android's `CoverSwatches`).
struct CoverSwatches: View {
  var current: UInt32
  /// The least room between two swatches; a row spreads them wider to reach both ends.
  var spacing: CGFloat = 8
  var onPick: (UInt32) -> Void
  @Environment(\.tali) private var c
  @Namespace private var ring

  var body: some View {
    SpreadRows(minGap: spacing, rowGap: spacing) {
      ForEach(Covers.all, id: \.self) { col in
        Circle().fill(Color(argb: col)).frame(width: 26, height: 26)
          .slidingOption(col, in: ring)
          .contentShape(Circle())
          .onTapGesture { onPick(col) }
          .accessibilityAddTraits(col == current ? [.isButton, .isSelected] : .isButton)
      }
    }
    .slidingHighlight(ring, selected: current, fill: .color(c.ink), corner: 100, ring: 2, above: true)
    // Moves as one piece: the new folder card opens the keyboard as it comes in, so the whole card
    // slides up mid-animation; on their own the swatches animated there while the ring, placed from
    // where they'd end up, followed a beat behind (the owner, 1 Dec 2026).
    .geometryGroup()
  }
}

/// Same-sized items (the cover colours) across the whole width: one row if they fit with [minGap]
/// between them, else as few rows as they need, shared out evenly (17 = 9 + 8), each row spread from
/// edge to edge and lined up in columns. With 9 to a row from the start, the folder card's colours
/// stopped halfway across and carried on underneath (the owner, 8 Dec 2026).
struct SpreadRows: SwiftUI.Layout {
  var minGap: CGFloat
  var rowGap: CGFloat

  private func plan(_ width: CGFloat?, _ subviews: Subviews) -> (perRow: Int, item: CGSize, gap: CGFloat) {
    let n = subviews.count
    guard n > 0 else { return (1, .zero, 0) }
    let item = subviews[0].sizeThatFits(.unspecified)
    guard let width, width.isFinite else { return (n, item, minGap) }
    let fit = max(1, Int((width + minGap) / (item.width + minGap)))
    let rows = (n + fit - 1) / fit
    let perRow = (n + rows - 1) / rows
    let gap = perRow > 1 ? max((width - CGFloat(perRow) * item.width) / CGFloat(perRow - 1), 0) : 0
    return (perRow, item, gap)
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let p = plan(proposal.width, subviews)
    let rows = subviews.isEmpty ? 0 : (subviews.count + p.perRow - 1) / p.perRow
    let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? CGFloat(p.perRow) * p.item.width + CGFloat(p.perRow - 1) * p.gap
    return CGSize(width: width, height: CGFloat(rows) * p.item.height + CGFloat(max(rows - 1, 0)) * rowGap)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    let p = plan(bounds.width, subviews)
    for (i, v) in subviews.enumerated() {
      let x = bounds.minX + CGFloat(i % p.perRow) * (p.item.width + p.gap)
      let y = bounds.minY + CGFloat(i / p.perRow) * (p.item.height + rowGap)
      v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(p.item))
    }
  }
}

/// Android's `Segmented` layout: as few rows as let every option show its whole label; in each row the
/// options get what they need and share the rest evenly (squeezed only if even one per row can't fit).
struct SegmentRows: SwiftUI.Layout {
  var gap: CGFloat

  /// How wide one row of options is at the widths given.
  private func span(_ row: [Int], _ widths: [CGFloat]) -> CGFloat {
    var total = gap * CGFloat(row.count - 1)
    for i in row { total += widths[i] }
    return total
  }

  private func rows(_ needs: [CGFloat], _ width: CGFloat?) -> [[Int]] {
    let all = Array(needs.indices)
    guard let width, !needs.isEmpty else { return [all] }
    for perRow in stride(from: needs.count, through: 1, by: -1) {
      let rows = stride(from: 0, to: needs.count, by: perRow).map { Array(all[$0..<min($0 + perRow, needs.count)]) }
      if rows.allSatisfy({ span($0, needs) <= width + 0.5 }) { return rows }
    }
    return all.map { [$0] }
  }

  private func plan(_ proposal: ProposedViewSize, _ subviews: Subviews) -> (rows: [[Int]], widths: [CGFloat], heights: [CGFloat], width: CGFloat) {
    let needs = subviews.map { ceil($0.sizeThatFits(.unspecified).width) }
    let bounded = proposal.width.flatMap { $0.isFinite ? $0 : nil }
    let rows = rows(needs, bounded)
    let full = bounded ?? rows.map { span($0, needs) }.max() ?? 0
    var widths = Array(repeating: CGFloat(0), count: needs.count)
    for r in rows {
      let room = full - gap * CGFloat(r.count - 1)
      let total = span(r, needs) - gap * CGFloat(r.count - 1)
      for i in r { widths[i] = total <= room ? needs[i] + (room - total) / CGFloat(r.count) : needs[i] * room / max(total, 1) }
    }
    let heights = rows.map { r in r.map { subviews[$0].sizeThatFits(ProposedViewSize(width: widths[$0], height: nil)).height }.max() ?? 0 }
    return (rows, widths, heights, full)
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let p = plan(proposal, subviews)
    return CGSize(width: p.width, height: p.heights.reduce(0, +) + gap * CGFloat(max(p.rows.count - 1, 0)))
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    let p = plan(ProposedViewSize(width: bounds.width, height: bounds.height), subviews)
    var y = bounds.minY
    for (k, r) in p.rows.enumerated() {
      var x = bounds.minX
      for i in r {
        subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: p.widths[i], height: p.heights[k]))
        x += p.widths[i] + gap
      }
      y += p.heights[k] + gap
    }
  }
}

/// A card's buttons (Android's `ButtonRow`): side by side at the end of the line at their full size.
/// When they don't all fit (a narrow phone, large text, a long translation) they go onto as many
/// lines as they need, and every line fills the whole width, its buttons sharing it, so the lines
/// line up at both edges and read as one set (the owner, 17 Dec 2026: lines lined up on their own
/// each started somewhere else). [fill]: lines fill the width even when everything fits on one.
struct ButtonRow<Content: View>: View {
  var spacing: CGFloat = 10
  var fill = false
  @ViewBuilder var content: Content

  var body: some View {
    ButtonRowLayout(spacing: spacing, fill: fill) { content }
      .environment(\.stretchesButtons, true)
  }
}

extension EnvironmentValues {
  /// The quiet and main buttons take the width they're offered, not just their words' (in a [ButtonRow]).
  @Entry var stretchesButtons = false
}

struct ButtonRowLayout: SwiftUI.Layout {
  var spacing: CGFloat = 10
  var fill = false

  private func lines(_ widths: [CGFloat], _ room: CGFloat) -> [[Int]] {
    var lines: [[Int]] = [], line: [Int] = [], used: CGFloat = 0
    for (i, w) in widths.enumerated() {
      if !line.isEmpty, used + spacing + w > room + 0.5 {
        lines.append(line)
        line = []
        used = 0
      }
      used += (line.isEmpty ? 0 : spacing) + w
      line.append(i)
    }
    if !line.isEmpty { lines.append(line) }
    return lines
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
    let room = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? .infinity
    let ls = lines(sizes.map(\.width), room)
    let width = ls.map { l in l.reduce(0) { $0 + sizes[$1].width } + spacing * CGFloat(l.count - 1) }.max() ?? 0
    let height = ls.map { l in l.map { sizes[$0].height }.max() ?? 0 }.reduce(0, +) + spacing * CGFloat(max(ls.count - 1, 0))
    return CGSize(width: room.isFinite ? room : width, height: height)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
    let ls = lines(sizes.map(\.width), bounds.width)
    let stretch = fill || ls.count > 1
    var y = bounds.minY
    for l in ls {
      let h = l.map { sizes[$0].height }.max() ?? 0
      let own = l.reduce(0) { $0 + sizes[$1].width } + spacing * CGFloat(l.count - 1)
      // Wrapped: the spare room shared out evenly, so the line runs edge to edge.
      let extra = stretch ? max(bounds.width - own, 0) / CGFloat(l.count) : 0
      var x = stretch ? bounds.minX : bounds.maxX - own
      for i in l {
        let slot = sizes[i].width + extra
        let size = stretch ? subviews[i].sizeThatFits(ProposedViewSize(width: slot, height: sizes[i].height)) : sizes[i]
        // A button that can't stretch sits in the middle of its share.
        subviews[i].place(at: CGPoint(x: x + max(slot - size.width, 0) / 2, y: y + (h - size.height) / 2), proposal: ProposedViewSize(width: stretch ? slot : sizes[i].width, height: sizes[i].height))
        x += slot + spacing
      }
      y += h + spacing
    }
  }
}
