import SwiftUI
import TaliCore

/// A notebook's hold menu (Android's card menu): the app's own small card beside the notebook,
/// instead of the system's, which dimmed the screen and lifted a second copy of the card over the first.
struct HoldMenu<Content: View>: View {
  @ViewBuilder var content: Content
  @Environment(\.tali) private var c

  var body: some View {
    VStack(alignment: .leading, spacing: 0) { content }
      .padding(.horizontal, 8).padding(.vertical, 8)
      .frame(width: 280)
      .environment(\.tali, c)
      .presentationCompactAdaptation(.popover)
      .presentationBackground(c.surface)
  }
}

/// One action in a hold menu: an icon and its name; a warning one in red.
struct HoldMenuRow: View {
  var icon: String
  var label: String
  var warning = false
  var action: () -> Void
  @Environment(\.tali) private var c

  var body: some View {
    Button(action: action) {
      HStack(spacing: 12) {
        Image(systemName: icon).font(.system(size: 16)).foregroundStyle(warning ? c.danger : c.inkMuted).frame(width: 20)
        Text(label).font(TaliType.bodyMedium).foregroundStyle(warning ? c.danger : c.ink).lineLimit(1)
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 8).frame(minHeight: 42).contentShape(Rectangle())
    }
    .buttonStyle(HoldRowStyle())
    .accessibilityLabel(label)
  }
}

private struct HoldRowStyle: ButtonStyle {
  @Environment(\.tali) private var c
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .background(RoundedRectangle(cornerRadius: 10).fill(configuration.isPressed ? c.accentSoft.opacity(0.7) : .clear))
  }
}

/// The cover colours in a hold menu: a row of dots, the current one ringed.
struct HoldMenuColours: View {
  var current: UInt32
  var onPick: (UInt32) -> Void
  @Environment(\.tali) private var c

  var body: some View {
    let columns = Array(repeating: GridItem(.fixed(26), spacing: 6), count: 8)
    LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
      ForEach(Covers.all, id: \.self) { col in
        let on = col | 0xFF00_0000 == current | 0xFF00_0000
        Circle().fill(Color(argb: col)).frame(width: 22, height: 22)
          .overlay(Circle().stroke(on ? c.accent : .clear, lineWidth: 2).padding(-3))
          .frame(width: 26, height: 26)
          .contentShape(Circle())
          .onTapGesture { onPick(col) }
          .accessibilityLabel(L("colour"))
          .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
      }
    }
    .padding(.horizontal, 8).padding(.vertical, 6)
  }
}

/// Whether the press that's ending was a hold: the tap that can still fire as the finger lifts after
/// a hold asks, and is dropped (it opened the notebook that was held, now and then).
@MainActor
enum HoldTracker {
  static var held = false

  /// True once after a hold, for the tap at the end of the same press.
  static func takeHold() -> Bool {
    defer { held = false }
    return held
  }
}

/// Pressing and holding a card (or a page): it sinks a touch while held and comes back up as its
/// menu opens; nothing else on the screen moves or darkens.
///
/// On iOS 18 and later the hold is UIKit's own long press, recognized alongside the scroll view's
/// pan: SwiftUI's `LongPressGesture` on every card stopped the library from scrolling at all (the
/// owner, 2 Dec 2026). iOS 17 keeps the SwiftUI gesture.
struct HoldPress: ViewModifier {
  var enabled = true
  var onHold: () -> Void
  @GestureState private var pressing = false
  @State private var sinking = false

  @ViewBuilder func body(content: Content) -> some View {
    if #available(iOS 18.0, *) {
      content
        .scaleEffect(sinking ? 0.96 : 1)
        .animation(.easeOut(duration: sinking ? 0.35 : 0.2), value: sinking)
        .gesture(HoldRecognizer(enabled: enabled, onPressing: { sinking = $0 }, onHold: held))
    } else {
      content
        .scaleEffect(pressing ? 0.96 : 1)
        .animation(.easeOut(duration: pressing ? 0.35 : 0.2), value: pressing)
        .simultaneousGesture(
          LongPressGesture(minimumDuration: 0.45)
            .updating($pressing) { value, state, _ in state = value }
            // A new press: whatever an earlier hold left is forgotten.
            .onChanged { _ in HoldTracker.held = false }
            .onEnded { _ in held() },
          including: enabled ? .all : .subviews)
    }
  }

  private func held() {
    HoldTracker.held = true
    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    onHold()
  }
}

/// A finger held still on a card: says when it's pressing (to sink the card) and when it has been
/// held long enough. It never stops other gestures: a scroll that starts takes the touch and ends it.
@available(iOS 18.0, *)
struct HoldRecognizer: UIGestureRecognizerRepresentable {
  static let duration: Double = 0.45
  /// How far the finger may wander before it's a drag, not a hold.
  static let slop: CGFloat = 10
  var enabled = true
  var onPressing: (Bool) -> Void
  var onHold: () -> Void

  @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
    var timer: Timer?
    var start: CGPoint = .zero
    var fired = false
    var onPressing: (Bool) -> Void = { _ in }
    var onHold: () -> Void = {}

    func fire() {
      timer = nil
      fired = true
      onPressing(false)
      onHold()
    }

    nonisolated func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
  }

  func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

  func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
    let g = UILongPressGestureRecognizer()
    // Begins at once (so the card can sink), and the time is kept here.
    g.minimumPressDuration = 0
    g.allowableMovement = .greatestFiniteMagnitude
    g.cancelsTouchesInView = false
    g.delaysTouchesBegan = false
    g.delaysTouchesEnded = false
    g.delegate = context.coordinator
    return g
  }

  func updateUIGestureRecognizer(_ g: UILongPressGestureRecognizer, context: Context) {
    g.isEnabled = enabled
    context.coordinator.onPressing = onPressing
    context.coordinator.onHold = onHold
  }

  func handleUIGestureRecognizerAction(_ g: UILongPressGestureRecognizer, context: Context) {
    let k = context.coordinator
    switch g.state {
    case .began:
      k.timer?.invalidate()
      k.fired = false
      k.start = g.location(in: g.view)
      // A new press: whatever an earlier hold left is forgotten.
      HoldTracker.held = false
      k.onPressing = onPressing
      k.onHold = onHold
      onPressing(true)
      k.timer = Timer.scheduledTimer(withTimeInterval: Self.duration, repeats: false) { [weak k] _ in
        MainActor.assumeIsolated { k?.fire() }
      }
    case .changed:
      let p = g.location(in: g.view)
      if !k.fired, hypot(p.x - k.start.x, p.y - k.start.y) > Self.slop {
        k.timer?.invalidate()
        k.timer = nil
        onPressing(false)
      }
    default:
      k.timer?.invalidate()
      k.timer = nil
      if !k.fired { onPressing(false) }
    }
  }
}
