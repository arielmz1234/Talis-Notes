import SwiftUI

/// One cloud's puffs (x, y, r as shares of its width), how many of the first make the crown, and the
/// flat base joining them (ported from `ui/components/Clouds.kt`).
private struct CloudRecipe {
  let crown: Int
  let puffs: [(CGFloat, CGFloat, CGFloat)]
  let base: CGRect
}

private let recipes: [CloudRecipe] = [
  // Big cumulus.
  CloudRecipe(
    crown: 5,
    puffs: [
      (0.31, 0.25, 0.12), (0.49, 0.17, 0.165), (0.68, 0.235, 0.135), (0.83, 0.32, 0.09), (0.17, 0.33, 0.085),
      (0.12, 0.405, 0.06), (0.25, 0.40, 0.075), (0.38, 0.405, 0.08), (0.51, 0.40, 0.085), (0.64, 0.405, 0.08), (0.77, 0.40, 0.075), (0.88, 0.41, 0.055),
    ],
    base: CGRect(x: 0.12, y: 0.28, width: 0.76, height: 0.19)),
  // Long, low cloud.
  CloudRecipe(
    crown: 5,
    puffs: [
      (0.25, 0.30, 0.10), (0.42, 0.235, 0.14), (0.61, 0.27, 0.12), (0.78, 0.33, 0.085), (0.11, 0.36, 0.07),
      (0.08, 0.415, 0.045), (0.18, 0.41, 0.06), (0.30, 0.41, 0.065), (0.43, 0.41, 0.07), (0.56, 0.41, 0.07), (0.69, 0.41, 0.065), (0.81, 0.41, 0.06), (0.90, 0.415, 0.045),
    ],
    base: CGRect(x: 0.08, y: 0.30, width: 0.82, height: 0.17)),
  // Small, round puff.
  CloudRecipe(
    crown: 4,
    puffs: [
      (0.36, 0.22, 0.17), (0.62, 0.24, 0.16), (0.20, 0.34, 0.11), (0.82, 0.35, 0.10),
      (0.14, 0.41, 0.06), (0.27, 0.405, 0.08), (0.42, 0.405, 0.085), (0.58, 0.405, 0.085), (0.73, 0.405, 0.08), (0.87, 0.41, 0.06),
    ],
    base: CGRect(x: 0.14, y: 0.28, width: 0.73, height: 0.19)),
]

/// The box is a little taller than the cloud so its floating shadow has room.
private let cloudAspect: CGFloat = 0.56

/// One fluffy cartoon cloud: sunlit puffs on top, a soft blue-lilac underside and a gentle shadow
/// floating beneath. Drawn into one layer (`drawingGroup`), so drifting it costs nothing.
struct Cloud: View {
  var width: CGFloat = 160
  var variant = 0
  @Environment(\.tali) private var c

  var body: some View {
    let recipe = recipes[variant % recipes.count]
    Canvas { ctx, size in
      let w = size.width
      func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGRect { CGRect(x: (x - r) * w, y: (y - r) * w, width: r * 2 * w, height: r * 2 * w) }
      // The shadow.
      var shadowCtx = ctx
      shadowCtx.addFilter(.blur(radius: w * 0.03))
      shadowCtx.fill(Path(ellipseIn: CGRect(x: w * 0.12, y: w * 0.47, width: w * 0.76, height: w * 0.06)), with: .color(c.skyCloudShadow))

      var body = Path()
      for (x, y, r) in recipe.puffs { body.addEllipse(in: circle(x, y, r)) }
      let b = recipe.base
      body.addRoundedRect(
        in: CGRect(x: b.minX * w, y: b.minY * w, width: b.width * w, height: b.height * w), cornerSize: CGSize(width: b.height * w / 2, height: b.height * w / 2))
      let top = recipe.puffs.map { $0.1 - $0.2 }.min()! * w
      let bottom = recipe.puffs.map { $0.1 + $0.2 }.max()! * w
      ctx.fill(
        body,
        with: .linearGradient(
          Gradient(stops: [
            .init(color: c.skyCloudTop, location: 0), .init(color: c.skyCloudTop, location: 0.42), .init(color: c.skyCloudMid, location: 0.78),
            .init(color: c.skyCloudLow, location: 1),
          ]), startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: bottom)))

      var inside = ctx
      inside.clip(to: body)
      // The glow: crown puffs lifted a touch and blurred so far that no circle edge survives.
      var glow = Path()
      for i in 0..<recipe.crown {
        let (x, y, r) = recipe.puffs[i]
        glow.addEllipse(in: circle(x - r * 0.05, y - r * 0.12, r * 0.92))
      }
      var glowCtx = inside
      glowCtx.addFilter(.blur(radius: w * 0.045))
      glowCtx.fill(glow, with: .color(c.skyCloudTop.opacity(0.95)))
      // Creases: a soft shade along the lower rim of each crown puff.
      var crease = inside
      crease.addFilter(.blur(radius: w * 0.014))
      for i in 1..<recipe.crown {
        let (x, y, r) = recipe.puffs[i]
        let start = x < 0.5 ? 63.0 : 27.0
        var arc = Path()
        arc.addArc(center: CGPoint(x: x * w, y: y * w), radius: r * w * 0.97, startAngle: .degrees(start), endAngle: .degrees(start + 90), clockwise: false)
        crease.stroke(arc, with: .color(c.skyCloudMid.opacity(0.55)), style: StrokeStyle(lineWidth: w * 0.022, lineCap: .round))
      }
    }
    .frame(width: width, height: width * cloudAspect)
    .drawingGroup()
  }
}

/// A cloud drifting gently from side to side. Tapped, it bursts: it swells a touch and melts into
/// mist, then quietly forms again a few seconds later somewhere else in the sky, clear of the other
/// clouds (Android's burstable `Cloud`; it stays where it was when there's no room). Placed at [at]
/// in the sky (`SkyClouds`), whose `SkyRoom` knows where every cloud is.
struct DriftingCloud: View {
  var width: CGFloat
  var variant = 0
  var drift: CGFloat = 10
  var period: Double = 9
  var alpha: Double = 1
  var at: CGPoint = .zero
  var room: SkyRoom?
  @State private var out = false
  /// How far it has moved from [at] by forming again elsewhere.
  @State private var shift: CGSize = .zero
  @State private var id = UUID()
  @State private var gone: Double = 0
  @State private var pressed = false
  @State private var puffStart: Date?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @AppStorage("minimal") private var minimal = false

  var body: some View {
    if !minimal {
      Cloud(width: width, variant: variant)
        .scaleEffect(1 + 0.08 * gone)
        .blur(radius: 8 * gone)
        .opacity(alpha * (1 - gone))
        .overlay {
          if let start = puffStart {
            PuffPlayer(start: start, duration: PuffTiming.burstMist)
          }
        }
        // A UIKit control (see ToolIcon): quick taps this near the top of the screen were often lost.
        // Over the cloud itself, not the room for its shadow.
        .overlay(alignment: .top) {
          TapCatcher(enabled: gone < 0.3, oval: true, pressed: $pressed, action: burst)
            .frame(width: width * 0.9, height: width * 0.48)
        }
        .offset(x: out ? drift : -drift)
        .offset(x: at.x + shift.width, y: at.y + shift.height)
        .onAppear {
          note()
          guard !reduceMotion, !ProcessInfo.processInfo.arguments.contains("-uitest") else { return }
          withAnimation(.easeInOut(duration: period / 2).repeatForever(autoreverses: true)) { out = true }
        }
        .onChange(of: at) { note() }
        .onDisappear { room?.set(id, nil) }
    }
  }

  /// Tells the sky where its tap area is now.
  private func note() {
    room?.set(id, CloudTap.box(width: width, drift: drift).offsetBy(dx: at.x + shift.width, dy: at.y + shift.height))
  }

  private func burst() {
    guard gone < 0.3 else { return }
    UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.6)
    puffStart = Date()
    withAnimation(Ease.outStrong(duration: PuffTiming.elementLeave)) { gone = 1 }
    Task { @MainActor in
      try? await Task.sleep(for: .seconds(PuffTiming.burstMist))
      puffStart = nil
      try? await Task.sleep(for: .seconds(PuffTiming.reformAfter - PuffTiming.burstMist))
      // Gone from sight: move it while nobody can see it, then let it form there.
      if let room, let moved = room.newShift(for: id, at: at, width: width, drift: drift, current: shift) {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { shift = moved }
        note()
      }
      withAnimation(Ease.outStrong(duration: 1.1)) { gone = 0 }
    }
  }
}

/// The sky behind the library's heading: two soft blues meeting, fading into the background.
struct SkyBand: View {
  var height: CGFloat = 320
  @Environment(\.tali) private var c

  var body: some View {
    ZStack {
      // As Android's SkyBand: from the top-left corner to the right edge 60% down (a diagonal to
      // the bottom corner gave the band more of the second colour than Android's).
      Canvas { ctx, s in
        ctx.fill(Path(CGRect(origin: .zero, size: s)), with: .linearGradient(Gradient(colors: [c.skyFrom, c.skyTo]), startPoint: .zero, endPoint: CGPoint(x: s.width, y: s.height * 0.6)))
      }
      LinearGradient(stops: [.init(color: .clear, location: 0.35), .init(color: c.background, location: 1)], startPoint: .top, endPoint: .bottom)
    }
    .frame(height: height)
  }
}

/// Clouds scattered across the sky band, arranged by the screen's width.
struct SkyClouds: View {
  var width: CGFloat
  /// A phone on its side, where the top-left cloud would sit on ☰.
  var clearOfMenu = false
  /// The tablet's side menu is a glass panel: no cloud behind it (refracted, it smeared into a blob).
  var clearOfSidebar = false
  @State private var room = SkyRoom()

  var body: some View {
    room.width = width
    room.topLimit = width < Layout.phoneWidth ? 30 : 0
    room.keepClear = clearOfSidebar ? CGRect(x: -2000, y: -2000, width: 2000 + 290, height: 4000)
      : clearOfMenu ? CGRect(x: -2000, y: -2000, width: 2000 + 96, height: 2000 + 120) : .null
    return ZStack(alignment: .topLeading) {
      if width >= 1100 {
        if !clearOfSidebar { DriftingCloud(width: 96, variant: 1, drift: 5, period: 23, alpha: 0.55, at: CGPoint(x: 196, y: 104), room: room) }
        DriftingCloud(width: 84, variant: 2, drift: 4, period: 26, alpha: 0.5, at: CGPoint(x: width - 196 - 84, y: 118), room: room)
        if !clearOfSidebar { DriftingCloud(width: 190, variant: 2, drift: 8, period: 14, at: CGPoint(x: -24, y: 18), room: room) }
        DriftingCloud(width: 230, variant: 1, drift: 12, period: 17, at: CGPoint(x: 300, y: 8), room: room)
        DriftingCloud(width: 260, variant: 0, drift: 14, period: 20, at: CGPoint(x: width / 2 - 130 + 170, y: 12), room: room)
        DriftingCloud(width: 170, variant: 2, drift: 8, period: 12, at: CGPoint(x: width - 20 - 170, y: 26), room: room)
        Sparkle(size: 11).offset(x: clearOfSidebar ? 560 : 230, y: 40)
        Sparkle(size: 13).offset(x: width / 2 - 60, y: 26)
        Sparkle(size: 9, opacity: 0.85).offset(x: width - 230, y: 76)
      } else if width < Layout.phoneWidth {
        // A phone: three, clear of each other (one under another couldn't be tapped) and below the
        // status bar.
        DriftingCloud(width: width * 0.4, variant: 2, drift: 5, period: 14, at: CGPoint(x: -22, y: 40), room: room)
        DriftingCloud(width: width * 0.58, variant: 0, drift: 6, period: 19, at: CGPoint(x: width * 0.4, y: 34), room: room)
        DriftingCloud(width: 90, variant: 1, drift: 5, period: 23, alpha: 0.55, at: CGPoint(x: width * 0.46, y: 38 + width * 0.29), room: room)
        Sparkle(size: 11).offset(x: width * 0.4, y: 116)
      } else {
        DriftingCloud(width: 90, variant: 1, drift: 5, period: 23, alpha: 0.55, at: CGPoint(x: clearOfSidebar ? 300 : 170, y: 110), room: room)
        if !clearOfMenu && !clearOfSidebar { DriftingCloud(width: 180, variant: 2, drift: 8, period: 14, at: CGPoint(x: -24, y: 18), room: room) }
        DriftingCloud(width: 230, variant: 0, drift: 12, period: 19, at: CGPoint(x: width * 0.36, y: 10), room: room)
        DriftingCloud(width: 160, variant: 2, drift: 8, period: 12, at: CGPoint(x: width - 16 - 160, y: 30), room: room)
        Sparkle(size: 11).offset(x: clearOfSidebar ? 320 : 214, y: 42)
        Sparkle(size: 9, opacity: 0.85).offset(x: width - 190, y: 96)
      }
    }
    .frame(width: width, alignment: .topLeading)
  }
}

/// Where a sky cloud takes taps: the oval inside the box over the cloud itself (not the room for its
/// shadow), a little fuller than the oval so its puffs at the corners count too.
enum CloudTap {
  /// How far round the oval taps still count (1 = the oval itself).
  static let reach: CGFloat = 1.3

  /// The tap box of a cloud [width] wide, from its top-left corner, widened by how far it drifts.
  static func box(width w: CGFloat, drift: CGFloat) -> CGRect {
    CGRect(x: w * 0.05 - drift, y: 0, width: w * 0.9 + drift * 2, height: w * 0.48)
  }

  /// Whether [p] lands on the cloud whose tap box is [r].
  static func hits(_ r: CGRect, _ p: CGPoint) -> Bool {
    guard r.contains(p), r.width > 0, r.height > 0 else { return false }
    let dx = (p.x - r.midX) / (r.width / 2), dy = (p.y - r.midY) / (r.height / 2)
    return dx * dx + dy * dy <= reach
  }

  /// Whether two clouds' tap areas come within [gap] of each other.
  static func meet(_ a: CGRect, _ b: CGRect, gap: CGFloat) -> Bool {
    let grown = b.insetBy(dx: -gap, dy: -gap)
    guard a.intersects(grown) else { return false }
    for i in 0...12 {
      for j in 0...6 {
        let p = CGPoint(x: a.minX + a.width * CGFloat(i) / 12, y: a.minY + a.height * CGFloat(j) / 6)
        if hits(a, p) && hits(grown, p) { return true }
      }
    }
    return false
  }
}

/// Where the library's sky clouds are, so one that forms again after bursting finds a new place in
/// the sky (Android's `SkyRoom`): anywhere across it, near its own height, at least half its width
/// from where it was, never on another cloud's tap area or over what the sky keeps clear.
@MainActor final class SkyRoom {
  var width: CGFloat = 0
  var topLimit: CGFloat = 0
  var keepClear: CGRect = .null
  private var spots: [UUID: CGRect] = [:]

  func set(_ id: UUID, _ box: CGRect?) { spots[id] = box }

  /// A new offset from [at] for the cloud [id], or nil when there's no room (it stays put).
  func newShift(for id: UUID, at: CGPoint, width w: CGFloat, drift: CGFloat, current: CGSize) -> CGSize? {
    guard width > w else { return nil }
    let box = CloudTap.box(width: w, drift: drift)
    let others = spots.filter { $0.key != id }.map(\.value)
    let now = at.x + current.width
    for _ in 0..<200 {
      let x = CGFloat.random(in: -20...(width - w + 20))
      if abs(x - now) < w * 0.5 { continue }
      let y = max(topLimit, at.y + CGFloat.random(in: -22...22))
      let spot = box.offsetBy(dx: x, dy: y)
      if !keepClear.isNull && spot.intersects(keepClear) { continue }
      if others.contains(where: { CloudTap.meet(spot, $0, gap: 6) }) { continue }
      return CGSize(width: x - at.x, height: y - at.y)
    }
    return nil
  }
}

/// A four-point sparkle.
struct Sparkle: View {
  var size: CGFloat = 10
  var opacity: Double = 1
  var color: Color = .white

  var body: some View {
    Canvas { ctx, s in
      let w = s.width, h = s.height
      var p = Path()
      p.move(to: CGPoint(x: w / 2, y: 0))
      p.addQuadCurve(to: CGPoint(x: w, y: h / 2), control: CGPoint(x: w * 0.56, y: h * 0.44))
      p.addQuadCurve(to: CGPoint(x: w / 2, y: h), control: CGPoint(x: w * 0.56, y: h * 0.56))
      p.addQuadCurve(to: CGPoint(x: 0, y: h / 2), control: CGPoint(x: w * 0.44, y: h * 0.56))
      p.addQuadCurve(to: CGPoint(x: w / 2, y: 0), control: CGPoint(x: w * 0.44, y: h * 0.44))
      ctx.fill(p, with: .color(color.opacity(opacity)))
    }
    .frame(width: size, height: size)
  }
}
