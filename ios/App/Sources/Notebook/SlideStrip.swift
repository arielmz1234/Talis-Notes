import SwiftUI
import TaliCore

/// The strip of pages down the left of the viewer (Android's `SlideStrip`): every page small, the
/// one in view ringed, tap one to glide to it. About 15% of a tablet's width, the pages fitted
/// beside it ([room]). Slid away to the left (or its ‹), it leaves a small tab at the edge that
/// brings it back (tap, or pull it out); it follows the finger and settles with a strong ease-out,
/// quicker leaving than arriving. Open or closed is kept for next time. On a phone it starts closed,
/// floats over the page and closes after a page is chosen.
struct SlideStrip: View {
  var count: Int
  var current: Int
  var kind: DocKind
  var aspect: CGFloat
  var phone: Bool
  var bridge: CanvasBridge
  var version: Int
  var onGo: (Int) -> Void
  /// The room it takes on the left (points), 0 when closed or floating.
  @Binding var room: CGFloat
  /// Where the strip shows on screen (window points): the panel while it's out, the small tab while
  /// it's away. The eye's mist plays there; this view itself fills the screen, and its frame put
  /// mist over everything (the owner, 1 Dec 2026).
  var onFrame: ((CGRect) -> Void)? = nil
  @AppStorage("stripOpen") private var stripOpen = true
  @State private var panelRect = CGRect.null
  @State private var tabRect = CGRect.null
  @State private var shown: CGFloat = -1
  @State private var drag: CGFloat = 0
  /// The strip's width, as last laid out.
  @State private var stripW: CGFloat = 160
  @Environment(\.tali) private var c

  /// Where the eye's mist plays over the open strip: a line as thick as a toolbar down the screen's
  /// edge beside it, so it's as quiet as the toolbars' (the owner, 1 Dec 2026: a mist over the strip
  /// itself was too much, even over just its top).
  static func mistSpot(_ panel: CGRect) -> CGRect {
    CGRect(x: max(panel.minX - edge, 0), y: panel.minY, width: 52, height: panel.height)
  }

  static let edge: CGFloat = 12
  static let gap: CGFloat = 8

  var body: some View {
    GeometryReader { geo in
      let w = phone ? min(max(geo.size.width * 0.34, 104), 150) : min(max(geo.size.width * 0.15, 132), 212)
      let full = w + Self.edge * 2
      let p = min(max((shown < 0 ? 0 : shown) + drag / full, 0), 1)
      ZStack(alignment: .leading) {
        // The tab left at the edge while the strip is away.
        tab
          .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
            tabRect = $0
            if p <= 0.5 { onFrame?($0) }
          }
          .opacity(Double(min(max(1 - p * 1.6, 0), 1)))
          .offset(x: -p * 24)
          .frame(maxHeight: .infinity)
          .gesture(dragGesture(full))
          .allowsHitTesting(p < 0.5)
        panel(width: w)
          .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
            panelRect = Self.mistSpot($0)
            if p > 0.5 { onFrame?(panelRect) }
          }
          .padding(.leading, Self.edge)
          .offset(x: -(1 - p) * full)
          .opacity(Double(min(p * 1.4, 1)))
          .gesture(dragGesture(full))
          .allowsHitTesting(p > 0.5)
      }
      .onAppear {
        stripW = w
        if shown < 0 { shown = (!phone && stripOpen) ? 1 : 0 }
        room = shown == 1 && !phone ? w + Self.edge + Self.gap : 0
      }
      .onChange(of: geo.size.width) { _, _ in
        stripW = w
        room = shown == 1 && !phone ? w + Self.edge + Self.gap : 0
      }
      .onChange(of: p > 0.5) { _, out in onFrame?(out ? panelRect : tabRect) }
      .onDisappear { room = 0 }
    }
  }

  private func settle(_ open: Bool, width w: CGFloat) {
    if !phone { stripOpen = open }
    room = open && !phone ? w + Self.edge + Self.gap : 0
    withAnimation(Ease.outStrong(duration: open ? 0.26 : 0.2)) {
      shown = open ? 1 : 0
      drag = 0
    }
  }

  private func dragGesture(_ full: CGFloat) -> some Gesture {
    DragGesture(minimumDistance: 10)
      .onChanged { v in
        guard abs(v.translation.width) > abs(v.translation.height) else { return }
        drag = v.translation.width
      }
      .onEnded { v in
        let p = (shown < 0 ? 0 : shown) + v.translation.width / full
        let speed = v.predictedEndTranslation.width - v.translation.width
        let open = abs(speed) > 60 ? speed > 0 : p > 0.5
        settle(open, width: full - Self.edge * 2)
      }
  }

  private var tab: some View {
    Button {
      settle(true, width: stripW)
    } label: {
      VStack(spacing: 2) {
        Image(systemName: "chevron.right").font(.system(size: 16, weight: .semibold)).foregroundStyle(c.accent)
        Text("\(current + 1)").font(TaliType.labelSmall).foregroundStyle(c.inkMuted)
      }
      .frame(width: 30, height: 86)
      .cloudSurface(radius: 14, shadowDepth: 5)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(L("show_pages"))
    .accessibilityIdentifier("strip-tab")
  }

  private func panel(width w: CGFloat) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 0) {
        VStack(alignment: .leading, spacing: 0) {
          Text(L(kind == .slides ? "slides" : "pages")).font(TaliType.titleSmall).foregroundStyle(c.ink).lineLimit(1).minimumScaleFactor(0.62)
          Text("\(current + 1) / \(count)").font(TaliType.labelSmall).foregroundStyle(c.inkFaint).lineLimit(1)
        }
        Spacer(minLength: 4)
        Button {
          settle(false, width: w)
        } label: {
          Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold)).foregroundStyle(c.inkMuted).frame(width: 40, height: 40)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("hide_pages"))
        .accessibilityIdentifier("strip-hide")
      }
      .padding(.leading, 14).padding(.trailing, 4).padding(.top, 6)
      ScrollViewReader { proxy in
        ScrollView(.vertical, showsIndicators: false) {
          LazyVStack(spacing: 10) {
            ForEach(0..<count, id: \.self) { i in
              StripPage(index: i, aspect: aspect, selected: i == current, bridge: bridge, version: version) {
                onGo(i)
                if phone { settle(false, width: w) }
              }
              .id(i)
            }
          }
          .padding(.leading, 6).padding(.trailing, 12).padding(.top, 6).padding(.bottom, 14)
        }
        // The page in view stays in view in the strip.
        .onChange(of: current) { _, now in withAnimation(Ease.outStrong(duration: 0.26)) { proxy.scrollTo(max(now - 1, 0), anchor: .top) } }
        .onAppear { proxy.scrollTo(max(current - 1, 0), anchor: .top) }
      }
    }
    .frame(width: w)
    .frame(maxHeight: .infinity)
    .cloudSurface(radius: 20, shadowDepth: 7)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("slide-strip")
  }
}

private struct StripPage: View {
  var index: Int
  var aspect: CGFloat
  var selected: Bool
  var bridge: CanvasBridge
  var version: Int
  var action: () -> Void
  @State private var picture: UIImage?
  @Environment(\.tali) private var c

  /// Pages already drawn, so a row scrolled back into view shows at once instead of being drawn
  /// again (each was drawn on the main thread, which made a fast scroll stutter).
  @MainActor private static let cache: NSCache<NSString, UIImage> = {
    let c = NSCache<NSString, UIImage>()
    c.countLimit = 160
    return c
  }()

  private var key: NSString { "\(ObjectIdentifier(bridge).hashValue)-\(index)-\(version)" as NSString }

  var body: some View {
    Button(action: action) {
      HStack(alignment: .top, spacing: 0) {
        Text("\(index + 1)").font(TaliType.labelMedium).foregroundStyle(selected ? c.accent : c.inkFaint)
          .frame(width: 24, alignment: .trailing).padding(.trailing, 6).padding(.top, 2)
        Color.white
          .aspectRatio(aspect, contentMode: .fit)
          .overlay { if let picture { Image(uiImage: picture).resizable().scaledToFill() } }
          .clipShape(RoundedRectangle(cornerRadius: 8))
          .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected ? c.accent : c.line, lineWidth: selected ? 2.5 : 1))
          // Only the page in view casts a soft shadow: one on every row was drawn off screen for each
          // as the strip scrolled.
          .shadow(color: c.accent.opacity(selected ? 0.18 : 0), radius: selected ? 6 : 0, y: 1)
          .animation(Ease.outStrong(duration: 0.18), value: selected)
      }
    }
    .buttonStyle(StripPress())
    .accessibilityLabel(L("look_at_page_n", index + 1))
    .accessibilityIdentifier("strip-page-\(index)")
    .onAppear { if picture == nil { picture = Self.cache.object(forKey: key) } }
    .task(id: version) {
      if let kept = Self.cache.object(forKey: key) {
        picture = kept
        return
      }
      // Rows flying past in a fast scroll are gone before this: only the ones she stops on are drawn.
      try? await Task.sleep(for: .milliseconds(90))
      if Task.isCancelled { return }
      if let made = bridge.pageImage(index, width: 240) {
        Self.cache.setObject(made, forKey: key)
        picture = made
      }
    }
  }
}

/// Pressed in a little, quickly, back a touch slower.
private struct StripPress: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed ? 0.96 : 1)
      .animation(Ease.outStrong(duration: configuration.isPressed ? 0.09 : 0.16), value: configuration.isPressed)
  }
}
