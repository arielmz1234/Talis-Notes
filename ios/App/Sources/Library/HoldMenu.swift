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
    .buttonStyle(HoldRowButtonStyle())
    .accessibilityLabel(label)
  }
}

struct HoldRowButtonStyle: ButtonStyle {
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

/// Holding a card in a scrolling list (Android's long press): one UIKit long press on the list's own
/// scroll view, which finds the card under the finger by where the cards are on screen. A hold
/// gesture on every card stopped the list from scrolling (SwiftUI's `LongPressGesture`, and UIKit
/// recognizers attached to the cards alike, the owner, 2 Dec 2026); one on the scroll view never
/// does: it waits 0.45 s, gives up as soon as the finger moves, and runs alongside the scroll.
@MainActor
final class HoldSpots {
  /// Where each card is, in window coordinates.
  var frames: [AnyHashable: CGRect] = [:]
  /// How many of each card's views are on screen: a lazy grid can bring a card's new view in before
  /// the old one goes, and the old one's leaving forgot where the card was (a hold there then did
  /// nothing, now and then, the owner, 2 Dec 2026).
  private var shown: [AnyHashable: Int] = [:]

  func appeared(_ id: AnyHashable) { shown[id, default: 0] += 1 }

  func left(_ id: AnyHashable) {
    let n = (shown[id] ?? 1) - 1
    if n <= 0 {
      shown[id] = nil
      frames[id] = nil
    } else {
      shown[id] = n
    }
  }

  /// The card under [p]; the nearest one within a few points when the finger is just off its edge.
  func card(at p: CGPoint) -> AnyHashable? {
    if let hit = frames.first(where: { $0.value.contains(p) }) { return hit.key }
    return frames.filter { $0.value.insetBy(dx: -6, dy: -6).contains(p) }.min { a, b in
      hypot(a.value.midX - p.x, a.value.midY - p.y) < hypot(b.value.midX - p.x, b.value.midY - p.y)
    }?.key
  }
}

extension View {
  /// This card can be held: [spots] knows where it is.
  func holdSpot(_ id: some Hashable, in spots: HoldSpots) -> some View {
    onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { spots.frames[AnyHashable(id)] = $0 }
      .onAppear { spots.appeared(AnyHashable(id)) }
      .onDisappear { spots.left(AnyHashable(id)) }
  }

  /// Put on the content of a scrolling list: holding one of its cards calls [onHold] with the card.
  func holdsCards(_ spots: HoldSpots, onHold: @escaping (AnyHashable) -> Void) -> some View {
    background(HoldInstaller(spots: spots, onHold: onHold).allowsHitTesting(false))
  }
}

private struct HoldInstaller: UIViewRepresentable {
  var spots: HoldSpots
  var onHold: (AnyHashable) -> Void

  func makeUIView(context: Context) -> Probe { Probe() }

  func updateUIView(_ v: Probe, context: Context) {
    v.spots = spots
    v.onHold = onHold
    v.install()
  }

  final class Probe: UIView, UIGestureRecognizerDelegate {
    var spots: HoldSpots?
    var onHold: (AnyHashable) -> Void = { _ in }
    private weak var scroll: UIScrollView?
    private lazy var press: UILongPressGestureRecognizer = {
      let g = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
      g.minimumPressDuration = 0.45
      // A resting finger drifts a little on glass; a scroll still wins as soon as it really moves.
      g.allowableMovement = 14
      g.cancelsTouchesInView = false
      g.delaysTouchesBegan = false
      g.delaysTouchesEnded = false
      g.delegate = self
      return g
    }()

    override init(frame: CGRect) {
      super.init(frame: frame)
      isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
      super.didMoveToWindow()
      install()
    }

    // And whenever it's laid out again: SwiftUI can put the list in a new scroll view (another
    // shelf, search), and the hold stayed on the old one.
    override func layoutSubviews() {
      super.layoutSubviews()
      install()
    }

    override func didMoveToSuperview() {
      super.didMoveToSuperview()
      install()
    }

    /// On the nearest scroll view above this (the list's own), once.
    func install() {
      guard window != nil else { return }
      var v = superview
      while let s = v, !(s is UIScrollView) { v = s.superview }
      guard let list = v as? UIScrollView, list !== scroll else { return }
      scroll?.removeGestureRecognizer(press)
      list.addGestureRecognizer(press)
      scroll = list
    }

    @objc private func held(_ g: UILongPressGestureRecognizer) {
      switch g.state {
      case .began:
        guard let id = spots?.card(at: g.location(in: nil)) else { return }
        HoldTracker.held = true
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        onHold(id)
      case .ended, .cancelled, .failed:
        // The tap that may fire as the held finger lifts has been told; a later tap is a tap.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { HoldTracker.held = false }
      default: break
      }
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
  }
}

/// A held card sinks a touch as its menu opens and comes back up.
struct HoldSink: ViewModifier {
  var sinking: Bool
  func body(content: Content) -> some View {
    content.scaleEffect(sinking ? 0.96 : 1).animation(.easeOut(duration: sinking ? 0.12 : 0.2), value: sinking)
  }
}
