import QuartzCore
import SwiftUI

/// What a gliding highlight is painted with: one colour, or colours running left to right across
/// the whole container (Android's horizontal gradient brushes, which span the container).
enum SlideFill: Equatable {
  case color(Color)
  case across([Color])
}

/// One highlight that glides from option to option, instead of each option switching its own
/// background (Android's `SlidingSelection`). Options say where they are with `slidingOption`; the
/// container draws the highlight with `slidingHighlight`. Its edges move on springs, the leading
/// edge stiffer than the trailing one, so it stretches as it travels and settles into the new option.
extension View {
  /// Marks this as the option [key] of the selection [group]. [fill] overrides the container's
  /// highlight for this option (a folder's own colour); the highlight blends between them as it
  /// moves. [clipped] options show only inside the group's `slidingClip` area (a scrolled list): the
  /// highlight keeps its whole shape and slides out of sight with its option.
  func slidingOption(_ key: some Hashable, in group: Namespace.ID, fill: SlideFill? = nil, clipped: Bool = false) -> some View {
    let id = SlideID(group: group, key: key)
    return transformAnchorPreference(key: SlideMap.self, value: .bounds) { $0.options[id] = SlideOption(bounds: $1, fill: fill, clipped: clipped) }
  }

  /// The visible part of a scrolling list of [group]'s options.
  func slidingClip(in group: Namespace.ID) -> some View {
    // Merged with what's inside: setting it outright would drop every option in the list.
    transformAnchorPreference(key: SlideMap.self, value: .bounds) { $0.clips[group] = $1 }
  }

  /// Draws [group]'s highlight under the option [selected], or nothing when it's nil. A [ring] width
  /// draws an outline instead of a fill; [lift] adds a soft shadow under it; [above] draws it over
  /// the options (for swatches that would hide it).
  func slidingHighlight(
    _ group: Namespace.ID, selected: AnyHashable?, fill: SlideFill, corner: CGFloat, ring: CGFloat = 0, lift: Bool = false, above: Bool = false
  ) -> some View {
    modifier(SlidingHighlight(group: group, selected: selected, fill: fill, corner: corner, ring: ring, lift: lift, above: above))
  }
}

private struct SlideID: Hashable {
  let group: Namespace.ID
  let key: AnyHashable
}

private struct SlideOption {
  let bounds: Anchor<CGRect>
  let fill: SlideFill?
  let clipped: Bool
}

private struct SlideMap: PreferenceKey {
  var options: [SlideID: SlideOption] = [:]
  var clips: [Namespace.ID: Anchor<CGRect>] = [:]

  static var defaultValue: SlideMap { SlideMap() }
  static func reduce(value: inout SlideMap, nextValue: () -> SlideMap) {
    let next = nextValue()
    value.options.merge(next.options) { $1 }
    value.clips.merge(next.clips) { $1 }
  }
}

private struct SlidingHighlight: ViewModifier {
  let group: Namespace.ID
  let selected: AnyHashable?
  let fill: SlideFill
  let corner: CGFloat
  let ring: CGFloat
  let lift: Bool
  let above: Bool
  @State private var glide = Glide()
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @AppStorage(GlassLook.key) private var glass = true
  @Environment(\.glassHere) private var glassHere

  func body(content: Content) -> some View {
    if above {
      content.overlayPreferenceValue(SlideMap.self) { map in layer(map) }
    } else {
      content.backgroundPreferenceValue(SlideMap.self) { map in layer(map) }
    }
  }

  private func layer(_ map: SlideMap) -> some View {
    GeometryReader { g in
      let option = selected.flatMap { map.options[SlideID(group: group, key: $0)] }
      let target = option.flatMap { o -> CGRect? in
        let r = g[o.bounds]
        return !r.isNull && r.width > 0 && r.height > 0 ? r : nil
      }
      let list = map.clips[group].map { g[$0] }
      GlidePaint(glide: glide, corner: corner, ring: ring, lift: lift, lens: ring == 0 && glass && glassHere && GlassLook.available)
        .modifier(GlideClip(glide: glide, size: g.size, on: list != nil))
        .onChange(of: GlideTarget(key: selected, rect: target, fill: option?.fill ?? fill, clip: option?.clipped == true ? list : nil), initial: true) { _, t in
          glide.go(t, reduceMotion: reduceMotion)
        }
    }
    // The option's place is read in plain left-to-right coordinates, so it's placed the same way:
    // in Hebrew or Arabic, `.position` counts from the right, and the Glass style's lens went to
    // the mirrored option (the Cloudy style's Canvas never flips). The owner, 8 Dec 2026.
    .environment(\.layoutDirection, .leftToRight)
    .allowsHitTesting(false)
  }
}

private struct GlideTarget: Equatable {
  let key: AnyHashable?
  let rect: CGRect?
  let fill: SlideFill
  /// The scrolled list the option is in; nil for one that's always whole.
  let clip: CGRect?
}

/// Cuts the highlight at the edges of the scrolled list its option is in, as the list cuts the
/// option's own words. (It used to be squeezed into what still showed, so the glass turned into a
/// thin strip as its folder scrolled away. The owner, 16 Dec 2026.)
private struct GlideClip: ViewModifier {
  let glide: Glide
  let size: CGSize
  let on: Bool

  func body(content: Content) -> some View {
    if on {
      // With nothing to cut, far enough out to leave the glass's own glow alone.
      let area = glide.clip?.insetBy(dx: -40, dy: 0) ?? CGRect(origin: .zero, size: size).insetBy(dx: -60, dy: -60)
      content
        .frame(width: size.width, height: size.height)
        .offset(x: -area.minX, y: -area.minY)
        .frame(width: max(area.width, 0), height: max(area.height, 0), alignment: .topLeading)
        .clipped()
        .offset(x: area.minX, y: area.minY)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    } else {
      content
    }
  }
}

/// Paints the highlight where [glide] has it now.
private struct GlidePaint: View {
  let glide: Glide
  let corner: CGFloat
  let ring: CGFloat
  let lift: Bool
  /// In the Glass style (the library) the highlight is a lens of Liquid Glass gliding between the
  /// options, as iOS 26's own selectors do, tinted with the option's fill.
  let lens: Bool

  var body: some View {
    if lens, #available(iOS 26.0, *) { glassLens } else { painted }
  }

  @available(iOS 26.0, *)
  private var glassLens: some View {
    let a = glide.shown
    let e = glide.edges
    let scale = 0.88 + 0.12 * a
    let w = max((e.r - e.l) * scale, 0)
    let h = max((e.b - e.t) * scale, 0)
    let radius = min(corner * scale, min(w, h) / 2)
    let tint: Color? =
      switch glide.to ?? glide.from {
      case .color(let c): c.opacity(0.6)
      case .across(let cs): cs.isEmpty ? nil : cs[cs.count / 2].opacity(0.6)
      case nil: nil
      }
    return Color.clear
      .frame(width: w, height: h)
      .glassEffect(Glass.regular.tint(tint), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
      .glassEffectTransition(.identity)
      .opacity(min(a * 1.4, 1))
      .position(x: (e.l + e.r) / 2, y: (e.t + e.b) / 2)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .opacity(a > 0.001 && w > 0 && h > 0 ? 1 : 0)
  }

  private var painted: some View {
    let a = glide.shown
    let edges = glide.edges
    let mix = glide.mix
    let from = glide.from
    let to = glide.to
    return Canvas { ctx, size in
      guard a > 0.001 else { return }
      let scale = 0.88 + 0.12 * a
      let w = (edges.r - edges.l) * scale
      let h = (edges.b - edges.t) * scale
      guard w > 0, h > 0 else { return }
      let cx = (edges.l + edges.r) / 2
      let cy = (edges.t + edges.b) / 2
      var rect = CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h)
      let radius = min(corner * scale, min(w, h) / 2)
      if lift {
        let shadow = Color(argb: 0xFF26_222E)
        ctx.fill(Path(roundedRect: rect.offsetBy(dx: 0, dy: 1.5), cornerRadius: radius), with: .color(shadow.opacity(0.05 * a)))
        ctx.fill(Path(roundedRect: rect.offsetBy(dx: 0, dy: 0.5), cornerRadius: radius), with: .color(shadow.opacity(0.04 * a)))
      }
      if ring > 0 { rect = rect.insetBy(dx: ring / 2, dy: ring / 2) }
      let shape = Path(roundedRect: rect, cornerRadius: max(radius - ring / 2, 0))
      func paint(_ fill: SlideFill, _ alpha: Double) {
        let shading: GraphicsContext.Shading =
          switch fill {
          case .color(let c): .color(c.opacity(alpha))
          case .across(let cs):
            .linearGradient(Gradient(colors: cs.map { $0.opacity(alpha) }), startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0))
          }
        if ring > 0 { ctx.stroke(shape, with: shading, lineWidth: ring) } else { ctx.fill(shape, with: shading) }
      }
      if let from, mix < 1 { paint(from, a * (1 - mix)) }
      if let to { paint(to, a * mix) }
    }
  }
}

/// The highlight's moving parts: its four edges on springs, how shown it is (popping in from a
/// little smaller), and the blend between two options' own fills.
@MainActor @Observable
private final class Glide {
  struct Edges: Equatable {
    var l: CGFloat = 0, t: CGFloat = 0, r: CGFloat = 0, b: CGFloat = 0
  }

  private(set) var edges = Edges()
  private(set) var shown: Double = 0
  private(set) var mix: Double = 1
  private(set) var from: SlideFill?
  private(set) var to: SlideFill?
  /// Where it may show: the scrolled list its option is in, and on the way there what it came from too.
  private(set) var clip: CGRect?

  @ObservationIgnored private var restClip: CGRect?
  @ObservationIgnored private var key: AnyHashable?
  @ObservationIgnored private var born: CFTimeInterval?
  @ObservationIgnored private var edgeMotion: [Motion] = Array(repeating: Motion(), count: 4)
  @ObservationIgnored private var shownMotion = Motion()
  @ObservationIgnored private var fade: (start: CFTimeInterval, from: Double)?
  @ObservationIgnored private var blend: CFTimeInterval?
  @ObservationIgnored private var link: CADisplayLink?
  @ObservationIgnored private var last: CFTimeInterval = 0

  /// A value riding a spring towards its target.
  struct Motion {
    var target: CGFloat = 0
    var velocity: CGFloat = 0
    var spring: Spring? = nil
    var threshold: CGFloat = 0.25
  }

  // Android's LEAD, TRAIL, EVEN and POP springs (mass 1).
  private static func spring(_ ratio: Double, _ stiffness: Double) -> Spring {
    Spring(mass: 1, stiffness: stiffness, damping: 2 * ratio * stiffness.squareRoot())
  }
  private static let lead = spring(0.8, 750)
  private static let trail = spring(0.86, 330)
  private static let even = spring(0.84, 500)
  private static let pop = spring(0.62, 400)

  func go(_ t: GlideTarget, reduceMotion: Bool) {
    let now = CACurrentMediaTime()
    // On something that has only just opened the highlight is simply there: popping in by itself, it
    // flashed as the notebook's menu opened (the owner, 4 Dec 2026).
    if born == nil { born = now }
    let still = reduceMotion || now - (born ?? now) < 0.3
    guard let target = t.rect else {
      // Fade out where it is, so it can come back from there.
      key = nil
      if shown > 0, fade == nil {
        shownMotion.spring = nil
        fade = (now, shown)
        run()
      }
      return
    }
    let sameKey = t.key == key
    let here = CGRect(x: edges.l, y: edges.t, width: edges.r - edges.l, height: edges.b - edges.t)
    if !sameKey, let restClip, !restClip.intersects(here) {
      // Its option was scrolled out of sight: it comes up at the new one, not flying in from there.
      shown = 0
      shownMotion = Motion()
      fade = nil
    }
    restClip = t.clip
    let hidden = shown == 0 && fade == nil && shownMotion.spring == nil
    key = t.key
    fade = nil
    if t.fill != to {
      if !hidden && !sameKey && to != nil && !reduceMotion {
        from = to
        mix = 0
        blend = now
      } else {
        from = nil
        mix = 1
        blend = nil
      }
      to = t.fill
    }
    let goal = Edges(l: target.minX, t: target.minY, r: target.maxX, b: target.maxY)
    if hidden || sameKey || reduceMotion {
      // Appearing, or the same option moved (a scroll, a rotation): be there at once.
      edges = goal
      clip = t.clip
      for i in 0..<4 { edgeMotion[i] = Motion(target: value(goal, i)) }
      if reduceMotion || (still && hidden) { shown = 1; shownMotion = Motion(target: 1) } else if shownMotion.target != 1 || shown < 1 { popIn() }
      run()
      return
    }
    popIn()
    clip = t.clip?.union(here)
    let dx = target.midX - (edges.l + edges.r) / 2
    let dy = target.midY - (edges.t + edges.b) / 2
    // The edge facing the way it moves leads; the other follows a little behind, so it stretches.
    let horizontal = abs(dx) >= abs(dy)
    let springs: [Spring] = [
      horizontal ? (dx < 0 ? Glide.lead : Glide.trail) : Glide.even,
      !horizontal ? (dy < 0 ? Glide.lead : Glide.trail) : Glide.even,
      horizontal ? (dx > 0 ? Glide.lead : Glide.trail) : Glide.even,
      !horizontal ? (dy > 0 ? Glide.lead : Glide.trail) : Glide.even,
    ]
    for i in 0..<4 {
      edgeMotion[i].target = value(goal, i)
      edgeMotion[i].spring = springs[i]
    }
    run()
  }

  private func popIn() {
    shownMotion.target = 1
    shownMotion.threshold = 0.002
    if shownMotion.spring == nil && shown < 1 { shownMotion.spring = Glide.pop }
  }

  private func value(_ e: Edges, _ i: Int) -> CGFloat { [e.l, e.t, e.r, e.b][i] }

  private func run() {
    guard link == nil else { return }
    last = CACurrentMediaTime()
    let proxy = LinkProxy { [weak self] in
      self?.step()
      return self != nil
    }
    let l = CADisplayLink(target: proxy, selector: #selector(LinkProxy.tick(_:)))
    l.add(to: .main, forMode: .common)
    link = l
    step()
  }

  private func step() {
    let now = CACurrentMediaTime()
    let dt = min(max(now - last, 0), 1.0 / 30)
    last = now
    var busy = false
    var e = edges
    for i in 0..<4 {
      guard let s = edgeMotion[i].spring else { continue }
      var v = Double(value(e, i))
      var vel = Double(edgeMotion[i].velocity)
      s.update(value: &v, velocity: &vel, target: Double(edgeMotion[i].target), deltaTime: dt)
      if abs(v - Double(edgeMotion[i].target)) < 0.25 && abs(vel) < 0.25 {
        v = Double(edgeMotion[i].target)
        vel = 0
        edgeMotion[i].spring = nil
      } else {
        busy = true
      }
      edgeMotion[i].velocity = CGFloat(vel)
      switch i {
      case 0: e.l = CGFloat(v)
      case 1: e.t = CGFloat(v)
      case 2: e.r = CGFloat(v)
      default: e.b = CGFloat(v)
      }
    }
    if e != edges { edges = e }
    if clip != restClip, !edgeMotion.contains(where: { $0.spring != nil }) { clip = restClip }
    if let s = shownMotion.spring {
      var v = shown
      var vel = Double(shownMotion.velocity)
      s.update(value: &v, velocity: &vel, target: Double(shownMotion.target), deltaTime: dt)
      if abs(v - Double(shownMotion.target)) < 0.002 && abs(vel) < 0.002 {
        v = Double(shownMotion.target)
        vel = 0
        shownMotion.spring = nil
      } else {
        busy = true
      }
      shownMotion.velocity = CGFloat(vel)
      shown = v
    }
    if let f = fade {
      // Android's tween(150) with its default ease.
      let p = min((now - f.start) / 0.15, 1)
      shown = f.from * (1 - Ease.cubic(0.4, 0, 0.2, 1, p))
      if p >= 1 {
        fade = nil
        shown = 0
      } else {
        busy = true
      }
    }
    if let start = blend {
      let p = min((now - start) / 0.28, 1)
      mix = Ease.cubic(0.4, 0, 0.2, 1, p)
      if p >= 1 {
        blend = nil
        from = nil
      } else {
        busy = true
      }
    }
    if !busy {
      link?.invalidate()
      link = nil
    }
  }
}

/// CADisplayLink holds its target strongly; this keeps it from holding the glide, and stops the
/// link once the glide is gone.
private final class LinkProxy: NSObject {
  let onTick: @MainActor () -> Bool
  init(_ onTick: @escaping @MainActor () -> Bool) { self.onTick = onTick }
  @MainActor @objc func tick(_ link: CADisplayLink) { if !onTick() { link.invalidate() } }
}
