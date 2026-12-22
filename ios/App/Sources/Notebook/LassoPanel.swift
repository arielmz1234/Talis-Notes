import SwiftUI
import TaliCore

/// How the lasso picks things up, app-wide, under the names Android's `AppSettings` uses. Views
/// watch the same keys with `@AppStorage`; the canvas reads them here when it needs them.
@MainActor
enum LassoSettings {
  enum Key {
    static let free = "lassoFree"
    static let rect = "lassoRect"
    static let shot = "lassoShot"
    static let locked = "lassoLocked"
    static let images = "lassoSelectsImages"
    static let affects = "lassoAffects"

    static let all = [free, rect, shot, locked, images, affects]
  }

  private static var store: UserDefaults { .standard }

  /// Free form: trace over or touch things, instead of circling them.
  static var free: Bool { store.bool(forKey: Key.free) }
  /// A rectangle dragged out from a corner: what's inside it or touched by its edges (Android's `lassoRect`).
  static var rect: Bool { store.bool(forKey: Key.rect) }
  /// The lasso takes a picture of the rectangle around what's drawn, instead of picking it up.
  static var shot: Bool { store.bool(forKey: Key.shot) }
  /// The lasso picks locked things up too (to move them or unlock them).
  static var pickLocked: Bool { store.bool(forKey: Key.locked) }
  static var snapShapes: Bool { store.object(forKey: ShapeSettings.Key.snapShapes) as? Bool ?? true }

  /// Whether the lasso picks up something made with [pen]; pictures and text (no pen) follow Images
  /// (Android's `lassoHits`).
  static func hits(_ pen: PenType?) -> Bool {
    guard let pen else { return store.object(forKey: Key.images) as? Bool ?? true }
    return PenFilters.load(Key.affects).hits(pen)
  }
}

/// The lasso's settings (Android's `LassoPanel`, titled Select): the classic loop or free form, the
/// screenshot lasso, what it picks up, and whether locked things come too.
struct LassoPanel: View {
  @AppStorage(LassoSettings.Key.free) private var free = false
  @AppStorage(LassoSettings.Key.rect) private var rect = false
  @AppStorage(LassoSettings.Key.shot) private var shot = false
  @AppStorage(LassoSettings.Key.locked) private var pickLocked = false
  @AppStorage(LassoSettings.Key.images) private var images = true
  @State private var affects = PenFilters.load(LassoSettings.Key.affects)
  @Environment(\.tali) private var c

  var body: some View {
    ScrollingPanel(width: 340) {
      VStack(alignment: .leading, spacing: 0) {
        Text(L("select")).font(TaliType.titleLarge).foregroundStyle(c.ink)
        Spacer().frame(height: 14)
        // The loop, free form, or a rectangle dragged out from a corner.
        Segmented(
          options: [0, 1, 2],
          selected: Binding(get: { rect ? 2 : free ? 1 : 0 }, set: { k in
            free = k == 1
            rect = k == 2
          })
        ) { k in k == 1 ? L("free_form") : k == 2 ? L("lasso_rectangle") : L("lasso") }
        Spacer().frame(height: 10)
        Text(shot ? L("draw_around_anything_to_take_a") : rect ? L("drag_a_box_over_anything") : free ? L("trace_over_or_touch_anything_to") : L("circle_anything_to_move_resize_recolour"))
          .font(TaliType.bodyMedium).foregroundStyle(c.inkMuted).fixedSize(horizontal: false, vertical: true)
        Spacer().frame(height: 6)
        ToggleRow(label: L("screenshot"), on: $shot, detail: L("the_lasso_takes_a_picture_of")).accessibilityIdentifier("lasso-screenshot")
        Spacer().frame(height: 14)
        SectionLabel(text: L("picks_up"))
        Spacer().frame(height: 8)
        PenFilterChips(filter: $affects, images: $images)
        Spacer().frame(height: 10)
        ToggleRow(label: L("pick_up_locked_items"), on: $pickLocked, detail: L("to_move_them_or_unlock_them")).accessibilityIdentifier("lasso-locked")
      }
    }
    .onChange(of: affects) { _, new in PenFilters.save(new, LassoSettings.Key.affects) }
  }
}

/// The lasso's icons drawn as Android's `TaliIcons` draws them, in a 24-unit box: the lasso dotted
/// with its tail, free form as a dotted circle, and the two mirrors.
struct SelectIcon: View {
  enum Kind { case lasso, freeForm, rectangle, mirrorLeftRight, mirrorUpsideDown, group, ungroup }
  var kind: Kind
  var color: Color
  var size: CGFloat = 24

  var body: some View {
    Canvas { ctx, canvasSize in
      let k = canvasSize.width / 24
      func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }
      let line = StrokeStyle(lineWidth: 1.8 * k, lineCap: .round, lineJoin: .round)
      func dotted(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat, dashes: Int, start: CGFloat = 0) -> Path {
        var p = Path()
        let step = 2 * CGFloat.pi / CGFloat(dashes)
        for i in 0..<dashes {
          let t0 = start + CGFloat(i) * step
          let pts: [CGPoint] = (0...2).map { (j: Int) -> CGPoint in
            let a: CGFloat = t0 + step * 0.42 * CGFloat(j) / 2
            return pt(cx + rx * cos(a), cy + ry * sin(a))
          }
          p.move(to: pts[0])
          p.addLine(to: pts[1])
          p.addLine(to: pts[2])
        }
        return p
      }
      func wedge(_ points: [(CGFloat, CGFloat)]) -> Path {
        var p = Path()
        p.addLines(points.map { pt($0.0, $0.1) })
        p.closeSubpath()
        return p
      }
      switch kind {
      case .lasso:
        var tail = Path()
        tail.move(to: pt(8.2, 14.2))
        tail.addCurve(to: pt(8.8, 17.5), control1: pt(6.9, 15.4), control2: pt(7.2, 17.1))
        tail.addCurve(to: pt(9.4, 20.4), control1: pt(10.2, 17.9), control2: pt(10.4, 19.2))
        ctx.stroke(dotted(12, 9.3, 8.2, 5.5, dashes: 12), with: .color(color), style: line)
        ctx.stroke(tail, with: .color(color), style: line)
      case .freeForm:
        ctx.stroke(dotted(12, 12, 8.4, 8.4, dashes: 12, start: 0.13), with: .color(color), style: line)
      case .rectangle:
        // A dotted rectangle with its corner being pulled out (Android's `TaliIcons.RectSelect`).
        var box = Path()
        for (a, b) in [((4.5, 5.5), (6.5, 5.5)), ((9, 5.5), (11, 5.5)), ((13.5, 5.5), (15.5, 5.5)), ((18, 5.5), (19.5, 5.5)), ((19.5, 5.5), (19.5, 7)),
          ((19.5, 9.5), (19.5, 11.5)), ((19.5, 14), (19.5, 15.5)), ((4.5, 5.5), (4.5, 7)), ((4.5, 9.5), (4.5, 11.5)), ((4.5, 14), (4.5, 16)),
          ((4.5, 18.5), (6, 18.5)), ((8.5, 18.5), (10.5, 18.5)), ((13, 18.5), (14, 18.5))] as [((CGFloat, CGFloat), (CGFloat, CGFloat))] {
          box.move(to: pt(a.0, a.1))
          box.addLine(to: pt(b.0, b.1))
        }
        var corner = Path()
        corner.move(to: pt(16.4, 15.4))
        corner.addLine(to: pt(20.6, 19.6))
        corner.move(to: pt(20.6, 16.6))
        corner.addLine(to: pt(20.6, 19.6))
        corner.addLine(to: pt(17.6, 19.6))
        ctx.stroke(box, with: .color(color), style: line)
        ctx.stroke(corner, with: .color(color), style: line)
      case .group:
        // Two shapes overlapping inside a frame's four corners (Android's `TaliIcons.Group`).
        var p = Path()
        for (a, b, end) in [((4, 7), (4, 4), (7, 4)), ((17, 4), (20, 4), (20, 7)), ((20, 17), (20, 20), (17, 20)), ((7, 20), (4, 20), (4, 17))] as [((CGFloat, CGFloat), (CGFloat, CGFloat), (CGFloat, CGFloat))] {
          p.move(to: pt(a.0, a.1))
          p.addLine(to: pt(b.0, b.1))
          p.addLine(to: pt(end.0, end.1))
        }
        p.addRect(CGRect(x: 8 * k, y: 8 * k, width: 5.4 * k, height: 5.4 * k))
        p.addLines([pt(16, 10.8), pt(16, 16), pt(10.8, 16)])
        ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 1.6 * k, lineCap: .round, lineJoin: .round))
      case .ungroup:
        // Two shapes apart, and a cut between them.
        var p = Path()
        p.addRect(CGRect(x: 4 * k, y: 4 * k, width: 7 * k, height: 7 * k))
        p.addRect(CGRect(x: 13 * k, y: 13 * k, width: 7 * k, height: 7 * k))
        p.addLines([pt(15.2, 8.8), pt(19, 5)])
        p.addLines([pt(5, 19), pt(8.8, 15.2)])
        ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 1.6 * k, lineCap: .round, lineJoin: .round))
      case .mirrorLeftRight, .mirrorUpsideDown:
        // A wedge filled on one side of a gap, its reflection outlined on the other.
        let filled: [(CGFloat, CGFloat)] = [(10.4, 4.6), (10.4, 19.4), (4.2, 16.6), (5.6, 7.2)]
        let outlined: [(CGFloat, CGFloat)] = [(13.6, 4.6), (13.6, 19.4), (19.8, 16.6), (18.4, 7.2)]
        let turn: ((CGFloat, CGFloat)) -> (CGFloat, CGFloat) = { self.kind == .mirrorUpsideDown ? ($0.1, $0.0) : $0 }
        let thin = StrokeStyle(lineWidth: 1.6 * k, lineCap: .round, lineJoin: .round)
        ctx.fill(wedge(filled.map(turn)), with: .color(color))
        ctx.stroke(wedge(filled.map(turn)), with: .color(color), style: thin)
        ctx.stroke(wedge(outlined.map(turn)), with: .color(color), style: thin)
      }
    }
    .frame(width: size, height: size)
  }
}

/// The laser pointer drawn as Android's `TaliIcons.Laser`: a pointer held at a slant, its beam, and
/// the dot it makes with two sparks beside it.
struct LaserIcon: View {
  var color: Color
  var size: CGFloat = 24

  var body: some View {
    Canvas { ctx, canvasSize in
      let k = canvasSize.width / 24
      func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }
      let line = StrokeStyle(lineWidth: 1.8 * k, lineCap: .round, lineJoin: .round)
      var p = Path()
      p.move(to: pt(20.2, 3.8)); p.addLine(to: pt(13.4, 10.6))
      p.move(to: pt(21.4, 5)); p.addLine(to: pt(14.6, 11.8)); p.addLine(to: pt(12.2, 9.4)); p.addLine(to: pt(19, 2.6)); p.closeSubpath()
      p.move(to: pt(10.6, 13.4)); p.addLine(to: pt(7.4, 16.6))
      p.addEllipse(in: CGRect(x: 3.7 * k, y: 16.6 * k, width: 3.8 * k, height: 3.8 * k))
      p.move(to: pt(3, 15.2)); p.addLine(to: pt(2.2, 14.4))
      p.move(to: pt(8.6, 21)); p.addLine(to: pt(9.4, 21.8))
      ctx.stroke(p, with: .color(color), style: line)
    }
    .frame(width: size, height: size)
  }
}
