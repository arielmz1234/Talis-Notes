import SwiftUI

/// A card over the screen, as Android's `DialogCard` shows one: the screen dims behind it (unless
/// [dim] is off, as for confirmations), the card sits in the middle (above the keyboard), and a tap
/// outside closes it. Drawn by the app rather than as a system sheet, so iOS adds no panel of its
/// own behind the card. It arrives from 96% with a strong ease-out and leaves faster than it came.
struct DialogOverlay<Card: View>: View {
  var dim = true
  var onClose: () -> Void
  @ViewBuilder var card: Card
  @Environment(\.tali) private var c
  /// A phone on its side. Read from the size class, never from the room left: the keyboard coming
  /// up on an upright phone shrank the room below the limit, the card swapped layouts, and the name
  /// field it was typing in was made again and lost the keyboard (the owner, 5 Dec 2026).
  @Environment(\.verticalSizeClass) private var heightClass

  var body: some View {
    ZStack {
      (dim ? c.scrim : Color.clear).contentShape(Rectangle()).ignoresSafeArea()
        .onTapGesture(perform: onClose)
        .transition(.opacity)
        .accessibilityHidden(true)
      GeometryReader { geo in
        if heightClass == .compact {
          // A phone on its side: a card taller than the screen scrolls as a whole, so every part of
          // it can be reached (its own scrolling middle had no room left). A tap beside it still closes.
          ScrollView {
            card
              .frame(maxWidth: max(geo.size.width - 48, 0))
              .padding(.vertical, 12)
              .frame(width: geo.size.width)
              .frame(minHeight: geo.size.height)
              .background(Color.clear.contentShape(Rectangle()).onTapGesture(perform: onClose))
              .environment(\.wholeCard, true)
          }
          .scrollBounceBehavior(.basedOnSize)
          .scrollIndicators(.hidden)
        } else {
          card
            // Never wider than the screen less 24 pt each side, whatever its contents would like.
            .frame(maxWidth: max(geo.size.width - 48, 0))
            // 24 pt clear of the top and bottom, so a card too tall for the screen gets that much
            // height (its middle scrolls) and never runs past the edges.
            .padding(.vertical, 24)
            .frame(width: geo.size.width, height: geo.size.height)
        }
      }
        .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.96)), removal: .opacity.combined(with: .scale(scale: 0.98))))
    }
    .accessibilityAddTraits(.isModal)
  }
}

/// The card itself (Android's `DialogCard` column): the soft cloud surface on a lilac shadow,
/// 28 pt inside, as wide as the screen allows up to [width].
struct DialogCard<Content: View>: View {
  var width: CGFloat = 520
  var padding: CGFloat = 28
  @ViewBuilder var content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 0) { content }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(padding)
      .cloudSurface(radius: 24, crown: .none, shadowDepth: 12, card: true)
      .frame(maxWidth: width)
  }
}

/// The middle of a card, between its title and its buttons (Android's `CardBody`): on a screen too
/// short for the card it scrolls, so the buttons under it are never cut off.
struct CardBody<Content: View>: View {
  var maxHeight: CGFloat = .infinity
  /// Scrolls only when the card doesn't fit the screen, and is its full height otherwise (Backups,
  /// Settings: the owner, 10 Dec 2026: Backups ran off the screen and couldn't be scrolled).
  var fits = false
  @ViewBuilder var content: Content
  @State private var contentHeight: CGFloat?

  @Environment(\.wholeCard) private var wholeCard

  var body: some View {
    // A phone on its side scrolls the whole card instead (`DialogOverlay`), so the middle doesn't.
    // (One layout or the other, never swapped while open: a swap made its name field again and the
    // keyboard dropped.)
    if wholeCard {
      VStack(alignment: .leading, spacing: 0) { content }
    } else if fits {
      // Always the same scroll view (nothing is made again, so a fold she opened or a backup's
      // status stays), never taller than what's in it: it only scrolls when the card is short of room.
      ScrollView {
        VStack(alignment: .leading, spacing: 0) { content }
          .padding(.horizontal, 6)
          .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
      }
      .padding(.horizontal, -6)
      .scrollBounceBehavior(.basedOnSize)
      .frame(maxHeight: contentHeight ?? .infinity)
    } else {
      ScrollView {
        VStack(alignment: .leading, spacing: 0) { content }
          // Room at the sides, as Compose leaves across a scroll, for a gliding ring overshooting the last option.
          .padding(.horizontal, 6)
      }
      .padding(.horizontal, -6)
      .scrollBounceBehavior(.basedOnSize)
      .frame(maxHeight: maxHeight)
      .fixedSize(horizontal: false, vertical: true)
    }
  }
}

/// Buttons at the end of a card, Cancel before the main one (Android's `ButtonRow`, end-aligned;
/// wrapped, each line fills the card).
struct CardButtons<Content: View>: View {
  @ViewBuilder var content: Content
  var body: some View {
    ButtonRow(spacing: 10) { content }
  }
}

/// Inside a card that scrolls as a whole (a phone on its side): its parts don't scroll on their own.
extension EnvironmentValues {
  @Entry var wholeCard = false
}
