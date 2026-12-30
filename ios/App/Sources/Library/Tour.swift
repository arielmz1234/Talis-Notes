import SwiftUI

/// A tour step: a title, a few lines, and the little moving picture that shows it.
struct TourStep {
  var title: String
  var body: String
  var picture: AnyView

  /// Switch back after erasing: an iPad's step only (an iPhone has no Apple Pencil).
  @MainActor static var switchBack: [TourStep] {
    PhoneWriting.onPhone ? [] : [TourStep(title: L("switch_back_title"), body: L("switch_back_tour"), picture: AnyView(SwitchBackPicture()))]
  }
}

/// A short walk through the app for someone new (Android's `TourCard`), ending on the colour
/// families: the last step's button opens Settings ([onSettings]); Skip stays there too.
struct TourCard: View {
  var onDone: () -> Void
  var onSettings: () -> Void
  var body: some View {
    let first: [TourStep] = [
      TourStep(title: L("tour_write_title"), body: L("tour_write_body"), picture: AnyView(WritingPicture())),
      TourStep(title: L("tour_pages_title"), body: L("tour_pages_body"), picture: AnyView(NewPagePicture())),
      TourStep(title: L("tour_pens_title"), body: L("tour_pens_body"), picture: AnyView(PensPicture())),
      TourStep(title: L("tour_hold_title"), body: L("tour_hold_body"), picture: AnyView(HoldPicture())),
      TourStep(title: L("tour_subjects_title"), body: L("tour_subjects_body"), picture: AnyView(StackPicture())),
      TourStep(title: L("tour_lasso_title"), body: L("tour_lasso_body"), picture: AnyView(LassoPicture())),
      TourStep(title: L("tour_fingerhold_title"), body: L("tour_fingerhold_body"), picture: AnyView(FingerHoldPicture())),
      TourStep(title: L("tour_voice_title"), body: L("tour_voice_body"), picture: AnyView(VoicePicture())),
      TourStep(title: L("tour_pencil_title"), body: L("tour_pencil_body"), picture: AnyView(PencilPicture())),
    ]
    let rest: [TourStep] = [
      TourStep(title: L("tour_backup_title"), body: L("tour_backup_body_ios"), picture: AnyView(BackupPicture())),
      TourStep(title: L("tour_look_title"), body: L("tour_look_body"), picture: AnyView(ColoursPicture())),
    ]
    StepsCard(steps: first + TourStep.switchBack + rest, finish: L("settings"), onDone: onDone, onFinish: onSettings)
  }
}

/// A card that walks through [steps] one at a time (Android's `StepsCard`): a counter (after
/// [heading], if any) and Skip along the top, the step's picture beside its words, then dots, Back
/// and Next; the last step's button says [finish].
struct StepsCard: View {
  var steps: [TourStep]
  var finish: String
  var heading: String?
  var onDone: () -> Void
  /// What the last step's button does, when it isn't [onDone] (the tour's Settings); Skip then
  /// stays on the last step too.
  var onFinish: (() -> Void)?
  @Environment(\.tali) private var c
  @Environment(\.layoutDirection) private var direction
  /// A phone on its side: a smaller card all round (picture, words, spacing), well inside the screen.
  @Environment(\.verticalSizeClass) private var heightClass
  private var short: Bool { heightClass == .compact }
  @State private var at = 0
  @State private var forward = true
  @State private var width: CGFloat = 0

  private var last: Bool { at == steps.count - 1 }

  var body: some View {
    DialogCard(width: short ? 620 : 760, padding: short ? 20 : 28) {
      HStack(spacing: 0) {
        Text([heading, L("tour_step_n_of_n", at + 1, steps.count)].compactMap { $0 }.joined(separator: "  ·  "))
          .font(TaliType.labelMedium).foregroundStyle(c.inkFaint)
        Spacer(minLength: 0)
        if !last || onFinish != nil {
          Button(action: onDone) {
            Text(L("tour_skip")).font(TaliType.labelLarge).foregroundStyle(c.accent)
              .padding(.horizontal, 10).padding(.vertical, 6).contentShape(Rectangle())
          }
          .buttonStyle(.plain).contentShape(Rectangle())
          .accessibilityIdentifier("tour-skip")
        }
      }
      Spacer().frame(height: short ? 2 : 6)
      ZStack(alignment: .topLeading) {
        page(steps[at]).id(at).transition(slide)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      // The sliding steps stay inside the card: a short slide, cut at the content's edges.
      .padding(2).clipped().padding(-2)
      .background(GeometryReader { g in Color.clear.onAppear { width = g.size.width }.onChange(of: g.size.width) { _, w in width = w } })
      Spacer().frame(height: short ? 10 : 18)
      HStack(spacing: 0) {
        dots.frame(maxWidth: .infinity, alignment: .leading)
        if at > 0 {
          Button(L("back")) { go(at - 1) }.buttonStyle(QuietButtonStyle())
          Spacer().frame(width: 8)
        }
        Button(last ? finish : L("tour_next")) { if last { (onFinish ?? onDone)() } else { go(at + 1) } }
          .buttonStyle(PrimaryButtonStyle())
          .accessibilityIdentifier("tour-next")
      }
    }
  }

  /// Forward slides in from the reading side's end: from the right in English, the left in Hebrew.
  private var slide: AnyTransition {
    let sign: CGFloat = (forward ? 1 : -1) * (direction == .rightToLeft ? -1 : 1)
    return .asymmetric(
      insertion: .offset(x: 28 * sign).combined(with: .opacity).animation(Ease.outStrong(duration: 0.28).delay(0.06)),
      removal: .offset(x: -20 * sign).combined(with: .opacity).animation(.easeOut(duration: 0.14)))
  }

  private func go(_ i: Int) {
    forward = i > at
    withAnimation(Ease.outStrong(duration: 0.26)) { at = i }
  }

  @ViewBuilder private func page(_ step: TourStep) -> some View {
    if width > 560 {
      HStack(spacing: short ? 18 : 26) {
        frame(step.picture)
        words(step).frame(maxWidth: .infinity, alignment: .leading)
      }
    } else {
      VStack(spacing: 16) {
        frame(step.picture)
        words(step).frame(maxWidth: .infinity, alignment: .leading)
      }
      .frame(maxWidth: .infinity)
    }
  }

  private func words(_ step: TourStep) -> some View {
    VStack(alignment: .leading, spacing: short ? 6 : 10) {
      Text(step.title).font(short ? TaliType.titleLarge : TaliType.headlineSmall).foregroundStyle(c.ink)
      Text(step.body).font(short ? TaliType.bodyMedium : TaliType.bodyLarge).foregroundStyle(c.inkMuted).fixedSize(horizontal: false, vertical: true)
    }
  }

  private func frame(_ picture: AnyView) -> some View {
    PictureFrame(picture: picture)
      .scaleEffect(short ? 0.48 : 1)
      .frame(width: short ? 280 * 0.48 : 280, height: short ? 230 * 0.48 : 230)
  }

  /// One dot per step; the current one is a wider pill. Tapping a dot goes there. Many steps on a
  /// phone get smaller dots, so all of them still fit beside Back and Next.
  private var dots: some View {
    ViewThatFits(in: .horizontal) {
      dots(size: 8, current: 22, spacing: 6)
      dots(size: 6, current: 14, spacing: 4)
      dots(size: 5, current: 10, spacing: 3)
    }
  }

  private func dots(size: CGFloat, current: CGFloat, spacing: CGFloat) -> some View {
    HStack(spacing: spacing) {
      ForEach(steps.indices, id: \.self) { i in
        Capsule().fill(i == at ? c.accent : c.line)
          .frame(width: i == at ? current : size, height: size)
          .animation(Ease.outStrong(duration: 0.24), value: at)
          .contentShape(Rectangle().inset(by: -6))
          .onTapGesture { go(i) }
      }
    }
  }
}

/// A soft page a step's picture sits on.
struct PictureFrame: View {
  var picture: AnyView
  @Environment(\.tali) private var c

  var body: some View {
    picture.frame(width: 240, height: 200)
      .frame(width: 280, height: 230)
      .background(RoundedRectangle(cornerRadius: 22).fill(c.surface))
      .overlay(RoundedRectangle(cornerRadius: 22).stroke(c.line, lineWidth: 1))
      .environment(\.layoutDirection, .leftToRight)
  }
}

// MARK: The pictures: small drawings that loop, in the app's colours

/// 0..1 over [seconds], round and round; with Reduce Motion, held at [still].
struct Loop<Content: View>: View {
  var seconds: Double
  var still: Double
  @ViewBuilder var content: (Double) -> Content
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    if reduceMotion {
      content(still)
    } else {
      TimelineView(.animation) { tl in
        content(tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: seconds) / seconds)
      }
    }
  }
}

func phase(_ t: Double, _ from: Double, _ to: Double) -> Double { min(max((t - from) / (to - from), 0), 1) }

func ease(_ x: Double) -> Double { 1 - (1 - x) * (1 - x) * (1 - x) }

/// Joined-up "handwriting" from [x0] to [x1] on [baseline]: loops like cursive letters (a prolate
/// trochoid), smaller and taller by turns, with gaps between words.
func cursive(_ x0: CGFloat, _ x1: CGFloat, _ baseline: CGFloat, _ height: CGFloat, seed: Int = 0) -> [CGPoint] {
  let step = height * 0.42
  let loops = max(Int((x1 - x0) / (step * 2 * .pi)), 2)
  var out: [CGPoint] = []
  for i in 0...(loops * 24) {
    let t = CGFloat(i) / 24 * 2 * .pi
    let letter = i / 24 + seed
    let word = letter % 5 == 4
    let tall: CGFloat = letter % 3 == 1 ? 1.35 : 1
    let amp = (word ? 0.12 : 0.5) * height * tall
    let x = x0 + step * t + amp * 1.3 * sin(t)
    let y = baseline - amp * (1 - cos(t))
    if x > x1 { break }
    out.append(CGPoint(x: x, y: y))
  }
  return out
}

/// The first [part] of a polyline, as a path.
func partial(_ points: [CGPoint], _ part: Double) -> Path {
  var path = Path()
  guard let first = points.first, part > 0 else { return path }
  var total: CGFloat = 0
  for i in 1..<points.count { total += hypot(points[i].x - points[i - 1].x, points[i].y - points[i - 1].y) }
  var left = total * part
  path.move(to: first)
  for i in 1..<points.count {
    let a = points[i - 1], b = points[i]
    let seg = hypot(b.x - a.x, b.y - a.y)
    if left >= seg {
      path.addLine(to: b)
      left -= seg
    } else {
      let f = seg > 0 ? left / seg : 0
      path.addLine(to: CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f))
      break
    }
  }
  return path
}

func ink(_ ctx: GraphicsContext, _ path: Path, _ color: Color, _ width: CGFloat = 3) {
  ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
}

func line(_ ctx: GraphicsContext, _ a: CGPoint, _ b: CGPoint, _ color: Color, _ width: CGFloat, round: Bool = false) {
  var p = Path()
  p.move(to: a)
  p.addLine(to: b)
  ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: round ? .round : .butt))
}

func ruledPage(_ ctx: GraphicsContext, _ size: CGSize, _ c: TaliColors) {
  var y: CGFloat = 26
  while y < size.height {
    line(ctx, CGPoint(x: 0, y: y), CGPoint(x: size.width, y: y), c.line, 1)
    y += 26
  }
}

private struct WritingPicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    Loop(seconds: 3.6, still: 0.95) { t in
      Canvas { ctx, size in
        ruledPage(ctx, size, c)
        let w = size.width
        for l in 0...1 {
          let base = 26 * CGFloat(2 + l) - 3
          let pts = cursive(w * 0.08, w * (l == 0 ? 0.92 : 0.66), base, 13, seed: l * 2)
          let part = phase(t, Double(l) * 0.35, Double(l) * 0.35 + 0.4)
          ink(ctx, partial(pts, ease(part)), c.ink, 2.4)
        }
        let u = ease(phase(t, 0.8, 0.92))
        if u > 0 { line(ctx, CGPoint(x: w * 0.08, y: 104), CGPoint(x: w * 0.08 + w * 0.5 * u, y: 104), c.accent, 3, round: true) }
      }
    }
  }
}

private struct PensPicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    Loop(seconds: 3, still: 0.99) { t in
      Canvas { ctx, size in
        let w = size.width, h = size.height
        let colours = [c.ink, Color(argb: 0xFF2F_6FE0), Color(argb: 0xFFE0_457B)]
        for (i, col) in colours.enumerated() {
          let y = h * (0.25 + CGFloat(i) * 0.22)
          let pts = (0..<40).map { k -> CGPoint in
            let f = CGFloat(k) / 39
            let x: CGFloat = w * 0.1 + w * 0.62 * f
            return CGPoint(x: x, y: y + sin(f * .pi * 2) * 8)
          }
          ink(ctx, partial(pts, ease(phase(t, Double(i) * 0.18, Double(i) * 0.18 + 0.45))), col, 2 + CGFloat(i) * 2.4)
          let dot = CGPoint(x: w * 0.86, y: y)
          ctx.fill(Path(ellipseIn: CGRect(x: dot.x - 9, y: dot.y - 9, width: 18, height: 18)), with: .color(col))
          if Int(t * 3) % 3 == i {
            ctx.stroke(Path(ellipseIn: CGRect(x: dot.x - 13, y: dot.y - 13, width: 26, height: 26)), with: .color(c.accent), lineWidth: 2)
          }
        }
      }
    }
  }
}

private struct HoldPicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    Loop(seconds: 4.2, still: 0.9) { t in
      Canvas { ctx, size in
        let w = size.width, h = size.height
        let l = w * 0.18, r = w * 0.82, top = h * 0.22, b = h * 0.78
        let corners = [CGPoint(x: l, y: top), CGPoint(x: r, y: top), CGPoint(x: r, y: b), CGPoint(x: l, y: b), CGPoint(x: l, y: top)]
        var wobbly: [CGPoint] = []
        var clean: [CGPoint] = []
        for s in 0..<4 {
          let a = corners[s], z = corners[s + 1]
          let dx = z.x - a.x, dy = z.y - a.y
          let len = hypot(dx, dy)
          for k in 0..<24 {
            let f = CGFloat(k) / 24
            let wob = sin(f * .pi * 3 + CGFloat(s)) * 5 * sin(f * .pi)
            wobbly.append(CGPoint(x: a.x + dx * f - dy / len * wob, y: a.y + dy * f + dx / len * wob))
            clean.append(CGPoint(x: a.x + dx * f, y: a.y + dy * f))
          }
        }
        wobbly.append(CGPoint(x: l + 4, y: top + 3))
        clean.append(corners[0])
        let draw = ease(phase(t, 0, 0.4))
        let hold = phase(t, 0.42, 0.6)
        let snap = ease(phase(t, 0.6, 0.7))
        let pts = wobbly.indices.map { i in
          CGPoint(x: wobbly[i].x + (clean[i].x - wobbly[i].x) * snap, y: wobbly[i].y + (clean[i].y - wobbly[i].y) * snap)
        }
        ink(ctx, partial(pts, draw), c.ink, 3)
        if hold > 0 && snap < 1, let tip = wobbly.last {
          var arc = Path()
          arc.addArc(center: tip, radius: 14, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * hold), clockwise: false)
          ctx.stroke(arc, with: .color(c.accent), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
        if snap >= 1 {
          for p in [CGPoint(x: (l + r) / 2, y: top), CGPoint(x: r, y: (top + b) / 2), CGPoint(x: (l + r) / 2, y: b), CGPoint(x: l, y: (top + b) / 2)] {
            handle(ctx, p, c, radius: 5, width: 1.6)
          }
        }
      }
    }
  }
}

private struct LassoPicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    Loop(seconds: 4.2, still: 0.7) { t in
      Canvas { ctx, size in
        let w = size.width, h = size.height
        let cx = w * 0.36 + ease(phase(t, 0.55, 0.8)) * w * 0.22
        let cy = h * 0.5
        var tri = Path()
        tri.move(to: CGPoint(x: cx - 22, y: cy + 16))
        tri.addLine(to: CGPoint(x: cx, y: cy - 20))
        tri.addLine(to: CGPoint(x: cx + 22, y: cy + 16))
        tri.closeSubpath()
        ink(ctx, tri, c.ink, 2.6)
        line(ctx, CGPoint(x: cx - 34, y: cy + 16), CGPoint(x: cx + 34, y: cy + 16), c.ink, 2.6, round: true)
        let loop = (0..<60).map { k -> CGPoint in
          let a = -CGFloat.pi / 2 + CGFloat(k) / 59 * .pi * 2.1
          return CGPoint(x: cx + cos(a) * 58, y: cy + sin(a) * 46)
        }
        if t < 0.92 {
          ctx.stroke(
            partial(loop, ease(phase(t, 0.05, 0.45))), with: .color(c.accent), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [6, 6]))
        }
        let paste = phase(t, 0.82, 0.88)
        if paste > 0 {
          let p = CGPoint(x: w * 0.2, y: h * 0.18)
          ctx.fill(Path(roundedRect: CGRect(x: p.x - 28, y: p.y - 12, width: 56, height: 24), cornerRadius: 12), with: .color(c.accent.opacity(paste)))
        }
      }
    }
  }
}

/// Finger hold picks up: a fingertip lands on a box and holds (a ring fills), the box is picked up
/// (dashed frame, dots and its menu, as the lasso shows), the finger carries it with the menu out of
/// the way, and lifts: the menu comes back. Same timings as Android's `FingerHoldPicture`.
private struct FingerHoldPicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    Loop(seconds: 4.8, still: 0.45) { t in
      Canvas { ctx, size in
        let w = size.width, h = size.height
        // The whole scene fades in and out at the loop's ends, so the box's jump back isn't seen.
        let scene = phase(t, 0, 0.05) * (1 - phase(t, 0.95, 1))
        let carry = ease(phase(t, 0.5, 0.76))
        let bw: CGFloat = 74, bh: CGFloat = 52
        let box = CGRect(x: w * 0.3 - bw / 2 + w * 0.26 * carry, y: h * 0.52 - bh / 2 + h * 0.1 * carry, width: bw, height: bh)
        // A little dotted paper.
        var y: CGFloat = 18
        while y < h {
          var x: CGFloat = 18
          while x < w {
            ctx.fill(circle(CGPoint(x: x, y: y), 1.4), with: .color(c.line.opacity(scene)))
            x += 22
          }
          y += 22
        }
        let shape = Path(roundedRect: box, cornerRadius: 4)
        ctx.fill(shape, with: .color(c.accent.opacity(0.16 * scene)))
        ctx.stroke(shape, with: .color(c.ink.opacity(scene)), lineWidth: 2.6)
        let held = phase(t, 0.16, 0.36)
        let picked = t >= 0.36
        // Picked up and still: frame, dots and menu; while carried they step aside; back once let go.
        let shown: Double =
          !picked ? 0 : t < 0.5 ? ease(phase(t, 0.36, 0.42)) : t < 0.8 ? 1 - phase(t, 0.5, 0.54) : ease(phase(t, 0.8, 0.86))
        let pop = 1 + 0.05 * (1 - ease(phase(t, 0.36, 0.44)))
        if shown > 0 {
          let pad = 8 * pop
          let f = box.insetBy(dx: -pad, dy: -pad)
          let a = shown * scene
          ctx.stroke(Path(roundedRect: f, cornerRadius: 6), with: .color(c.accent.opacity(a)), style: StrokeStyle(lineWidth: 1.6, dash: [6, 4]))
          for p in [CGPoint(x: f.midX, y: f.minY), CGPoint(x: f.maxX, y: f.midY), CGPoint(x: f.midX, y: f.maxY), CGPoint(x: f.minX, y: f.midY)] {
            ctx.fill(circle(p, 4.5), with: .color(.white.opacity(a)))
            ctx.stroke(circle(p, 4.5), with: .color(c.accent.opacity(a)), lineWidth: 1.6)
          }
          // The menu: a small pill above, with its buttons.
          let mw: CGFloat = 92, mh: CGFloat = 26
          let m = CGRect(x: f.midX - mw / 2, y: f.minY - mh - 10 + 4 * (1 - shown), width: mw, height: mh)
          ctx.fill(Path(roundedRect: m.offsetBy(dx: 0, dy: 2), cornerRadius: mh / 2), with: .color(c.ink.opacity(0.10 * a)))
          ctx.fill(Path(roundedRect: m, cornerRadius: mh / 2), with: .color(c.surface.opacity(a)))
          ctx.stroke(Path(roundedRect: m, cornerRadius: mh / 2), with: .color(c.line.opacity(a)), lineWidth: 1)
          for k in 0..<4 {
            let r = CGRect(x: m.minX + mw * (0.2 + CGFloat(k) * 0.2) - 5, y: m.midY - 5, width: 10, height: 10)
            ctx.fill(Path(roundedRect: r, cornerRadius: 3), with: .color(c.inkMuted.opacity(a)))
          }
        }
        // The fingertip: lands, holds (its ring fills), carries, lifts.
        let down = ease(phase(t, 0.08, 0.16)) * (1 - phase(t, 0.78, 0.84))
        if down > 0 {
          let tip = CGPoint(x: box.midX + 6, y: box.midY + 10)
          let r = 15 * (1.25 - 0.25 * down)
          ctx.fill(circle(tip, r), with: .color(c.ink.opacity(0.16 * down * scene)))
          ctx.stroke(circle(tip, r), with: .color(c.ink.opacity(0.32 * down * scene)), lineWidth: 1.4)
          if held > 0 && !picked {
            var ring = Path()
            ring.addArc(center: tip, radius: r + 5, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * held), clockwise: false)
            ctx.stroke(ring, with: .color(c.accent.opacity(scene)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
          }
        }
      }
    }
  }
}

func circle(_ center: CGPoint, _ radius: CGFloat) -> Path {
  Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
}

/// A dot like a shape's handle: white, ringed in the accent.
func handle(_ ctx: GraphicsContext, _ at: CGPoint, _ c: TaliColors, radius: CGFloat = 5.5, width: CGFloat = 1.8) {
  ctx.fill(circle(at, radius), with: .color(.white))
  ctx.stroke(circle(at, radius), with: .color(c.accent), lineWidth: width)
}

func star(_ ctx: GraphicsContext, _ at: CGPoint, _ r: CGFloat, _ inner: CGFloat, _ color: Color) {
  var p = Path()
  for k in 0..<10 {
    let rr = k % 2 == 0 ? r : inner
    let a = -CGFloat.pi / 2 + CGFloat(k) * .pi / 5
    let q = CGPoint(x: at.x + rr * cos(a), y: at.y + rr * sin(a))
    if k == 0 { p.move(to: q) } else { p.addLine(to: q) }
  }
  p.closeSubpath()
  ctx.fill(p, with: .color(color))
}

private struct StackPicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    Loop(seconds: 3.6, still: 0.5) { t in
      Canvas { ctx, size in
        let w = size.width, h = size.height
        let grow = t < 0.5 ? ease(phase(t, 0.08, 0.45)) : 1 - ease(phase(t, 0.6, 0.95))
        let cell: CGFloat = 22
        let top = h * 0.1
        let height = cell * (2.2 + 5 * grow)
        let l = w * 0.36, r = w * 0.64
        ctx.stroke(Path(roundedRect: CGRect(x: l, y: top, width: r - l, height: height), cornerRadius: 3), with: .color(c.ink), lineWidth: 2.4)
        var y = top + cell
        while y < top + height - 4 {
          line(ctx, CGPoint(x: l, y: y), CGPoint(x: r, y: y), c.ink, 2)
          y += cell
        }
        let dot = CGPoint(x: (l + r) / 2, y: top + height)
        handle(ctx, dot, c, radius: 6, width: 2)
        var way = Path()
        way.move(to: CGPoint(x: dot.x, y: top + cell * 2.2))
        way.addLine(to: CGPoint(x: dot.x, y: top + cell * 7.2))
        ctx.stroke(way, with: .color(c.accent.opacity(0.35)), style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
        star(ctx, CGPoint(x: w * 0.82, y: h * 0.2), 13, 5.5, starGold)
      }
    }
  }
}

private let memoRed = Color(argb: 0xFFE5_484D)

private struct VoicePicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    Loop(seconds: 2.4, still: 0.25) { t in
      Canvas { ctx, size in
        let w = size.width, h = size.height
        ctx.stroke(Path(roundedRect: CGRect(x: w * 0.06, y: h * 0.08, width: w * 0.5, height: h * 0.84), cornerRadius: 8), with: .color(c.line), lineWidth: 1.5)
        for k in 0..<6 {
          let y = h * (0.2 + CGFloat(k) * 0.12)
          line(ctx, CGPoint(x: w * 0.12, y: y), CGPoint(x: w * 0.5, y: y), c.line, 1)
        }
        let b = CGPoint(x: w * 0.74, y: h * 0.32)
        let pulse = sin(t * 2 * .pi) * 0.5 + 0.5
        ctx.fill(circle(b, 20 + 6 * pulse), with: .color(memoRed.opacity(0.18)))
        ctx.fill(circle(b, 14), with: .color(memoRed))
        for k in 0..<9 {
          let x = w * 0.62 + CGFloat(k) * 9
          let wave: Double = sin(Double(k) * 1.3 + t * 2 * .pi * 2) * 0.5 + 0.5
          let amp = CGFloat(0.3 + 0.7 * wave) * 22
          line(ctx, CGPoint(x: x, y: h * 0.66 - amp / 2), CGPoint(x: x, y: h * 0.66 + amp / 2), c.accent, 4, round: true)
        }
      }
    }
  }
}

/// Apple Pencil lying along [y] from [l] to [r] (its tip to the right), and the two quick rings of
/// a double-tap on its side while [tapped] (0..1) runs.
func pencil(_ ctx: GraphicsContext, _ c: TaliColors, y: CGFloat, l: CGFloat, r: CGFloat, tapped: Double) {
  ctx.fill(Path(roundedRect: CGRect(x: l, y: y - 7, width: r - l, height: 14), cornerRadius: 4), with: .color(c.inkMuted))
  var tip = Path()
  tip.move(to: CGPoint(x: r, y: y - 7))
  tip.addLine(to: CGPoint(x: r + 22, y: y))
  tip.addLine(to: CGPoint(x: r, y: y + 7))
  tip.closeSubpath()
  ctx.fill(tip, with: .color(c.inkMuted.opacity(0.7)))
  ctx.fill(circle(CGPoint(x: r + 20, y: y), 2), with: .color(c.ink))
  for (from, to) in [(0.0, 0.45), (0.5, 0.95)] {
    let k = phase(tapped, from, to)
    guard k > 0 && k < 1 else { continue }
    ctx.stroke(circle(CGPoint(x: r - 22, y: y), 5 + 12 * k), with: .color(c.accent.opacity(1 - k)), lineWidth: 2)
  }
}

private struct PencilPicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    Loop(seconds: 3.4, still: 0.62) { t in
      Canvas { ctx, size in
        let w = size.width, h = size.height
        ruledPage(ctx, size, c)
        let pts = cursive(w * 0.12, w * 0.88, 26 * 3 - 3, 14, seed: 1)
        let wiped = ease(phase(t, 0.45, 0.8))
        let cut = w * 0.12 + w * 0.76 * wiped
        var word = ctx
        if wiped > 0 { word.clip(to: Path(CGRect(x: cut, y: 0, width: w - cut, height: h))) }
        ink(word, partial(pts, ease(phase(t, 0, 0.35))), c.ink, 2.6)
        if wiped > 0.01 && wiped < 0.99 {
          ctx.stroke(circle(CGPoint(x: cut, y: 26 * 3 - 9), 12), with: .color(c.accent), lineWidth: 2)
        }
        pencil(ctx, c, y: h * 0.84, l: w * 0.2, r: w * 0.74, tapped: phase(t, 0.33, 0.45))
      }
    }
  }
}

/// Switch back after erasing: a word is written, a double-tap picks the eraser, it takes the end of the
/// word, a ring fills for the wait, and the pen is back by itself and writes on. The two tools along
/// the bottom show which is in use.
struct SwitchBackPicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    Loop(seconds: 6.4, still: 0.97) { t in
      Canvas { ctx, size in draw(ctx, size, t) }
    }
  }

  private func draw(_ ctx: GraphicsContext, _ size: CGSize, _ t: Double) {
    let w = size.width, h = size.height, base: CGFloat = 26 * 2 - 3
    let from = w * 0.1, to = w * 0.9, cut = w * 0.52
    ruledPage(ctx, size, c)
    // The word, all but what's erased of its end.
    let word = cursive(from, to, base, 14, seed: 1)
    let wiped = CGFloat(ease(phase(t, 0.36, 0.5)))
    let edge = to + 14 - (to + 14 - cut) * wiped
    var kept = ctx
    if wiped > 0 { kept.clip(to: Path(CGRect(x: 0, y: 0, width: edge, height: h))) }
    ink(kept, partial(word, ease(phase(t, 0, 0.2))), c.ink, 2.6)
    if wiped > 0.01, wiped < 0.99 { ctx.stroke(circle(CGPoint(x: edge, y: base - 6), 12), with: .color(c.accent), lineWidth: 2) }
    // What's written once the pen is back.
    ink(ctx, partial(cursive(cut + 8, to, base, 14, seed: 3), ease(phase(t, 0.76, 0.92))), c.accent, 2.6)

    let picked = phase(t, 0.3, 0.34), back = phase(t, 0.68, 0.72)
    let erasing = CGFloat(ease(picked) - ease(back))
    let y = h * 0.55, pen = CGPoint(x: w * 0.36, y: y), eraser = CGPoint(x: w * 0.64, y: y)
    let at = CGPoint(x: pen.x + (eraser.x - pen.x) * erasing, y: y)
    ctx.fill(Path(roundedRect: CGRect(x: at.x - 23, y: at.y - 23, width: 46, height: 46), cornerRadius: 14), with: .color(c.accentSoft))
    for (name, o, on) in [("pencil.tip", pen, 1 - erasing), ("eraser", eraser, erasing)] {
      var icon = ctx.resolve(Image(systemName: name))
      icon.shading = .color(on > 0.5 ? c.accent : c.inkFaint)
      let k = 25 / max(icon.size.width, icon.size.height, 1)
      ctx.draw(icon, in: CGRect(x: o.x - icon.size.width * k / 2, y: o.y - icon.size.height * k / 2, width: icon.size.width * k, height: icon.size.height * k))
    }
    // The wait after the last pass.
    let wait = phase(t, 0.52, 0.68)
    if wait > 0, wait < 1 {
      var arc = Path()
      arc.addArc(center: eraser, radius: 28, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * wait), clockwise: false)
      ctx.stroke(arc, with: .color(c.accent), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
    }
    pencil(ctx, c, y: h * 0.87, l: w * 0.2, r: w * 0.74, tapped: phase(t, 0.2, 0.32))
  }
}

/// As in a notebook (`PageChrome.showSign`): pulled up past the last page, the sign in the space under
/// it turns from an arrow into a plus; let go, the new page is there, and the page scrolls on to it. It
/// ends as it began, so the loop has no jump (Android's `NewPagePicture`).
private struct NewPagePicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    Loop(seconds: 5.2, still: 0.55) { t in
      Canvas { ctx, size in draw(ctx, size, t) }
    }
  }

  private func draw(_ ctx: GraphicsContext, _ size: CGSize, _ t: Double) {
    let w = size.width, h = size.height
    let rest: CGFloat = 32, gap: CGFloat = 14
    let pull = CGFloat(ease(phase(t, 0.2, 0.5)))
    let added = t >= 0.62
    let scrolled = phase(t, 0.7, 0.94)
    let on = CGFloat(scrolled * scrolled * (3 - 2 * scrolled))
    let pulled = h * 0.66
    let space = rest + (pulled - rest) * pull
    // Each page is as tall as the picture.
    let bottom = h - space - (h + gap + rest - pulled) * on
    let pw = w * 0.62, px = (w - pw) / 2
    ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 12), with: .color(c.desk))
    func page(_ top: CGFloat) {
      ctx.fill(Path(roundedRect: CGRect(x: px, y: top, width: pw, height: h), cornerRadius: 4), with: .color(.white))
      var y = top + 18
      while y < top + h - 6 {
        line(ctx, CGPoint(x: px + 8, y: y), CGPoint(x: px + pw - 8, y: y), Color(argb: 0xFFE2_DDF0), 1)
        y += 18
      }
    }
    page(bottom - h)
    // Dark ink on the white page's lines, in dark mode too.
    for i in 0..<3 {
      let words = cursive(px + 12, px + pw * (i == 2 ? 0.6 : 0.86), bottom - h + 90 + 36 * CGFloat(i), 9, seed: i + 2)
      let from = 0.02 + Double(i) * 0.05
      ink(ctx, partial(words, phase(t, from, from + 0.05)), Color(argb: 0xFF2B_2640), 2)
    }
    if added { page(bottom + gap) }
    let show = min(max((space - rest - 6) / 40, 0), 1)
    guard !added, show > 0 else { return }
    let ready = pull >= 0.85
    let tone = Color(argb: c.isDark ? 0xFFC9_C3D6 : 0xFF77_718A).opacity(Double(show))
    let o = CGPoint(x: w / 2, y: (bottom + h) / 2 - 10)
    let r: CGFloat = 13, s: CGFloat = 6
    var sign = circle(o, r)
    if ready {
      sign.move(to: CGPoint(x: o.x - s, y: o.y))
      sign.addLine(to: CGPoint(x: o.x + s, y: o.y))
      sign.move(to: CGPoint(x: o.x, y: o.y - s))
      sign.addLine(to: CGPoint(x: o.x, y: o.y + s))
    } else {
      sign.move(to: CGPoint(x: o.x, y: o.y + s))
      sign.addLine(to: CGPoint(x: o.x, y: o.y - s))
      sign.addLine(to: CGPoint(x: o.x - s * 0.7, y: o.y - s * 0.3))
      sign.move(to: CGPoint(x: o.x, y: o.y - s))
      sign.addLine(to: CGPoint(x: o.x + s * 0.7, y: o.y - s * 0.3))
    }
    ink(ctx, sign, tone, 1.6)
    let words = ctx.resolve(Text(ready ? L("release_to_add_a_page") : L("drag_for_a_new_page")).font(.system(size: 12)).foregroundStyle(tone))
    ctx.draw(words, at: CGPoint(x: o.x, y: o.y + r + 14))
  }
}

/// A cloud, a page rising into it, and a tick once it's there (Android's `BackupPicture`).
private struct BackupPicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    Loop(seconds: 3.0, still: 0.8) { t in
      Canvas { ctx, size in
        let w = size.width, h = size.height
        let cx = w / 2, cy = h * 0.36
        let r = min(w, h) * 0.13
        for (o, rr) in [(CGPoint(x: cx - r * 1.1, y: cy + r * 0.3), r * 0.9), (CGPoint(x: cx, y: cy - r * 0.2), r * 1.2), (CGPoint(x: cx + r * 1.1, y: cy + r * 0.3), r * 0.85)] {
          ctx.fill(circle(o, rr), with: .color(c.accentSoft))
        }
        ctx.fill(Path(roundedRect: CGRect(x: cx - r * 2, y: cy + r * 0.1, width: r * 4, height: r * 1.1), cornerRadius: r * 0.55), with: .color(c.accentSoft))
        let rise = ease(phase(t, 0.05, 0.5))
        let pageY = h * 0.86 - (h * 0.86 - cy - r * 0.2) * rise
        let fade = 1 - phase(t, 0.5, 0.6)
        ctx.stroke(Path(roundedRect: CGRect(x: cx - 16, y: pageY - 20, width: 32, height: 40), cornerRadius: 4), with: .color(c.ink.opacity(fade)), lineWidth: 2)
        let tick = ease(phase(t, 0.6, 0.75))
        if tick > 0 {
          ink(ctx, partial([CGPoint(x: cx - 12, y: cy + 2), CGPoint(x: cx - 3, y: cy + 11), CGPoint(x: cx + 14, y: cy - 8)], tick), c.accent, 4)
        }
      }
    }
  }
}

/// The colour families, the ring gliding from one to the next and the sky following (Android's
/// `ColoursPicture`).
struct ColoursPicture: View {
  @Environment(\.tali) private var c
  var body: some View {
    Loop(seconds: 6.0, still: 0.3) { t in
      Canvas { ctx, size in
        let w = size.width, h = size.height
        // Lilac, Sky, Sage, Peach and Tangerine: each family's sky and its accent.
        let skies: [(Color, Color)] = [
          (Color(argb: 0xFFD9_CCF7), Color(argb: 0xFF8E_6CF0)), (Color(argb: 0xFFCF_E2F7), Color(argb: 0xFF3B_82D6)),
          (Color(argb: 0xFFD5_EADB), Color(argb: 0xFF2F_9E73)), (Color(argb: 0xFFFB_DCCB), Color(argb: 0xFFE0_7A5F)),
          (Color(argb: 0xFFFF_D9AE), Color(argb: 0xFFC9_4A0A)),
        ]
        let i = min(max(Int(t * Double(skies.count)), 0), skies.count - 1)
        ctx.fill(Path(roundedRect: CGRect(x: w * 0.06, y: h * 0.06, width: w * 0.88, height: h * 0.48), cornerRadius: 14), with: .color(skies[i].0))
        let r = min(w, h) * 0.07
        for (o, rr) in [(CGPoint(x: w * 0.32, y: h * 0.3), r), (CGPoint(x: w * 0.42, y: h * 0.24), r * 1.3), (CGPoint(x: w * 0.53, y: h * 0.3), r)] {
          ctx.fill(circle(o, rr), with: .color(.white))
        }
        for (k, sky) in skies.enumerated() {
          let o = CGPoint(x: w * (0.14 + CGFloat(k) * 0.18), y: h * 0.76)
          ctx.fill(circle(o, 12), with: .color(sky.1))
          if k == i { ctx.stroke(circle(o, 17), with: .color(c.accent), lineWidth: 2.2) }
        }
      }
    }
  }
}
