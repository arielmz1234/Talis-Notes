import SwiftUI

/// A status line (Android's `WorkingText`). While something is under way (the text ends with "…",
/// like "Backing up…"), the three dots hop one after another in a little wave, so she can see it's
/// working; when the text changes (to "Backed up." or an error) the new line rises in softly in place
/// of the old one. Still on the same "…" line after 10 s (a big restore from Drive or iCloud), a
/// quieter line under it says it can take a while, so she knows nothing is stuck.
struct WorkingText: View {
  var text: String
  var font: Font
  var color: Color

  init(_ text: String, font: Font, color: Color) {
    self.text = text
    self.font = font
    self.color = color
  }

  /// "Restoring 3 of 12…": only the numbers move on, in place, so a quick count doesn't blink.
  private var kind: String { text.hasSuffix("…") ? text.filter { !$0.isNumber } : text }

  var body: some View {
    line
      .id(kind)
      .transition(
        .asymmetric(
          insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.06)).combined(with: .offset(y: 6)),
          removal: .opacity.animation(.easeOut(duration: 0.12))))
      .animation(Ease.outStrong(duration: 0.26), value: kind)
  }

  @ViewBuilder private var line: some View {
    if text.hasSuffix("…") {
      Working(text: text, font: font, color: color)
    } else {
      Text(text).font(font).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
    }
  }
}

/// A line still under way: the words and the hopping dots, and after `slowAfter` seconds on the same
/// line (it's a new view for each kind of text, `.id(kind)`), a quieter line saying it can take a while.
private struct Working: View {
  var text: String
  var font: Font
  var color: Color
  @State private var slow = false
  static let slowAfter: Double = 10

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(alignment: .firstTextBaseline, spacing: 0) {
        Text(String(text.dropLast())).font(font).foregroundStyle(color)
        HoppingDots(font: font, color: color)
      }
      if slow {
        Text(L("this_may_take_a_while")).font(font).foregroundStyle(color.opacity(0.75))
          .transition(.opacity.combined(with: .offset(y: 4)))
      }
    }
    .fixedSize(horizontal: false, vertical: true)
    .task {
      try? await Task.sleep(for: .seconds(Self.slowAfter))
      if Task.isCancelled { return }
      withAnimation(Ease.outStrong(duration: 0.26)) { slow = true }
    }
  }
}

/// Three dots hopping in a wave: each rises and lands in 420 ms, 120 ms after the one before, and
/// the wave comes round every 1150 ms (Android's `HoppingDots`).
private struct HoppingDots: View {
  var font: Font
  var color: Color
  private static let wave = 1.15, hop = 0.42, gap = 0.12

  var body: some View {
    TimelineView(.animation) { context in
      let ms = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Self.wave)
      HStack(spacing: 0) {
        ForEach(0..<3, id: \.self) { i in
          let t = min(max((ms - Double(i) * Self.gap) / Self.hop, 0), 1)
          let up = sin(.pi * t)
          Text(".").font(font).foregroundStyle(color)
            .scaleEffect(1 + 0.25 * up, anchor: UnitPoint(x: 0.5, y: 0.8))
            .offset(y: -up * 5)
        }
      }
    }
    .accessibilityHidden(true)
  }
}
