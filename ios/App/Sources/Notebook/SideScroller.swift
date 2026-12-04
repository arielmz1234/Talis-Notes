import SwiftUI
import TaliCore
import UIKit

/// The part of the notebook the side scroller travels through, in the scroll view's own points:
/// A4 pages from the first to the last, an endless canvas what's written plus what's on screen.
struct ScrollSpan: Equatable {
  var top: CGFloat
  var bottom: CGFloat
  var viewTop: CGFloat
  var viewHeight: CGFloat
}

extension NoteCanvas.Coordinator {
  /// Android's `scrollSpan`: nil when the notebook fits on the screen (nothing to scroll). [content]
  /// is an endless canvas's writing (in points), worked out once while the scroller is awake.
  func scrollSpan(content: inout CGRect?) -> ScrollSpan? {
    guard let canvas, canvas.bounds.height > 0 else { return nil }
    let z = max(canvas.zoomScale, 0.01)
    let viewTop = canvas.contentOffset.y + canvas.contentInset.top
    let viewHeight = canvas.bounds.height - canvas.contentInset.top
    let top: CGFloat, bottom: CGFloat
    if paged {
      top = 0
      bottom = CGFloat(layout.rect(max(pageCount, 1) - 1).bottom) * z
    } else {
      if content == nil { content = contentBounds.map { CGRect($0) }.map { CGRect(x: $0.minX * z, y: $0.minY * z, width: $0.width * z, height: $0.height * z) } ?? .null }
      guard let c = content, !c.isNull else { return nil }
      top = min(c.minY, viewTop)
      bottom = max(c.maxY, viewTop + viewHeight)
    }
    guard bottom - top > viewHeight * 1.05 else { return nil }
    return ScrollSpan(top: top, bottom: bottom, viewTop: viewTop, viewHeight: viewHeight)
  }

  /// The side scroller dragged: the view's top to [y] (points in the scroll view).
  func scrollViewTo(_ y: CGFloat) {
    guard let canvas else { return }
    canvas.setContentOffset(CGPoint(x: canvas.contentOffset.x, y: y - canvas.contentInset.top), animated: false)
  }
}

/// Whether the side scroller shows, and where: woken by every move of the page, asleep 1.2 s after
/// the last (Android's `SideScroller`).
@MainActor @Observable
final class SideScrollerModel {
  var span: ScrollSpan?
  var awake = false
  /// Held: the span when the drag began, and how far down it is (0…1).
  var held: ScrollSpan?
  var dragFrac: CGFloat = 0
  @ObservationIgnored weak var bridge: CanvasBridge?
  @ObservationIgnored private var content: CGRect?
  @ObservationIgnored private var sleep: DispatchWorkItem?

  /// The page moved (scrolled, zoomed, or she dragged the thumb).
  func moved() {
    guard let coordinator = bridge?.coordinator else { return }
    if !awake { content = nil }
    let s = coordinator.scrollSpan(content: &content)
    if s != span { span = s }
    if !awake { awake = true }
    sleep?.cancel()
    let w = DispatchWorkItem { [weak self] in
      guard let self, self.held == nil else { return }
      self.awake = false
    }
    sleep = w
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.awakeFor, execute: w)
  }

  func begin() {
    guard let coordinator = bridge?.coordinator, let s = coordinator.scrollSpan(content: &content) else { return }
    held = s
    dragFrac = Self.frac(s)
  }

  func drag(by dy: CGFloat, travel: CGFloat) {
    guard let h = held else { return }
    dragFrac = min(max(dragFrac + dy / max(travel, 1), 0), 1)
    bridge?.coordinator?.scrollViewTo(h.top + dragFrac * max(h.bottom - h.top - h.viewHeight, 0))
  }

  func end() {
    held = nil
    moved()
  }

  /// 1.2 s, as on Android; a UI test (slower than that between two touches) may ask for longer.
  static let awakeFor: Double = {
    if ProcessInfo.processInfo.arguments.contains("-uitest"), let s = UserDefaults.standard.string(forKey: "scrollerAwake").flatMap(Double.init) { return s }
    return 1.2
  }()

  static func frac(_ s: ScrollSpan) -> CGFloat {
    min(max((s.viewTop - s.top) / max(s.bottom - s.top - s.viewHeight, 1), 0), 1)
  }
}

/// A slim thumb along the right edge, as long as the share of the notebook on screen. It fades in
/// while the page moves and away a moment after; held, it widens and dragging it travels through the
/// whole notebook, with a bubble beside it naming the page (Android's `SideScroller`, item 69b).
struct SideScroller: View {
  var model: SideScrollerModel
  /// The page in the middle of the screen (0-based) and how many there are.
  var page: Int
  var pages: Int
  @Environment(\.tali) private var c
  @State private var last: CGFloat = 0

  var body: some View {
    GeometryReader { geo in
      if let s = model.held ?? model.span {
        let held = model.held != nil
        let shown = model.awake || held
        let track = geo.size.height
        let thumb = max(44, track * min(s.viewHeight / max(s.bottom - s.top, 1), 1))
        let frac = held ? model.dragFrac : SideScrollerModel.frac(s)
        let y = (track - thumb) * frac
        ZStack(alignment: .topTrailing) {
          Capsule().fill(c.accent.opacity(held ? 0.85 : 0.45))
            .frame(width: held ? 10 : 5, height: thumb)
            .padding(.trailing, 4)
            .frame(width: 36, height: thumb, alignment: .trailing)
            .contentShape(Rectangle())
            .offset(y: y)
            .gesture(
              DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .onChanged { g in
                  if model.held == nil {
                    model.begin()
                    last = g.translation.height
                  }
                  model.drag(by: g.translation.height - last, travel: track - thumb)
                  last = g.translation.height
                }
                .onEnded { _ in
                  last = 0
                  model.end()
                })
            // Asleep it takes no touches: writing near the edge stays writing.
            .allowsHitTesting(shown)
            .accessibilityIdentifier("side-scroller")
          if held, page >= 0 {
            Text("\(page + 1) / \(pages)").font(TaliType.labelLarge).foregroundStyle(c.ink).lineLimit(1).fixedSize()
              .padding(.horizontal, 12).frame(height: 32)
              .background(Capsule().fill(c.surface))
              .overlay(Capsule().stroke(c.line, lineWidth: 1))
              .offset(x: -44, y: y + thumb / 2 - 16)
              .accessibilityIdentifier("side-scroller-page")
          }
        }
        .frame(width: geo.size.width, height: track, alignment: .topTrailing)
        .opacity(shown ? 1 : 0)
        .animation(.easeOut(duration: shown ? 0.15 : 0.4), value: shown)
        .animation(Ease.outStrong(duration: 0.16), value: held)
      }
    }
    .frame(width: 140)
  }
}
