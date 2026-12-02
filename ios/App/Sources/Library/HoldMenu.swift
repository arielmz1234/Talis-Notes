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

/// Pressing and holding a card (or a page): it sinks a touch as its menu opens; nothing else on the
/// screen moves or darkens.
///
/// On iOS 18 and later the hold is UIKit's own long press, which only begins once the finger has
/// rested 0.45 s and fails as soon as it moves, so the scroll view under it always gets its drags.
/// (SwiftUI's `LongPressGesture` on every card stopped the library scrolling, and a press that began
/// at once to sink the card took every touch from the sidebar and the library, the owner, 2 Dec 2026.)
/// iOS 17 keeps the SwiftUI gesture.
struct HoldPress: ViewModifier {
  var enabled = true
  var onHold: () -> Void
  @GestureState private var pressing = false
  @State private var sinking = false

  @ViewBuilder func body(content: Content) -> some View {
    if #available(iOS 18.0, *) {
      content
        .scaleEffect(sinking ? 0.96 : 1)
        .gesture(HoldRecognizer(enabled: enabled) {
          // Sinks as it's held, and comes back up as the menu opens (only this state animates, so a
          // tap's own changes, like the sidebar's gliding highlight, keep their animation).
          withAnimation(.easeOut(duration: 0.12)) { sinking = true }
          held()
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { withAnimation(.easeOut(duration: 0.2)) { sinking = false } }
        })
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

/// A finger rested on a card for the hold: UIKit's long press, recognized alongside everything else
/// (the scroll view's pan, the card's tap), never blocking them.
@available(iOS 18.0, *)
struct HoldRecognizer: UIGestureRecognizerRepresentable {
  var enabled = true
  var onHold: () -> Void

  final class Coordinator: NSObject, UIGestureRecognizerDelegate {
    nonisolated func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
  }

  func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

  func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
    let g = UILongPressGestureRecognizer()
    g.minimumPressDuration = 0.45
    g.allowableMovement = 10
    g.cancelsTouchesInView = false
    g.delaysTouchesBegan = false
    g.delaysTouchesEnded = false
    g.delegate = context.coordinator
    return g
  }

  func updateUIGestureRecognizer(_ g: UILongPressGestureRecognizer, context: Context) {
    g.isEnabled = enabled
  }

  func handleUIGestureRecognizerAction(_ g: UILongPressGestureRecognizer, context: Context) {
    switch g.state {
    case .began: onHold()
    case .ended, .cancelled, .failed:
      // The tap that may fire as the held finger lifts has been told; a later tap is a tap.
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { HoldTracker.held = false }
    default: break
    }
  }
}
